-- Real Garages VI: Rafi's back door.

local G = require("real_garages_game")
local Now = require("real_garages_shop_now")

local Door = {}

-- The bay ---------------------------------------------------------------------------------------------------------
-- The back door (0.13.0): Euroform's roller door rolls up as a car comes near, and driving up to it (slow, facing it)
-- takes the car in, as Pay 'n' Spray grabs you in its doorway: the screen goes black and the car's on the car park
-- roof, where the work is done (the shop inside is too small for big vehicles, and the game's own shop takes over a
-- car that goes in). Door calls as the game's shop uses them (traced 2026-12-19) and as the executable lays them out:
-- _GET_DOOR_FROM_ENTITY (entity -> door), _SET_DOOR_OPEN_RATIO (door, ratio, flag, flag), _GET_DOOR_OPEN_RATIO.
Door.DOOR_OPEN_M = 15 -- the door rolls up when you're this close
Door.DOOR_CLOSE_M = 20 -- and down again once you're this far
local DOOR_GO_M = 3.5 -- the car's centre this close to the door: in you go
local DOOR_INSIDE_M = 14 -- past the door line this far counts as inside the shop (taken at any speed)
local DOOR_INSIDE_W = 5 -- and this far either side of the door's middle
local DOOR_REARM_M = 10 -- after coming out, the door takes you again only once you've been this far away
Door.door = { obj = nil :: string?, h = nil :: string?, open = false, armed = true, look_t = 0.0, check_t = nil :: number?,
	tries = 0, said = false, looks = 0, pin = nil :: number?, cleared = false }

-- The door is a map prop: a script reaches it only by pinning it first (as the game's scripts do: pin the closest
-- map entity of a model at a place, wait until it's pinned, then ask for its entity), then asks for the entity's door.
local function door_handle(d: any): string?
	if Door.door.h then return Door.door.h end
	if Door.door.look_t > 0 then return nil end
	Door.door.look_t = 1.0
	Door.door.looks += 1
	local quiet = not (Door.door.looks <= 3 or Door.door.looks % 20 == 0)
	if not Door.door.pin then
		for _, m in ipairs({ { "mm3", vise.mm3_64(d.model) }, { "joaat", vise.joaat(d.model) } }) do
			local ok, pin = pcall(G.N, "ENTITY::PIN_CLOSEST_MAP_ENTITY", "u64,v3,i32->i32", m[2], d.x, d.y, d.z, 5)
			if not quiet then Now.say(string.format("back door: pin by %s -> %s %s", m[1], tostring(ok), tostring(pin))) end
			if ok and type(pin) == "number" and pin ~= 0 then Door.door.pin = pin; break end
		end
		if not Door.door.pin then return nil end
	end
	local pok, pinned = pcall(G.N, "ENTITY::IS_MAP_ENTITY_PINNED", "i32->b", Door.door.pin)
	if not (pok and pinned) then
		if not quiet then Now.say("back door: not pinned yet (" .. tostring(pok) .. " " .. tostring(pinned) .. ")") end
		return nil
	end
	for _, how in ipairs({ "ENTITY::_GET_PINNED_MAP_ENTITY", "ENTITY::_GET_PHYSICAL_ENTITY_OF_PINNED_MAP_ENTITY" }) do
		local eok, obj = pcall(G.N, how, "i32->h", Door.door.pin)
		if eok and G.exists(obj) then
			local hok, h = pcall(G.N, "OBJECT::_GET_DOOR_FROM_ENTITY", "h->u64", obj)
			if not quiet then Now.say(string.format("back door: %s -> door %s %s", how, tostring(hok), tostring(h))) end
			if hok and h ~= nil and h ~= "0x0000000000000000" then
				Door.door.obj, Door.door.h = obj, h
				Now.say("back door: door " .. tostring(h))
				return h
			end
		elseif not quiet then
			Now.say(string.format("back door: %s -> no entity (%s)", how, tostring(eok)))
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
		if not ok then Now.say("back door: the unlock was refused (" .. tostring(err) .. ")") end
	end
	local ok, err = pcall(G.N, "OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,i32,i32->", h, ratio, if alt then 1 else 0, 2)
	if not ok then Now.say("back door: the game refused (" .. tostring(err) .. ")") end
end

-- the door for a car at (x, y, z), the bay at (bx, by): opens it near, shuts it far; true when the car should go in
-- now (at the door facing it, at any speed, or already inside)
function Door.tick_door(dt: number, d: any, v: string, x: number, y: number, z: number, bx: number, by: number): boolean
	Door.door.look_t -= dt
	local dist = math.sqrt((x - d.x) ^ 2 + (y - d.y) ^ 2)
	if dist > DOOR_REARM_M then Door.door.armed = true end
	local h = if dist < Door.DOOR_CLOSE_M then door_handle(d) else Door.door.h
	if h then
		if dist < Door.DOOR_OPEN_M and not Door.door.open then
			Door.door.open, Door.door.tries = true, 0
			door_set(h, 1.0, false)
			Door.door.check_t = 1.2
		elseif dist > Door.DOOR_CLOSE_M and Door.door.open then
			Door.door.open = false
			door_set(h, 0.0, false)
			Now.say("back door: shut")
		end
		if Door.door.check_t then
			Door.door.check_t -= dt
			if Door.door.check_t <= 0 then
				Door.door.check_t = nil
				local r = door_ratio(h)
				if (r or 0) < 0.05 and Door.door.tries == 0 and Door.door.open then
					-- not moving: the other way round with the two flags (their meaning isn't known), once
					Door.door.tries = 1
					door_set(h, 1.0, true)
					Door.door.check_t = 1.2
					Now.say("back door: didn't move (ratio " .. tostring(r) .. "), trying again")
				else
					Now.say(string.format("back door: open ratio %s%s", tostring(r), if Door.door.tries > 0 then " (second way)" else ""))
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
			Door.door.armed = false
			Now.say(string.format("back door: caught inside (%.1f m in)", depth))
			return true
		end
	end
	if not Door.door.armed or dist > DOOR_GO_M then return false end
	-- facing the door: the car's nose (heading in radians, 0 = north) within about 70 degrees of it
	local hd = G.heading(v)
	local fx, fy = -math.sin(hd), math.cos(hd)
	local tx, ty = d.x - x, d.y - y
	local tl = math.sqrt(tx * tx + ty * ty)
	if tl < 0.01 or (fx * tx + fy * ty) / tl < 0.35 then return false end
	Door.door.armed = false
	return true
end

return Door
