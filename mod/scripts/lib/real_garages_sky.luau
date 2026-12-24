-- Real Garages VI: the look at the sky that hides a repair or a swap.

local G = require("real_garages_game")
local Live = require("real_garages_live")

local Sky = {}

-- The look at the sky while a vehicle near you is repaired or replaced, so the change isn't seen: our camera starts as
-- the game's own view, tilts up, go() does the work (true once done), and it tilts back down.
local SKY_WAIT_S, SKY_TILT_S, SKY_HOLD_S, SKY_MAX_S = 0.6, 0.9, 0.7, 12.0

function Sky.sky_end()
	local s = Live.sky
	Live.sky = nil
	if not s or not s.cam then return end
	pcall(G.N, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
	pcall(G.N, "CAMERA::SET_CAM_ACTIVE", "i32,b->", s.cam, false)
	pcall(G.N, "CAMERA::DESTROY_CAM", "i32,b->", s.cam, false)
end

function Sky.tick_sky(dt: number)
	local s = Live.sky
	if not s then return end
	s.t += dt
	local up = 0
	if s.phase == "wait" then
		if s.t < SKY_WAIT_S then return end -- a moment for the press to be seen
		local ok, fov = pcall(G.N, "CAMERA::GET_GAMEPLAY_CAM_FOV", "->f32")
		local made, cam = pcall(G.N, "CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			vise.joaat("DEFAULT_SCRIPTED_CAMERA"), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
			if ok and type(fov) == "number" and fov > 1 then fov else 50.0, true, 2)
		if made and type(cam) == "number" and cam ~= 0 then s.cam = cam else Live.say("no camera for the look at the sky; done without") end
		s.phase, s.t = "up", 0
	elseif s.phase == "up" then
		up = math.min(1, s.t / SKY_TILT_S)
		if up >= 1 or not s.cam then s.phase, s.t = "hold", 0 end
	elseif s.phase == "hold" then
		up = 1
		if s.go and s.go() then s.go = nil end
		local busy = s.go ~= nil or (Live.delivery ~= nil and Live.delivery.phase ~= "wait")
		if (s.t >= SKY_HOLD_S and not busy) or s.t >= SKY_MAX_S then s.phase, s.t = "down", 0 end
	else
		up = 1 - s.t / SKY_TILT_S
		if up <= 0 or not s.cam then return Sky.sky_end() end
	end
	if not s.cam then return end
	local pok, x, y, z = pcall(G.N, "CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
	local rok, rx, _, rz = pcall(G.N, "CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2) -- radians
	if not pok or not rok or type(x) ~= "number" or type(rx) ~= "number" then return Sky.sky_end() end
	local k = up * up * (3 - 2 * up)
	pcall(G.N, "CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, x, y, z, false)
	pcall(G.N, "CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, rx + (math.rad(80) - rx) * k, 0.0, rz, 2, false)
	if s.phase == "up" and s.t == 0 then
		pcall(G.N, "CAMERA::SET_CAM_ACTIVE", "i32,b->", s.cam, true)
		pcall(G.N, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
	end
end

return Sky
