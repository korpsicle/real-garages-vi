--!nonstrict
-- Dev only: what the game's mod shop does to hold the car and still let it rev (docs/research/controls.md)
-- Number pad 1..3 turn one on for 8 seconds, then it's undone. Copy it into the game's scripts folder; delete it after.
local N = vise.native.call
local HOLD_S = 8

local function say(s: string) vise.log("[hudlab] " .. s) end
local function try(what: string, ...)
	local ok, r = pcall(N, ...)
	say(what .. (if ok then " ok " .. tostring(r) else " FAILED " .. tostring(r)))
	return if ok then r else nil
end

local car: any = nil
local function my_car(): any
	local ok, ped = pcall(N, "PLAYER::PLAYER_PED_ID", "->h")
	local vok, v = pcall(N, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", if ok then ped else nil, false)
	return if vok then v else nil
end
local SCENE = vise.joaat("shopmenuscene")
local function state(on: boolean)
	try("state", if on then "SCRIPT::_INVOKE_SCRIPT_STATE_REQUEST" else "SCRIPT::_REVOKE_SCRIPT_STATE_REQUEST", "u32->", SCENE)
end
-- What the shop calls after the hold, once parked and again now and then: lifts part of it for the player?
local function release_part()
	local id = try("player id", "PLAYER::_GET_CURRENT_PLAYER_ID", "->u32")
	if type(id) == "number" then try("clear 3", "PLAYER::_CLEAR_PLAYER_CHARACTER_STATE_REQUEST", "u32,i32,u32->", id, 3, SCENE) end
end
local since = 0
local function release_each(dt: number)
	since += dt
	if since >= 1 then
		since = 0
		release_part()
	end
end
local function override(on: boolean)
	if on then car = my_car() end
	if car then try("override", "VEHICLE::_SET_VEHICLE_OVERRIDE_CONTROL_INPUTS", "h,b->", car, on) else say("not in a car") end
	if not on then car = nil end
end
local PARKED = 0x7685CCAB -- the control set the shop adds once the car is parked; name unknown
local request: any = nil
local function controls(on: boolean)
	if on then
		request = try("controls", "PAD::_ADD_CONTROL_REQUEST", "u32,i32,u32->i32", PARKED, 2, 0)
	elseif type(request) == "number" then
		try("controls off", "PAD::_DEACTIVATE_CONTROL_REQUEST", "i32->b", request)
		request = nil
	end
end
local function lock(on: boolean)
	local v = my_car()
	if v then try("doors", "VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", v, if on then 2 else 1) end
end
-- sixth round (2026-12-23): the hold, and the right trigger fed to the engine by us (input names: VISE's
-- docs/re-deep/vehicles-driving-traffic, section 4)
local THROTTLE, HANDBRAKE = 0xEA0151DC, 0x281E61A5
local told: { [number]: boolean } = {}
local function feed(key: number, value: number)
	if not car then return end
	local ok, why = pcall(N, "VEHICLE::_SET_VEHICLE_CONTROL_INPUT_FLOAT", "h,u64,f32,i32->", car, key, value, 0)
	if not told[key] then
		told[key] = true
		say(string.format("input %08X %s %s", key, tostring(ok), tostring(why)))
	end
end
local function rev() feed(THROTTLE, vise.input.pad_axis("RT")) end
local LAB = {
	{ key = 0x61, name = "1 hold, override, handbrake, our throttle", on = function() override(true) state(true) end,
		each = function() feed(HANDBRAKE, 1) rev() end,
		off = function() feed(THROTTLE, 0) feed(HANDBRAKE, 0) state(false) override(false) end },
	{ key = 0x62, name = "2 hold, override, our throttle", on = function() override(true) state(true) end,
		each = rev, off = function() feed(THROTTLE, 0) state(false) override(false) end },
	{ key = 0x63, name = "3 hold, our throttle, no override", on = function() car = my_car() state(true) end,
		each = function() feed(HANDBRAKE, 1) rev() end,
		off = function() feed(THROTTLE, 0) feed(HANDBRAKE, 0) state(false) car = nil end },
}

local now, left = nil, 0
vise.on_tick(function(dt: number)
	if now then
		left -= dt
		if now.each then now.each(dt) end
		if left <= 0 then
			now.off()
			say("OFF " .. now.name)
			now = nil
		end
		return
	end
	for _, t in LAB do
		if vise.input.just_pressed(t.key) then
			now, left = t, HOLD_S
			say("ON " .. t.name)
			t.on()
			return
		end
	end
end)
say("ready: number pad 1 to 3")
vise.on_unload(function()
	if now then now.off() end
end)
