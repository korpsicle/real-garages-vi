-- Puts Sunshine on the phone. From phone-kit 0.3.0 by dazacode (MIT OR Apache-2.0, third_party/phone-kit), renamed so both
-- can be installed.
--
-- Puts a tile on the iFruit home screen for each app in real_garages_phone/apps, and while one is open draws the phone
-- host's newest frame on the handset's own screen (a render target swapped in for the phone's, then given back). The
-- arrows or d-pad, A, B, X and Y go to the page instead of the game: every source of them is read here and only here
-- (lib/real_garages_buttons), so one press is one message.
-- The way a render target is put on the handset was worked out by vise-trailer (bagelshootingvertigo) and Palmshift
-- (Piixell); phone-kit has its own code for it.
--
-- Game calls from pages (`phone.call(fn, ...)`): the runtime answers `notify`; any other is emitted as an
-- `rgvi_phone.call` event {id, app, fn, args} for a script, which answers with
-- vise.events.emit("rgvi_phone.reply", {id = id, ok = true, v = value}). `phone.emit(name, v)` in a page arrives as
-- `rgvi_phone.app` {app, name, v}; a script sends an event to the open page with
-- vise.events.emit("rgvi_phone.to_page", {name = ..., v = ...}).

local D = require("ui_kit_draw")
local Buttons = require("real_garages_buttons")
local Input = require("real_garages_input")
local N = vise.native
local phone = vise.gameui.phone

local W, H = 690, 1206
local RT_FORMAT = 28 -- what Palmshift and vise-trailer allocate with
local MAX_TILES = 8 -- VISE's limit for added tiles
local KEEP_FRAMES = 2 -- frames kept loaded behind the newest
local WARM_DRAWS = 3 -- draws into a new render target before it goes on the handset
local CALL_TIMEOUT = 5
-- The game draws a frame or two behind scripts: after the phone has its own screen back, ours and
-- the last frames stay alive this long before they are freed, and controls stay blocked this long
-- after an app closes so the button that closed it does not also reach the phone.
local SETTLE = 0.5
-- The handset can leave the hand for a moment while an app is open (a crash, getting out of a vehicle, an animation
-- that swaps hands): the app waits this long for it before closing.
local LOST_GRACE = 4.0
local BLOCK_AFTER = 0.3

-- Controls the phone's own screens and the player react to, taken from the game while an app
-- is open (the list Palmshift found).
local BLOCK = {
	0x911CB09E, 0x0DC15ADD, 0x6319DB71, 0x4403F97F, 0xB1DA5574, 0x05CA7C52,
	0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4, 0x65F9EC5B, 0x82A9B758, 0xDEB34313,
	0x43DBF61F, 0x37933367, 0xC7B5340A, 0x308588E6, 0x22A3B800, 0x156F7119,
	0xD596CFB0, 0x771D6E13, 0x7C0162C0, 0x4CF871D0,
}
local buttons = Buttons.new()
local open_app: string? = nil -- the app on screen

local is_held = Input.reader(function(...) return N.call(...) end, "[rgvi-phone] ", function() return open_app ~= nil end)

local function log(s: string) vise.log("[rgvi-phone] " .. s) end
local function to_host(msg) vise.events.emit("rgvi_phone.to_host", msg) end
local function call(name: string, sig: string, ...) return N.call(name, sig, ...) end
local function valid(e) return type(e) == "string" and N.handle_valid(e) end

-- ---- state ----------------------------------------------------------------------------
local apps = {} -- id -> {label, icon, tile, icon_key}
local tile_app = {} -- tile id -> app id
local host_ok = true
local hello_at = -1
local warmed = false -- the host was told that the phone came out
local refused: string? = nil -- VISE can't put tiles on the phone this session ("not_supported"): asking again doesn't help

local opened_at = 0
local lost_at: number? = nil -- when the handset left the hand, while an app is open
local closing = false
local block_until = 0
local frames = {} -- loaded frames, oldest first: {key, name, seq}
local unreleased = {} -- picture keys VISE refused to release yet
local newest_seq = 0

local rt: any = { id = nil, entity = nil, original = nil, attached = false, confirmed = false, draws = 0, restoring = false,
	give_back_at = nil, gave_up = false }
local calls = {} -- id -> {app, at}: calls waiting for another script's answer
local queued = {} -- built-in calls to run on the next tick (natives only work inside vise.on_tick)

-- ---- pictures -------------------------------------------------------------------------
local function release(key: string)
	local ok, done = pcall(vise.gameui.picture_release, key)
	if not (ok and done == true) then table.insert(unreleased, key) end
end

local function retry_releases()
	if #unreleased == 0 then return end
	local still = unreleased
	unreleased = {}
	for _, key in still do release(key) end
end

local function drop_frames()
	for _, f in frames do release(f.key) end
	frames = {}
end

local function on_frame(path: string, seq: number)
	if not open_app or seq <= newest_seq then return end
	newest_seq = seq
	local name = "rgvi_frame_" .. seq
	local ok, key, why = pcall(vise.gameui.picture_load, path, name)
	if not ok or type(key) ~= "string" then
		log("frame " .. seq .. " not loaded: " .. tostring(if ok then why else key))
		return
	end
	for _, f in frames do
		if f.key == key then return end -- VISE gave back a cached picture: keep the one we have
	end
	table.insert(frames, { key = key, name = name, seq = seq })
	while #frames > KEEP_FRAMES + 1 do
		release(table.remove(frames, 1).key)
	end
end

-- ---- the handset's screen -------------------------------------------------------------
local function handset()
	local ped = call("PLAYER::PLAYER_PED_ID", "->h")
	if not valid(ped) then return nil end
	local model = call("MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED", "h->u32", ped)
	if type(model) ~= "number" or model == 0 then return nil end
	for _, native in { "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND", "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND" } do
		local e = call(native, "h->h", ped)
		if valid(e) and call("ENTITY::GET_ENTITY_MODEL", "h->u32", e) == model then return e end
	end
	return nil
end

local function screen_of(e) return call("HUD::_GET_ENTITY_RENDER_TARGET_ID", "h,i32->i32", e, 0) end
local function set_screen(e, id) return call("GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY", "h,i32,i32->i32", e, 0, id) end

-- Gives the phone its own screen back and frees ours. True when done (the game can take a few
-- ticks to report the swap back; until then this is called again).
local GIVE_BACK_MAX = 2.0 -- seconds the swap back may take before the screen is freed anyway

local function give_back(): boolean
	if not rt.id then return true end
	local started = rt.give_back_at or vise.time.clock()
	rt.give_back_at = started
	-- A handset that left the hand (a crash, a vehicle exit) may never report the swap back: without a limit the
	-- runtime stayed "closing", blocking the phone's buttons for good.
	local overdue = vise.time.clock() - started > GIVE_BACK_MAX
	if overdue and not rt.gave_up then
		rt.gave_up = true
		log("the phone's screen didn't swap back in time; freeing ours anyway")
	end
	if rt.attached and valid(rt.entity) and not overdue then
		local now = screen_of(rt.entity)
		if not rt.restoring and (now == rt.id or now == rt.original or type(now) ~= "number" or now <= 0) then
			set_screen(rt.entity, rt.original)
			rt.restoring = true
			now = screen_of(rt.entity)
		end
		if rt.restoring and now ~= rt.original then return false end
	end
	local now = vise.time.clock()
	if not rt.settle then
		rt.settle = now + SETTLE
		return false
	end
	if now < rt.settle then return false end
	call("GRAPHICS::_DEALLOCATE_RENDER_TARGET", "i32->", rt.id)
	rt = { id = nil, entity = nil, original = nil, attached = false, confirmed = false, draws = 0, restoring = false,
		give_back_at = nil, gave_up = false }
	return true
end

local function draw_page()
	local f = frames[#frames]
	if f then
		D.image(f :: any, 0, 0, D.width(), D.height())
	else
		D.rect(0, 0, D.width(), D.height(), { 11, 11, 12, 1 })
	end
end

local function render(dt: number)
	local e = handset()
	if not e then
		-- The handset can take a moment to reach the hand after the tile is pressed.
		local now = vise.time.clock()
		if not rt.id and now - opened_at < 1.5 then return end
		if not lost_at then
			lost_at = now
			log("the phone left the hand; waiting for it")
		end
		if now - (lost_at :: number) < LOST_GRACE then return end
		error("the phone is not in the player's hand")
	end
	if lost_at then
		log(string.format("the phone is back in the hand (%.1f s)", vise.time.clock() - (lost_at :: number)))
		lost_at = nil
	end
	if rt.entity and rt.entity ~= e then
		-- the game gave the player a new handset: the old one gets its own screen back, ours goes on the new one
		if rt.attached and valid(rt.entity) and type(rt.original) == "number" then pcall(set_screen, rt.entity, rt.original) end
		rt.entity, rt.original, rt.attached, rt.confirmed, rt.draws, rt.restoring = e, nil, false, false, 0, false
		log("the phone changed; the app moves to the new one")
	end
	if not rt.id then
		local id = call("GRAPHICS::_ALLOCATE_RENDER_TARGET", "i32,i32,i32,b->i32", W, H, RT_FORMAT, false)
		if type(id) ~= "number" or id <= 0 then error("no render target") end
		rt.id, rt.entity = id, e
	end
	if rt.draws >= WARM_DRAWS then
		if not rt.attached then
			local orig = screen_of(e)
			if type(orig) ~= "number" or orig <= 0 or orig == rt.id then error("the phone has no screen to swap") end
			rt.original, rt.attached = orig, true
			set_screen(e, rt.id)
		else
			local now = screen_of(e)
			if now == rt.id then
				rt.confirmed = true
			elseif rt.confirmed then
				error("the game took the phone's screen back")
			end
		end
	end
	local default = call("HUD::GET_DEFAULT_SCRIPT_RENDERTARGET_RENDER_ID", "->i32")
	D.begin_frame(dt)
	if D.backend() ~= "game" then
		D.end_frame()
		error("VISE's game drawing is not available")
	end
	local ow, oh = D.width(), D.height()
	D.set_screen(W, H)
	call("HUD::SET_TEXT_RENDER_ID", "i32->", rt.id)
	local ok, err = pcall(draw_page)
	call("HUD::SET_TEXT_RENDER_ID", "i32->", default)
	D.set_screen(ow, oh)
	D.end_frame()
	if not ok then error(err) end
	rt.draws += 1
end

-- ---- opening and closing --------------------------------------------------------------
-- Tells VISE an app covers the phone's home screen, so other phone mods can leave it alone (VISE 0.7.0). VISE drops the claim
-- by itself when the home is built again, so it's made every tick; the same claim twice costs nothing.
local OVERLAY = vise.joaat("rgvi_phone")
local function cover(on: boolean)
	local set = (phone :: any).overlay_set
	if type(set) == "function" then pcall(set, OVERLAY, on, if on then "Sunshine" else nil) end
end

local function close(reason: string)
	if not open_app then return end
	log("closed " .. open_app .. " (" .. reason .. ")")
	to_host({ t = "close" })
	cover(false)
	open_app = nil
	closing = true
	block_until = vise.time.clock() + BLOCK_AFTER
	for id, c in calls do calls[id] = nil end
	queued = {}
end

local function open(id: string)
	if open_app == id then return end
	if open_app then close("another app") end
	if not host_ok then
		pcall(vise.gameui.notice, "tip", "Sunshine", "The phone app isn't running. See real_garages_phone.log.", nil, 5)
		return
	end
	open_app, newest_seq, closing, opened_at, lost_at = id, 0, false, vise.time.clock(), nil
	buttons:reset(is_held) -- the press that opened the app isn't one for the page
	to_host({ t = "open", app = id })
	log("opened " .. id)
end

-- ---- game calls -----------------------------------------------------------------------
local builtin = {}
builtin["notify"] = function(text)
	local ok, err = vise.gameui.notice("tip", apps[open_app or ""] and apps[open_app or ""].label or "Sunshine", tostring(text), nil, 5)
	if type(ok) ~= "number" then error(tostring(err)) end
	return true
end

local function run_queued()
	if #queued == 0 then return end
	local list = queued
	queued = {}
	for _, c in list do
		local ok, v = pcall(builtin[c.fn], table.unpack(c.args))
		if not ok then
			v = (tostring(v):gsub("^.-:%d+: ", ""))
			log(c.fn .. " failed: " .. v)
		end
		to_host({ t = "reply", id = c.id, ok = ok, v = v })
	end
end

local function on_call(msg)
	local id, fn = msg.id, msg.fn
	if type(id) ~= "number" or type(fn) ~= "string" or msg.app ~= open_app then return end
	if builtin[fn] then
		-- Event handlers run outside the script tick, where game natives can't be called: run it there.
		table.insert(queued, { id = id, fn = fn, args = if type(msg.args) == "table" then msg.args else {} })
	else
		calls[id] = { app = open_app, at = vise.time.clock() }
		vise.events.emit("rgvi_phone.call", { id = id, app = msg.app, fn = fn, args = msg.args })
	end
end

-- ---- tiles ----------------------------------------------------------------------------
local function register(list)
	for _, a in list do
		if refused then break end
		if type(a.id) == "string" and not apps[a.id] then
			local count = 0
			for _ in apps do count += 1 end
			if count >= MAX_TILES then
				log("no room for " .. a.id .. " (VISE adds at most " .. MAX_TILES .. " tiles)")
				continue
			end
			local icon_key = nil
			if type(a.icon) == "string" then
				local ok, key = pcall(vise.gameui.picture_load, a.icon, "rgvi_icon_" .. a.id)
				if ok and type(key) == "string" then icon_key = key end
			end
			local tile, err = phone.app_add("rgvi_" .. a.id, tostring(a.label), icon_key)
			if type(tile) ~= "number" then
				log("tile for " .. a.id .. " refused: " .. tostring(err))
				if icon_key then release(icon_key) end
				if string.find(tostring(err), "not_supported", 1, true) then refused = tostring(err) end
				continue
			end
			apps[a.id] = { label = tostring(a.label), tile = tile, icon_key = icon_key }
			tile_app[tile] = a.id
			log("app " .. a.id .. " on the home screen")
		end
	end
	-- said on every list, so the main script hears it after a reload of its own too (real_garages_screen tells the player)
	if refused then vise.events.emit("rgvi_phone.refused", { why = refused }) end
end

-- ---- events from the host and other scripts --------------------------------------------
vise.events.on("rgvi_phone.host", function(msg)
	if type(msg) ~= "table" then return end
	local t = msg.t
	if t == "frame" and type(msg.path) == "string" and type(msg.seq) == "number" then
		on_frame(msg.path, msg.seq)
	elseif t == "apps" and type(msg.list) == "table" then
		host_ok = true
		register(msg.list)
	elseif t == "call" then
		on_call(msg)
	elseif t == "exit" then
		if msg.why then log("app " .. tostring(msg.app) .. " could not open: " .. tostring(msg.why)) end
		close("left the app")
	elseif t == "emit" then
		vise.events.emit("rgvi_phone.app", { app = msg.app, name = msg.name, v = msg.v })
	elseif t == "gone" then
		host_ok, warmed = false, false
		close("the web host stopped")
		log("the web host stopped; see real_garages_phone.log")
	end
end)

vise.events.on("rgvi_phone.reply", function(msg)
	if type(msg) ~= "table" or type(msg.id) ~= "number" or not calls[msg.id] then return end
	calls[msg.id] = nil
	to_host({ t = "reply", id = msg.id, ok = msg.ok == true, v = msg.v })
end)

vise.events.on("rgvi_phone.to_page", function(msg)
	if open_app and type(msg) == "table" and type(msg.name) == "string" then
		to_host({ t = "event", name = msg.name, v = msg.v })
	end
end)

-- ---- the tick -------------------------------------------------------------------------
local function tick(dt: number)
	retry_releases()
	if hello_at < 0 or (next(apps) == nil and not refused and host_ok and vise.time.clock() - hello_at > 10) then
		hello_at = vise.time.clock()
		to_host({ t = "hello" })
	end
	if not N.available() then
		if open_app then close("game not available") end
		return
	end
	local polled = {}
	for tile, id in tile_app do
		local n = phone.app_poll(tile) -- always read, so a press while closing is not kept for later
		if type(n) == "number" and n > 0 then polled[id] = true end
	end
	if closing or vise.time.clock() < block_until then
		for _, c in BLOCK do call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false) end
	end
	if closing then
		if give_back() then
			closing = false
			drop_frames() -- only now: the game may have been drawing the last one until the screen went back
		end
		return
	end
	if phone.is_open() then
		-- The host's browser takes a second to start: it does that while the player looks at the home screen.
		if not warmed and host_ok and next(apps) ~= nil then
			warmed = true
			to_host({ t = "warm" })
		end
		for id in polled do open(id) break end
	end
	if not open_app then return end
	if not phone.is_open() then
		close("phone put away")
		return
	end
	cover(true)
	for _, c in BLOCK do call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false) end
	for _, press in buttons:step(vise.time.clock(), is_held) do
		to_host({ t = "pad", b = press.b, r = press.r })
	end
	run_queued()
	local now = vise.time.clock()
	for id, c in calls do
		if now - c.at > CALL_TIMEOUT then
			calls[id] = nil
			to_host({ t = "reply", id = id, ok = false, v = "no script answered" })
		end
	end
	render(dt)
end

local last_error = nil
vise.on_tick(function(dt)
	local ok, err = pcall(tick, dt or 1 / 30)
	if not ok then
		if open_app then
			close("error: " .. tostring(err))
		elseif err ~= last_error then
			log(tostring(err))
		end
		last_error = err
	end
end)

vise.on_unload(function(reason)
	if open_app then close("unloading") end
	pcall(give_back)
	drop_frames()
	retry_releases()
	if reason ~= "shutdown" then
		for tile in tile_app do pcall(phone.app_remove, tile) end
		for _, a in apps do
			if a.icon_key then pcall(vise.gameui.picture_release, a.icon_key) end
		end
	end
end)

log("loaded")
