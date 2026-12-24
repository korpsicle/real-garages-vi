-- Real Garages VI: the showroom at Rafi's: clock and weather, the night look, lamps, the HUD, and which controls are off.

local G = require("real_garages_game")
local Views = require("real_garages_views")
local Now = require("real_garages_shop_now")

local Light = {}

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

function Light.block_controls()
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
function Light.set_player_control(on: boolean, force: boolean?)
	if on ~= not held or force then
		local call = if on then "SCRIPT::_REVOKE_SCRIPT_STATE_REQUEST" else "SCRIPT::_INVOKE_SCRIPT_STATE_REQUEST"
		local hok, herr = pcall(G.N, call, "u32->", HELD)
		if hok or on then held = not on end
		if not hok then Now.say("holding the player " .. (if on then "off" else "on") .. " failed: " .. tostring(herr)) end
	end
	local ok, id = pcall(G.N, "PLAYER::PLAYER_ID", "->i32")
	if not ok or type(id) ~= "number" then return end
	-- SET_PLAYER_CONTROL is no switch: it adds a hold of a kind (0 frozen, 1 can't be hurt) under a name, and only the
	-- clear call, with the same kind and name, takes it off (docs/research/controls.md). Up to 0.17.2 this added "can't be
	-- hurt" to let go, and both stayed on until a load.
	local done, err = pcall(G.N, if on then "PLAYER::_CLEAR_PLAYER_CHARACTER_STATE_REQUEST" else "PLAYER::SET_PLAYER_CONTROL",
		"i32,i32,i32->", id, 0, HELD)
	if not done then Now.say("player control " .. (if on then "on" else "off") .. " failed: " .. tostring(err)) end
	if on then -- the ones an older version left on, after a hot reload
		pcall(G.N, "PLAYER::_CLEAR_PLAYER_CHARACTER_STATE_REQUEST", "i32,i32,i32->", id, 0, 0)
		pcall(G.N, "PLAYER::_CLEAR_PLAYER_CHARACTER_STATE_REQUEST", "i32,i32,i32->", id, 1, 0)
	end
end

-- Showroom light while the shop is open (2026-12-19, until there's an interior bay): noon on a paused clock, and the
-- car dry (wetness and puddles overridden); the clock goes back to the time it was and the overrides are cleared on
-- leaving. The weather type is left alone (no rain stopping yet: SET_WEATHER_TYPE's arguments aren't known).
local function shop_clock(s: any, night: boolean)
	if not s.clock then return end
	local h, m = Views.shop_hour(s.clock[1], night), 0
	if not h then h, m = s.clock[1], s.clock[2] end
	pcall(G.N, "CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", h, m, 0, false)
	Now.say(string.format("clock: %02d:%02d shown, %02d:%02d really", h, m, s.clock[1], s.clock[2]))
end
function Light.showroom(s: any, on: boolean)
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
Light.Night = { HEADLIGHTS = 0xC6A2C4F2, ROOF = 0x3A6B40DB, ROOF_INPUT = 0x9CB9FA3D, AGAIN_S = 0.5 }
function Light.Night.roof(car: string, on: boolean)
	pcall(G.N, "VEHICLE::_SET_VEHICLE_CONTROL_INPUT_INT", "h,u64,i32,i32->", car, Light.Night.ROOF_INPUT, if on then 0x18 else 0x17, 0)
end
function Light.Night.lights(car: string, on: boolean, hazards: boolean)
	pcall(G.N, "VEHICLE::SET_VEHICLE_LIGHTS", "h,i32->", car, if on then 2 else 1)
	pcall(G.N, "VEHICLE::_SET_VEHICLE_ALL_LIGHTS_ON", "h,b->", car, hazards) -- the hazards, whatever its name says
end
function Light.Night.off(s: any)
	local n = s.night
	if not n then return end
	s.night = nil
	if G.exists(s.car) then
		Light.Night.lights(s.car, n.were_on, false)
		Light.Night.roof(s.car, n.roof_on)
	end
	shop_clock(s, false)
end
function Light.Night.tick(s: any, dt: number)
	if s.group ~= "Lights" or (s.level ~= 2 and s.level ~= 3) then return Light.Night.off(s) end
	local n = s.night
	if not n then
		local ok, on = pcall(G.N, "VEHICLE::_GET_LIGHTS_STATE", "h,u32->b", s.car, Light.Night.HEADLIGHTS)
		local rok, roof = pcall(G.N, "VEHICLE::_GET_LIGHTS_STATE", "h,u32->b", s.car, Light.Night.ROOF)
		n = { were_on = ok and on == true, roof_on = rok and roof == true, t = 0, hazards = false }
		s.night = n
		shop_clock(s, true)
	end
	local hazards = s.level == 3 and s.slot.name == "Turn Signal Tint"
	n.t -= dt
	if n.t > 0 and hazards == n.hazards then return end
	-- the hazards only when they change: asking again could restart the blink
	if hazards ~= n.hazards then Light.Night.lights(s.car, true, hazards) else pcall(G.N, "VEHICLE::SET_VEHICLE_LIGHTS", "h,i32->", s.car, 2) end
	Light.Night.roof(s.car, true)
	n.t, n.hazards = Light.Night.AGAIN_S, hazards
end

-- Before daylight the clock can't go to noon (Views.shop_hour), so lamps light the car: four round it and one above, drawn by the
-- game each frame. Off on Lights, which wants the dark. Brightness and distance: the user's pick, at 7:00 and at 3:00.
Light.LAMPS = { TO = 8, POWER = 11259.00, AWAY = 4.0, told = false }
function Light.LAMPS.draw(s: any)
	local hour = if s.clock then s.clock[1] else nil
	if not hour or hour >= Light.LAMPS.TO or s.night then return end
	local x, y, z = G.pos(s.car)
	local h = G.heading(s.car)
	local function lamp(dx: number, dy: number, dz: number)
		G.N("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x + dx, y + dy, z + dz, 255, 244, 229, Light.LAMPS.AWAY * 2.5, Light.LAMPS.POWER)
	end
	for i = 0, 3 do
		local a = h + math.rad(45 + 90 * i)
		lamp(math.cos(a) * Light.LAMPS.AWAY, math.sin(a) * Light.LAMPS.AWAY, 2.2)
	end
	lamp(0, 0, 3.2)
end

function Light.set_hud(on: boolean)
	-- not 0xE51744387071BD00, which VISE's docs call the HUD switch: it blocks "identity discovery" (docs/research/controls.md)
	pcall(G.N, "MAP::_SET_SHOW_MINIMAP_OVERRIDE", "b->", on)
end

return Light
