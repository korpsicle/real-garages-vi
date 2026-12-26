-- Real Garages VI: Rafi's camera, and revving the engine in front of it. Where it looks for each kind of part is in
-- real_garages_views.

local G = require("real_garages_game")
local Views = require("real_garages_views")
local Now = require("real_garages_shop_now")
local Parts = require("real_garages_shop_parts")

local Camera = {}

Camera.CAM_HASH = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
Camera.ROT_ORDER = 2

-- Camera ----------------------------------------------------------------------------------------------------------
function Camera.cam_place(s: any, snap: boolean)
	if s.inside then return Camera.Inside.place(s) end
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
	pcall(G.N, "CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, rx, 0.0, rz, Camera.ROT_ORDER, false)
	pcall(G.N, "STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", cx, cy, cz, 0.0, 0.0, 0.0)
end

-- Inside the car, on the pages for what's in there (2026-12-25), as the game's shops do: from the driver's eyes, with everybody in
-- the car hidden, and the right stick looks around. Whoever was hidden is noted in the store too, for a script that goes down.
Camera.Inside = { FOV = 60, FOV_MIN = 25, FOV_MAX = 75, PITCH_MIN = -75, PITCH_MAX = 60, NEAR = 0.03, HEAD = vise.joaat("skel_head"), OUTSIDE_FOV = 50 }
-- the driver's eyes, to the car's right, ahead and up; nil without a driver, or on a motorcycle
local function eyes(s: any): { number }?
	if s.class == "Motorcycles & Bicycles" then return nil end
	local ped = G.ped_in_seat(s.car, -1)
	if not ped then return nil end
	local px, py, pz = G.pos(ped)
	local x, y, z, how = px, py, pz + 0.65, "a guess"
	local ok, b = pcall(G.N, "ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Camera.Inside.HEAD)
	if ok and type(b) == "number" and b >= 0 then
		local pok, hx, hy, hz = pcall(G.N, "ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, b)
		if pok and type(hx) == "number" and type(hy) == "number" and type(hz) == "number" and G.dist(hx, hy, hz, px, py, pz) < 1.3 then
			x, y, z, how = hx, hy, hz + 0.06, "the head"
		end
	end
	local cx, cy, cz = G.pos(s.car)
	local dx, dy, h = x - cx, y - cy, G.heading(s.car)
	local eye = { dx * math.cos(h) + dy * math.sin(h), dx * -math.sin(h) + dy * math.cos(h) + 0.08, z - cz }
	Now.say(string.format("inside: eyes %.2f right, %.2f ahead, %.2f up (%s)", eye[1], eye[2], eye[3], how))
	return eye
end
local function see(ped: string, on: boolean)
	pcall(G.N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, on)
end
function Camera.Inside.show(hidden: any)
	for _, ped in (if type(hidden) == "table" then hidden else {}) do
		if type(ped) == "string" and G.exists(ped) then see(ped, true) end
	end
end
local function note_hidden(s: any)
	pcall(vise.storage.set, "shop_open", { car = s.car, clock = s.clock, hidden = s.hidden })
end
local function lens(s: any, fov: number)
	pcall(G.N, "CAMERA::SET_CAM_FOV", "i32,f32->", s.cam, fov)
end
-- Goes in, or looks at the next thing in there; false when it can't, for the view from outside.
function Camera.Inside.go(s: any, v: Views.Inside): boolean
	s.eye = s.eye or eyes(s)
	if not s.eye then return false end
	if not s.inside then
		local ok, near = pcall(G.N, "CAMERA::GET_FINAL_RENDERED_CAM_NEAR_CLIP", "->f32")
		s.near = if ok and type(near) == "number" and near > 0 and near < 1 then near else 0.1
		pcall(G.N, "CAMERA::SET_CAM_NEAR_CLIP", "i32,f32->", s.cam, Camera.Inside.NEAR)
		s.hidden = {}
		for seat = -1, 14 do
			local ped = G.ped_in_seat(s.car, seat)
			if ped then
				local vok, seen = pcall(G.N, "ENTITY::IS_ENTITY_VISIBLE", "h->b", ped)
				if not (vok and seen == false) then table.insert(s.hidden, ped) end -- (one another mod hides stays its business)
			end
		end
		note_hidden(s) -- before it's done, so nobody stays hidden
		for _, ped in s.hidden do see(ped, false) end
	end
	s.inside = { view = v, yaw = Views.first_look(v, s.eye[1]), pitch = v.pitch, fov = Camera.Inside.FOV }
	lens(s, s.inside.fov)
	return true
end
function Camera.Inside.out(s: any)
	if not s.inside then return end
	s.inside = nil
	Camera.Inside.show(s.hidden)
	s.hidden = nil
	if Now.shop == s then note_hidden(s) end
	pcall(G.N, "CAMERA::SET_CAM_NEAR_CLIP", "i32,f32->", s.cam, s.near)
	lens(s, Camera.Inside.OUTSIDE_FOV)
end
-- turn and tilt in degrees, zoom in degrees of view
function Camera.Inside.move(s: any, turn: number, tilt: number, zoom: number)
	local i, C = s.inside, Camera.Inside
	i.yaw -= turn
	i.pitch = math.clamp(i.pitch + tilt, C.PITCH_MIN, C.PITCH_MAX)
	if zoom ~= 0 then
		i.fov = math.clamp(i.fov - zoom, C.FOV_MIN, C.FOV_MAX)
		lens(s, i.fov)
	end
end
function Camera.Inside.place(s: any)
	local cx, cy, cz = G.pos(s.car)
	local x, y, z, facing = Views.look(s.inside.view, s.eye, s.inside.yaw, G.heading(s.car))
	pcall(G.N, "CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, cx + x, cy + y, cz + z, false)
	pcall(G.N, "CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, math.rad(s.inside.pitch), 0.0, facing, Camera.ROT_ORDER, false)
	pcall(G.N, "STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", cx, cy, cz, 0.0, 0.0, 0.0)
end

-- Revving on the engine's pages, as the game's mod shops let you (docs/research/controls.md): the bonnet open, the camera
-- on the engine, and the right trigger fed to the engine by us, as the hold on the player (HELD) keeps it from the game.
Camera.Rev = { told = false,
	-- the transmission revs too (the user, 2026-12-23)
	THROTTLE = 0xEA0151DC, HANDBRAKE = 0x281E61A5, -- the car's own names for its inputs
	DOORS = { { door = 4, bone = "bonnet" }, { door = 5, bone = "boot" } },
	SLOTS = { ["Engine"] = true, ["Induction"] = true, ["Air Intakes"] = true, ["Air Filter"] = true,
		["Camshafts"] = true, ["Cooling"] = true, ["Cylinder Head"] = true, ["Performance Exhaust"] = true,
		["Exhaust Manifold"] = true, ["Fuel System"] = true, ["Ignition"] = true, ["Intake Manifold"] = true, ["Pistons"] = true, ["Valves"] = true,
		["Nitrous / Boost"] = true, ["Transmission"] = true, ["Engine Bay Colorway"] = true, ["Engine Bay Layout"] = true, ["Engine Wear"] = true },
	-- revving with the camera on the part and the bonnet shut (user, 2026-12-25)
	OUTSIDE = { ["Exhaust"] = true, ["Exhaust Flames"] = true },
}
local function rev_call(name: string, sig: string, ...)
	local ok, err = pcall(G.N, name, sig, ...)
	if not ok and not Camera.Rev.told then
		Camera.Rev.told = true
		Now.say("revving failed: " .. tostring(err))
	end
end
-- The car's inputs taken over, as the game's shop does: without that and its own handbrake input held it drove off (2026-12-23).
function Camera.Rev.take(car: string, on: boolean)
	rev_call("VEHICLE::_SET_VEHICLE_OVERRIDE_CONTROL_INPUTS", "h,b->", car, on)
end
function Camera.Rev.throttle(car: string, value: number, handbrake: number)
	rev_call("VEHICLE::_SET_VEHICLE_CONTROL_INPUT_FLOAT", "h,u64,f32,i32->", car, Camera.Rev.HANDBRAKE, handbrake, 0)
	rev_call("VEHICLE::_SET_VEHICLE_CONTROL_INPUT_FLOAT", "h,u64,f32,i32->", car, Camera.Rev.THROTTLE, value, 0)
end
function Camera.Rev.release(car: string)
	Camera.Rev.throttle(car, 0, 0)
	Camera.Rev.take(car, false)
end
-- where a bone of the car is, from its middle: x, y, z and how far ahead of the middle; nil when it hasn't got it
function Camera.Rev.bone(car: string, name: string): (number?, number?, number?, number?)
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
function Camera.aim_part(s: any, slot: Parts.Slot?)
	local v = if slot then Views.of(slot.group, slot.name) else nil
	if not v or not s.box_min then
		if s.look then aim(s, nil, 40, 14, s.home_dist) end
		return
	end
	local h = G.heading(s.car)
	local x, y, z = Views.place(v, s.box_min, s.box_max, h)
	if v.bone then
		local bx, by, bz = Camera.Rev.bone(s.car, v.bone)
		if bx and by and bz then x, y, z = bx, by, bz end
	end
	aim(s, { x, y, z - s.lift }, v.yaw, v.pitch, v.dist)
end
-- outside: the page has its own view, and nothing to open
function Camera.Rev.start(s: any, outside: boolean?)
	local rev: any = {}
	s.rev = rev
	if s.pinned then
		s.pinned = false
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", s.car, false)
	end
	Camera.Rev.take(s.car, true)
	if outside then return end
	local ex, ey, ez, ahead = Camera.Rev.bone(s.car, "engine")
	if ex and ey and ez and ahead then
		aim(s, { ex, ey, math.max(0, ez - s.lift) }, 25 + (if ahead < -0.3 then 180 else 0), 28, 3.0)
	end
	-- the door over the engine: the nearest of the two (a car with its engine in the back opens there)
	local best, said = math.huge, {}
	for _, d in Camera.Rev.DOORS do
		local dok, has = pcall(G.N, "VEHICLE::_DOES_VEHICLE_HAVE_DOOR", "h,i32->b", s.car, d.door)
		if dok and has == true then
			local _, _, _, at = Camera.Rev.bone(s.car, d.bone)
			local far = if at and ahead then math.abs(at - ahead) elseif d.door == 4 then 50 else 100
			table.insert(said, string.format("%s %s", d.bone, if at then string.format("%.2f m", at) else "?"))
			if far < best then best, rev.door = far, d.door end
		end
	end
	if rev.door then
		pcall(G.N, "VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", s.car, rev.door, false, false)
	end
	Now.say(string.format("engine page: engine %s ahead of the middle, %s: door %s", if ahead then string.format("%.2f m", ahead) else "?",
		table.concat(said, ", "), tostring(rev.door)))
end
-- Cargo is in the trunk, so its page opens it (user, 2026-12-25).
local BOOT = 5
function Camera.shut_boot(s: any)
	if not s.boot_open then return end
	s.boot_open = nil
	if G.exists(s.car) then pcall(G.N, "VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", s.car, BOOT, false) end
end
local function open_boot(s: any)
	local ok, has = pcall(G.N, "VEHICLE::_DOES_VEHICLE_HAVE_DOOR", "h,i32->b", s.car, BOOT)
	Now.say("cargo page: " .. (if ok and has == true then "trunk opened" else "no trunk door"))
	if not (ok and has == true) then return end
	s.boot_open = true
	pcall(G.N, "VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", s.car, BOOT, false, false)
end

-- The page being browsed changed (nil: none): its view, and what can be done there.
function Camera.page(s: any, slot: Parts.Slot?)
	Camera.Rev.stop(s)
	Camera.shut_boot(s)
	local v = if slot and not Camera.Rev.SLOTS[slot.name] then Views.of(slot.group, slot.name) else nil
	if v and v.inside and Camera.Inside.go(s, v.inside) then return end
	local was_in = s.inside ~= nil
	Camera.Inside.out(s)
	if slot and Camera.Rev.SLOTS[slot.name] then Camera.Rev.start(s); return end
	Camera.aim_part(s, slot)
	if slot and Camera.Rev.OUTSIDE[slot.name] then Camera.Rev.start(s, true) end
	if slot and slot.name == "Cargo" then open_boot(s) end
	if was_in then -- a cut, not a glide through the door
		s.yaw, s.pitch = s.yaw_to or s.yaw, s.pitch_to or s.pitch
		s.look_off = if s.look then table.clone(s.look) else { 0, 0, 0 }
		Camera.cam_place(s, true)
	end
end

function Camera.Rev.stop(s: any)
	local rev = s.rev
	if not rev then return end
	s.rev = nil
	if not G.exists(s.car) then return end
	Camera.Rev.release(s.car)
	if rev.door then pcall(G.N, "VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", s.car, rev.door, true) end
end

return Camera
