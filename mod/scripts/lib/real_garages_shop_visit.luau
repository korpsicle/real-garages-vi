-- Real Garages VI: opening Rafi's shop on a car, and closing it.

local Core = require("real_garages_core")
local Data = require("real_garages_data")
local G = require("real_garages_game")
local Now = require("real_garages_shop_now")
local Names = require("real_garages_shop_names")
local Sunshine = require("real_garages_shop_sunshine")
local PlatePage = require("real_garages_shop_plate")
local Parts = require("real_garages_shop_parts")
local Paint = require("real_garages_shop_paint")
local Respray = require("real_garages_respray")
local Light = require("real_garages_shop_light")
local Camera = require("real_garages_shop_camera")
local Presets = require("real_garages_shop_presets")
local Slots = require("real_garages_shop_slots")
local Models = require("real_garages_models")
local Prices = require("real_garages_shop_prices")
local Trip = require("real_garages_shop_trip")
local Lines = require("real_garages_shop_lines")
local Lang = require("real_garages_lang")
local T = Lang.t

local Visit = {}

-- Rafi says something as his shop opens, never at the prompt: that comes up again on the way out (user, 2026-12-27). Asked before the shop sets the clock.
Visit.clock = 0 -- seconds, counted by the script's tick
function Visit.greet(car: string, hog: boolean)
	local hour = G.clock_hour()
	if not hour then return end
	local line = Lines.greet(hog, hour :: number, G.model_type(G.model(car)) or "land", Visit.clock, function(n: number): number return math.random(n) end)
	if line then Now.toast = { text = line, t = 4.0 } end
end

-- Opening and closing ---------------------------------------------------------------------------------------------
-- The game's own shop drives a car that comes in (its drive-in: the player's ped is given the driving): if it got hold
-- of the car before Rafi did (a fast run through the back door, 2026-12-21), the drive went on after Rafi's and the car
-- drove itself at the shop's entrance. This takes the driving back.
function Visit.stop_game_drive(car: string?)
	if car and G.exists(car) then
		pcall(G.N, "TASK::CLEAR_VEHICLE_TASKS", "h->", car)
	end
	local ok, me = pcall(G.me)
	if ok and me then pcall(G.N, "TASK::CLEAR_PED_TASKS", "h->", me) end
end

-- a car taken at speed: dead still at once, before the fade, so it can't roll on into the game's shop while it goes dark
function Visit.stop_car(car: string)
	pcall(G.N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", car, 0.0, 0.0, 0.0)
	pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, true)
end

function Visit.open(car: string)
	-- a custom vehicle (not the game's own) gets a repair, its tracker out and registering, and nothing that changes it: what Rafi does goes
	-- into the save, and that isn't tested enough on them (user, 2026-12-31)
	local custom = Models[G.model(car)] == nil
	local groups, by_group, count = {} :: { string }, {} :: any, 0
	if not custom then groups, by_group, count = Slots.build_slots(car) end
	if count == 0 and not custom then
		Now.note(T("Rafi: nothing I can change on this one."))
		local all, known, hidden = G.slots_of(car), 0, 0
		for _, hash in all do
			local si = Names.SLOT_INFO[hash]
			if si then known += 1; if Slots.HIDE_GROUPS[si.group] then hidden += 1 end end
		end
		Now.say(string.format("no slots with parts on this vehicle (%d slots, %d known, %d hidden)", #all, known, hidden))
		return
	end
	local model = G.model(car)
	local len, _, hgt = G.dims(model)
	len = len or 4.5
	local ok, cam = pcall(G.N, "CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", Camera.CAM_HASH,
		0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 50.0, true, Camera.ROT_ORDER)
	if not ok or type(cam) ~= "number" or cam == 0 then
		Now.note(T("Rafi: can't set up the camera."))
		Now.say("camera create failed: " .. tostring(cam))
		return
	end
	local papers = Sunshine.garage(car) or {}
	local keeps = papers.sunshine ~= nil or papers.game == true
	local kind = G.model_type(model)
	local boat = kind == "boat"
	local flies = kind == "heli" or kind == "plane"
	local on_it = if flies then G.fitted(car) or {} else {}
	local guns = flies and Core.has_guns(Data, G.has_weapons(car), on_it)
	local presets, factory = Presets.preset_rows(papers.model_name), Presets.factory_preset(papers.model_name)
	-- on the water none that need a fresh car (one with a build on another kit): it's set on the ground, here the seabed. The others are
	-- fine on a boat (in game, 2026-12-27: outboard motors and back)
	if boat or papers.water == true then
		for _, p in presets do
			if p.kit then presets, factory = {}, nil; break end
		end
	end
	local ver = papers.ver or papers.found_ver
	Visit.greet(car, papers.hog == true)
	Prices.bring_over(papers)
	Prices.book_carry_over(car, papers, presets, ver)
	Now.shop = {
		car = car, cam = cam, title = papers.title or "Vehicle",
		place = papers.name, -- which of his places this is, on top of the menu
		class = papers.class, book_key = Prices.book_key(Sunshine.garage(car) or papers),
		keeps = keeps,
		free = papers.free == true, -- everything_free in the settings file
		times = Core.multiplier(papers.times) * (papers.rate or 1), -- price_multiplier, and what this place of his charges
		off = if papers.rate and papers.rate < 1 and papers.free ~= true then math.floor((1 - papers.rate) * 100 + 0.5) else nil, -- percent less than in town
		repairs_only = custom,
		game = papers.game == true, -- on the state's books: never swapped for a fresh car (the game keeps that one)
		clean = papers.sunshine ~= nil or #G.trackers_on(car) == 0, -- no tracker of its own (Marv takes none with one): any a preset brings comes off
		reg = if keeps then nil else Sunshine.reg_offer(car), -- registering here: Marv's fee and your lots
		factory = factory,
		boat = boat,
		arm_fee = papers.arm_fee or 0, -- what guns add (Prices.build_price)
		flies = flies,
		stuck = guns or on_it[Data.armed.light] ~= nil, -- guns or a searchlight on it now: they never quite come off this one (Swap.needs_new_car)
		-- paid for: it came in armed, or he was paid for them
		armed = flies and (guns or ((papers.arm_fee or 0) > 0 and Prices.book_get(Prices.book_key(papers)).spent >= papers.arm_fee)),
		engine = flies and G.engine_on(car), -- running as it came in: off while he works (user, 2026-12-27), started again as you leave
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
	Now.shop.home_dist = Now.shop.dist
	Now.shop.box_min, Now.shop.box_max = G.box(model)
	-- held by the handbrake, not frozen: a frozen car can't settle, and a suspension or Race Prep change only shows when
	-- the car sits on its own weight (the player's controls are off meanwhile, so it doesn't drive off)
	pcall(G.N, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", car, true)
	if flies then G.engine(car, false) end
	if boat then G.moor(car, true) end -- (which doesn't hold a boat)
	-- B is also the game's open-door / hit-a-ped button, and a script can't keep a pad button from the game (VISE has
	-- no input block for Luau; no control name we tried stopped it): locked doors, so it opens nothing
	local lk_ok, lk = pcall(G.N, "VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", car)
	Now.shop.lock = if lk_ok and type(lk) == "number" then lk else 1
	pcall(G.N, "VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, 4)
	Sunshine.hold(car)
	Light.set_hud(false)
	Light.set_player_control(false)
	Light.showroom(Now.shop, true)
	Parts.new_visit()
	Now.shop.base = Parts.snapshot(car)
	Now.shop.had = Now.shop.base -- as it came in
	if keeps and not custom and Respray.on(Now.shop.base) then Now.shop.old_paint = Sunshine.old_paint(car) end
	if keeps then Now.shop.custom = Sunshine.plate(car) end
	Now.shop.check_t = 0
	Camera.cam_place(Now.shop, true)
	pcall(G.N, "CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
	pcall(G.N, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 600, true, false, 0)
	pcall(vise.storage.set, "shop_open", { car = car, clock = Now.shop.clock })
	-- the preset the game last built it with (rgvi-loadout 1.7.0): a car on another kit goes back to the factory on a
	-- fresh car, or the factory preset strips its body (Kerosene's Police Riot, 2026-12-21)
	pcall(vise.events.emit, "rgvi.car.preset", { car = (string.gsub(car, ".", function(ch) return string.format("%02x", string.byte(ch)) end)) })
	Now.say(string.format("open: %s, %d slots in %d groups, %s", Now.shop.title, count, #groups,
		if custom then "custom: repair, tracker and registering only" elseif Now.shop.keeps then "registered (parts kept)" else "not registered (look only)"))
end

function Visit.close(why: string)
	local s = Now.shop
	if not s then return end
	Now.shop = nil
	pcall(vise.storage.set, "shop_open", false)
	Camera.Rev.stop(s)
	Camera.shut_boot(s)
	Camera.Inside.out(s)
	Light.Night.off(s)
	Visit.stop_game_drive(s.car)
	local put_back = 0
	pcall(G.refit.flush, s.car)
	if G.exists(s.car) then
		PlatePage.undo(s)
		for _, slot in s.touched do
			if slot.on ~= slot.original then
				if not s.base then Parts.set_part(s.car, slot, slot.original) end -- (else it's settled, below)
				put_back += 1
			end
		end
		-- (just bought: what the part brings may still be going on, and nothing else was shown since)
		if not s.base_t and not Parts.buying() and not s.preset_settle and not s.factory_t and why ~= "swap" then
			Parts.settle(s, if s.level == 3 and s.shown and s.slot and (s.slot.no_stock or s.slot.redraw) then Slots.redraw_part(s, s.slot) elseif s.redraw then s.redraw.part else nil)
		elseif s.base_t and s.base and not s.preset_settle and not s.factory_t and why ~= "swap" then
			Parts.leave(s)
		end
		if s.preset_browsed then Parts.repair_after(s.car) end -- presets seen: no driving off on its rims
		-- a tracker stays on unless Rafi was paid to take it out (Remove Tracker); previews never touch the tracker slot
		pcall(G.N, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", s.car, false)
		if s.boat then G.moor(s.car, false) end
		if s.engine then G.engine(s.car, true) end
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", s.car, false)
		-- back at Euroform's back door: held while it loads on a normal leave (the fade lets it go), else let go now
		if s.door and why ~= "swap" then Trip.put_car(s.car, s.door, why == "left") end
		pcall(G.N, "VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.car, s.lock or 1)
	end
	pcall(G.N, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 600, true, false, 0)
	pcall(G.N, "CAMERA::SET_CAM_ACTIVE", "i32,b->", s.cam, false)
	pcall(G.N, "CAMERA::DESTROY_CAM", "i32,b->", s.cam, false)
	pcall(G.N, "STREAMING::CLEAR_FOCUS", "->")
	Light.set_hud(true)
	Light.set_player_control(true)
	Light.showroom(s, false)
	-- what was only looked at, for Sunshine to leave out of the car's look; and whether it really came off
	local still = {}
	for _, x in (if G.exists(s.car) then G.parts_on(s.car) else nil) or {} do still[x] = true end
	local stuck = {}
	for _, slot in s.touched do
		for x in slot.tried do
			if x ~= slot.on and still[x] then table.insert(stuck, string.format("%s %08X", slot.name, x)) end
		end
	end
	if #stuck > 0 then Now.say("still on after taking off: " .. table.concat(stuck, ", ")) end
	local gone = table.clone(s.factory_gone or {})
	for x in s.seen or {} do
		if not s.base_t and not s.base[x] then table.insert(gone, x) end
	end
	-- what became its own here goes in the look, whatever an earlier visit said of it (not what it came in with: a part only
	-- looked at that wouldn't come off then is still no part of its look)
	local own, sure, factory = {}, {}, {}
	for _, x in s.factory_gone or {} do factory[x] = true end
	for x in (if s.base_t and G.exists(s.car) then Parts.snapshot(s.car) else s.base) or {} do
		if factory[x] or not (s.had and s.had[x]) then own[x] = true end
	end
	for _, slot in s.touched do
		if slot.on == slot.original then for _, x in Paint.brings(slot.hash, slot.on) do table.insert(sure, x) end end
	end
	Sunshine.hold(nil, Core.visit_parts(s.touched, gone, s.built or {}, G.TRACKERS, own, sure))
	Now.view = nil
	if s.bought > 0 then Now.note(if s.bought == 1 then T("Rafi: 1 part fitted.") else T("Rafi: {n} parts fitted.", { n = s.bought })) end
	Now.say(string.format("closed (%s): %d bought, %d put back", why, s.bought, put_back))
end

return Visit
