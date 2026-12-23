-- Real Garages VI: Rafi's Garage, a mod shop for any car the game's own shops turn away.
--
-- Stop in Rafi's bay (Data.garage, or where the dev tools put it), press D-pad right: the car is held still, the camera
-- goes round it and a mod shop menu opens. Highlighting a part shows it on the car; A buys it, B goes
-- back and puts the slot back as it was. Any car can look; only a registered car (Sunshine's, or the game's) keeps
-- parts. Leaving puts back every part that wasn't bought.
--
-- Its own script, apart from real_garages.luau: the camera and menu run every frame and must never share that script's
-- step budget. Sunshine answers through two exports: real_garages.garage (where the bay is, whose car this is) and
-- real_garages.garage_hold (leave this car's look alone while it's in the bay; read it again when it leaves).
--
-- The parts a slot offers are the game's own list for the car (_GET_MOD_ITEMS_FOR_SLOT, what its mod shops show);
-- their names are Kerosene's (lib/real_garages_partnames.luau, MIT). Why not the game's shop: docs/research/
-- mod-shop-door.md.

local G = require("real_garages_game")
local Data = require("real_garages_data")
local Core = require("real_garages_core")
local Marv = require("real_garages_marv")
local Buttons = require("real_garages_buttons")
local Views = require("real_garages_views")
local Input = require("real_garages_input")

local TAG = "[rafi] "
-- VISE drops log lines past 16 in one tick: lines wait here and go out a few a tick (on_tick flushes them)
local log_queue: { string } = {}
local function say(s: string) table.insert(log_queue, TAG .. s) end
local function flush_log()
	for _ = 1, math.min(#log_queue, 8) do vise.log(table.remove(log_queue, 1) :: string) end
end

-- Tuning ----------------------------------------------------------------------------------------------------------
local STOP_SPEED = 1.0 -- m/s: slower than this counts as stopped in the bay
local INFO_EVERY_S = 0.5 -- how often the bay and the car's papers are asked for while driving around
local PREVIEW_DELAY_S = 0.12 -- a part goes on the car once the highlight rests this long (scrolling stays smooth)
local ROTATE_DEG_S, PITCH_DEG_S, ZOOM_M_S = 110, 55, 4.0
local PITCH_MIN, PITCH_MAX = 3, 65 -- degrees above the car
local ROWS_SHOWN = 8 -- the game draws 400 script sprites a frame, and every letter is one
local HIDE_GROUPS = { Advanced = true } -- rental, taxi ads, wear...: not things a mechanic sells
local GROUP_ORDER = { "Performance", "Presets", "Armor", "Body", "Wheels & Tires", "Paint & Wraps", "Lights", "Windows & Interior",
	"Plates", "Police & Emergency" }
local CAM_HASH = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ORDER = 2

-- Controls the game must not get while the shop is open (the car is frozen, but the phone, the wheels, the horn,
-- getting out and the camera button would all still fire). Names the game doesn't know cost nothing.
local BLOCK = {}
for _, n in { "INPUT_LOOK_LR", "INPUT_LOOK_UD", "INPUT_LOOK_UP_ONLY", "INPUT_LOOK_DOWN_ONLY", "INPUT_LOOK_LEFT_ONLY",
	"INPUT_LOOK_RIGHT_ONLY", "INPUT_LOOK_UP", "INPUT_LOOK_DOWN", "INPUT_LOOK_LEFT", "INPUT_LOOK_RIGHT",
	"INPUT_VEH_ACCELERATE", "INPUT_VEH_BRAKE", "INPUT_VEH_EXIT", "INPUT_VEH_HORN", "INPUT_VEH_HEADLIGHT",
	"INPUT_VEH_SELECT_NEXT_WEAPON", -- the radio's buttons aren't here: the radio wheel works in the shop (0.13.0)
	"INPUT_VEH_SELECT_PREV_WEAPON", "INPUT_VEH_CIN_CAM", "INPUT_VEH_LOOK_BEHIND", "INPUT_VEH_HANDBRAKE",
	"INPUT_VEH_MOVE_LR", "INPUT_VEH_MOVE_UD", "INPUT_VEH_DUCK", "INPUT_VEH_AIM", "INPUT_VEH_ATTACK",
	"INPUT_VEH_ATTACK2", "INPUT_VEH_ROOF", "INPUT_VEH_JUMP", "INPUT_VEH_SPECIAL", "INPUT_PHONE", "INPUT_CELLPHONE_UP",
	"INPUT_CELLPHONE_DOWN", "INPUT_CELLPHONE_LEFT", "INPUT_CELLPHONE_RIGHT", "INPUT_CELLPHONE_SELECT",
	"INPUT_CELLPHONE_CANCEL", "INPUT_NEXT_CAMERA", "INPUT_CHARACTER_WHEEL", "INPUT_SELECT_WEAPON",
	"INPUT_SELECT_CHARACTER_FRANKLIN", "INPUT_MULTIPLAYER_INFO", "INPUT_ENTER", "INPUT_CONTEXT",
	"INPUT_CONTEXT_SECONDARY", "INPUT_SPECIAL_ABILITY", "INPUT_INTERACTION_MENU", "INPUT_MAP_POI", "INPUT_WHISTLE",
	"INPUT_GAME_MENU_UP", "INPUT_GAME_MENU_DOWN", "INPUT_GAME_MENU_LEFT", "INPUT_GAME_MENU_RIGHT",
	"INPUT_GAME_MENU_ACCEPT", "INPUT_GAME_MENU_CANCEL", "INPUT_FRONTEND_UP", "INPUT_FRONTEND_DOWN",
	"INPUT_FRONTEND_LEFT", "INPUT_FRONTEND_RIGHT", "INPUT_FRONTEND_ACCEPT", "INPUT_FRONTEND_CANCEL",
	-- from VISE's own menu, which blocks these (B in a car opens the door or hits a ped: one of the melee/context ones)
	"INPUT_FRONTEND_X", "INPUT_FRONTEND_Y", "INPUT_GAME_MENU_OPTION", "INPUT_GAME_MENU_TAB_LEFT",
	-- D-pad down on the pad: brings up the HUD, with the money and the minimap (2026-12-23)
	"INPUT_REVEAL_HUD", "INPUT_EXPAND_RADAR", "INPUT_SELECT_RADAR_MODE", "INPUT_REGULAR_RADAR", "INPUT_SIMPLE_RADAR",
	"INPUT_GAME_MENU_TAB_RIGHT", "INPUT_HUD_SPECIAL", "INPUT_JUMP", "INPUT_SPRINT", "INPUT_ATTACK", "INPUT_AIM",
	"INPUT_MELEE_ATTACK_LIGHT", "INPUT_MELEE_ATTACK_HEAVY", "INPUT_RELOAD", "INPUT_OPEN_WHEEL_MENU", "INPUT_CONTEXT_Y",
	"INPUT_COVER", "INPUT_VEH_MELEE_HOLD", "INPUT_VEH_MELEE_LEFT", "INPUT_VEH_MELEE_RIGHT", "INPUT_VEH_OPEN_DOOR" } do
	table.insert(BLOCK, vise.joaat(n))
end

-- Names -----------------------------------------------------------------------------------------------------------
-- One long "HHHHHHHH Name" text: looked up a part at a time with string.find (a single C call), never split up
-- (23,000 lines in Luau would cost more steps than VISE allows a frame).
-- the names, in four files by the hash's top two bits (VISE refuses a module over 256 KiB), each loaded when needed
local NAMES: { [number]: string } = {}
local name_cache: { [number]: string } = {}

local SLOT_INFO: { [number]: { group: string, name: string } } = {}
for _, s in G.SLOTS do SLOT_INFO[s[1]] = { group = s[2], name = s[3] } end

local preset_label: { [number]: string } = {} -- unnamed preset parts: "Preset Look N", set as the slot is built

local function part_name(h: number): string
	if preset_label[h] then return preset_label[h] end
	local hit = name_cache[h]
	if hit then return hit end
	local part = h // 1073741824
	local text = NAMES[part]
	if text == nil then
		local ok, got = pcall(require, "real_garages_partnames_" .. part)
		text = if ok and type(got) == "string" then "\n" .. got else "\n"
		NAMES[part] = text
		if not (ok and type(got) == "string") then say("part names " .. part .. " didn't load: " .. tostring(got)) end
	end
	local key = string.format("\n%08X ", h)
	local at = string.find(text, key, 1, true)
	local name
	if at then
		local stop = string.find(text, "\n", at + 1, true)
		name = string.sub(text, at + #key, (stop or 0) - 1)
	else
		name = string.format("Part %08X", h)
	end
	name_cache[h] = name
	return name
end

-- Names from the game (research, dev installs only): X on a part asks the game for its words two ways, its
-- own hash as a text label (VISE::_GET_TEXT_LABEL) and every value _ITEMDATABASE_FILLOUT_UI_DATA writes for it.
local function game_text(label: number): string?
	local out = buffer.create(256)
	local ok, n = pcall(G.N, "VISE::_GET_TEXT_LABEL", "u32,buf,i32->i32", label, out, 256)
	if ok and type(n) == "number" and n > 0 then return buffer.readstring(out, 0, n) end
	return nil
end

local function probe_name(item: number)
	local own = game_text(item)
	say(string.format("name probe %08X (%s): own hash as label -> %s", item, part_name(item), tostring(own)))
	local ui = buffer.create(4096)
	local ok, err = pcall(G.N, "ITEMDATABASE::_ITEMDATABASE_FILLOUT_UI_DATA", "u32,buf,i32->", item, ui, 0)
	if not ok then say("  ui data failed: " .. tostring(err)); return end
	local hex, hits, last = {}, {}, 0
	for o = 0, 4092, 4 do
		local v = buffer.readu32(ui, o)
		if v ~= 0 then
			last = o
			local words = game_text(v)
			if words then table.insert(hits, string.format("+%X %08X \"%s\"", o, v, words)) end
		end
	end
	for o = 0, math.min(last, 124), 4 do table.insert(hex, string.format("%08X", buffer.readu32(ui, o))) end
	say(string.format("  ui data: last non-zero at +%X; first cells %s", last, table.concat(hex, " ")))
	say("  words: " .. (if #hits > 0 then table.concat(hits, "; ") else "none"))
	-- the cells at +8 and +0x10 hold addresses (2026-12-19): what's there
	for _, o in { 8, 16 } do
		local at = buffer.readu32(ui, o) + buffer.readu32(ui, o + 4) * 4294967296
		if at ~= 0 then
			local mem = vise.memory.read(at, 64)
			if not mem then
				say(string.format("  +%X -> %X: unreadable", o, at))
			else
				local cells, txt, found = {}, {}, {}
				for i = 0, 60, 4 do
					local v = buffer.readu32(mem, i)
					table.insert(cells, string.format("%08X", v))
					local w = if v ~= 0 then game_text(v) else nil
					if w then table.insert(found, string.format("+%X \"%s\"", i, w)) end
				end
				for i = 0, 63 do
					local c = buffer.readu8(mem, i)
					table.insert(txt, if c >= 32 and c < 127 then string.char(c) else ".")
				end
				say(string.format("  +%X -> %X: %s", o, at, table.concat(cells, " ")))
				say(string.format("    text %s; labels %s", table.concat(txt), if #found > 0 then table.concat(found, "; ") else "none"))
				-- a text object (2026-12-19): +0x10 length, +0x20 the characters' address
				local len = buffer.readu32(mem, 0x10)
				local sat = buffer.readu32(mem, 0x20) + buffer.readu32(mem, 0x24) * 4294967296
				local sm = if sat > 65536 and len > 0 and len < 512 then vise.memory.read(sat, len * 2) else nil
				if sm then
					local a, w = {}, {}
					for i = 0, len - 1 do
						local c = buffer.readu8(sm, i)
						table.insert(a, if c >= 32 and c < 127 then string.char(c) else ".")
					end
					for i = 0, len * 2 - 2, 2 do
						local c = buffer.readu16(sm, i)
						table.insert(w, if c >= 32 and c < 127 then string.char(c) else ".")
					end
					say(string.format("    characters at %X (%d): \"%s\" / utf16 \"%s\"", sat, len, table.concat(a), table.concat(w)))
				end
				-- and one more hop: the first cell as an address
				local at2 = buffer.readu32(mem, 0) + buffer.readu32(mem, 4) * 4294967296
				local m2 = if at2 > 65536 then vise.memory.read(at2, 64) else nil
				if m2 then
					local t2 = {}
					for i = 0, 63 do
						local c = buffer.readu8(m2, i)
						table.insert(t2, if c >= 32 and c < 127 then string.char(c) else ".")
					end
					say(string.format("    first cell -> %X: text %s", at2, table.concat(t2)))
				end
			end
		end
	end
end

-- Sunshine's answers ----------------------------------------------------------------------------------------------
local function garage(h: string?): any
	if not vise.exports.has("real_garages.garage") then return nil end
	local ok, info = pcall(vise.exports.call, "real_garages.garage", h)
	return if ok then info else nil
end

-- Registering from the bay (0.11.0): what Marv would charge and where it could go, and doing it.
local function reg_offer(h: string): any
	if not vise.exports.has("real_garages.reg_offer") then return nil end
	local ok, o = pcall(vise.exports.call, "real_garages.reg_offer", h)
	return if ok and type(o) == "table" then o else nil
end

-- tracker: Rafi's price for taking the tracker out, paid together with the fee (nil: there is none).
local function reg_register(h: string, lot_id: string, tracker: number?): any
	if not vise.exports.has("real_garages.reg_register") then return { ok = false, why = "Sunshine isn't running." } end
	local ok, r = pcall(vise.exports.call, "real_garages.reg_register", h, lot_id, tracker)
	if ok and type(r) == "table" then return r end
	return { ok = false, why = "Sunshine couldn't answer: " .. tostring(r) }
end

-- Presets (0.13.0): tells Sunshine the car was made into a version (0 = back to factory); returns its name now
local function set_version(h: string, ver: number): string?
	if not vise.exports.has("real_garages.set_version") then return nil end
	local ok, name = pcall(vise.exports.call, "real_garages.set_version", h, ver)
	return if ok and type(name) == "string" then name else nil
end

-- Something for Marv to write about (real_garages_marv): "preset", "factory", "tracker", "spent", "armor"
local function tell_marv(what: string, h: string)
	if vise.exports.has("real_garages.tell_marv") then pcall(vise.exports.call, "real_garages.tell_marv", what, h) end
end

local function hold(h: string?, skipped: { number }?, kept: { number }?)
	if vise.exports.has("real_garages.garage_hold") then
		pcall(vise.exports.call, "real_garages.garage_hold", h, skipped, kept)
	end
end

-- State -----------------------------------------------------------------------------------------------------------
type Slot = { hash: number, name: string, group: string, parts: { number }, original: number, on: number, no_stock: boolean, tried: { [number]: boolean }, sweeps: { number }, extra: boolean? }
-- The game applies a part some time after it's asked to (reading the slot straight after says it's still empty,
-- 2026-12-19): an add still on its way can land after the remove meant for it, so taking off only "what's on" leaves
-- a preview behind. So the shop keeps its own record of what each slot should hold (slot.on), and every change takes
-- off every part tried in that slot this visit (and what it came in with) except the one wanted, then does that twice
-- more a moment later to catch adds that land late.
local SWEEP_AT = { 0.25, 0.6 }

local function sweep(car: string, slot: Slot)
	for x in slot.tried do
		if x ~= slot.on then pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", car, x) end
	end
end

local function set_part(car: string, slot: Slot, item: number)
	if slot.original ~= 0 then slot.tried[slot.original] = true end
	local was = slot.on
	slot.on = item
	sweep(car, slot)
	if item ~= 0 and item ~= was then
		G.add_part(car, item)
		slot.tried[item] = true
	end
	slot.sweeps = table.clone(SWEEP_AT)
end

-- the later sweeps (SWEEP_AT: seconds after the change)
local function run_sweeps(car: string, slots: { [number]: Slot }, dt: number)
	for _, slot in slots do
		local due = slot.sweeps
		if #due > 0 then
			for i = 1, #due do due[i] -= dt end
			if due[1] <= 0 then
				table.remove(due, 1)
				sweep(car, slot)
			end
		end
	end
end

-- Kits: a part that fits other parts with it (Race Prep: tyres, rim size, camber, suspension). Taking the kit off
-- leaves those (2026-12-19: a Vitello stuck with Race Prep's big rear tyres and odd camber). So the shop remembers every
-- part on the car (s.base, renewed after a purchase) and, before each kit preview and when one isn't bought, takes off
-- whatever came since and fits the remembered parts again.
-- 9BBFB64C: a model's preset looks (27 unnamed parts on the Vitello): each one repaints the car and swaps parts and
-- suspension kits. Hidden at first because they piled on each other while browsing; back (2026-12-19, user) as a kit,
-- so the snapshot undo takes the last one off before the next shows.
local PRESET_SLOT = 0x9BBFB64C

local function is_kit(slot: Slot): boolean
	return slot.hash == PRESET_SLOT or string.lower(slot.name) == "race prep"
end

local function snapshot(car: string): { [number]: boolean }
	local set = {}
	for _, x in G.parts_on(car) or {} do set[x] = true end
	return set
end

local function undo_kit(s: any)
	if not s.base then return end
	-- only what changed: the kit's parts off, and back only the parts it knocked off. Refitting every part the car
	-- came in with (156 on a Patriot) on each Race Prep preview crashed the game after a minute of browsing (twice,
	-- 2026-12-19/20: no fault logged, the game just went).
	local took, put = 0, 0
	local now: { [number]: boolean } = {}
	for _, x in G.parts_on(s.car) or {} do
		now[x] = true
		if not s.base[x] then
			pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", s.car, x)
			took += 1
		end
	end
	for x in s.base do
		if not now[x] then G.add_part(s.car, x); put += 1 end
	end
	-- a kit's own tracker never stays on; the car's own tracker does (only Remove Tracker takes that out)
	for _, x in G.trackers_on(s.car) do
		if not s.base[x] then pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", s.car, x) end
	end
	s.kit_dirty = false
	say(string.format("kit undone: %d parts off, %d put back", took, put))
end

type Row = { text: string, right: string?, tick: boolean?, dim: boolean?, standout: boolean? }

local info: any = nil -- the last answer about the bay (and the car you're in)
local info_t = INFO_EVERY_S

local shop: any = nil -- open: { car, model, groups, slots, level, ... }
local toast: { text: string, t: number }? = nil
local view: any = nil -- what the HUD draws, built on the tick (natives can't run in the HUD callback)

local function note(text: string)
	toast = { text = text, t = 3.0 }
end

-- Rafi's tracker jammer --------------------------------------------------------------------------------------------
-- Like Randy's in the story: near Rafi's (the bay out front, or inside Euroform) a tracker on the car you drive can't
-- call it in, and its icon goes flat grey. The game jams a tracker when the car is in a map zone of type 77 (Randy's
-- compound has one; docs/research/tracker-jammer.md). No native makes such a zone, so the companion plugin
-- rgvi-jammer.asi answers the game's zone check for Rafi's: this script sends it the zone (event rgvi.jammer) while a
-- tracked car is in range. Without the plugin there is no jammer, and the first tracked car in range says so once.
local JAM_M = 100 -- in range: the tracker is jammed
local JAM_OFF_M = 125 -- out of range again (further than JAM_M, so the edge doesn't flicker)
local jam_car: string? = nil -- the car being jammed now
local jam_t, jam_info_t, jam_send_t = 0.0, 99.0, 99.0
local jam_info: any = nil
local jammer_ready = false -- rgvi-jammer.asi answered
local jammer_hello = false
local jammer_missing_said = false

vise.events.on("rgvi.jammer.ready", function(p: any)
	if not jammer_ready then say("jammer: rgvi-jammer " .. tostring(type(p) == "table" and p.version or "?") .. " is in") end
	jammer_ready = true
end)
vise.events.on("rgvi.jammer.state", function(p: any)
	say("jammer: the game " .. (if type(p) == "table" and p.jammed then "jams" else "no longer jams") .. " a tracker")
end)

local function near_rafi(h: string, m: number): boolean
	local gi = jam_info
	if not gi or not gi.x then return false end
	local x, y, z = G.pos(h)
	if G.dist(x, y, z, gi.x, gi.y, gi.z) <= m then return true end
	local ins = gi.inside
	return type(ins) == "table" and G.dist(x, y, z, ins[1], ins[2], ins[3]) <= m
end

local function send_zone(on: boolean)
	local gi = jam_info
	if not on or not gi or not gi.x then
		vise.events.emit("rgvi.jammer", { on = false })
		return
	end
	local z: any = { on = true, x = gi.x, y = gi.y, z = gi.z, r = JAM_OFF_M }
	local ins = gi.inside
	if type(ins) == "table" then z.ix, z.iy, z.iz = ins[1], ins[2], ins[3] end
	vise.events.emit("rgvi.jammer", z)
end

local function tick_jam(dt: number)
	if not jammer_hello then
		jammer_hello = true
		vise.events.emit("rgvi.jammer.hello", nil)
	end
	jam_info_t += dt
	if jam_info_t >= 2 then
		jam_info_t = 0
		jam_info = garage(nil)
	end
	if not (jam_info and jam_info.open) then return end
	jam_t += dt
	jam_send_t += dt
	if jam_t < 0.25 then return end
	jam_t = 0
	local v = G.current_vehicle()
	if jam_car then
		if v ~= jam_car or not G.exists(jam_car) or not near_rafi(jam_car, JAM_OFF_M) then
			if v == jam_car then note("Out of Rafi's range: the tracker's live again.") end
			send_zone(false)
			jam_car = nil
		elseif #G.trackers_on(jam_car) == 0 then
			send_zone(false)
			jam_car = nil -- Rafi took it out
		elseif jam_send_t >= 1 then
			jam_send_t = 0
			send_zone(true) -- the plugin drops a zone not renewed for 5 s
		end
	elseif v and near_rafi(v, JAM_M) and #G.trackers_on(v) > 0 then
		if not jammer_ready then
			if not jammer_missing_said then
				jammer_missing_said = true
				note("Rafi's jammer needs rgvi-jammer.asi in the plugins folder.")
				say("jammer: rgvi-jammer.asi didn't answer; no jammer")
			end
			return
		end
		jam_car = v
		jam_send_t = 0
		send_zone(true)
		note("Rafi's jammer: tracker blocked.")
		say(string.format("jammer: on for the %s", tostring(G.model(v))))
	end
end

local function block_controls()
	-- groups 0 and 2, as VISE's own menu does. Last argument false: true also blocks the "related" controls, and then the
	-- menu actions never answer the menu's own reads (docs/research/controls.md)
	for _, c in BLOCK do
		pcall(G.N, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false)
		pcall(G.N, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 2, c, false)
	end
end

-- The player's own control off while the shop is open, as the game's cutscenes do: B is also the in-car open-door /
-- hit-a-ped button, no control name we tried blocked it, and locked doors didn't stop it either (2026-12-19). The menu
-- reads the pad itself, so it keeps working.
-- And the game's own "player held" request, which its mod shop makes too (docs/research/controls.md): no driving, revving
-- or getting out until it's revoked. `force` revokes one a script that went down may have left.
local HELD = 0x22AA3641
local held = false
local function set_player_control(on: boolean, force: boolean?)
	if on ~= not held or force then
		local call = if on then "SCRIPT::_REVOKE_SCRIPT_STATE_REQUEST" else "SCRIPT::_INVOKE_SCRIPT_STATE_REQUEST"
		local hok, herr = pcall(G.N, call, "u32->", HELD)
		if hok or on then held = not on end
		if not hok then say("holding the player " .. (if on then "off" else "on") .. " failed: " .. tostring(herr)) end
	end
	local ok, id = pcall(G.N, "PLAYER::PLAYER_ID", "->i32")
	if not ok or type(id) ~= "number" then return end
	local done, err = pcall(G.N, "PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", id, if on then 1 else 0, 0)
	if not done then say("player control " .. (if on then "on" else "off") .. " failed: " .. tostring(err)) end
end

-- Showroom light while the shop is open (2026-12-19, until there's an interior bay): noon on a paused clock, and the
-- car dry (wetness and puddles overridden); the clock goes back to the time it was and the overrides are cleared on
-- leaving. The weather type is left alone (no rain stopping yet: SET_WEATHER_TYPE's arguments aren't known).
local function shop_clock(s: any, night: boolean)
	if not s.clock then return end
	local h, m = Views.shop_hour(s.clock[1], night), 0
	if not h then h, m = s.clock[1], s.clock[2] end
	pcall(G.N, "CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", h, m, 0, false)
	say(string.format("clock: %02d:%02d shown, %02d:%02d really", h, m, s.clock[1], s.clock[2]))
end
local function showroom(s: any, on: boolean)
	if on then
		local okh, h = pcall(G.N, "CLOCK::GET_CLOCK_HOURS", "->i32")
		local okm, m = pcall(G.N, "CLOCK::GET_CLOCK_MINUTES", "->i32")
		if okh and okm and type(h) == "number" and type(m) == "number" then
			s.clock = { h, m }
			shop_clock(s, false)
			pcall(G.N, "CLOCK::PAUSE_CLOCK", "b->", true)
		end
		pcall(G.N, "MISC::_SET_WEATHER_WETNESS_OVERRIDE", "f32->", 0.0)
		pcall(G.N, "MISC::_SET_WEATHER_PUDDLE_OVERRIDE", "f32->", 0.0)
	else
		if s.clock then
			pcall(G.N, "CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", s.clock[1], s.clock[2], 0, false)
			pcall(G.N, "CLOCK::PAUSE_CLOCK", "b->", false)
			s.clock = nil
		end
		pcall(G.N, "MISC::_SET_WEATHER_WETNESS_OVERRIDE", "f32->", -1.0)
		pcall(G.N, "MISC::_SET_WEATHER_PUDDLE_OVERRIDE", "f32->", -1.0)
	end
end

-- Night while the Lights group is open, with the car's lights on, so tints and colours show; noon again on leaving it. The
-- clock is stopped meanwhile, and showroom(s, false) puts the real time back. SET_VEHICLE_LIGHTS: 1 off, 2 on.
-- Roof lights ("auxiliary" to the game) don't come on with the headlights, so they're switched on too: 0x18 on, 0x17 off
-- (docs/research/controls.md). Asked for again now and then, as a part just fitted starts unlit.
local Night = { HEADLIGHTS = 0xC6A2C4F2, ROOF = 0x3A6B40DB, ROOF_INPUT = 0x9CB9FA3D, AGAIN_S = 0.5 }
function Night.roof(car: string, on: boolean)
	pcall(G.N, "VEHICLE::_SET_VEHICLE_CONTROL_INPUT_INT", "h,u64,i32,i32->", car, Night.ROOF_INPUT, if on then 0x18 else 0x17, 0)
end
function Night.lights(car: string, on: boolean, hazards: boolean)
	pcall(G.N, "VEHICLE::SET_VEHICLE_LIGHTS", "h,i32->", car, if on then 2 else 1)
	pcall(G.N, "VEHICLE::_SET_VEHICLE_ALL_LIGHTS_ON", "h,b->", car, hazards) -- the hazards, whatever its name says
end
function Night.off(s: any)
	local n = s.night
	if not n then return end
	s.night = nil
	if G.exists(s.car) then
		Night.lights(s.car, n.were_on, false)
		Night.roof(s.car, n.roof_on)
	end
	shop_clock(s, false)
end
function Night.tick(s: any, dt: number)
	if s.group ~= "Lights" or (s.level ~= 2 and s.level ~= 3) then return Night.off(s) end
	local n = s.night
	if not n then
		local ok, on = pcall(G.N, "VEHICLE::_GET_LIGHTS_STATE", "h,u32->b", s.car, Night.HEADLIGHTS)
		local rok, roof = pcall(G.N, "VEHICLE::_GET_LIGHTS_STATE", "h,u32->b", s.car, Night.ROOF)
		n = { were_on = ok and on == true, roof_on = rok and roof == true, t = 0, hazards = false }
		s.night = n
		shop_clock(s, true)
	end
	local hazards = s.level == 3 and s.slot.name == "Turn Signal Tint"
	n.t -= dt
	if n.t > 0 and hazards == n.hazards then return end
	-- the hazards only when they change: asking again could restart the blink
	if hazards ~= n.hazards then Night.lights(s.car, true, hazards) else pcall(G.N, "VEHICLE::SET_VEHICLE_LIGHTS", "h,i32->", s.car, 2) end
	Night.roof(s.car, true)
	n.t, n.hazards = Night.AGAIN_S, hazards
end

-- Before daylight the clock can't go to noon (Views.shop_hour), so lamps light the car: four round it and one above, drawn by the
-- game each frame. Off on Lights, which wants the dark. Brightness and distance: the user's pick, at 7:00 and at 3:00.
local LAMPS = { TO = 8, POWER = 11259.00, AWAY = 4.0, told = false }
function LAMPS.draw(s: any)
	local hour = if s.clock then s.clock[1] else nil
	if not hour or hour >= LAMPS.TO or s.night then return end
	local x, y, z = G.pos(s.car)
	local h = G.heading(s.car)
	local function lamp(dx: number, dy: number, dz: number)
		G.N("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x + dx, y + dy, z + dz, 255, 244, 229, LAMPS.AWAY * 2.5, LAMPS.POWER)
	end
	for i = 0, 3 do
		local a = h + math.rad(45 + 90 * i)
		lamp(math.cos(a) * LAMPS.AWAY, math.sin(a) * LAMPS.AWAY, 2.2)
	end
	lamp(0, 0, 3.2)
end

local function set_hud(on: boolean)
	-- not 0xE51744387071BD00, which VISE's docs call the HUD switch: it blocks "identity discovery" (docs/research/controls.md)
	pcall(G.N, "MAP::_SET_SHOW_MINIMAP_OVERRIDE", "b->", on)
end

-- Camera ----------------------------------------------------------------------------------------------------------
local function cam_place(s: any, snap: boolean)
	local cx, cy, cz = G.pos(s.car)
	cz += s.lift
	-- the engine page looks at the engine (Rev, below); the glide there and back is this one
	local look, off = s.look, s.look_off or { 0, 0, 0 }
	for i = 1, 3 do off[i] += ((if look then look[i] else 0) - off[i]) * 0.15 end
	s.look_off = off
	cx, cy, cz = cx + off[1], cy + off[2], cz + off[3]
	if s.yaw_to then
		s.yaw += (s.yaw_to - s.yaw) * 0.15
		if math.abs(s.yaw_to - s.yaw) < 0.5 then s.yaw_to = nil end
	end
	if s.pitch_to then
		s.pitch += (s.pitch_to - s.pitch) * 0.15
		if math.abs(s.pitch_to - s.pitch) < 0.3 then s.pitch_to = nil end
	end
	local yaw, pitch = math.rad(s.yaw), math.rad(s.pitch)
	if snap then s.cur_d = s.dist end
	s.cur_d += (s.dist - s.cur_d) * 0.25
	local d = s.cur_d
	local px = cx + d * math.cos(pitch) * -math.sin(yaw)
	local py = cy + d * math.cos(pitch) * math.cos(yaw)
	local pz = cz + d * math.sin(pitch)
	local dx, dy, dz = cx - px, cy - py, cz - pz
	local rz = math.atan2(-dx, dy)
	local rx = math.atan2(dz, math.sqrt(dx * dx + dy * dy))
	pcall(G.N, "CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, px, py, pz, false)
	pcall(G.N, "CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, rx, 0.0, rz, ROT_ORDER, false)
	pcall(G.N, "STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", cx, cy, cz, 0.0, 0.0, 0.0)
end

-- Revving on the engine's pages, as the game's mod shops let you (docs/research/controls.md): the bonnet open, the camera
-- on the engine, and the right trigger fed to the engine by us, as the hold on the player (HELD) keeps it from the game.
local Rev = {
	-- the transmission revs too (the user, 2026-12-23)
	THROTTLE = 0xEA0151DC, HANDBRAKE = 0x281E61A5, -- the car's own names for its inputs
	DOORS = { { door = 4, bone = "bonnet" }, { door = 5, bone = "boot" } },
	SLOTS = { ["Engine"] = true, ["Engine Tune"] = true, ["Induction"] = true, ["Air Intakes"] = true, ["Air Filter"] = true,
		["Camshafts"] = true, ["Cooling"] = true, ["Cylinder Head"] = true, ["Performance Exhaust"] = true,
		["Exhaust Manifold"] = true, ["Fuel System"] = true, ["Ignition"] = true, ["Intake Manifold"] = true, ["Pistons"] = true, ["Valves"] = true,
		["Nitrous / Boost"] = true, ["Transmission"] = true, ["Engine Bay Colorway"] = true, ["Engine Bay Layout"] = true },
}
local function rev_call(name: string, sig: string, ...)
	local ok, err = pcall(G.N, name, sig, ...)
	if not ok and not Rev.told then
		Rev.told = true
		say("revving failed: " .. tostring(err))
	end
end
-- The car's inputs taken over, as the game's shop does: without that and its own handbrake input held it drove off (2026-12-23).
function Rev.take(car: string, on: boolean)
	rev_call("VEHICLE::_SET_VEHICLE_OVERRIDE_CONTROL_INPUTS", "h,b->", car, on)
end
function Rev.throttle(car: string, value: number, handbrake: number)
	rev_call("VEHICLE::_SET_VEHICLE_CONTROL_INPUT_FLOAT", "h,u64,f32,i32->", car, Rev.HANDBRAKE, handbrake, 0)
	rev_call("VEHICLE::_SET_VEHICLE_CONTROL_INPUT_FLOAT", "h,u64,f32,i32->", car, Rev.THROTTLE, value, 0)
end
function Rev.release(car: string)
	Rev.throttle(car, 0, 0)
	Rev.take(car, false)
end
-- where a bone of the car is, from its middle: x, y, z and how far ahead of the middle; nil when it hasn't got it
function Rev.bone(car: string, name: string): (number?, number?, number?, number?)
	local ok, b = pcall(G.N, "ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", car, vise.joaat(name))
	if not ok or type(b) ~= "number" or b < 0 then return nil end
	local pok, x, y, z = pcall(G.N, "ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", car, b)
	if not pok or type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return nil end
	local cx, cy, cz = G.pos(car)
	local dx, dy, h = x - cx, y - cy, G.heading(car)
	if math.abs(dx) + math.abs(dy) > 12 then return nil end
	return dx, dy, z - cz, dx * -math.sin(h) + dy * math.cos(h)
end
-- The camera glides to a side of the car (yaw as in real_garages_views), looking at a place given from the car's middle.
local function aim(s: any, look: { number }?, yaw: number, pitch: number, dist: number)
	s.look = look
	s.yaw_to = Views.short_way(s.yaw, math.deg(G.heading(s.car)) + yaw)
	s.pitch_to, s.dist = pitch, dist
end
-- The view for the part being browsed, and back to the three-quarter view the shop opens with.
local function aim_part(s: any, slot: Slot?)
	local v = if slot then Views.of(slot.group, slot.name) else nil
	if not v or not s.box_min then
		if s.look then aim(s, nil, 40, 14, s.home_dist) end
		return
	end
	local h = G.heading(s.car)
	local x, y, z = Views.place(v, s.box_min, s.box_max, h)
	if v.bone then
		local bx, by, bz = Rev.bone(s.car, v.bone)
		if bx and by and bz then x, y, z = bx, by, bz end
	end
	aim(s, { x, y, z - s.lift }, v.yaw, v.pitch, v.dist)
end
function Rev.start(s: any)
	local rev: any = {}
	s.rev = rev
	if s.pinned then
		s.pinned = false
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", s.car, false)
	end
	Rev.take(s.car, true)
	local ex, ey, ez, ahead = Rev.bone(s.car, "engine")
	if ex and ey and ez and ahead then
		aim(s, { ex, ey, math.max(0, ez - s.lift) }, 25 + (if ahead < -0.3 then 180 else 0), 28, 3.0)
	end
	-- the door over the engine: the nearest of the two (a car with its engine in the back opens there)
	local best, said = math.huge, {}
	for _, d in Rev.DOORS do
		local dok, has = pcall(G.N, "VEHICLE::_DOES_VEHICLE_HAVE_DOOR", "h,i32->b", s.car, d.door)
		if dok and has == true then
			local _, _, _, at = Rev.bone(s.car, d.bone)
			local far = if at and ahead then math.abs(at - ahead) elseif d.door == 4 then 50 else 100
			table.insert(said, string.format("%s %s", d.bone, if at then string.format("%.2f m", at) else "?"))
			if far < best then best, rev.door = far, d.door end
		end
	end
	if rev.door then
		pcall(G.N, "VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", s.car, rev.door, false, false)
	end
	say(string.format("engine page: engine %s ahead of the middle, %s: door %s", if ahead then string.format("%.2f m", ahead) else "?",
		table.concat(said, ", "), tostring(rev.door)))
end
function Rev.stop(s: any)
	local rev = s.rev
	if not rev then return end
	s.rev = nil
	if not G.exists(s.car) then return end
	Rev.release(s.car)
	if rev.door then pcall(G.N, "VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", s.car, rev.door, true) end
end

-- Opening and closing ---------------------------------------------------------------------------------------------
-- "Must pick one" slots: a paint, colourway, tint or wheel look the car came without. Taking a part off doesn't redraw
-- the car (the game's, not ours: Kerosene's shop does the same, 2026-12-19), so once changed there's no going back to
-- the factory look in the shop: no Stock row, and the panel says so. A car put away and brought back looks stock again.
local function looks_only(slot: Slot): boolean
	if slot.group == "Paint & Wraps" or slot.group == "Wheels & Tires" then return true end
	local n = string.lower(slot.name)
	if is_kit(slot) then return true end -- a kit (tyres, rim size, suspension, handling): no taking it back off
	return string.find(n, "tint", 1, true) ~= nil or string.find(n, "colo", 1, true) ~= nil
end

-- The factory look: the first preset of the model's own kit (Field Tools test on a Vitello, 2026-12-19: preset 1 put
-- it back to its base look, kit leftovers like Race Prep's big rear tyres included). nil when the model isn't known.
local presets: any = nil
local function factory_preset(name: string?): number?
	if not name then return nil end
	if presets == nil then
		local ok, t = pcall(require, "real_garages_presets")
		presets = if ok then t else {}
	end
	local p = presets[name]
	return if p and #p >= 2 then p[2] else nil
end

-- Presets (0.13.0): every preset the game has for the model, on any of its kits (real_garages_versions, from the game
-- files): the named ones (the standouts: Valiant Tempesta, Gold Rush Tempesta...) first, then the rest as "Preset N".
-- A preset is the game's own build: applying one swaps the car's parts, paint and livery for the preset's.
local Versions = require("real_garages_versionlist")
local function preset_rows(name: string?): { any }
	local v = Versions.get(name)
	if not v then return {} end
	local rows, n = {}, 0
	for _, p in v.p do
		local named = v.n[p]
		if not named then n += 1 end
		table.insert(rows, { hash = p, name = named or ("Preset " .. n), standout = named ~= nil, kit = v.k[p], fp = v.f[p] })
	end
	return rows
end
local preset_wont: { [number]: boolean } = {} -- presets that didn't go on (another kit's, on a car already made)

-- Previewing a preset: the car goes back to its factory look first (parts pile up between builds otherwise, as they did
-- with Race Prep), then the preset goes on, and on again a moment later for the parts the game fits late. Backing out
-- puts back what the car came in with (undo_kit). A preset on another mod kit than the car's can't go on a car that's
-- already made (the game changes kits only on a new car): its fingerprint parts never show, and it's marked WON'T FIT.
local PRESET_STEPS = { 0.0, 0.25, 0.85, 1.4 } -- factory look, the preset, the preset again, the check

local function apply_preset(car: string, p: number): boolean
	local ok, err = pcall(G.N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", car, p)
	if not ok then say(string.format("preset %08X refused: %s", p, tostring(err))) end
	return ok
end

local function start_preset(s: any, p: any)
	s.pv = { p = p, t = 0, step = 1 }
	s.kit_dirty = true
end

local function tick_preset(s: any, dt: number)
	local pv = s.pv
	if not pv then return end
	pv.t += dt
	while pv and pv.step <= #PRESET_STEPS and pv.t >= PRESET_STEPS[pv.step] do
		local step = pv.step
		pv.step += 1
		if step == 1 then
			if s.factory and s.factory ~= pv.p.hash then apply_preset(s.car, s.factory) end
		elseif step == 2 or step == 3 then
			apply_preset(s.car, pv.p.hash)
			s.shown_preset = pv.p.hash
		else
			s.pv = nil
			pv = nil
			-- did it go on? a named one has fingerprint parts: each sits in its own slot
			local p = s.shown_preset and s.presets[s.sel[5]]
			if p and p.hash == s.shown_preset and p.fp then
				local seen = 0
				for _, x in p.fp do
					local slot = G.slot_of_part(x)
					if slot ~= 0 and G.part_in(s.car, slot) == x then seen += 1 end
				end
				if seen == 0 then
					preset_wont[p.hash] = true
					say(string.format("preset %s (%08X%s) didn't go on: none of its %d own parts show", p.name, p.hash,
						if p.kit then string.format(", kit %08X", p.kit) else "", #p.fp))
					note(if p.kit then "Rafi: that build needs a car fresh off the line." else "Rafi: that one won't go on this vehicle.")
				else
					say(string.format("preset %s (%08X) on: %d of %d own parts show", p.name, p.hash, seen, #p.fp))
				end
			end
		end
	end
end


-- A slot of the car's own that Kerosene's slot list doesn't name (2026-12-19: a Vitello has 459 slots, 196 named;
-- bumpers, diffusers, skirts and their materials were among the rest): named after its parts ("Front Bumper 02" ->
-- "Front Bumper"), in the group its name points to. nil when it offers nothing.
local BODY_WORDS = { "bumper", "skirt", "diffuser", "spoiler", "wing", "hood", "bonnet", "grille", "grill", "fender",
	"splitter", "roof", "mirror", "exhaust", "intake", "scoop", "vent", "arch", "door", "trunk", "boot", "bar", "rack",
	"bed", "panel", "lip", "canard", "louver", "louvre", "cage", "chassis", "bodywork", "kit" }
local unnamed_cache: { [number]: any } = {}

local function slot_label(name: string): string
	local n = string.gsub(name, "%s*%b()", "")
	n = string.gsub(n, "[%s%d]+$", "")
	return if #n > 0 then n else name
end

-- Slots Kerosene's list doesn't have whose game name we found (joaat of the name; "rims", "window_tints", "plate_base")
-- or whose parts say what they are: { group, name }.
local MORE_SLOTS: { [number]: { string } } = {
	[0x5FBD8E4D] = { "Wheels & Tires", "Rims" },
	[0x84FC20A8] = { "Windows & Interior", "Window Tint" },
	[0xE6190438] = { "Plates", "Plate Mount" },
	-- named in game by the user, or plain from their parts (2026-12-19, a Vitello)
	[0x0796D948] = { "Body", "Hood Catches" },
	[0xFEE28844] = { "Windows & Interior", "Interior Trim" },
	[0x3997FAD5] = { "Windows & Interior", "Shifter Head" },
	[0x07E6C5F6] = { "Windows & Interior", "Seat Material" },
	[0x2E3ACCE1] = { "Windows & Interior", "Upholstery Coverage" },
	[0xA239AC32] = { "Plates", "Plate Style" },
	[0xDBA01671] = { "Lights", "Light Bulbs" },
	-- body panel materials (Painted, Black Plastic, carbon weaves...), named in game by the user
	[0x0C11AE5A] = { "Body", "Front Bumper Material" },
	[0x18EC47FB] = { "Body", "Rear Bumper Material" },
	[0x0D18AAB9] = { "Body", "Mirror Material" },
	[0x138DFF3F] = { "Body", "Roof Material" },
	[0x1B5879F1] = { "Body", "Spoiler Material" },
	[0x2D2757FB] = { "Body", "Exterior Trim Material" },
	[0xAD04B881] = { "Body", "Hood Material" },
	[0x1713BFAF] = { "Wheels & Tires", "Brake Caliper Color" },
	[0x9BBFB64C] = { "Paint & Wraps", "Preset Looks" }, -- the whole-build Presets have their own page (0.13.0)
	-- body parts, named in game by the user
	[0x473DDC0C] = { "Body", "Front Splitter" },
	[0x5A4394AB] = { "Body", "Side Skirts" },
	[0x75705483] = { "Windows & Interior", "Roll Cage" },
	[0xA44B452A] = { "Body", "Roof Scoop" },
	[0xB32AEA33] = { "Body", "Canards" },
	[0xE646752C] = { "Body", "Rear Diffuser" },
	[0xFF4FB4A6] = { "Body", "Roof Attachments" },
	-- underglow colours (Blue / Cyan / Gold...), placed by the user; underglow itself isn't switched on from here yet
	[0x15CEB2AA] = { "Lights", "Rear Underglow Color" },
	[0x52B492A1] = { "Lights", "Front Underglow Color" },
	[0xD0A6F538] = { "Lights", "Side Underglow Color" },
	-- named in game by the user on a Stockade (2026-12-22)
	[0x58EBCB76] = { "Paint & Wraps", "Frame Color" },
	[0xD0FABDA3] = { "Lights", "Turn Signal Tint" },
	[0xA4148D12] = { "Body", "Exhaust Tip Color" }, -- named in game by the user on a Shifter (2026-12-22)
}

-- Slots never shown: 9BBFB64C is a preset system (27 unnamed parts): each one repaints the car and swaps its suspension
-- kits, and they pile on each other as you browse (user, 2026-12-19).
local HIDE_SLOTS: { [number]: boolean } = {}

local function unnamed_slot(car: string, hash: number): any
	if HIDE_SLOTS[hash] then return nil end
	local parts = G.slot_parts(car, hash)
	if not parts or #parts == 0 then return nil end
	local known = MORE_SLOTS[hash]
	if known then return { group = known[1], name = known[2], found = true } end
	local label = string.format("Unnamed %04X: ", hash // 65536) .. slot_label(part_name(parts[1]))
		.. (if #parts > 1 then ", ..." else "")
	if string.sub(part_name(parts[1]), 1, 5) == "Part " then label = string.format("Unnamed slot %08X", hash) end
	local low, group = string.lower(label), "More Parts"
	for _, w in BODY_WORDS do
		if string.find(low, w, 1, true) then group = "Body"; break end
	end
	if string.find(low, "material", 1, true) or string.find(low, "finish", 1, true) then group = "Body" end
	local si = { group = group, name = label, found = true }
	if not unnamed_cache[hash] then
		unnamed_cache[hash] = si
		local some = {}
		for i = 1, math.min(#parts, 6) do table.insert(some, part_name(parts[i])) end
		say(string.format("unnamed slot %08X: %d parts, shown as %s > %s: %s", hash, #parts, group, label,
			table.concat(some, " | ")))
	end
	return si
end

-- The model scan: every part the model's factory looks use across all its kits (Kerosene's data, generated into
-- real_garages_modelparts_0..7), sorted by slot (the game's item->slot native) a batch a frame while the screen is
-- black; build_slots offers them in slots the shop's list call left empty. That call only gives parts with a shop
-- category, so a Mule's Truck Bed came back empty, and the game's kit list and model slot catalog didn't have them
-- either (2026-12-19). Some are another kit's, which the fit call refuses: a preview that doesn't show marks it.
local KIT_PER_TICK = 1500
local scan: any = nil
local won_t_fit: { [number]: boolean } = {}
local model_parts: { [number]: any } = {}

local function model_part_list(name: string): { number }
	local b = 0
	for i = 1, #name do b += string.byte(name, i) end
	b %= 8
	if model_parts[b] == nil then
		local ok, t = pcall(require, "real_garages_modelparts_" .. b)
		model_parts[b] = if ok and type(t) == "table" then t else false
		if not ok then say("model parts " .. b .. " didn't load: " .. tostring(t)) end
	end
	local t = model_parts[b]
	local s = if t then t[name] else nil
	local out = {}
	if type(s) == "string" then
		for h in string.gmatch(s, "%x+") do table.insert(out, tonumber(h, 16) :: number) end
	end
	return out
end

-- What Rafi offers beyond the game's shop lists (real_garages_extras, tools/gen_extras.py): parts the car's own kit takes
-- that the shop leaves out of a slot it does list (71 of the Shifter's 72 liveries, 2026-12-22), and the game's generic
-- engine and transmission upgrades for land vehicles whose shop has none. The fit call has no kit check
-- (docs/research/mod-parts.md); these engine stages are the ones without an engine family's own sound record.
local ENGINE_SLOT, GEARBOX_SLOT = 0x1324C9DA, 0x03BC4FB4
local ENGINE_STAGES = { 0x13910C13, 0x21D5A89C, 0xEAB2BA57, 0x390A5705 }
local GEARBOX_LEVELS = { 0xFB581211, 0x31CA7EF5, 0x20D4DD0A }
for i, x in ENGINE_STAGES do preset_label[x] = "Engine Upgrade Stage " .. i end
-- Armor (2026-12-22): the game's own armour parts, which no shop lists; plain parts, so they're saved and refunded like
-- any other. Only with armored_vehicles=yes in the settings file: strong, and not something the game sells. For land vehicles; a motorcycle has no panels or glass to speak of, only tires.
local ARMOR = {
	{ slot = 0x76694229, name = "Body Armor", parts = { 0xCDFB47AB, 0xDB37E224, 0xF9951EE2, 0x06F8B9A9 },
		labels = { "Armor Level 1", "Armor Level 2", "Armor Level 3", "Armor Level 4" } },
	{ slot = 0xC496B855, name = "Bulletproof Tires", parts = { 0x814A5969 }, labels = { "Bulletproof Tires" }, bikes = true },
	{ slot = 0xBF7DCC43, name = "Bulletproof Glass", parts = { 0xB8F23806 }, labels = { "Bulletproof Glass" } },
}
local armor_price: { [number]: number } = {} -- by part: flat prices, whatever the car
do
	local p = Data.garage.prices.armor
	for i, x in ARMOR[1].parts do armor_price[x] = p.body[i] end
	armor_price[ARMOR[2].parts[1]], armor_price[ARMOR[3].parts[1]] = p.tires, p.glass
end
local NO_ARMOR = { ["Boats"] = true, ["Planes"] = true, ["Helicopters"] = true, ["Trailers & Trains"] = true }
local armor_slot: { [number]: any } = {}
for _, a in ARMOR do
	armor_slot[a.slot] = a
	SLOT_INFO[a.slot] = { group = "Armor", name = a.name }
	for i, x in a.parts do preset_label[x] = a.labels[i] end
end

local function armor_for(class: string?, hash: number): any
	local a = armor_slot[hash]
	if not a or not class or NO_ARMOR[class] or (class == "Motorcycles & Bicycles" and not a.bikes) then return nil end
	return a
end

-- slots whose nameless parts are numbered ("Livery 12") rather than shown by hash
local NUMBERED: { [number]: string } = { [0x805D8F10] = "Livery", [0x46268FEE] = "Livery", [0xD0FABDA3] = "Turn Signal Tint" }
local extras: any = nil

local function extras_for(name: string?): { engine: boolean, gearbox: boolean, set: { [number]: boolean } }
	if extras == nil then
		local ok, t = pcall(require, "real_garages_extras")
		extras = if ok and type(t) == "table" then t else {}
		if not ok then say("extras didn't load: " .. tostring(t)) end
	end
	local out = { engine = false, gearbox = false, set = {} }
	local s = if name then extras[name] else nil
	if type(s) ~= "string" then return out end
	local cut = string.find(s, ";", 1, true) or #s + 1
	local stages = string.sub(s, 1, cut - 1)
	out.engine, out.gearbox = string.find(stages, "E", 1, true) ~= nil, string.find(stages, "T", 1, true) ~= nil
	for h in string.gmatch(string.sub(s, cut + 1), "%x+") do out.set[tonumber(h, 16) :: number] = true end
	return out
end

local function start_scan(car: string)
	local p = garage(car) or {}
	local items = if p.model_name then model_part_list(p.model_name) else {}
	scan = { car = car, items = items, i = 1, by_slot = {}, done = false }
	say(string.format("model parts: %d for %s", #items, tostring(p.model_name)))
end

local function tick_scan()
	if not scan or scan.done then return end
	local items, by_slot = scan.items, scan.by_slot
	local stop = math.min(#items, scan.i + KIT_PER_TICK - 1)
	for k = scan.i, stop do
		local x = items[k]
		local sl = G.slot_of_part(x)
		if sl ~= 0 then
			local l = by_slot[sl]
			if not l then l = {}; by_slot[sl] = l end
			table.insert(l, x)
		end
	end
	scan.i = stop + 1
	if scan.i > #items then scan.done = true end
end

local function build_slots(car: string): ({ string }, { [string]: { Slot } }, number)
	local groups, by_group, count = {}, {}, 0
	-- what each slot came in with: the game's list of parts on the car (the slot reader often can't answer)
	local fitted = G.fitted(car) or {}
	local on_car: { [number]: boolean } = {}
	local n_on = 0
	for _, x in G.parts_on(car) or {} do on_car[x] = true; n_on += 1 end
	say(string.format("car has %d parts the game lists", n_on))
	local found = 0
	local papers = garage(car) or {}
	local more = extras_for(papers.model_name)
	local all = G.slots_of(car)
	for _, a in ARMOR do
		if not table.find(all, a.slot) then table.insert(all, a.slot) end
	end
	for _, hash in all do
		local si = SLOT_INFO[hash] or unnamed_slot(car, hash)
		if si and si.found then found += 1 end
		if si and not HIDE_GROUPS[si.group] and not (armor_slot[hash] and not papers.armor) and hash ~= G.TRACKER_SLOT then -- a tracker is Rafi's paid job, not a part
			local parts, why = G.slot_parts(car, hash)
			if parts == nil then
				-- the game's list call failed: stop at once (repeated faults can take the game down)
				say(string.format("the parts list failed on slot %08X (%s): giving up on this car", hash, tostring(why)))
				return {}, {}, 0
			end
			local extra = false
			local armor = armor_for(papers.class, hash)
			if armor then
				-- whatever the shop has for the slot, then ours (one that doesn't go on is marked WON'T FIT)
				local list = table.clone(parts)
				for _, x in armor.parts do if not table.find(list, x) then table.insert(list, x) end end
				say(string.format("%s (%08X): %d from the shop, %d with ours", armor.name, hash, #parts, #list))
				parts, extra = list, true
			elseif (hash == ENGINE_SLOT and more.engine) or (hash == GEARBOX_SLOT and more.gearbox) then
				parts = table.clone(if hash == ENGINE_SLOT then ENGINE_STAGES else GEARBOX_LEVELS)
				extra = true
				say(string.format("%s (%08X): the generic upgrades, the shop has none", si.name, hash))
			elseif #parts > 0 and scan and scan.done and scan.car == car and scan.by_slot[hash] then
				-- the shop's list first, then what it leaves out
				local have, add = {}, {}
				for _, x in parts do have[x] = true end
				for _, x in scan.by_slot[hash] do
					if more.set[x] and not have[x] and not won_t_fit[x] then table.insert(add, x) end
				end
				if #add > 0 then
					table.sort(add, function(a, b) return part_name(a) < part_name(b) end)
					for _, x in add do table.insert(parts, x) end
					extra = true
					say(string.format("%s (%08X): %d parts the shop leaves out", si.name, hash, #add))
				end
			end
			if #parts == 0 and scan and scan.done and scan.car == car and scan.by_slot[hash] then
				parts = {}
				for _, x in scan.by_slot[hash] do
					if not won_t_fit[x] then table.insert(parts, x) end
				end
				table.sort(parts, function(a, b) return part_name(a) < part_name(b) end)
				extra = #parts > 0
				say(string.format("%s (%08X): %d parts from the model's looks", si.name, hash, #parts))
			end
			if #parts > 0 then
				if hash == PRESET_SLOT then
					for i, x in parts do
						if string.sub(part_name(x), 1, 5) == "Part " then preset_label[x] = "Preset Look " .. i end
					end
				end
				local label = NUMBERED[hash]
				if label then
					for i, x in parts do
						if string.sub(part_name(x), 1, 5) == "Part " then preset_label[x] = label .. " " .. i end
					end
				end
				local list = by_group[si.group]
				if not list then list = {}; by_group[si.group] = list end
				table.insert(list, { hash = hash, name = si.name, group = si.group, parts = parts,
					original = fitted[hash] or G.part_in(car, hash), on = 0, no_stock = false, tried = {}, sweeps = {},
					extra = extra })
				-- the slot's own list says best which of the car's parts sits here (the item->slot native's answers
				-- didn't match the shop's slot hashes: Factory Rims read as empty on a Stanier, 2026-12-19)
				for _, x in parts do
					if on_car[x] then list[#list].original = x; break end
				end
				local made = list[#list]
				made.on = made.original
				made.no_stock = made.original == 0 and looks_only(made)
				list[#list].on = list[#list].original
				count += 1
			end
		end
	end
	for _, g in GROUP_ORDER do if by_group[g] then table.insert(groups, g) end end
	for g in by_group do if not table.find(groups, g) then table.insert(groups, g) end end
	for _, list in by_group do table.sort(list, function(a, b) return a.name < b.name end) end
	return groups, by_group, count
end

-- Prices and the per-car book --------------------------------------------------------------------------------------
-- What each car has had done at Rafi's lives in this script's own storage (not the game save: Sunshine's room there is
-- tight): book[key] = { spent = total, log = { { part, price }, ... newest last, at most BOOK_LOG } }. The key
-- (Core.book_key) is the playthrough's id, then Sunshine's id for its cars, the model for one only the game registered
-- (no plate reader yet).
local PRICES = Data.garage.prices
local BOOK_LOG = 40

local function money(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then out = out:sub(2) end
	return "$" .. out
end

local function class_mult(s: any): number
	return PRICES.class[s.class or ""] or 1
end

local function slot_base(slot: Slot): number
	if is_kit(slot) then return PRICES.slots[1][2] end
	local n = string.lower(slot.name)
	for _, e in PRICES.slots do
		if string.find(n, e[1], 1, true) then return e[2] end
	end
	return PRICES.default
end

-- index: the part's place in the slot's list (1 = first)
local function price_of(s: any, slot: Slot, index: number): number
	if s.free then return 0 end
	local flat = armor_price[slot.parts[index] or 0]
	if flat then return flat end
	local step = math.min(1 + PRICES.step * (index - 1), PRICES.step_max)
	local p = slot_base(slot) * class_mult(s) * step
	p = math.floor(p / 50 + 0.5) * 50
	return math.clamp(p, 50, PRICES.cap)
end

-- a whole build: a flat price by the car's class, a standout more (Data.garage.prices.preset / .standout)
local function preset_price(s: any, p: any): number
	if s.free then return 0 end
	local base = if p.standout then (PRICES.standout or 6000) else (PRICES.preset or 4000)
	return math.clamp(math.floor(base * class_mult(s) / 50 + 0.5) * 50, 50, PRICES.cap)
end

local function tracker_price(s: any): number
	return if s.free then 0 else PRICES.tracker
end

-- a price on a menu row
local function tag(n: number): string
	return if n == 0 then "FREE" else money(n)
end

local function repair_price(s: any): number
	if s.free then return 0 end
	return math.clamp(math.floor(PRICES.repair * class_mult(s) / 50 + 0.5) * 50, 50, PRICES.cap)
end

local function make_book_id(): string?
	if not vise.exports.has("real_garages.book_id") then return nil end
	local ok, id = pcall(vise.exports.call, "real_garages.book_id")
	return if ok and type(id) == "string" then id else nil
end

-- make: a playthrough without an id gets one now (a purchase needs it; a look round doesn't)
local function book_key(papers: any, make: boolean?): string?
	local id = papers.book or (if make then make_book_id() else nil)
	return (Core.book_key(id, papers.sunshine, papers.game == true, papers.model_name))
end

-- An entry from up to 0.14.0, when the key had no playthrough in it: this car's, if what it lists is on the car.
local function book_carry_over(car: string, papers: any, presets: any, ver: number?)
	local _, old = Core.book_key(nil, papers.sunshine, papers.game == true, papers.model_name)
	local all = vise.storage.get("book")
	if not old or type(all) ~= "table" or type(all[old]) ~= "table" then return end
	local on_car: { [string]: boolean } = {}
	for _, x in G.parts_on(car) or {} do on_car[part_name(x)] = true end
	for _, p in presets do if p.hash == ver then on_car[p.name] = true end end
	if not Core.book_matches(all[old].log, on_car) then
		say(string.format("book %s: an old entry, but nothing in it is on this car; left alone", old))
		return
	end
	local key = book_key(papers, true)
	if key and Core.book_claim(all, key, old, on_car) then
		local ok, err = pcall(vise.storage.set, "book", all)
		say(if ok then string.format("book %s: carried over to %s", old, key) else "book not saved: " .. tostring(err))
	end
end

local function book_get(key: string?): any
	if not key then return { spent = 0, log = {} } end
	local all = vise.storage.get("book")
	local b = if type(all) == "table" then all[key] else nil
	if type(b) ~= "table" then return { spent = 0, log = {} } end
	b.spent = tonumber(b.spent) or 0
	b.log = if type(b.log) == "table" then b.log else {}
	return b
end

local function book_put(key: string?, b: any)
	if not key then return end
	local all = vise.storage.get("book")
	if type(all) ~= "table" then all = {} end
	all[key] = if b.spent > 0 or #b.log > 0 then b else nil
	local ok, err = pcall(vise.storage.set, "book", all)
	if not ok then say("book not saved: " .. tostring(err)) end
end

local function book_add(s: any, what: string, price: number)
	if not s.book_key then s.book_key = book_key(garage(s.car) or {}, true) end
	local b = book_get(s.book_key)
	b.spent += price
	table.insert(b.log, { what, price })
	while #b.log > BOOK_LOG do table.remove(b.log, 1) end
	book_put(s.book_key, b)
	if b.spent >= Marv.SPENT and b.spent - price < Marv.SPENT then tell_marv("spent", s.car) end
	say(string.format("book %s: %s %s (spent on this car %s)", tostring(s.book_key), what, money(price), money(b.spent)))
end

-- The trip into Euroform and back: the screen goes black (drawn by us: there's no fade native in VISE's list), the car
-- moves, and it comes back. fade.alpha is what's drawn; fade.go runs once it's fully black; fade.hold keeps it black
-- a moment more (the shop streams in).
local fade = { alpha = 0, target = 0, go = nil :: (() -> ())?, hold = 0, after = nil :: (() -> ())? }
local FADE_S = 0.35

-- go: once black; after: when the hold is over, just before the picture comes back
local function fade_then(go: () -> (), hold: number, after: (() -> ())?)
	fade.target, fade.go, fade.hold, fade.after = 1, go, hold, after
end

local function tick_fade(dt: number)
	if fade.target >= 1 then
		if fade.alpha < 1 then
			fade.alpha = math.min(1, fade.alpha + dt / FADE_S)
			return
		end
		-- fully black: the move, then a moment for the place to stream in, then back
		if fade.go then
			local go = fade.go :: () -> ()
			fade.go = nil
			local ok, err = pcall(go)
			if not ok then say("trip failed: " .. tostring(err)) end
			return
		end
		fade.hold -= dt
		if fade.hold <= 0 then
			if fade.after then
				local after = fade.after :: () -> ()
				if scan and not scan.done then
					fade.hold = 0.05 -- still reading the car's kit: stay black a moment more
					return
				end
				fade.after = nil
				local ok, err = pcall(after)
				if not ok then say("trip failed: " .. tostring(err)) end
			end
			fade.target = 0
		end
	elseif fade.alpha > 0 then
		fade.alpha = math.max(0, fade.alpha - dt / (FADE_S * 1.6))
	end
end

-- The place is asked to load first, and the car held still on its mark (frozen) until it has: moved straight onto
-- the car park roof, it fell through to a floor below before the roof's collision was there (2026-12-19).
local function put_car(car: string, at: { number }, hold: boolean)
	pcall(G.N, "STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", at[1], at[2], at[3], 0.0, 0.0, 0.0)
	pcall(G.N, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", at[1], at[2], at[3])
	pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, true)
	pcall(G.N, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", car, at[1], at[2], at[3] + 0.3, false, false,
		false, 0.0)
	pcall(G.N, "ENTITY::SET_ENTITY_HEADING", "h,f32->", car, at[4])
	if not hold then
		-- let go on the ground, awake: released in the air, a car that sat frozen floated a couple of seconds before
		-- its physics woke up and it dropped (2026-12-19)
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, false)
		pcall(G.N, "ENTITY::SET_ENTITY_DYNAMIC", "h,b->", car, true)
		pcall(G.N, "VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", car, false, 0, false)
		pcall(G.N, "PHYSICS::ACTIVATE_PHYSICS", "h->", car)
		-- and the world's streaming back on the player: left on the back door, everything round a player driving away
		-- dropped to low detail and textures (2026-12-19). In the shop the camera sets it again each frame.
		pcall(G.N, "STREAMING::CLEAR_FOCUS", "->")
	end
end

local TRIP_HOLD_S = 1.5

-- The game's own shop drives a car that comes in (its drive-in: the player's ped is given the driving): if it got hold
-- of the car before Rafi did (a fast run through the back door, 2026-12-21), the drive went on after Rafi's and the car
-- drove itself at the shop's entrance. This takes the driving back.
local function stop_game_drive(car: string?)
	if car and G.exists(car) then
		pcall(G.N, "TASK::CLEAR_VEHICLE_TASKS", "h->", car)
	end
	local ok, me = pcall(G.me)
	if ok and me then pcall(G.N, "TASK::CLEAR_PED_TASKS", "h->", me) end
end

-- a car taken at speed: dead still at once, before the fade, so it can't roll on into the game's shop while it goes dark
local function stop_car(car: string)
	pcall(G.N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", car, 0.0, 0.0, 0.0)
	pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, true)
end

local function open(car: string)
	local groups, by_group, count = build_slots(car)
	if count == 0 then
		note("Rafi: nothing I can change on this one.")
		local all, known, hidden = G.slots_of(car), 0, 0
		for _, hash in all do
			local si = SLOT_INFO[hash]
			if si then known += 1; if HIDE_GROUPS[si.group] then hidden += 1 end end
		end
		say(string.format("no slots with parts on this vehicle (%d slots, %d known, %d hidden)", #all, known, hidden))
		return
	end
	local model = G.model(car)
	local len, _, hgt = G.dims(model)
	len = len or 4.5
	local ok, cam = pcall(G.N, "CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", CAM_HASH,
		0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 50.0, true, ROT_ORDER)
	if not ok or type(cam) ~= "number" or cam == 0 then
		note("Rafi: can't set up the camera.")
		say("camera create failed: " .. tostring(cam))
		return
	end
	local papers = garage(car) or {}
	local keeps = papers.sunshine ~= nil or papers.game == true
	local presets = preset_rows(papers.model_name)
	local ver = papers.ver or papers.found_ver
	book_carry_over(car, papers, presets, ver)
	shop = {
		car = car, cam = cam, title = papers.title or "Vehicle",
		class = papers.class, book_key = book_key(garage(car) or papers),
		keeps = keeps,
		free = papers.free == true, -- everything_free in the settings file
		game = papers.game == true, -- on the state's books: never swapped for a fresh car (the game keeps that one)
		clean = #G.trackers_on(car) == 0, -- no tracker of its own: any a preset brings comes off
		reg = if keeps then nil else reg_offer(car), -- registering here: Marv's fee and your lots
		factory = factory_preset(papers.model_name),
		presets = presets,
		ver = ver, -- the version it is now: on the books, or a standout as found
		base_title = papers.base_title or papers.title or "Vehicle",
		door = nil,
		dev = papers.dev == true,
		groups = groups, by_group = by_group,
		level = 1, sel = { 1, 1, 1, 1, 1 }, top = { 1, 1, 1, 1, 1 }, group = nil, slot = nil,
		touched = {}, bought = 0,
		yaw = math.deg(G.heading(car)) + 40, pitch = 14, dist = math.clamp(len * 1.15, 3.5, 14),
		min_d = math.clamp(len * 0.6, 2.2, 8), max_d = math.clamp(len * 2.2, 6, 25), cur_d = 0,
		lift = (hgt or 1.5) * 0.35, preview_t = 0, preview_item = nil,
	}
	shop.home_dist = shop.dist
	shop.box_min, shop.box_max = G.box(model)
	-- held by the handbrake, not frozen: a frozen car can't settle, and a suspension or Race Prep change only shows when
	-- the car sits on its own weight (the player's controls are off meanwhile, so it doesn't drive off)
	pcall(G.N, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", car, true)
	-- B is also the game's open-door / hit-a-ped button, and a script can't keep a pad button from the game (VISE has
	-- no input block for Luau; no control name we tried stopped it): locked doors, so it opens nothing
	local lk_ok, lk = pcall(G.N, "VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", car)
	shop.lock = if lk_ok and type(lk) == "number" then lk else 1
	pcall(G.N, "VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, 4)
	hold(car)
	set_hud(false)
	set_player_control(false)
	showroom(shop, true)
	shop.base = snapshot(car)
	shop.check_t = 0
	cam_place(shop, true)
	pcall(G.N, "CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
	pcall(G.N, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 600, true, false, 0)
	pcall(vise.storage.set, "shop_open", { car = car, clock = shop.clock })
	-- the preset the game last built it with (rgvi-loadout 1.7.0): a car on another kit goes back to the factory on a
	-- fresh car, or the factory preset strips its body (Kerosene's Police Riot, 2026-12-21)
	pcall(vise.events.emit, "rgvi.car.preset", { car = (string.gsub(car, ".", function(ch) return string.format("%02x", string.byte(ch)) end)) })
	say(string.format("open: %s, %d slots in %d groups, %s", shop.title, count, #groups,
		if shop.keeps then "registered (parts kept)" else "not registered (look only)"))
end

local function close(why: string)
	local s = shop
	if not s then return end
	shop = nil
	pcall(vise.storage.set, "shop_open", false)
	Rev.stop(s)
	Night.off(s)
	stop_game_drive(s.car)
	local put_back = 0
	if G.exists(s.car) then
		for _, slot in s.touched do
			if slot.on ~= slot.original then
				set_part(s.car, slot, slot.original)
				put_back += 1
			end
		end
		if s.kit_dirty then undo_kit(s) end
		if s.preset_browsed then G.repair(s.car) end -- presets seen: no driving off on its rims
		-- a tracker stays on unless Rafi was paid to take it out (Remove Tracker); previews never touch the tracker slot
		pcall(G.N, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", s.car, false)
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", s.car, false)
		-- back at Euroform's back door: held while it loads on a normal leave (the fade lets it go), else let go now
		if s.door and why ~= "swap" then put_car(s.car, s.door, why == "left") end
		pcall(G.N, "VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.car, s.lock or 1)
	end
	pcall(G.N, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 600, true, false, 0)
	pcall(G.N, "CAMERA::SET_CAM_ACTIVE", "i32,b->", s.cam, false)
	pcall(G.N, "CAMERA::DESTROY_CAM", "i32,b->", s.cam, false)
	pcall(G.N, "STREAMING::CLEAR_FOCUS", "->")
	set_hud(true)
	set_player_control(true)
	showroom(s, false)
	-- what was only looked at, for Sunshine to leave out of the car's look; and whether it really came off
	local skipped, kept = {}, {}
	local still = {}
	for _, x in (if G.exists(s.car) then G.parts_on(s.car) else nil) or {} do still[x] = true end
	local stuck = {}
	for _, slot in s.touched do
		if slot.on ~= 0 then table.insert(kept, slot.on) end
		for x in slot.tried do
			if x ~= slot.on then
				table.insert(skipped, x)
				if still[x] then table.insert(stuck, string.format("%s %08X", slot.name, x)) end
			end
		end
	end
	if #stuck > 0 then say("still on after taking off: " .. table.concat(stuck, ", ")) end
	for _, x in s.factory_gone or {} do table.insert(skipped, x) end
	for _, x in G.TRACKERS do table.insert(skipped, x) end
	hold(nil, skipped, kept)
	view = nil
	if s.bought > 0 then note(string.format("Rafi: %d part%s fitted.", s.bought, if s.bought == 1 then "" else "s")) end
	say(string.format("closed (%s): %d bought, %d put back", why, s.bought, put_back))
end

-- The fresh-car swap (0.13.0) ------------------------------------------------------------------------------------
-- A build on another mod kit (Valiant Tempesta: the police kit) only takes on a newly made car: tried on one already
-- made, the car moved onto that kit, lost its body and nothing brought it back (2026-12-21). So Rafi, with the screen
-- black: lifts the old car out of the way, makes a new one of the model where it stood, puts the build on it first,
-- seats you in it, moves Sunshine's record over to it (same lot, same space), takes the old one away and opens the shop
-- on the new car. Anything going wrong on the way: the money back and the old car where it was.
local SWAP_LIFT_M = 40 -- the old car waits this far above its spot (frozen, out of the new one's way)
local SWAP_WAIT_S = 12 -- the model loading, then the new car turning up, each this long at most
local swap: any = nil
-- The game builds a swap's new car for the plugin's preset create and leaves it with no script owner, so no delete
-- native takes on it (2026-12-21): the plugin removes those (rgvi.delete)
local function plugin_delete(h: string)
	pcall(vise.events.emit, "rgvi.delete", { car = (string.gsub(h, ".", function(ch) return string.format("%02x", string.byte(ch)) end)) })
end
pcall(vise.events.on, "rgvi.car.preset.done", function(p: any)
	if not shop or type(p) ~= "table" or type(p.car) ~= "string" then return end
	local hex = string.gsub(shop.car, ".", function(ch) return string.format("%02x", string.byte(ch)) end)
	if p.car ~= hex then return end
	shop.game_preset = tonumber(tostring(p.preset), 16)
	say(string.format("the game built it with preset %s", tostring(p.preset)))
end)
pcall(vise.events.on, "rgvi.create.done", function(p: any)
	if swap and type(p) == "table" then swap.create_result = tonumber(p.result) end
end)
-- A build on another kit than the car's factory one goes on a fresh car the game builds from the preset itself
-- (rgvi-loadout's rgvi.create.preset): the kit only changes on a new car, and putting the build on a car already
-- made left it a bare frame (Valiant Tempesta, 2026-12-21). Confirmed in game on the Valiant, Enforcer Coquette, Alpha
-- Bison, Patriot, Riot, Stanier G2 and Stockade builds.
local SWAP_READY = true
local SWAP_SETTLE_S = 1.0 -- the game-built car, a moment to be ready before you're put in it

local function swap_fail(why: string)
	local w = swap
	if not w then return end
	swap = nil
	if w.new and G.exists(w.new) and w.new ~= w.old then plugin_delete(w.new) end
	if G.exists(w.old) then
		put_car(w.old, w.at, true)
		pcall(G.N, "PED::SET_PED_INTO_VEHICLE", "h,h,i32->", G.me(), w.old, -1)
		put_car(w.old, w.at, false)
	end
	G.model_done(w.model)
	G.refund(w.price)
	say("swap failed: " .. why .. string.format(" (refunded %s)", money(w.price)))
	if G.exists(w.old) then
		open(w.old)
		if shop then shop.door = w.door end
	else
		set_player_control(true)
	end
	note("Rafi: couldn't get a fresh one. Your money's back.")
	fade.hold = 0.2
end

-- whether the car is built on another kit than its factory one: its preset on the books, or the one the game built
-- it with, is a build that needs a fresh car
local function on_other_kit(s: any): boolean
	for _, p in s.presets or {} do
		if p.kit and (p.hash == s.ver or p.hash == s.game_preset) then return true end
	end
	return false
end

-- A build that goes on a fresh car: one on another kit than the car's factory one, or any build at all while the
-- car is on another kit (a factory-kit preset over a police-kit Riot mixed the two, 2026-12-21). Read from the game
-- data and the car itself, so a new car with its own kits sorts itself.
local function needs_new_car(s: any, p: any): boolean
	return p.kit ~= nil or on_other_kit(s)
end

local function start_swap(s: any, p: any, price: number)
	local car = s.car
	local x, y, z = G.pos(car)
	local model = G.model(car)
	-- a tracker of the car's own stays (only Remove Tracker takes it out); one the build brings never does
	local tracked = #G.trackers_on(car) > 0
	swap = { phase = "wait", t = 0, old = car, model = model, tracked = tracked, ver = p.hash, name = p.name, price = price, factory = p.factory == true,
		at = { x, y, z, G.heading(car) }, door = s.door, tries = 0 }
	-- black first; the rest happens in the dark (tick_swap), which lets the fade back in when it's done
	fade_then(function()
		local w = swap
		if not w then return end
		close("swap")
		set_player_control(false)
		G.request_model(w.model)
		-- the old car out of the way: up in the air, frozen, you still in it until the new one's there
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", w.old, true)
		pcall(G.N, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", w.old, w.at[1], w.at[2],
			w.at[3] + SWAP_LIFT_M, false, false, false, 0.0)
		w.phase, w.t = "load", 0
	end, 600, nil)
end

local function tick_swap(dt: number)
	local w = swap
	if not w or w.phase == "wait" then return end
	w.t += dt
	if w.phase == "load" then
		if not G.model_loaded(w.model) then
			G.request_model(w.model)
			if w.t > SWAP_WAIT_S then swap_fail("the model didn't load") end
			return
		end
		-- the game builds the car from the preset itself, as it builds the ones it spawns (rgvi-loadout 1.5.0)
		if w.create_result == nil then
			if not w.create_asked then
				w.create_asked, w.create_t = true, 0
				local ok = pcall(vise.events.emit, "rgvi.create.preset", { preset = string.format("%08X", w.ver), x = w.at[1], y = w.at[2], z = w.at[3] + 0.3, h = w.at[4] })
				if not ok then swap_fail("Rafi's lift isn't working (rgvi-loadout)") end
				return
			end
			w.create_t += dt
			if w.create_t > 2.0 then swap_fail("no answer from rgvi-loadout") end
			return
		end
		if w.create_result == 0 then w.create_result, w.create_asked = nil, false; return end -- busy: again
		if w.create_result ~= 1 then swap_fail("the game wouldn't build it from the preset"); return end
		say("swap: made by the game from the preset")
		w.phase, w.t = "find", 0
	elseif w.phase == "find" then
		local v = G.car_at(w.at[1], w.at[2], w.at[3], 4.0, w.model)
		if not v or v == w.old then
			if w.t > SWAP_WAIT_S then swap_fail("made, but not found") end
			return
		end
		w.new = v
		-- yours, as the game makes a car it brings out for you: not stolen, no keys, no hotwiring, owned
		G.not_stolen(v)
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", v, true)
		w.phase, w.t = "build", 0
	elseif w.phase == "build" then
		if w.t < SWAP_SETTLE_S then return end
		if not G.exists(w.new) then swap_fail("the new car went away"); return end
		say(string.format("swap: the game built it: %d parts", #(G.parts_on(w.new) or {})))
		-- police builds fit a tracker (Kerosene's notes; the Valiant came out with one, 2026-12-21): off, as a kit's
		if not w.tracked then
			local had = #G.trackers_on(w.new)
			if had > 0 then G.remove_trackers(w.new); say(string.format("swap: the build's tracker off (%d)", had)) end
		end
		-- the books move over, then you, then the old car goes
		local moved = vise.exports.has("real_garages.swap_car")
			and select(2, pcall(vise.exports.call, "real_garages.swap_car", w.old, w.new)) == true
		if not moved then swap_fail("Sunshine didn't take the new car"); return end
		pcall(G.N, "PED::SET_PED_INTO_VEHICLE", "h,h,i32->", G.me(), w.new, -1)
		put_car(w.new, w.at, true)
		put_car(w.new, w.at, false)
		stop_game_drive(w.new)
		pcall(G.N, "VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", w.new, true, true, false)
		set_version(w.new, if w.factory then 0 else w.ver)
		w.phase, w.t = "seat", 0
	elseif w.phase == "seat" then
		if w.t < 0.5 then return end
		if G.current_vehicle() ~= w.new then
			pcall(G.N, "PED::SET_PED_INTO_VEHICLE", "h,h,i32->", G.me(), w.new, -1)
			if w.t < 3 then return end
			say("swap: couldn't seat you in the new car")
		end
		-- the old car: the delete (a car you drove in goes with it)
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", w.old, false)
		G.remove(w.old)
		w.phase, w.t = "gone", 0
	elseif w.phase == "gone" then
		if w.t < 0.4 then return end
		-- a car the game built for Rafi (in an earlier swap, or before a reload) is the plugin's to remove: it removes only
		-- cars no script holds. Then Sunshine, which holds the cars on its books, for any other.
		if G.exists(w.old) and not w.asked_plugin then
			w.asked_plugin = true
			plugin_delete(w.old)
			w.t = 0.1
			return
		end
		if G.exists(w.old) and not w.asked_sunshine then
			w.asked_sunshine = true
			local ok, gone = pcall(vise.exports.call, "real_garages.drop_car", w.old)
			say(string.format("swap: Sunshine asked to drop the old car: %s", if ok then tostring(gone) else "no answer"))
			w.t = 0.1
			return
		end
		if G.exists(w.old) then
			-- still there: out of sight, no collision, up out of the way, and the game's to clean up
			pcall(G.N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", w.old, false)
			pcall(G.N, "ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", w.old, false, false, false)
			pcall(G.N, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", w.old, w.at[1], w.at[2], w.at[3] + SWAP_LIFT_M + 60, false, false, false, 0.0)
			pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", w.old, true)
			G.forget(w.old)
			say("swap: the old car wouldn't delete: hidden up out of the way")
		else
			say("swap: the old car's gone")
		end
		if not w.tracked and #G.trackers_on(w.new) > 0 then
			G.remove_trackers(w.new)
			say("swap: a tracker was still on: off again")
		end
		G.model_done(w.model)
		local new = w.new
		swap = nil
		open(new)
		if shop then
			shop.door = w.door
			shop.preset_browsed = true -- a free repair on the way out, like any preset visit
		end
		if not w.factory then tell_marv("preset", new) end
		note(if w.factory then "Rafi: back to how it left the factory, on a fresh car." else w.name .. ": built on a fresh car.")
		fade.hold = 0.2
	end
end

-- The menu --------------------------------------------------------------------------------------------------------
-- The first page: Register with Sunshine on top for a car that isn't (with the tracker taken out as part of it), then
-- Remove Tracker when the car has one, the part groups, then Back to Factory Look, Repair Vehicle (only when the car is
-- hurt: a sound car can't be paid for again and again) and Leave Rafi's.
type Root = { kind: string, group: string? }
local function root_of(s: any): { Root }
	local out: { Root } = {}
	if not s.keeps and s.reg and s.reg.fee then table.insert(out, { kind = "register" }) end
	if s.tracker then table.insert(out, { kind = "tracker" }) end
	if #s.presets > 0 then table.insert(out, { kind = "presets" }) end
	for _, g in s.groups do table.insert(out, { kind = "group", group = g }) end
	if s.factory then table.insert(out, { kind = "factory" }) end
	if s.damaged then table.insert(out, { kind = "repair" }) end
	table.insert(out, { kind = "leave" })
	return out
end

-- What the first page depends on, asked twice a second: is there a tracker on it, is it hurt.
local function check_car(s: any)
	local was = #root_of(s)
	local trk = #G.trackers_on(s.car) > 0
	-- a model's preset looks (and kits) can fit a tracker (2026-12-20, a Comet 88): on a car that came in without one,
	-- or that Rafi took it out of, it comes straight off again. A car's own tracker stays until it's paid for.
	if trk and s.clean then
		G.remove_trackers(s.car)
		trk = false
		if not s.strip_said then s.strip_said = true; say("a preset fitted a tracker: taken off again") end
	end
	s.tracker = trk
	local e, b = G.health(s.car)
	s.damaged = e ~= nil and ((e :: number) < 100 or (b :: number) < 100)
	local n = #root_of(s)
	if n ~= was and s.level == 1 then
		-- keep the highlight on the same row when Remove Tracker or Repair Vehicle comes or goes above it
		s.sel[1] = math.clamp(s.sel[1], 1, n)
		if s.top[1] > s.sel[1] then s.top[1] = s.sel[1] end
	end
end

-- under the Presets list: a preset takes armour off (Animus, 2026-12-22), and its price stays on the book
local PRESET_WARN = "A preset can replace parts you've bought, and takes armor and bulletproof tires and glass off. "
	.. "Back to Factory Look still pays you back for them."

local function rows_of(s: any): ({ Row }, string)
	local rows: { Row } = {}
	if s.level == 1 then
		for _, e in root_of(s) do
			if e.kind == "group" then
				table.insert(rows, { text = e.group, right = tostring(#s.by_group[e.group]) })
			elseif e.kind == "register" then
				table.insert(rows, { text = if s.tracker then "Remove Tracker & Register" else "Register with Sunshine",
					right = tag(s.reg.fee + (if s.tracker then tracker_price(s) else 0)) })
			elseif e.kind == "tracker" then
				table.insert(rows, { text = "Remove Tracker", right = tag(tracker_price(s)) })
			elseif e.kind == "presets" then
				table.insert(rows, { text = "Presets", right = tostring(#s.presets) })
			elseif e.kind == "factory" then
				local spent = book_get(s.book_key).spent
				table.insert(rows, { text = "Back to Factory Look",
					right = if spent > 0 then "+" .. money(spent) else "FREE" })
			elseif e.kind == "repair" then table.insert(rows, { text = "Repair Vehicle", right = tag(repair_price(s)) })
			else table.insert(rows, { text = "Leave Rafi's" }) end
		end
		return rows, s.title
	elseif s.level == 4 then
		-- where Marv keeps it: your lots, nearest first
		for _, l in s.reg.lots do
			table.insert(rows, { text = l.name, right = if l.slot then string.upper(l.space) else string.upper(l.why or "full") })
		end
		return rows, "Register  >  Keep it at"
	elseif s.level == 5 then
		for _, p in s.presets do
			table.insert(rows, { text = p.name, standout = p.standout, tick = p.hash == s.ver,
				right = if p.hash == s.ver then "OWNED" elseif needs_new_car(s, p) then (if (SWAP_READY or s.dev) then "NEW CAR  " .. tag(preset_price(s, p)) else "NOT YET") elseif preset_wont[p.hash] then "WON'T FIT"
					else tag(preset_price(s, p)) })
		end
		return rows, "Presets"
	elseif s.level == 2 then
		for _, slot in s.by_group[s.group] do
			local cur = slot.on
			table.insert(rows, { text = slot.name, right = if cur == 0 then "Stock" else part_name(cur) })
		end
		return rows, s.group
	end
	local slot: Slot = s.slot
	if not slot.no_stock then table.insert(rows, { text = "Stock", right = "FREE", tick = slot.original == 0 }) end
	for i, p in slot.parts do
		table.insert(rows, { text = part_name(p),
			right = if slot.original == p then "OWNED" elseif won_t_fit[p] then "WON'T FIT" else tag(price_of(s, slot, i)),
			tick = slot.original == p })
	end
	return rows, s.group .. "  >  " .. slot.name
end

local function item_at(s: any, row: number): number
	if s.slot.no_stock then return s.slot.parts[row] or 0 end
	if row <= 1 then return 0 end
	return s.slot.parts[row - 1] or 0
end

local function enter_level(s: any, level: number)
	s.level = level
	if level == 3 then
		-- start on the part that's on now
		local cur = s.slot.on
		local p1 = s.slot.parts[1]
		say(string.format("%s (%08X): came in with %08X, now %08X; the game files its first part %08X under %08X",
			s.slot.name, s.slot.hash, s.slot.original, cur, p1 or 0, if p1 then G.slot_of_part(p1) else 0))
		local off = if s.slot.no_stock then 0 else 1
		local row = 1
		for i, p in s.slot.parts do if p == cur then row = i + off end end
		s.shown = false -- nothing previewed in this slot yet
		s.sel[3], s.top[3] = row, math.max(1, row - math.floor(ROWS_SHOWN / 2))
		s.preview_item, s.preview_t = nil, 0
	end
end

local function move(s: any, dir: number, n: number)
	local i = s.sel[s.level] + dir
	if i < 1 then i = n elseif i > n then i = 1 end
	s.sel[s.level] = i
	if i < s.top[s.level] then s.top[s.level] = i end
	if i >= s.top[s.level] + ROWS_SHOWN then s.top[s.level] = i - ROWS_SHOWN + 1 end
	if s.level == 3 then s.preview_t = if is_kit(s.slot) then 0.45 else PREVIEW_DELAY_S end
	if s.level == 5 then s.preview_t = 0.45 end
end

local function pressed(pad: string, vk: number): boolean
	return vise.input.pad_just_pressed(pad) or vise.input.just_pressed(vk)
end

-- The menu's buttons, read as the phone app reads its own (real_garages_input). Not Esc: the game's pause menu takes it here.
local MENU_BUTTONS = {}
local BACK: any = nil
local HOLD_EXIT_S = 0.9
for _, b in Buttons.LIST do
	if b.id == "up" or b.id == "down" or b.id == "a" then
		table.insert(MENU_BUTTONS, b)
	elseif b.id == "b" then
		local back = table.clone(b)
		back.keys = { 0x08 }
		BACK = back
		table.insert(MENU_BUTTONS, back)
	end
end
-- never blocked again by the reader: block_controls does it right after the read
local menu_held = Input.reader(G.N, TAG, function() return false end)

-- Leaving: black, the shop closes (the car goes back to the door), and the screen comes back.
local function leave()
	if not shop then return end
	if shop.door then
		shop.leaving = true
		local car, door = shop.car, shop.door
		fade_then(function() close("left") end, TRIP_HOLD_S, function()
			if G.exists(car) then put_car(car, door, false) end
		end)
	else
		close("left")
	end
end

local function tick_shop(dt: number)
	local s = shop
	if not G.exists(s.car) or G.current_vehicle() ~= s.car then
		close("left the car")
		return
	end
	-- the pause menu's buttons aren't ours: A there would pick, or buy, here. What is held on coming back is no press.
	local pok, paused = pcall(G.N, "MISC::_GET_PAUSE_STATE_FLAGS", "->b")
	paused = pok and paused == true
	if paused ~= (s.paused or false) then
		s.paused = paused
		say(if paused then "paused" else "back from the pause")
	end
	if paused then
		if s.rev then Rev.throttle(s.car, 0, 1) end
		s.buttons, s.back_t = nil, nil
		return
	end
	local got: { [string]: boolean } = {}
	if not s.buttons then
		s.buttons = Buttons.new(MENU_BUTTONS)
		s.buttons:reset(menu_held) -- what is held as the shop opens is no press
	elseif not s.leaving then
		for _, press in s.buttons:step(vise.time.clock(), menu_held) do got[press.b] = true end
	end
	block_controls()
	if s.leaving then return end
	-- B held drives out from any page, as in the game's shops; a tap is still one page back. Not while a build is settling.
	if got.b then s.back_t = 0 end
	if s.back_t then
		s.back_t = if menu_held(BACK) then s.back_t + dt else nil
		if s.back_t and s.back_t >= HOLD_EXIT_S and not s.preset_settle then
			s.back_t = nil
			leave()
			return
		end
	end
	s.check_t -= dt
	if s.check_t <= 0 then
		s.check_t = INFO_EVERY_S
		check_car(s)
		local bok, bank = pcall(G.bank)
		s.bank = if bok and type(bank) == "number" and bank >= 0 then money(bank) else nil
	end
	pcall(G.N, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", s.car, true)
	run_sweeps(s.car, s.touched, dt)

	-- camera: right stick turns and tilts, triggers zoom (keyboard: arrows turn, PageUp/PageDown zoom)
	local rx, ry = vise.input.pad_axis("RX"), vise.input.pad_axis("RY")
	if vise.input.is_key_down(0x25) then rx = -1 elseif vise.input.is_key_down(0x27) then rx = 1 end
	if math.abs(rx) > 0.2 or math.abs(ry) > 0.2 then s.yaw_to, s.pitch_to = nil, nil end
	s.yaw -= rx * ROTATE_DEG_S * dt
	s.pitch = math.clamp(s.pitch - ry * PITCH_DEG_S * dt, PITCH_MIN, PITCH_MAX)
	local browsing: Slot? = if s.level == 3 then s.slot else nil
	if browsing ~= s.browsing then
		s.browsing = browsing
		Rev.stop(s)
		if browsing and Rev.SLOTS[browsing.name] then Rev.start(s) else aim_part(s, browsing) end
	end
	Night.tick(s, dt)
	local lit, why_not = pcall(LAMPS.draw, s)
	if not lit and not LAMPS.told then
		LAMPS.told = true
		say("the lamps failed: " .. tostring(why_not))
	end
	-- the triggers zoom (on the engine's pages the right one revs), and the game still takes them as throttle and brake (player control off doesn't stop that): the
	-- car is held still while one is pressed, and left to sit on its own weight otherwise
	local lt, rt = vise.input.pad_axis("LT"), vise.input.pad_axis("RT")
	if s.rev then
		if vise.input.is_key_down(0x57) then rt = 1 end -- W
		Rev.throttle(s.car, if rt > 0.05 then rt else 0, 1)
		lt, rt = 0, 0
	end
	local pinned = lt > 0.05 or rt > 0.05
	if pinned ~= (s.pinned or false) then
		s.pinned = pinned
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", s.car, pinned)
	end
	if s.base_t then
		s.base_t -= dt
		if s.base_t <= 0 then s.base_t = nil; s.base = snapshot(s.car) end
	end
	local zoom = rt - lt
	if vise.input.is_key_down(0x21) then zoom = 1 elseif vise.input.is_key_down(0x22) then zoom = -1 end
	s.dist = math.clamp(s.dist - zoom * ZOOM_M_S * dt, if s.look then 1.4 else s.min_d, s.max_d)
	cam_place(s, false)

	-- menu: d-pad (or keyboard up/down) moves, held repeats; A / Enter picks; B / Backspace goes back; or whatever the player bound
	local rows = rows_of(s)
	local n = #rows
	local dir = if got.up then -1 elseif got.down then 1 else 0
	if dir ~= 0 then move(s, dir, n) end

	if s.level == 3 and s.preview_t > 0 then
		s.preview_t -= dt
		if s.preview_t <= 0 then
			local item = item_at(s, s.sel[3])
			s.touched[s.slot.hash] = s.slot
			if is_kit(s.slot) then
				if s.kit_dirty then undo_kit(s) end
				s.slot.on = s.slot.original -- undo_kit put it back
				s.kit_dirty = item ~= s.slot.original
			end
			set_part(s.car, s.slot, item)
			s.shown = true
			-- a part from the model's looks may be another kit's: see whether it went on
			if s.slot.extra and item ~= 0 then s.fit_check = { item = item, t = 0.8 } else s.fit_check = nil end
		end
	end
	if s.level == 5 and s.preview_t > 0 and not s.preset_settle then
		s.preview_t -= dt
		if s.preview_t <= 0 then
			local p = s.presets[s.sel[5]]
			if p and p.hash == s.ver and not s.shown_preset then
				-- the build it already has: nothing to show
			elseif p and p.hash == s.ver and s.kit_dirty then
				s.pv = nil
				undo_kit(s)
				s.shown_preset = nil
			elseif p and needs_new_car(s, p) then
				-- another kit's build (Valiant Tempesta: the police kit) is never tried on a car already made: in game
				-- (2026-12-21) it moved the Tempesta onto the police kit, which has none of its body parts, the body
				-- vanished, and no factory look brought it back. It needs a new car (not built yet).
				s.preview_t = 0
			elseif p then
				start_preset(s, p)
			end
		end
	end
	tick_preset(s, dt)
	if s.preset_fix_t then
		s.preset_fix_t -= dt
		if s.preset_fix_t <= 0 then
			s.preset_fix_t = nil
			G.repair(s.car)
			s.check_t = 1.5 -- the game takes a moment to report the new health
			say("presets left: repaired for free")
		end
	end
	if s.preset_settle then
		s.preset_settle -= dt
		if s.preset_settle <= 0 and not s.pv then
			-- a moment after buying a preset: what's on the car now is what it "came in with"
			s.preset_settle = nil
			s.groups, s.by_group = build_slots(s.car)
			s.touched = {}
			s.base, s.kit_dirty, s.shown_preset = snapshot(s.car), false, nil
			G.repair(s.car) -- a tyreless preset seen before it leaves the car on its rims until repaired
			check_car(s)
			say("preset bought: the car's parts read again, repaired")
		end
	end

	if s.fit_check then
		local fc = s.fit_check
		fc.t -= dt
		if fc.t <= 0 then
			s.fit_check = nil
			local on = false
			for _, x in G.parts_on(s.car) or {} do if x == fc.item then on = true; break end end
			if not on then
				won_t_fit[fc.item] = true
				say(string.format("won't fit: %s (%08X)", part_name(fc.item), fc.item))
				if item_at(s, s.sel[3]) == fc.item then note("Rafi: that one won't go on this vehicle.") end
			end
		end
	end

	-- a moment after Back to Factory Look: what the game lists now becomes what the car "came in with"
	if s.factory_t then
		s.factory_t -= dt
		if s.factory_t <= 0 then
			s.factory_t = nil
			local after = {}
			local n_after, kept_old, new = 0, 0, 0
			for _, x in G.parts_on(s.car) or {} do
				after[x] = true; n_after += 1
				if s.factory_before[x] then kept_old += 1 else new += 1 end
			end
			local gone = 0
			for x in s.factory_before do
				if not after[x] then gone += 1; table.insert(s.factory_gone, x) end
			end
			say(string.format("factory look: %d parts before, %d after (%d new, %d still listed, %d gone)",
				s.factory_n, n_after, new, kept_old, gone))
			s.groups, s.by_group = build_slots(s.car)
			s.touched = {}
			s.base, s.kit_dirty = after, false
			G.remove_trackers(s.car) -- a model's base preset can carry one
			check_car(s)
			s.sel[1] = math.min(s.sel[1], #root_of(s))
		end
	end

	if s.dev and s.level == 3 and pressed("X", 0x4E) then
		pcall(probe_name, item_at(s, s.sel[3]))
	end

	if got.a then
		local entry = if s.level == 1 then root_of(s)[s.sel[1]] else nil
		local extra = if entry and entry.kind ~= "group" then entry.kind else nil
		if s.level == 4 then
			local l = s.reg.lots[s.sel[4]]
			local total = s.reg.fee + (if s.tracker then tracker_price(s) else 0)
			if not (l and l.slot) then
				note(string.format("Marv: %s %s.", if l then l.name else "that lot",
					if l and l.why and l.why ~= "full" then "only " .. l.why else "is full"))
			elseif G.bank() < total then
				note("Not enough money in the bank: " .. money(total) .. ".")
			else
				-- one bill for both: two payments in a row, and the bank refuses the second (G.pay)
				local cut = s.tracker == true
				local r = reg_register(s.car, l.id, if cut then tracker_price(s) else nil)
				if r.ok then
					if cut then
						G.remove_trackers(s.car)
						s.tracker, s.clean = false, true
						say("tracker removed for " .. money(tracker_price(s)) .. " (with registration)")
						tell_marv("tracker", s.car)
					end
					local papers = garage(s.car) or {}
					s.keeps, s.reg = true, nil
					s.book_key = book_key(papers)
					s.level, s.sel[1], s.top[1] = 1, 1, 1
					note(string.format("Marv: on the books, kept at %s, %s. %s%s", tostring(r.lot), tostring(r.space),
						money(r.fee or 0), if cut then " (tracker out: " .. money(tracker_price(s)) .. ")" else ""))
					say(string.format("registered here at %s, %s, for %s", tostring(r.lot), tostring(r.space), money(r.fee or 0)))
				else
					note(tostring(r.why))
					say("registration here failed: " .. tostring(r.why))
					s.reg = reg_offer(s.car)
					s.level = 1
				end
				check_car(s)
				s.sel[1] = math.clamp(s.sel[1], 1, #root_of(s))
			end
		elseif extra == "register" then
			s.reg = reg_offer(s.car) or s.reg -- spaces may have changed since the car came in
			if not s.reg.ok then
				note(s.reg.why or "Marv can't take this one.")
			else
				local first = 1
				for i, l in s.reg.lots do if l.slot then first = i; break end end
				s.sel[4], s.top[4] = first, math.max(1, first - ROWS_SHOWN + 1)
				s.level = 4
			end
		elseif extra == "tracker" then
			local paid, why = G.pay(tracker_price(s))
			if not paid then
				note(why or "Not enough money in the bank.")
			else
				G.remove_trackers(s.car)
				s.tracker, s.clean = false, true
				note("Rafi: tracker's out. Nobody's following this one. " .. money(tracker_price(s)))
				say("tracker removed for " .. money(tracker_price(s)))
				tell_marv("tracker", s.car)
				check_car(s)
			end
		elseif extra == "repair" then
			check_car(s)
			if not s.damaged then
				note("Rafi: nothing to fix on this one.")
			else
				local price = repair_price(s)
				local paid, why = G.pay(price)
				if not paid then
					note(why or "Not enough money in the bank.")
				else
					G.repair(s.car)
					s.damaged = false
					note("Rafi: good as new. " .. money(price))
					say("repaired for " .. money(price))
					s.check_t = 1.5 -- the game takes a moment to report the new health
					check_car(s)
				end
			end
		elseif extra == "leave" then
			leave()
		elseif extra == "presets" then
			check_car(s)
			if s.damaged then
				-- some presets come without tyres (world-only builds): after one, the car drove on its rims (sparks,
				-- grinding) until repaired, tyres on or not (2026-12-21). Leaving the page repairs it for free, so the
				-- page opens only on a sound car (else it'd be a free repair).
				note("Rafi: let's fix it up first. Repair Vehicle, then the presets.")
			else
				s.preset_browsed = true
				s.level = 5
				local row = 1
				for i, p in s.presets do if p.hash == s.ver then row = i end end
				s.sel[5], s.top[5] = row, math.max(1, row - math.floor(ROWS_SHOWN / 2))
				s.preview_t, s.shown_preset = 0, nil
			end
		elseif extra == "factory" then
			if not s.keeps then
				note("Register this car with Sunshine to keep parts.")
			elseif not s.factory_t and on_other_kit(s) then
				-- on another kit: the factory preset can't go on over it (the body goes); a fresh car from the factory
				local b = book_get(s.book_key)
				if b.spent > 0 then
					G.refund(b.spent)
					say(string.format("factory look: refunded %s for %d purchase(s)", money(b.spent), #b.log))
					tell_marv("factory", s.car)
				end
				book_put(s.book_key, { spent = 0, log = {} })
				say(string.format("factory look: on another kit; preset %08X on a fresh car", s.factory))
				start_swap(s, { hash = s.factory, name = "Factory look", factory = true }, 0)
			elseif not s.factory_t then
				-- put back unbought previews first, then the factory preset
				for _, slot in s.touched do set_part(s.car, slot, slot.original) end
				local before, count = {}, 0
				for _, x in G.parts_on(s.car) or {} do before[x] = true; count += 1 end
				s.factory_before, s.factory_n = before, count
				s.factory_gone = s.factory_gone or {}
				-- armour isn't part of any kit, so the preset may leave it on, and it's refunded here: off first
				for _, a in ARMOR do
					for _, x in a.parts do
						if before[x] then pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", s.car, x) end
					end
				end
				local ok, err = pcall(G.N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", s.car, s.factory)
				if ok then
					s.factory_t = 1.5
					s.bought += 1
					-- everything spent on this car back: a fresh start for a car the parts made a mess of
					local b = book_get(s.book_key)
					if b.spent > 0 then
						G.refund(b.spent)
						say(string.format("factory look: refunded %s for %d purchase(s)", money(b.spent), #b.log))
						tell_marv("factory", s.car)
						note("Rafi: back to how it left the factory. " .. money(b.spent) .. " back.")
					else
						note("Rafi: back to how it left the factory.")
					end
					book_put(s.book_key, { spent = 0, log = {} })
					say(string.format("factory look: preset %08X applied", s.factory))
					-- no version any more: plain "Tempesta" again
					if s.ver then
						s.ver = nil
						s.title = set_version(s.car, 0) or s.base_title
					end
				else
					note("Rafi: couldn't do that one.")
					say("factory look failed: " .. tostring(err))
				end
			end
		elseif s.level == 5 then
			local p = s.presets[s.sel[5]]
			if not p or s.preset_settle then
				-- still settling from the last one
			elseif p.hash == s.ver and not s.shown_preset then
				note("Already on.")
			elseif preset_wont[p.hash] then
				note("Rafi: that one won't go on this vehicle.")
			elseif not s.keeps then
				note("Register this car with Sunshine to keep parts.")
			elseif needs_new_car(s, p) and not (SWAP_READY or s.dev) then
				note("Rafi: can't build that one whole yet. Not taking your money for half a car.")
			elseif needs_new_car(s, p) and s.game then
				note("Rafi: it's on the state's books. I can't swap that one out.")
			elseif needs_new_car(s, p) then
				local price = preset_price(s, p)
				local paid, why = G.pay(price)
				if not paid then
					note(why or "Not enough money in the bank.")
				else
					book_add(s, "Preset: " .. p.name, price)
					say(string.format("bought preset %s (%08X) for %s: a fresh car", p.name, p.hash, money(price)))
					start_swap(s, p, price)
				end
			else
				local price = preset_price(s, p)
				local paid, why = G.pay(price)
				if not paid then
					note(why or "Not enough money in the bank.")
				else
					book_add(s, "Preset: " .. p.name, price)
					if not (s.pv and s.pv.p == p) and s.shown_preset ~= p.hash then start_preset(s, p) end
					s.ver = p.hash
					s.title = set_version(s.car, p.hash) or (if p.standout then p.name else s.base_title)
					s.bought += 1
					s.preset_settle = 1.5
					note(p.name .. ": built.")
					say(string.format("bought preset %s (%08X) for %s", p.name, p.hash, money(price)))
					tell_marv("preset", s.car)
				end
			end
		elseif s.level == 1 and entry and entry.kind == "group" then
			s.group = entry.group
			s.sel[2], s.top[2] = 1, 1
			enter_level(s, 2)
		elseif s.level == 2 then
			s.slot = s.by_group[s.group][s.sel[2]]
			enter_level(s, 3)
		else
			local item = item_at(s, s.sel[3])
			local slot: Slot = s.slot
			local price = 0
			if item ~= 0 then
				local idx = table.find(slot.parts, item) or 1
				price = price_of(s, slot, idx)
			end
			local paid, why = true, nil
			if item ~= slot.original and s.keeps and price > 0 and not won_t_fit[item] then paid, why = G.pay(price) end
			if won_t_fit[item] then
				paid = true
				note("Rafi: that one won't go on this vehicle.")
			elseif item == slot.original then
				note("Already on.")
			elseif not s.keeps then
				note("Register this car with Sunshine to keep parts.")
			elseif not paid then
				note(why or "Not enough money in the bank.")
			else
				if price > 0 then book_add(s, slot.name .. ": " .. part_name(item), price) end
				if slot.hash == ARMOR[1].slot and item ~= 0 then tell_marv("armor", s.car) end
				set_part(s.car, slot, item)
				slot.original = item
				s.bought += 1
				s.kit_dirty = false
				s.base_t = 1.5 -- what's on the car a moment from now is the new "came in with"
				note(if item == 0 then "Back to stock." else part_name(item) .. " fitted.")
				say(string.format("bought %s: %s", slot.name, if item == 0 then "stock" else part_name(item)))
			end
		end
	elseif got.b then
		if s.level == 3 then
			local slot: Slot = s.slot
			s.touched[slot.hash] = slot
			if slot.no_stock and s.shown and slot.on ~= slot.original then
				note("Not kept: it shows until the car's put away.")
			end
			set_part(s.car, slot, slot.original)
			if is_kit(slot) and s.kit_dirty then undo_kit(s) end
			s.preview_t = 0
			s.level = 2
		elseif s.level == 5 then
			if not s.preset_settle then
				s.pv = nil
				if s.kit_dirty then undo_kit(s) end
				s.shown_preset = nil
			end
			s.preview_t = 0
			s.level = 1
			s.preset_fix_t = 1.0 -- free repair once its own parts (tyres too) are back on
		elseif s.level == 2 or s.level == 4 then
			s.level = 1
		end
		-- on the first page a tap of B does nothing (backing out too far drove you out): hold it, or pick Leave Rafi's
	end

	-- what the HUD draws this frame
	local list, crumb = rows_of(s)
	-- the heading, as the game's shops have it: where you came from in grey, where you are in white
	local parent, here = string.match(crumb, "^(.-)  >  (.+)$")
	if s.level == 1 then parent, here = nil, "Rafi's Garage" elseif not parent then parent, here = "Rafi's Garage", crumb end
	view = { title = string.upper(here), parent = if parent then string.upper(parent) else nil,
		sub = if s.level == 1 then string.upper(crumb) else nil, bank = s.bank, rows = list, sel = s.sel[s.level],
		top = s.top[s.level], keeps = s.keeps, level = s.level,
		warn = if s.level == 5 and s.keeps then PRESET_WARN
			elseif s.level == 3 and s.slot.no_stock then "No going back to stock here once changed: pick one you like."
			elseif s.level == 5 and s.presets[s.sel[5]] and s.presets[s.sel[5]].kit then
				(if (SWAP_READY or s.dev) then "Rafi swaps in a fresh car for this build: same papers, none of this car's parts."
					else "Rafi can't build this one whole yet: it comes out with no body.")
			elseif s.level == 5 then "A preset is a whole build: paint, parts and livery."
			else nil }
end

-- The bay ---------------------------------------------------------------------------------------------------------
-- The back door (0.13.0): Euroform's roller door rolls up as a car comes near, and driving up to it (slow, facing it)
-- takes the car in, as Pay 'n' Spray grabs you in its doorway: the screen goes black and the car's on the car park
-- roof, where the work is done (the shop inside is too small for big vehicles, and the game's own shop takes over a
-- car that goes in). Door calls as the game's shop uses them (traced 2026-12-19) and as the executable lays them out:
-- _GET_DOOR_FROM_ENTITY (entity -> door), _SET_DOOR_OPEN_RATIO (door, ratio, flag, flag), _GET_DOOR_OPEN_RATIO.
local DOOR_OPEN_M = 15 -- the door rolls up when you're this close
local DOOR_CLOSE_M = 20 -- and down again once you're this far
local DOOR_GO_M = 3.5 -- the car's centre this close to the door: in you go
local DOOR_INSIDE_M = 14 -- past the door line this far counts as inside the shop (taken at any speed)
local DOOR_INSIDE_W = 5 -- and this far either side of the door's middle
local DOOR_REARM_M = 10 -- after coming out, the door takes you again only once you've been this far away
local door = { obj = nil :: string?, h = nil :: string?, open = false, armed = true, look_t = 0.0, check_t = nil :: number?,
	tries = 0, said = false, looks = 0, pin = nil :: number?, cleared = false }

-- The door is a map prop: a script reaches it only by pinning it first (as the game's scripts do: pin the closest
-- map entity of a model at a place, wait until it's pinned, then ask for its entity), then asks for the entity's door.
local function door_handle(d: any): string?
	if door.h then return door.h end
	if door.look_t > 0 then return nil end
	door.look_t = 1.0
	door.looks += 1
	local quiet = not (door.looks <= 3 or door.looks % 20 == 0)
	if not door.pin then
		for _, m in ipairs({ { "mm3", vise.mm3_64(d.model) }, { "joaat", vise.joaat(d.model) } }) do
			local ok, pin = pcall(G.N, "ENTITY::PIN_CLOSEST_MAP_ENTITY", "u64,v3,i32->i32", m[2], d.x, d.y, d.z, 5)
			if not quiet then say(string.format("back door: pin by %s -> %s %s", m[1], tostring(ok), tostring(pin))) end
			if ok and type(pin) == "number" and pin ~= 0 then door.pin = pin; break end
		end
		if not door.pin then return nil end
	end
	local pok, pinned = pcall(G.N, "ENTITY::IS_MAP_ENTITY_PINNED", "i32->b", door.pin)
	if not (pok and pinned) then
		if not quiet then say("back door: not pinned yet (" .. tostring(pok) .. " " .. tostring(pinned) .. ")") end
		return nil
	end
	for _, how in ipairs({ "ENTITY::_GET_PINNED_MAP_ENTITY", "ENTITY::_GET_PHYSICAL_ENTITY_OF_PINNED_MAP_ENTITY" }) do
		local eok, obj = pcall(G.N, how, "i32->h", door.pin)
		if eok and G.exists(obj) then
			local hok, h = pcall(G.N, "OBJECT::_GET_DOOR_FROM_ENTITY", "h->u64", obj)
			if not quiet then say(string.format("back door: %s -> door %s %s", how, tostring(hok), tostring(h))) end
			if hok and h ~= nil and h ~= "0x0000000000000000" then
				door.obj, door.h = obj, h
				say("back door: door " .. tostring(h))
				return h
			end
		elseif not quiet then
			say(string.format("back door: %s -> no entity (%s)", how, tostring(eok)))
		end
	end
	return nil
end

local function door_ratio(h: string): number?
	local ok, r = pcall(G.N, "OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", h)
	return if ok and type(r) == "number" then r else nil
end

-- as a game script opens a door: (door, ratio, 0, 2); the second way (1, 2) only if that didn't move it
local function door_set(h: string, ratio: number, alt: boolean)
	-- The game locks the door at times (flags bit 0), and a locked door ignores the ratio: it stayed shut after a
	-- reload (2026-12-21). Unlocked first the scripts' way, mask 1 value 0 (VISE docs/re-deep/world-doors-1.0.2.1.md);
	-- the old clear of the flag request could drop that very unlock.
	if ratio > 0 then
		local ok, err = pcall(G.N, "0x395269F19E3F424E", "u64,b,i32,i32,i32->", h, true, 1, 0, 0) -- OBJECT::_REQUEST_DOOR_FLAGS (VISE has no name for it)
		if not ok then say("back door: the unlock was refused (" .. tostring(err) .. ")") end
	end
	local ok, err = pcall(G.N, "OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,i32,i32->", h, ratio, if alt then 1 else 0, 2)
	if not ok then say("back door: the game refused (" .. tostring(err) .. ")") end
end

-- the door for a car at (x, y, z), the bay at (bx, by): opens it near, shuts it far; true when the car should go in
-- now (at the door facing it, at any speed, or already inside)
local function tick_door(dt: number, d: any, v: string, x: number, y: number, z: number, bx: number, by: number): boolean
	door.look_t -= dt
	local dist = math.sqrt((x - d.x) ^ 2 + (y - d.y) ^ 2)
	if dist > DOOR_REARM_M then door.armed = true end
	local h = if dist < DOOR_CLOSE_M then door_handle(d) else door.h
	if h then
		if dist < DOOR_OPEN_M and not door.open then
			door.open, door.tries = true, 0
			door_set(h, 1.0, false)
			door.check_t = 1.2
		elseif dist > DOOR_CLOSE_M and door.open then
			door.open = false
			door_set(h, 0.0, false)
			say("back door: shut")
		end
		if door.check_t then
			door.check_t -= dt
			if door.check_t <= 0 then
				door.check_t = nil
				local r = door_ratio(h)
				if (r or 0) < 0.05 and door.tries == 0 and door.open then
					-- not moving: the other way round with the two flags (their meaning isn't known), once
					door.tries = 1
					door_set(h, 1.0, true)
					door.check_t = 1.2
					say("back door: didn't move (ratio " .. tostring(r) .. "), trying again")
				else
					say(string.format("back door: open ratio %s%s", tostring(r), if door.tries > 0 then " (second way)" else ""))
				end
			end
		end
	end
	-- already through the door (too fast for the doorway): inside the shop, any speed or angle, Rafi takes it before
	-- the game's own shop does. Inside = past the door line, away from the bay, and no wider than the shop.
	local nx, ny = d.x - bx, d.y - by
	local nl = math.sqrt(nx * nx + ny * ny)
	if nl > 0.5 then
		nx, ny = nx / nl, ny / nl
		local depth = (x - d.x) * nx + (y - d.y) * ny
		local side = math.abs((x - d.x) * ny - (y - d.y) * nx)
		if depth > 0 and depth < DOOR_INSIDE_M and side < DOOR_INSIDE_W and math.abs(z - d.z) < 4 then
			door.armed = false
			say(string.format("back door: caught inside (%.1f m in)", depth))
			return true
		end
	end
	if not door.armed or dist > DOOR_GO_M then return false end
	-- facing the door: the car's nose (heading in radians, 0 = north) within about 70 degrees of it
	local hd = G.heading(v)
	local fx, fy = -math.sin(hd), math.cos(hd)
	local tx, ty = d.x - x, d.y - y
	local tl = math.sqrt(tx * tx + ty * ty)
	if tl < 0.01 or (fx * tx + fy * ty) / tl < 0.35 then return false end
	door.armed = false
	return true
end

-- A story save loaded (Sunshine's save generation changed): the world was rebuilt, so the door's handle and pin are
-- gone, and a trip, a swap or a fade caught by the load would leave the screen dark and you without control (the
-- door stuck shut and the phone dead after loading with Rafi's open, 2026-12-21). Everything Rafi holds starts over.
local last_gen: any = nil
local gen_t = 0
local function after_load()
	if shop then pcall(close, "save loaded") end
	if swap then
		G.model_done(swap.model)
		swap = nil
	end
	fade.alpha, fade.target, fade.go, fade.after, fade.hold = 0, 0, nil, nil, 0
	door.obj, door.h, door.pin, door.open, door.armed = nil, nil, nil, false, true
	door.look_t, door.check_t, door.tries, door.looks, door.cleared = 0, nil, 0, 0, false
	set_player_control(true)
	set_hud(true)
	pcall(G.N, "STREAMING::CLEAR_FOCUS", "->")
	view = nil
	G.drop_owed()
	say("a save was loaded: Rafi's starts over (door, trip, swap)")
end

-- Can the menu be drawn at all? By the game itself (paint_ready, below), or else by VISE's overlay, which VISE leaves off
-- to keep frame generation (0.9.8, with no ViceHook plugin such as Kerosene) while vise.ui.available() still says yes. The
-- shop then opened with no menu and the player was stuck in it (2026-12-23). For the overlay: has the HUD callback run lately.
local NO_DRAW_S = 2
local since_draw = math.huge
local paint_ready: () -> boolean = function() return false end
local paint_starting: () -> boolean = function() return false end -- not had a frame to start in yet
local told_no_menu = false
local near_bay = false -- the painter gets ready (the font takes a few seconds)
local function can_draw(): boolean return paint_ready() or since_draw < NO_DRAW_S end
local function no_menu()
	if told_no_menu then return end
	told_no_menu = true
	say("not opening: neither the game nor VISE's overlay is drawing for us (frame_gen_compat in vise.ini)")
	-- the game's own notice: ours (note) needs one of the two
	pcall(function()
		vise.gameui.notice("tip", "", "Rafi's Garage can't show its menu. Update VISE, or set frame_gen_compat = off in vise.ini and restart.", nil, 10)
	end)
end

local function tick_bay(dt: number)
	info_t += dt
	local v = G.current_vehicle()
	if info_t >= INFO_EVERY_S then
		info_t = 0
		info = garage(nil)
		if info and info.gen ~= last_gen then
			if last_gen ~= nil and info.gen ~= nil then after_load() end
			last_gen = info.gen
		end
	end
	near_bay = false
	if not (v and info and info.open) then view = nil; return end
	local x, y, z = G.pos(v)
	-- the back door, when the bay is still at it (the dev tools can move the bay): no button
	local d = info.door
	local by_door = d ~= nil and G.dist(info.x, info.y, info.z, d.x, d.y, d.z) < 12
	local away = if by_door then G.dist(x, y, z, d.x, d.y, d.z) else G.dist(x, y, z, info.x, info.y, info.z)
	near_bay = away < 60
	if away < 60 and fade.alpha == 0 and not can_draw() then
		-- the door stays shut
		view = nil
		if paint_starting() then return end
		if away < DOOR_OPEN_M then no_menu() elseif away > DOOR_CLOSE_M then told_no_menu = false end
		return
	end
	local go = false
	if by_door then
		view = nil
		if not door.cleared then
			-- once after loading: a game drive-in left running from before (the 2026-12-21 run) is stopped near the shop
			door.cleared = true
			if G.dist(x, y, z, d.x, d.y, d.z) < 80 then stop_game_drive(v); say("back door: cleared the game's drive near the shop") end
		end
		-- not while the screen's dark: on the trip the car's far off on the roof, and the door would roll down and up again
		-- round a visit. It stays up through Rafi's, and rolls down once you've driven off.
		if fade.alpha == 0 then go = tick_door(dt, d, v, x, y, z, info.x, info.y) end
	else
		if G.dist(x, y, z, info.x, info.y, info.z) > info.radius then view = nil; return end
		local ok, speed = pcall(G.N, "ENTITY::GET_ENTITY_SPEED", "h->f32", v)
		if not ok or type(speed) ~= "number" or speed > STOP_SPEED then view = nil; return end
		view = { prompt = true }
		go = pressed("DPAD_RIGHT", 0x47) and fade.alpha == 0
	end
	if go then
		if by_door then
			say("back door: in you go")
			stop_car(v)
			stop_game_drive(v)
		end
		start_scan(v)
		local len = G.dims(G.model(v))
		local kind = G.model_type(G.model(v))
		local fits = kind == nil and (len == nil or len <= (info.inside_max or 8))
		if info.inside and not fits then
			say(string.format("worked on at the door: %s, %.1f m", tostring(kind or "land"), len or 0))
		end
		if info.inside and fits then
			local car = v
			-- out of the back door facing away from it (turned half round: headings are radians)
			local inside, door = info.inside, { info.x, info.y, info.z, (info.heading + math.pi) % (2 * math.pi) }
			-- a long one: along the alley instead (only at the real door: the dev tools can move the bay)
			if by_door and info.long_exit and len and len >= (info.long_min or math.huge) then door = info.long_exit end
			fade_then(function()
				put_car(car, inside, true) -- held while the roof loads
			end, TRIP_HOLD_S, function()
				put_car(car, inside, false) -- on its mark again, now there's a floor under it
				open(car)
				if shop then shop.door = door end
			end)
		else
			local car = v
			fade_then(function() end, 0.1, function() open(car) end) -- a blink while the kit is read
		end
	end
end

-- Unloaded with the shop open (a reinstall mid-visit, 2026-12-21), the close on unload didn't run: the player
-- was left without control, the HUD off and Rafi's camera on. The next load puts that back, once.
local recovered = false
local function recover_open_shop()
	recovered = true
	local ok, was = pcall(vise.storage.get, "shop_open")
	if not (ok and type(was) == "table") then return end
	pcall(vise.storage.set, "shop_open", false)
	pcall(G.N, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
	pcall(G.N, "STREAMING::CLEAR_FOCUS", "->")
	set_hud(true)
	set_player_control(true, true)
	showroom({ clock = if type(was.clock) == "table" then was.clock else nil }, false) -- the clock was left stopped
	local car = if type(was.car) == "string" then was.car else nil
	if car and G.exists(car) then
		Rev.release(car)
		pcall(G.N, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", car, false)
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, false)
		pcall(G.N, "VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, 1)
	end
	say("the shop was left open by the last unload: control, HUD and camera put back")
end

local draw_native: (number) -> () -- below, with the rest of the drawing

vise.on_tick(function(dt: number)
	if not recovered then pcall(recover_open_shop) end
	flush_log()
	since_draw += dt
	if not vise.native.available() then return end
	pcall(G.pay_owed, dt)
	tick_scan()
	tick_fade(dt)
	gen_t = (gen_t or 0) + dt
	if (shop or swap or fade.alpha > 0) and gen_t >= 1.0 then
		gen_t = 0
		local g = garage(nil)
		if g and g.gen ~= nil and last_gen ~= nil and g.gen ~= last_gen then
			last_gen = g.gen
			after_load()
		end
	end
	if swap then
		local sok, serr = pcall(tick_swap, dt)
		if not sok then pcall(swap_fail, "error: " .. tostring(serr)) end
	end
	local jok, jerr = pcall(tick_jam, dt)
	if not jok then say("jammer failed: " .. tostring(jerr)) end
	if toast then
		toast.t -= dt
		if toast.t <= 0 then toast = nil end
	end
	if shop then
		local ok, err = pcall(tick_shop, dt)
		if not ok then
			say("shop failed: " .. tostring(err))
			pcall(close, "error")
		end
	else
		local ok, err = pcall(tick_bay, dt)
		if not ok then say("bay failed: " .. tostring(err)) end
	end
	draw_native(dt)
end)

-- Drawing ---------------------------------------------------------------------------------------------------------
-- Two painters with the same calls. NATIVE: the game's own script sprites, through VISE's ui_kit_draw (0.9.x; not shipped
-- with us), in the game's font and button icons, on the tick: it needs no overlay, so frame generation stays on.
-- OVERLAY: VISE's overlay in its HUD callback, for a VISE without the kit. A font is a table: { size, face } or { id }.
local ACCENT = { 0.96, 0.65, 0.14 } -- Sunshine's orange
-- The game's mod shops, measured on 2576x1449 screenshots (2026-12-23), in units of a screen 1080 high
local NAVY = { 0.125, 0.125, 0.173 } -- the dark side, and the words on the highlight
local WHITE = { 0.976, 0.976, 0.976 }
local LOOK = { x = 32, w = 488, text_x = 49, head_y = 33, head_step = 42, head_cap = 27, rows_y = 157, row_h = 62.5,
	solid = 380, dark_w = 900, foot_pad = 14,
	-- the balance: its right edge and the badge's middle, from the right of the screen; the middle of the line; badge size
	money_right = 77, badge_right = 48, money_mid = 45, badge = 33, money_cap = 23 }
-- BuckMe's own app icon, drawn from the player's game (docs/research/controls.md). Not there: the balance stands alone.
local BUCKME: any = { name = "app_icon_payment", key = nil, held = false }
function BUCKME.draw(W: number, H: number, x: number, y: number, size: number)
	local g = vise.gameui
	if BUCKME.failed or type(g) ~= "table" or type(g.texture_set) ~= "function" then return end
	BUCKME.key = BUCKME.key or vise.mm3_64(BUCKME.name)
	local ok, loaded, why = pcall(g.texture_set, BUCKME.key)
	if ok and loaded ~= nil then BUCKME.held = true end
	if ok and loaded then
		ok, why = pcall(G.N, "GRAPHICS::_DRAW_SPRITE_WITH_UV", "u64,u64,f32,f32,f32,f32,f32,i32,i32,i32,i32,f32,f32,f32,f32->",
			BUCKME.key, BUCKME.key, x / W, y / H, size / W, size / H, 0.0, 255, 255, 255, 255, 0.0, 0.0, 1.0, 1.0)
	end
	if not ok or (loaded == nil and why == "not_found") then
		BUCKME.failed = true
		say("BuckMe's icon isn't drawn: " .. tostring(if ok then why else (why or loaded)))
	end
end
function BUCKME.release()
	if not BUCKME.held then return end
	BUCKME.held = false
	pcall(vise.gameui.texture_set_release, BUCKME.key)
end
local STANDOUT = { 0.878, 0.271, 0.482 } -- standouts: the Sunshine app's pink (#E0457B), never the highlight's orange


local KEYS = { { { "btn_a" }, "Select" }, { { "btn_b" }, "Back" }, { { "btn_rs" }, "Turn" }, { { "btn_lt", "btn_rt" }, "Zoom" } }
-- the hints for the page: B leaves from the first one, the right trigger revs on the engine's
local REV_KEY, EXIT_KEY = { { "btn_rt" }, "Rev" }, { { "btn_b" }, "Hold to exit" }
local function keys_now(): { any }
	local s = shop
	return { KEYS[1], if s and s.level == 1 then EXIT_KEY else KEYS[2], KEYS[3], if s and s.rev then REV_KEY else KEYS[4] }
end

local OVERLAY: any = {}
do
	-- The font: Windows' own Bahnschrift, copied next to the scripts by tools/install.ps1 (not shipped with the mod);
	-- without it, the overlay's default font.
	local fonts: any = nil
	function OVERLAY.fonts(h: number): any
		if fonts and fonts.h == h then return fonts end
		local function load(px: number): any
			local ok, f = pcall(vise.ui.load_font, "fonts/rg_bahnschrift.ttf", math.clamp(math.floor(px), 8, 128))
			return { id = if ok then f else nil }
		end
		fonts = { h = h, title = load(h * 0.036), row = load(h * 0.023), small = load(h * 0.018), money = load(h * 0.030) }
		return fonts
	end
	function OVERLAY.rect(...) vise.ui.draw_rect(...) end
	function OVERLAY.line(...) vise.ui.draw_line(...) end
	-- a colour going out to the right: the overlay has no such picture, so in steps
	function OVERLAY.fade(x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number)
		for i = 0, 23 do vise.ui.draw_rect(x + w * i / 24, y, w / 24, h, r, g, b, a * (1 - (i + 0.5) / 24), 0) end
	end
	function OVERLAY.money(W: number, u: number, s: string)
		local f = OVERLAY.fonts(1080 * u).money
		local w, h = OVERLAY.measure(s, f)
		local x, y = W - LOOK.money_right * u - w, LOOK.money_mid * u - h / 2
		OVERLAY.text(x + 2 * u, y + 2 * u, s, 0, 0, 0, 0.9, f)
		OVERLAY.text(x, y, s, WHITE[1], WHITE[2], WHITE[3], 1, f)
	end
	function OVERLAY.tick(x: number, y: number, size: number)
		vise.ui.draw_line(x + size * 0.15, y + size * 0.5, x + size * 0.4, y + size * 0.8, ACCENT[1], ACCENT[2], ACCENT[3], 1, 2.5)
		vise.ui.draw_line(x + size * 0.4, y + size * 0.8, x + size * 0.9, y + size * 0.2, ACCENT[1], ACCENT[2], ACCENT[3], 1, 2.5)
	end
	function OVERLAY.text(x: number, y: number, s: string, r: number, g: number, b: number, a: number, f: any)
		vise.ui.draw_text(x, y, s, r, g, b, a, f.id)
	end
	function OVERLAY.measure(s: string, f: any): (number, number) return vise.ui.measure_text(s, f.id) end
	function OVERLAY.keys(W: number, H: number, pad: number)
		local F = OVERLAY.fonts(H)
		local keys = "A  Select     " .. (if shop and shop.level == 1 then "Hold B  Exit" else "B  Back") .. "     Right stick  Turn     " .. (if shop and shop.rev then "RT  Rev" else "LT / RT  Zoom")
		local kw, kh = OVERLAY.measure(keys, F.small)
		local kx, ky = W - kw - W * 0.03, H * 0.93
		OVERLAY.rect(kx - pad, ky - pad * 0.6, kw + pad * 2, kh + pad * 1.2, 0, 0, 0, 0.6, 4)
		OVERLAY.text(kx, ky, keys, 1, 1, 1, 0.9, F.small)
	end
end

local kit_ok, Kit: any = pcall(require, "ui_kit_draw")
local NATIVE: any = nil
if kit_ok and type(Kit) == "table" then
	NATIVE = {}
	local H = Kit.height()
	pcall(function() Kit.GAME.max_per_frame = 390 end) -- the kit keeps to 360 of the game's 400; nobody else draws in the shop
	local fonts: any = nil
	-- sizes by the height of the capitals: they differ between the game's font and the kit's own
	function NATIVE.fonts(_: number): any
		if not fonts or fonts.source ~= Kit.font_source() then
			local function font(cap: number, face: string): any return { size = Kit.cap_size(cap, face), face = face } end
			fonts = { source = Kit.font_source(), title = font(LOOK.head_cap, "condensed"), row = font(17.6, "plain"),
				small = font(14, "plain"), money = font(20, "heavy"), hint = font(17, "heavy") }
		end
		return fonts
	end
	local function color(r: number, g: number, b: number, a: number): { number } return { r * 255, g * 255, b * 255, a } end
	function NATIVE.rect(x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number, _round: number?)
		Kit.rect(x, y, w, h, color(r, g, b, a))
	end
	function NATIVE.line(x1: number, y1: number, x2: number, y2: number, r: number, g: number, b: number, a: number, thick: number)
		Kit.line(x1, y1, x2, y2, thick, color(r, g, b, a))
	end
	function NATIVE.text(x: number, y: number, s: string, r: number, g: number, b: number, a: number, f: any)
		Kit.text(s, x, y, { size = f.size, face = f.face, color = color(r, g, b, a) })
	end
	function NATIVE.measure(s: string, f: any): (number, number)
		return Kit.measure(s, f.size, f.face), Kit.line_height(f.size, f.face)
	end
	function NATIVE.fade(x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number)
		Kit.shape("fade_right", x, y, w, h, color(r, g, b, a))
	end
	-- the bank balance where the game's shops have it, BuckMe's icon beside it (the face: the user's pick of the kit's four)
	function NATIVE.money(W: number, _u: number, s: string)
		local size = Kit.cap_size(LOOK.money_cap, "bold")
		local x, y = W - LOOK.money_right, LOOK.money_mid - LOOK.money_cap / 2
		local function put(dx: number, dy: number, c: any)
			Kit.text(s, x + dx, y + dy, { size = size, face = "bold", color = c, align = "right", capline = true })
		end
		put(1.5, 1.5, color(0, 0, 0, 0.8))
		put(0, 0, color(WHITE[1], WHITE[2], WHITE[3], 1))
		BUCKME.draw(W, H, W - LOOK.badge_right, LOOK.money_mid, LOOK.badge)
	end
	function NATIVE.tick(x: number, y: number, size: number)
		Kit.shape("circle", x, y, size, size, color(WHITE[1], WHITE[2], WHITE[3], 1))
		Kit.shape("check", x + size * 0.18, y + size * 0.18, size * 0.64, size * 0.64, color(NAVY[1], NAVY[2], NAVY[3], 1))
	end
	-- WORD (button), from the right edge, nothing behind them but a shadow
	function NATIVE.keys(W: number, _H: number, _pad: number)
		local f, size = NATIVE.fonts(H).hint, 31
		local x, y = W - 40, 1022
		local list = keys_now()
		-- a full page of long names: the words go without their shadow, or the notice under the list loses its last letters
		-- (396 pieces on a Shifter, 2026-12-23)
		local shadow = Kit.count() <= 240
		for i = #list, 1, -1 do
			local k = list[i]
			for j = #k[1], 1, -1 do
				local bw, bh = Kit.button_size(k[1][j], size)
				x -= bw
				Kit.icon(k[1][j], x, y + (size - bh) / 2, bw, bh)
				x -= if j > 1 then 5 else 11
			end
			local word = string.upper(k[2])
			x -= Kit.measure(word, f.size, f.face)
			local ty = y + (size - Kit.line_height(f.size, f.face)) / 2
			if shadow then NATIVE.text(x + 1.5, ty + 1.5, word, 0, 0, 0, 0.8, f) end
			NATIVE.text(x, ty, word, WHITE[1], WHITE[2], WHITE[3], 1, f)
			if i == 2 and shop and shop.back_t and shop.back_t > 0.15 then
				-- how far the hold is, under the hint
				local full = Kit.measure(word, f.size, f.face) + 11 + size
				Kit.rect(x, y + size + 5, full * math.clamp(shop.back_t / HOLD_EXIT_S, 0, 1), 3, color(WHITE[1], WHITE[2], WHITE[3], 1))
			end
			x -= 18
		end
	end
	paint_ready = function() return Kit.backend() == "game" end
	paint_starting = function() return Kit.backend() == nil end
end

local P: any = OVERLAY -- the painter in use while something is being drawn

local function text(x: number, y: number, s: string, r: number, g: number, b: number, a: number, f: any)
	P.text(x, y, s, r, g, b, a, f)
end

local function text_right(xr: number, y: number, s: string, r: number, g: number, b: number, a: number, f: any)
	P.text(xr - P.measure(s, f), y, s, r, g, b, a, f)
end

-- s, cut to max_w. What was cut is kept: the same rows are drawn every frame, and measuring costs steps.
local cuts: { [string]: string } = {}
local cuts_n = 0
local function forget_cuts() table.clear(cuts); cuts_n = 0 end
local function fit(s: string, max_w: number, f: any): string
	if P.measure(s, f) <= max_w then return s end
	local key = string.format("%s|%d|%s", s, max_w, tostring(f))
	if cuts[key] then return cuts[key] end
	local cut = s
	while #cut > 1 and P.measure(cut .. "...", f) > max_w do cut = string.sub(cut, 1, #cut - 1) end
	if cuts_n > 200 then forget_cuts() end
	cuts[key] = cut .. "..."
	cuts_n += 1
	return cuts[key]
end

-- A notice in as many lines as it needs, broken between words. The last one is kept: it's drawn every frame.
local wrapped = { s = "", w = 0, f = nil :: any, lines = {} :: { string } }
local function wrap(s: string, max_w: number, f: any): { string }
	if wrapped.s == s and wrapped.w == max_w and wrapped.f == f then return wrapped.lines end
	local lines, line = {}, ""
	for word in string.gmatch(s, "%S+") do
		local longer = if line == "" then word else line .. " " .. word
		if line ~= "" and P.measure(longer, f) > max_w then
			table.insert(lines, line)
			line = word
		else
			line = longer
		end
	end
	table.insert(lines, line)
	wrapped = { s = s, w = max_w, f = f, lines = lines }
	return lines
end

local function draw_all(W: number, H: number)
	-- the trip's black, over everything: nothing else is worth its sprites meanwhile
	if fade.alpha > 0 then
		P.rect(0, 0, W, H, 0, 0, 0, fade.alpha, 0)
		return
	end
	local F = P.fonts(H)
	local v = view

	if toast then
		local a = math.min(1, toast.t / 0.4)
		local tw, th = P.measure(toast.text, F.row)
		local x, y = (W - tw) / 2, H * 0.08
		P.rect(x - H * 0.015, y - H * 0.008, tw + H * 0.03, th + H * 0.016, NAVY[1], NAVY[2], NAVY[3], 0.9 * a, 4)
		text(x, y, toast.text, 1, 1, 1, a, F.row)
	end

	if not v then return end
	if v.prompt then
		local s = "Rafi's Garage    [D-pad right]"
		local tw, th = P.measure(s, F.row)
		local x, y = (W - tw) / 2, H * 0.86
		P.rect(x - H * 0.02, y - H * 0.01, tw + H * 0.04, th + H * 0.02, 0, 0, 0, 0.7, 4)
		P.rect(x - H * 0.02, y - H * 0.01, H * 0.006, th + H * 0.02, ACCENT[1], ACCENT[2], ACCENT[3], 1, 0)
		text(x, y, s, 1, 1, 1, 1, F.row)
		return
	end

	-- as the game's own mod shops: no box, a dark left side the scene shows through
	local u = H / 1080
	local x, w = LOOK.x * u, LOOK.w * u
	local pad = 12 * u
	P.rect(0, 0, LOOK.solid * u, H, NAVY[1], NAVY[2], NAVY[3], 0.86, 0)
	P.fade(LOOK.solid * u, 0, (LOOK.dark_w - LOOK.solid) * u, H, NAVY[1], NAVY[2], NAVY[3], 0.86)

	local hy = LOOK.head_y * u
	if v.parent then
		text(x, hy, v.parent .. " /", 0.6, 0.6, 0.62, 1, F.title)
		text(x, hy + LOOK.head_step * u, fit(v.title, w * 1.3, F.title), WHITE[1], WHITE[2], WHITE[3], 1, F.title)
	else
		text(x, hy, v.title, WHITE[1], WHITE[2], WHITE[3], 1, F.title)
		if v.sub then text(x, hy + LOOK.head_step * u, fit(v.sub, w * 1.3, F.title), 0.6, 0.6, 0.62, 1, F.title) end
	end
	if v.bank then
		P.money(W, u, v.bank)
	end

	local y, row_h = LOOK.rows_y * u, LOOK.row_h * u
	local line = math.max(1, 1.5 * u)
	local last = math.min(#v.rows, v.top + ROWS_SHOWN - 1)
	for i = v.top, last do
		local row = v.rows[i]
		local sel = i == v.sel
		if sel then
			-- white, going see-through to the right
			P.rect(x, y, w, row_h, WHITE[1], WHITE[2], WHITE[3], 0.6, 0)
			P.rect(x, y, w * 0.45, row_h, WHITE[1], WHITE[2], WHITE[3], 1, 0)
			P.fade(x + w * 0.45, y, w * 0.55, row_h, WHITE[1], WHITE[2], WHITE[3], 1)
		else
			P.rect(x, y + row_h - line, w, line, 1, 1, 1, 0.16, 0)
		end
		if row.standout then
			-- a standout: Vice pink down the row's edge (the Sunshine app frames them the same colour)
			P.rect(x, y, 5 * u, row_h - line, STANDOUT[1], STANDOUT[2], STANDOUT[3], 1, 0)
		end
		local c = if sel then NAVY else WHITE
		local left = LOOK.text_x * u
		local right = row.right or ""
		if right ~= "" then
			right = fit(right, w * 0.42, F.small)
			local _, sh = P.measure(right, F.small)
			text_right(x + w - pad, y + (row_h - sh) / 2, right, c[1], c[2], c[3], if sel then 1 else 0.75, F.small)
		end
		if row.tick then
			-- the part on the car now
			P.tick(left, y + (row_h - 24 * u) / 2, 24 * u)
			left += 34 * u
		end
		local _, rh = P.measure(row.text, F.row)
		if row.standout and not sel then c = STANDOUT end
		local room = x + w - left - pad * 2 - (if right ~= "" then P.measure(right, F.small) else 0)
		text(left, y + (row_h - rh) / 2, fit(row.text, room, F.row), c[1], c[2], c[3], 1, F.row)
		y += row_h
	end
	if #v.rows > ROWS_SHOWN then
		-- more above / below
		local h = 5 * u
		y += 8 * u
		P.rect(x, y, w, h, 1, 1, 1, 0.12, 0)
		local bar = math.max(w * ROWS_SHOWN / #v.rows, w * 0.06)
		P.rect(x + (w - bar) * (v.top - 1) / math.max(1, #v.rows - ROWS_SHOWN), y, bar, h, 1, 1, 1, 0.55, 0)
		y += h
	end
	y += LOOK.foot_pad * u
	text(LOOK.text_x * u, y, string.format("%d / %d", v.sel, #v.rows), 0.8, 0.8, 0.82, 1, F.row)
	local _, count_h = P.measure("0", F.row)
	y += count_h + LOOK.foot_pad * u

	P.keys(W, H, pad)

	-- a message is up: its letters come out of the same 400 (358 seen on a full page, 2026-12-23), so the notice waits
	if toast and P ~= OVERLAY then return end

	-- the notice under the list: whether this car keeps what it gets, or a warning
	P.rect(x, y, w, line, 1, 1, 1, 0.16, 0)
	y += LOOK.foot_pad * u
	local foot = v.warn or (if v.keeps then "Registered: Rafi's work stays on this car."
		else "Not registered: look all you like, Sunshine cars keep parts.")
	local _, fh = P.measure(foot, F.small)
	for i, l in wrap(foot, w - pad * 2, F.small) do
		text(LOOK.text_x * u, y + (i - 1) * fh * 1.15, l, 0.85, 0.85, 0.87, 1, F.small)
	end
end

local kit_font: string? = nil
local native_failed = false
draw_native = function(dt: number)
	if not shop then BUCKME.release() end
	if not NATIVE or native_failed then return end
	if not (view or toast or shop or near_bay or fade.alpha > 0) then return end
	local ok, err = pcall(function()
		Kit.begin_frame(dt)
		if Kit.backend() ~= "game" then return end
		local font = Kit.font_source()
		if font ~= kit_font then
			-- the kit's own font until the game's is read: other widths
			kit_font = font
			forget_cuts()
			wrapped.s = ""
		end
		P = NATIVE
		draw_all(Kit.width(), Kit.height())
		Kit.end_frame()
	end)
	if not ok then
		native_failed = true
		paint_ready = function() return false end
		paint_starting = paint_ready
		say("drawing in the game failed, on to the overlay: " .. tostring(err))
		if shop and since_draw >= NO_DRAW_S then pcall(close, "nothing to draw with") end
	end
end

vise.ui.on_hud(function()
	local W, H = vise.ui.viewport_size()
	if not W or W <= 0 then return end
	since_draw = 0
	if paint_ready() then return end -- the game draws it
	P = OVERLAY
	draw_all(W, H)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(close, "script " .. reason)
end)

vise.log("[real-garages] Rafi's Garage loaded")
