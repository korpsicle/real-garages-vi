-- Real Garages VI trunk probe (dev only, never shipped): why does a vehicle have no trunk menu?
-- Copy into the game's scripts folder; delete it when done. Read-only. Logs the vehicle you're in or last used, once
-- each ([trunkprobe]): the attachment bones the game's trunk check wants (docs/research/trunk-stash.md) and its doors.
local G = require("real_garages_game")
local BONES = { { "6BDEFB0C (door type 9)", 0x6BDEFB0C }, { "8BC68B21 (door type 11)", 0x8BC68B21 } }
local seen: { [string]: boolean } = {}
local t = 0.0

local function try(name: string, sig: string, ...): string
	local ok, r = pcall(G.N, name, sig, ...)
	return if ok then tostring(r) else "error: " .. tostring(r)
end

vise.on_tick(function(dt: number)
	t += dt
	if t < 1 then return end
	t = 0
	local h = G.current_vehicle() or G.last_vehicle()
	if not h or seen[h] then return end
	seen[h] = true
	local model = G.model(h)
	vise.log(string.format("[trunkprobe] model %s, %s doors, can have inventory: %s", tostring(model),
		try("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS", "h->i32", h),
		try("INVENTORY::_INVENTORY_CAN_VEHICLE_HAVE_INVENTORY", "h->b", h)))
	local x, y, z = G.pos(h)
	local a = math.rad(G.heading(h))
	for _, b in BONES do
		local ok, i = pcall(G.N, "ENTITY::_GET_INDEX_OF_ENTITY_BONE", "h,u32->i32", h, b[2])
		local where = ""
		if ok and i >= 0 then
			local pok, bx, by, bz = pcall(G.N, "ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", h, i)
			if pok then
				local dx, dy = bx - x, by - y
				where = string.format(", %.2f right, %.2f forward, %.2f up", dx * math.cos(a) + dy * math.sin(a),
					dy * math.cos(a) - dx * math.sin(a), bz - z)
			end
		end
		vise.log(string.format("[trunkprobe]   bone %s: %s%s", b[1], tostring(i), where))
	end
	local d = {}
	for i = 0, 15 do
		if try("VEHICLE::_DOES_VEHICLE_HAVE_DOOR", "h,i32->b", h, i) == "true" then table.insert(d, tostring(i)) end
	end
	vise.log("[trunkprobe]   doors by number: " .. table.concat(d, " "))
	local l = {}
	for _, i in d do table.insert(l, i .. "=" .. try("VEHICLE::GET_VEHICLE_INDIVIDUAL_DOOR_LOCK_STATUS", "h,i32->i32", h, tonumber(i))) end
	vise.log(string.format("[trunkprobe]   vehicle lock %s, door locks: %s; handle %s",
		try("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", h), table.concat(l, " "),
		(string.gsub(h, ".", function(ch) return string.format("%02x", string.byte(ch)) end))))
end)
vise.log("[trunkprobe] loaded")
