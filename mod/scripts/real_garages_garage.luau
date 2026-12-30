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
local Plates = require("real_garages_plates")
local Now = require("real_garages_shop_now")
local Sunshine = require("real_garages_shop_sunshine")
local Light = require("real_garages_shop_light")
local Camera = require("real_garages_shop_camera")
local Slots = require("real_garages_shop_slots")
local Parts = require("real_garages_shop_parts")
local Trip = require("real_garages_shop_trip")
local Jammer = require("real_garages_shop_jammer")
local Visit = require("real_garages_shop_visit")
local Swap = require("real_garages_shop_swap")
local Menu = require("real_garages_shop_menu")
local Door = require("real_garages_shop_door")
local Draw = require("real_garages_shop_draw")
local Lang = require("real_garages_lang")
local T = Lang.t
Lang.load({ fr = require("real_garages_lang_fr") :: any, es = require("real_garages_lang_es") :: any, zh = require("real_garages_lang_zh") :: any })

-- Tuning ----------------------------------------------------------------------------------------------------------
local STOP_SPEED = 1.0 -- m/s: slower than this counts as stopped in the bay
local info: any = nil -- the last answer about the bay (and the car you're in)
local info_t = Now.INFO_EVERY_S

-- A story save loaded (Sunshine's save generation changed): the world was rebuilt, so the door's handle and pin are
-- gone, and a trip, a swap or a fade caught by the load would leave the screen dark and you without control (the
-- door stuck shut and the phone dead after loading with Rafi's open, 2026-12-21). Everything Rafi holds starts over.
local last_gen: any = nil
local gen_t = 0
local function after_load()
	if Now.shop then pcall(Visit.close, "save loaded") end
	if Now.swap then
		G.model_done(Now.swap.model)
		Now.swap = nil
	end
	Trip.fade.alpha, Trip.fade.target, Trip.fade.go, Trip.fade.after, Trip.fade.hold = 0, 0, nil, nil, 0
	Door.door.obj, Door.door.h, Door.door.pin, Door.door.open, Door.door.armed = nil, nil, nil, false, true
	Door.door.look_t, Door.door.check_t, Door.door.tries, Door.door.looks, Door.door.cleared = 0, nil, 0, 0, false
	Light.set_player_control(true)
	Light.set_hud(true)
	pcall(G.N, "STREAMING::CLEAR_FOCUS", "->")
	Now.view = nil
	G.drop_owed()
	Now.say("a save was loaded: Rafi's starts over (door, trip, swap)")
end

local told_no_menu = false
local function can_draw(): boolean return Now.paint_ready() or Now.since_draw < Now.NO_DRAW_S end
local function no_menu()
	if told_no_menu then return end
	told_no_menu = true
	Now.say("not opening: neither the game nor VISE's overlay is drawing for us (frame_gen_compat in vise.ini)")
	-- the game's own notice: ours (note) needs one of the two
	pcall(function()
		vise.gameui.notice("tip", "", T("Rafi's Garage can't show its menu. Update VISE, or set frame_gen_compat = off in vise.ini and restart."), nil, 10)
	end)
end

local function tick_bay(dt: number)
	info_t += dt
	local v = G.current_vehicle()
	if info_t >= Now.INFO_EVERY_S then
		info_t = 0
		info = Sunshine.garage(nil)
		if info then
			Lang.set(info.lang)
		end
		if info and info.gen ~= last_gen then
			if last_gen ~= nil and info.gen ~= nil then after_load() end
			last_gen = info.gen
		end
	end
	Now.near_bay = false
	if not (v and info and info.open) then Now.view = nil; return end
	local x, y, z = G.pos(v)
	-- the back door, when the bay is still at it (the dev tools can move the bay): no button
	local d = info.door
	local by_door = d ~= nil and G.dist(info.x, info.y, info.z, d.x, d.y, d.z) < 12
	local away = if by_door then G.dist(x, y, z, d.x, d.y, d.z) else G.dist(x, y, z, info.x, info.y, info.z)
	Now.near_bay = away < 60
	if away < 60 and Trip.fade.alpha == 0 and not can_draw() then
		-- the door stays shut
		Now.view = nil
		if Now.paint_starting() then return end
		if away < Door.DOOR_OPEN_M then no_menu() elseif away > Door.DOOR_CLOSE_M then told_no_menu = false end
		return
	end
	local go = false
	if by_door then
		Now.view = nil
		if not Door.door.cleared then
			-- once after loading: a game drive-in left running from before (the 2026-12-21 run) is stopped near the shop
			Door.door.cleared = true
			if G.dist(x, y, z, d.x, d.y, d.z) < 80 then Visit.stop_game_drive(v); Now.say("back door: cleared the game's drive near the shop") end
		end
		-- not while the screen's dark: on the trip the car's far off on the roof, and the door would roll down and up again
		-- round a visit. It stays up through Rafi's, and rolls down once you've driven off.
		if Trip.fade.alpha == 0 then go = Door.tick_door(dt, d, v, x, y, z, info.x, info.y) end
	else
		if G.dist(x, y, z, info.x, info.y, info.z) > info.radius then Now.view = nil; return end
		local ok, speed = pcall(G.N, "ENTITY::GET_ENTITY_SPEED", "h->f32", v)
		if not ok or type(speed) ~= "number" or speed > STOP_SPEED then Now.view = nil; return end
		local what = G.model_type(G.model(v))
		if info.takes and not table.find(info.takes, what or "land") then Now.view = nil; return end
		-- not a helicopter hovering there: its engine is turned off in the shop
		if (what == "heli" or what == "plane") and not info.water and not G.landed(v) then Now.view = nil; return end
		Now.view = { prompt = true, name = info.name }
		go = Menu.pressed("DPAD_RIGHT", 0x47) and Trip.fade.alpha == 0
	end
	if go then
		if by_door then
			Now.say("back door: in you go")
			Visit.stop_car(v)
			Visit.stop_game_drive(v)
		end
		Slots.start_scan(v)
		local len = G.dims(G.model(v))
		local kind = G.model_type(G.model(v))
		local fits = kind == nil and (len == nil or len <= (info.inside_max or 8))
		if info.inside and not fits then
			Now.say(string.format("worked on at the door: %s, %.1f m", tostring(kind or "land"), len or 0))
		end
		if info.inside and fits then
			local car = v
			-- out of the back door facing away from it (turned half round: headings are radians)
			local inside, door = info.inside, { info.x, info.y, info.z, (info.heading + math.pi) % (2 * math.pi) }
			-- a long one: along the alley instead (only at the real door: the dev tools can move the bay)
			if by_door and info.long_exit and len and len >= (info.long_min or math.huge) then door = info.long_exit end
			Trip.fade_then(function()
				Trip.put_car(car, inside, true) -- held while the roof loads
			end, Trip.TRIP_HOLD_S, function()
				Trip.put_car(car, inside, false) -- on its mark again, now there's a floor under it
				Visit.open(car)
				if Now.shop then Now.shop.door = door end
			end)
		else
			local car = v
			Trip.fade_then(function() end, 0.1, function() Visit.open(car) end) -- a blink while the kit is read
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
	Camera.Inside.show(was.hidden)
	Light.set_hud(true)
	Light.set_player_control(true, true)
	local car = if type(was.car) == "string" then was.car else nil
	-- the clock was left stopped. The game may have been closed since, and another playthrough loaded: then the time isn't its own
	local same = car ~= nil and G.exists(car)
	if not same then pcall(G.N, "CLOCK::PAUSE_CLOCK", "b->", false) end
	Light.showroom({ clock = if same and type(was.clock) == "table" then was.clock else nil }, false)
	if car and G.exists(car) then
		Camera.Rev.release(car)
		local what = G.model_type(G.model(car))
		if what == "boat" then G.moor(car, false) elseif what then G.engine(car, true) end
		pcall(G.N, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", car, false)
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, false)
		pcall(G.N, "VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, 1)
	end
	Now.say("the shop was left open by the last unload: control, HUD and camera put back")
end

vise.on_tick(function(dt: number)
	if not recovered then pcall(recover_open_shop) end
	Now.flush_log()
	Now.since_draw += dt
	Visit.clock += dt
	if not vise.native.available() then return end
	pcall(G.pay_owed, dt)
	Slots.tick_scan()
	Trip.tick_fade(dt)
	gen_t = (gen_t or 0) + dt
	if (Now.shop or Now.swap or Trip.fade.alpha > 0) and gen_t >= 1.0 then
		gen_t = 0
		local g = Sunshine.garage(nil)
		if g and g.gen ~= nil and last_gen ~= nil and g.gen ~= last_gen then
			last_gen = g.gen
			after_load()
		end
	end
	if Now.swap then
		local sok, serr = pcall(Swap.tick_swap, dt)
		if not sok then pcall(Swap.swap_fail, "error: " .. tostring(serr)) end
	end
	local jok, jerr = pcall(Jammer.tick_jam, dt)
	if not jok then Now.say("jammer failed: " .. tostring(jerr)) end
	if Now.toast then
		Now.toast.t -= dt
		if Now.toast.t <= 0 then Now.toast = nil end
	end
	if Now.shop then G.cargo_again(Now.shop.car) end
	pcall(Parts.tick_settling, dt)
	pcall(Plates.tick, dt)
	if Now.shop then
		local ok, err = pcall(Menu.tick_shop, dt)
		if not ok then
			Now.say("shop failed: " .. tostring(err))
			pcall(Visit.close, "error")
		end
	else
		local ok, err = pcall(tick_bay, dt)
		if not ok then Now.say("bay failed: " .. tostring(err)) end
	end
	Draw.draw_native(dt)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(Visit.close, "script " .. reason)
end)

vise.log("[real-garages] Rafi's Garage loaded")
