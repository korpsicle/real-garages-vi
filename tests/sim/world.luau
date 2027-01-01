-- A pretend game for the scripts to run in, offline: vehicles, slots and parts, a bank, a save, VISE's calls. Every call the
-- scripts make is written to the trace, so two versions of them can be compared (tests/sim/run.py). It says nothing about
-- how the real game behaves: only that nothing errors and that a refactor changed nothing.
--
-- run.py puts this in one file with the scripts, as MODULES (name -> function), SCRIPTS and SEED, TICKS, QUIET.

local unpack = table.unpack
local function fmt(v: any): string
	local t = type(v)
	if t == "number" then return if v == math.floor(v) and math.abs(v) < 1e15 then string.format("%d", v) else string.format("%.4f", v) end
	if t == "buffer" then return "buf" .. buffer.len(v) end
	if t == "function" then return "fn" end
	if t == "table" then
		local keys, out = {}, {}
		for k in v do table.insert(keys, k) end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		for _, k in keys do table.insert(out, tostring(k) .. "=" .. fmt(v[k])) end
		return "{" .. table.concat(out, ",") .. "}"
	end
	return tostring(v)
end

-- The trace: a running hash, and the lines themselves when asked for
local lines: { string } = {}
local total = 0
local muted = false -- (a check of something new: an older version it's compared with makes none of its calls)
local function trace(s: string)
	if muted then return end
	total += 1
	table.insert(lines, s)
	if #lines >= 2000 then print(table.concat(lines, "\n")); table.clear(lines) end
end
local errors: { [string]: number } = {}
local function note_error(s: string)
	errors[s] = (errors[s] or 0) + 1
end

-- Its own random numbers, apart from math.random (which the scripts use)
local rng = SEED * 7919 + 17
local function rnd(n: number): number
	rng = (rng * 1103515245 + 12345) % 2147483648
	return (rng // 65536) % n + 1
end
local function pick(list: { any }): any return list[rnd(#list)] end
math.randomseed(SEED)

local clock = 100.0
local world: any = { story = 100, next = 1, wanted = 0, hour = 12, minute = 0, paused = false, bank = 90000000, wallet = 4000, phone = false, fade = false }
local ents: { [string]: any } = {}
local order: { string } = {}
local NONE = string.rep("\0", 16)

local SLOTS = nil :: any
local function ent(model: string, x: number, y: number, z: number, h: number, pop: number): string
	local id = string.format("E%015d", world.next)
	world.next += 1
	ents[id] = { id = id, model = model, x = x, y = y, z = z, h = h, pop = pop, eng = 1.0, body = 1.0, parts = {}, stubborn = rnd(3) == 1 }
	-- fitted body parts (a Comet's), so a repair has something to refit
	for _, x in { 0x86DC1A2A, 0x547568B0, 0x67E3C6A3 } do if pop ~= 7 then ents[id].parts[SLOTS[x % #SLOTS + 1][1]] = x end end
	table.insert(order, id)
	return id
end
local me = ent("0x0000000000000001", 0, 0, 5, 0, 7)
local inside: string? = nil
local last: string? = nil

local function dist(e: any, x: number, y: number, z: number): number
	return math.sqrt((e.x - x) ^ 2 + (e.y - y) ^ 2 + (e.z - z) ^ 2)
end

local Data = nil :: any
local Models = nil :: any
local Versions = nil :: any

local heap: { [number]: buffer } = {}
local heap_at = 0x100000
local function alloc(b: buffer): number
	heap_at += 0x10000
	heap[heap_at] = b
	return heap_at
end
local function put_ptr(out: buffer, at: number)
	buffer.writeu32(out, 0, at % 4294967296)
	buffer.writeu32(out, 4, at // 4294967296)
end
local function put_array(out: buffer, list: { number })
	local b = buffer.create(0x28 + math.max(1, #list) * 4)
	buffer.writeu32(b, 0x08, #list)
	buffer.writeu32(b, 0x0C, #list + 4)
	for i, x in list do buffer.writeu32(b, 0x28 + (i - 1) * 4, x) end
	put_ptr(out, alloc(b))
end

local slot_of: { [number]: number } = {}
local function slot_for(item: number): number
	if slot_of[item] then return slot_of[item] end
	return SLOTS[item % #SLOTS + 1][1]
end
local stocked: { [number]: { number } } = {} -- a slot with real parts in it, for a visit that needs them
local function shop_parts(slot: number): { number }
	local out = {}
	if stocked[slot] then
		for _, item in stocked[slot] do slot_of[item] = slot; table.insert(out, item) end
		return out
	end
	if slot % 3 ~= 0 then
		for i = 1, slot % 5 + 1 do
			local item = (slot + i * 65537) % 4294967296
			slot_of[item] = slot
			table.insert(out, item)
		end
	end
	return out
end
local function by_slot(e: any): { number }
	local slots, out = {}, {}
	for s in e.parts do table.insert(slots, s) end
	table.sort(slots)
	for _, s in slots do table.insert(out, e.parts[s]) end
	return out
end

local kinds: { [string]: string } = {}
local function kind_of(model: string): string?
	if kinds[model] == nil then
		local m = Models[model]
		local c = if m then m[3] else ""
		kinds[model] = if c == "Boats" then "boat" elseif c == "Planes" then "plane"
			elseif c == "Helicopters" or (m and m[1] == "polmav") then "heli" elseif c == "Motorcycles & Bicycles" then "bike" else "land"
	end
	return kinds[model]
end

-- only for versions up to 0.20.0-beta.3, which searched with it (--update-from)
local function closest(x: number, y: number, z: number, r: number, model: any, flags: number): string
	local best, best_d = NONE, r
	for _, id in order do
		local e = ents[id]
		if e and id ~= me and id ~= inside and (model == 0 or e.model == model) then
			local k = kind_of(e.model)
			local ok = if k == "boat" then flags == 12294 elseif k == "plane" or k == "heli" then flags == 24646 else (flags == 70 or (flags == 0 and e.pop ~= 9))
			local d = dist(e, x, y, z)
			if ok and d <= best_d then best, best_d = id, d end
		end
	end
	return best
end

local function water(x: number, y: number): number?
	for _, p in { { -932, -2488 }, { 828, 1755 } } do
		if math.abs(x - p[1]) < 400 and math.abs(y - p[2]) < 400 and x % 90 > 12 then return 0.3 end
	end
	return nil
end
local function gone(id: string)
	if inside == id then inside = nil end
	if last == id then last = nil end
	ents[id] = nil
	local i = table.find(order, id)
	if i then table.remove(order, i) end
end

local loaded: { [string]: number } = {}
local cams, blips, waypoints = 0, 0, 0
local pressed_actions: { [number]: boolean } = {}
local N: { [string]: (...any) -> ...any } = {}
local function is(k: string) return function(m: string): boolean return kind_of(m) == k end end

N["STATS::STAT_ID_GET_FLOAT"] = function(_id, out)
	if world.story == nil then return false end
	buffer.writef32(out, 0, world.story)
	return true
end
N["ENTITY::DOES_ENTITY_EXIST"] = function(h) return ents[h] ~= nil end
N["PLAYER::PLAYER_PED_ID"] = function() return me end
N["ENTITY::GET_ENTITY_COORDS"] = function(h) local e = ents[h] or error("bad entity"); return e.x, e.y, e.z end
N["INTERIOR::GET_INTERIOR_FROM_ENTITY"] = function(_h) return world.interior or 0 end
N["ENTITY::GET_ENTITY_HEADING"] = function(h) return (ents[h] or error("bad entity")).h end
N["ENTITY::GET_ENTITY_MODEL"] = function(h) return (ents[h] or error("bad entity")).model end
N["PED::IS_PED_IN_ANY_VEHICLE"] = function() return inside ~= nil end
N["PED::GET_VEHICLE_PED_IS_USING"] = function() return inside or NONE end
N["PLAYER::GET_PLAYERS_LAST_VEHICLE"] = function() return last or NONE end
N["CAMERA::IS_SCREEN_FADED_OUT"] = function() return world.fade end
N["LOCALIZATION::GET_CURRENT_LANGUAGE"] = function() return LANG end
N["DLC::GET_IS_LOADING_SCREEN_ACTIVE"] = function() return false end
N["VEHICLE::GET_CLOSEST_VEHICLE"] = closest
-- the vehicle search: item sets, as the game hands them out. A set left behind is an error (the game has only so many).
local sets: { [number]: { string } }, set_n, items = {}, 0, {} :: { string }
world.open_sets = function(): number local n = 0; for _ in sets do n += 1 end; return n end
N["ITEMSETS::CREATE_ITEMSET"] = function() set_n += 1; sets[set_n] = {}; return set_n end
N["ITEMSETS::IS_ITEMSET_VALID"] = function(s) return sets[s] ~= nil end
N["ITEMSETS::DESTROY_ITEMSET"] = function(s) sets[s] = nil end
N["ITEMSETS::GET_ITEMSET_SIZE"] = function(s) return #sets[s] end
N["ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET"] = function(i, s)
	table.insert(items, sets[s][i + 1])
	return #items
end
N["MISC::_GET_PED_FROM_INDEXED_ITEM"] = function(i) return items[i] end
N["MISC::_GET_VEHICLE_FROM_INDEXED_ITEM"] = function(i) return items[i] end
N["ENTITY::_GET_ENTITIES_NEAR_POINT"] = function(x, y, z, r, s, kind)
	assert(kind == 1 or kind == 2 or kind == 3, "peds, vehicles or objects")
	if kind == 1 then
		if rnd(6) == 1 then table.insert(sets[s], me) end -- someone in the way now and then
		return #sets[s]
	end
	if kind == 3 then return 0 end
	for _, id in order do if id ~= me and dist(ents[id], x, y, z) <= r then table.insert(sets[s], id) end end
	return #sets[s]
end
N["PED::GET_PED_NEARBY_VEHICLES"] = function(_, out)
	local near, p = {}, ents[me]
	for _, id in order do if id ~= me and #near < 60 and dist(ents[id], p.x, p.y, p.z) < 60 then table.insert(near, id) end end
	local b = buffer.create(0x28 + math.max(1, #near) * 16)
	buffer.writeu32(b, 0x08, #near)
	buffer.writeu32(b, 0x10, 16)
	for i, id in near do buffer.writestring(b, 0x28 + (i - 1) * 16, id) end
	put_ptr(out, alloc(b))
end
N["DECORATOR::DECOR_EXIST_ON"] = function(h) return ents[h].game == true end
N["DECORATOR::DECOR_GET_BOOL"] = function(h) return ents[h].game == true end
N["ENTITY::GET_ENTITY_POPULATION_TYPE"] = function(h) return ents[h].pop end
N["VEHICLE::IS_VEHICLE_SEAT_FREE"] = function(h) return inside ~= h end
N["ENTITY::IS_ENTITY_ON_SCREEN"] = function(h) return (string.byte(h, 16) + math.floor(clock / 3)) % 3 == 0 end
N["ENTITY::GET_ENTITY_SPEED"] = function(h) return ents[h].speed or 0 end
local function delete(out: buffer)
	local h = buffer.readstring(out, 0, 16)
	local e = ents[h]
	if not e then return end
	e.asked = (e.asked or 0) + 1
	if (e.stubborn and e.asked < 3) or e.stuck or h == inside then return end
	gone(h)
end
N["ENTITY::DELETE_ENTITY"] = delete
N["VEHICLE::DELETE_VEHICLE"] = delete
N["ENTITY::SET_ENTITY_COORDS_NO_OFFSET"] = function(h, x, y, z) local e = ents[h]; e.x, e.y, e.z, e.up = x, y, z, true end
-- a moved car hangs where it was put until it's let go and its physics is woken (in game, 2026-12-25); e.asleep: that many more times
N["PHYSICS::ACTIVATE_PHYSICS"] = function(h)
	local e = ents[h]
	if e.frozen or not e.up then return end
	if (e.asleep or 0) > 0 then e.asleep -= 1; return end
	e.z, e.up = e.z - 1.3, nil
end
N["ENTITY::SET_ENTITY_HEADING"] = function(h, a) ents[h].h = a end
N["ENTITY::FREEZE_ENTITY_POSITION"] = function(h, on) (ents[h] or error("bad entity")).frozen = on end
N["WATER::GET_WATER_HEIGHT_NO_WAVES"] = function(x, y, _, out)
	local w = water(x, y)
	if w then buffer.writef32(out, 0, w) end
	return w ~= nil
end
N["MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD"] = function(x, y, z, out)
	if water(x, y) then return false end
	buffer.writef32(out, 0, z - 3)
	return true
end
N["MISC::GET_MODEL_DIMENSIONS"] = function(m, mn, mx)
	local k = kind_of(m)
	local l = if k == "boat" then 12 elseif k == "plane" then 15 elseif k == "heli" then 11 elseif string.byte(m, 6) % 16 == 4 then 12 elseif string.byte(m, 6) % 4 == 0 then 8.5 else 4.6
	buffer.writef32(mn, 0, -1); buffer.writef32(mn, 4, -l / 2); buffer.writef32(mn, 8, -0.6)
	buffer.writef32(mx, 0, 1); buffer.writef32(mx, 4, l / 2); buffer.writef32(mx, 8, 0.8)
end
N["VEHICLE::IS_THIS_MODEL_A_HELI"] = is("heli")
N["VEHICLE::IS_THIS_MODEL_A_PLANE"] = is("plane")
N["VEHICLE::IS_THIS_MODEL_A_BOAT"] = is("boat")
N["VEHICLE::IS_THIS_MODEL_A_BIKE"] = is("bike")
N["VEHICLE::DOES_VEHICLE_HAVE_WEAPONS"] = function(h) return kind_of(ents[h].model) == "plane" end
N["VEHICLE::GET_VEHICLE_ENGINE_HEALTH"] = function(h) return ents[h].eng end
N["VEHICLE::GET_VEHICLE_BODY_HEALTH"] = function(h) return ents[h].body end
N["VEHICLE::IS_VEHICLE_DRIVEABLE"] = function(h) return ents[h].eng > 0 end
N["VEHICLE::SET_VEHICLE_ENGINE_HEALTH"] = function(h, v) ents[h].eng = v end
N["VEHICLE::SET_VEHICLE_BODY_HEALTH"] = function(h, v) ents[h].body = v end
N["CLOCK::GET_CLOCK_HOURS"] = function() return world.hour end
N["CLOCK::GET_CLOCK_MINUTES"] = function() return world.minute end
N["PATH::IS_POINT_ON_ROAD"] = function(x, y) return y > -4000 and x % 100 < 9 end
N["PATH::_IS_POINT_NEAR_ROAD"] = function(x) return x % 100 < 20 end
-- the game's search for a place to leave a vehicle: sometimes nothing, sometimes no answer, else spots around the point asked about
local roads: { [number]: any } = {}
local road_n = 0
N["PATH::_CREATE_ROAD_SPAWN_SEARCH"] = function(b)
	assert(buffer.len(b) >= 0xB6 and buffer.readi32(b, 0) == -1, "a road search as the game's scripts fill it in")
	if rnd(12) == 1 then return 0 end
	road_n += 1
	roads[road_n] = { x = buffer.readf32(b, 0x10), y = buffer.readf32(b, 0x14), z = buffer.readf32(b, 0x18), r = buffer.readf32(b, 0x24),
		wait = if rnd(20) == 1 then 1e9 else rnd(4), n = if rnd(3) == 1 then 0 else rnd(100) }
	return road_n
end
N["PATH::_IS_ROAD_SPAWN_SEARCH_COMPLETE"] = function(id)
	local a = roads[id]
	if not a then return true end
	a.wait -= 1
	return a.wait <= 0
end
N["PATH::_GET_ROAD_SPAWN_SEARCH_RESULTS"] = function(id, out)
	local a = roads[id]
	if not a or a.n == 0 then return false end
	local b = buffer.create(0x28 + a.n * 80)
	buffer.writeu32(b, 0x08, a.n)
	buffer.writeu32(b, 0x0C, a.n)
	buffer.writeu32(b, 0x10, 80)
	for i = 0, a.n - 1 do
		local o, h, d = 0x28 + i * 80, rnd(628) / 100, rnd(math.max(1, math.floor(a.r)))
		buffer.writef32(b, o, a.x + math.cos(h) * d); buffer.writef32(b, o + 4, a.y + math.sin(h) * d); buffer.writef32(b, o + 8, a.z + rnd(5) - 3)
		buffer.writef32(b, o + 0x10, math.cos(h)); buffer.writef32(b, o + 0x14, math.sin(h)); buffer.writef32(b, o + 0x30, d * 1.2)
	end
	put_ptr(out, alloc(b))
	return true
end
N["PATH::_CLEAR_ROAD_SPAWN_SEARCH"] = function(id) roads[id] = nil end
N["PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING"] = function(x, y, z, h, p, a)
	if rnd(5) == 1 then return false end
	buffer.writef32(p, 0, x + math.cos(h) * 4); buffer.writef32(p, 4, y + math.sin(h) * 4); buffer.writef32(p, 8, z); buffer.writef32(a, 0, math.deg(h))
	return true
end
N["ENTITY::WOULD_ENTITY_BE_OCCLUDED"] = function() return rnd(3) > 1 end
N["ENTITY::GET_ENTITY_VELOCITY"] = function(h) return 0, ents[h].speed or 0, 0 end
N["PATH::NAVMESH_REQUEST_PATH"] = function() return rnd(6) - 1 end
N["PATH::_NAVMESH_REQUESTED_PATH_QUERY_STATUS"] = function() return rnd(3) - 1 end
N["PATH::_NAVMESH_REQUESTED_PATH_WAYPOINTS_FOUND"] = function() return rnd(4) > 1 end
N["PATH::_NAVMESH_CLEAR_REQUESTED_PATH"] = function() return true end
N["PLAYER::GET_PLAYER_WANTED_LEVEL"] = function() return world.wanted end
N["PLAYER::PLAYER_ID"] = function() return 0 end
N["MAP::BLIP_ADD_FOR_COORDS"] = function() blips += 1; return blips end
N["MAP::SET_BLIP_COORDS"] = function() return true end
N["STREAMING::IS_MODEL_VALID"] = function(m) return m ~= "0x00000000DEADBEEF" or rnd(4) > 1 end -- (its mod is gone now and then)
N["STREAMING::HAS_MODEL_LOADED"] = function(m) loaded[m] = (loaded[m] or 0) + 1; return loaded[m] > 2 end
N["VISE::_CREATE_VEHICLE"] = function(m, x, y, z, h)
	if rnd(12) == 1 then return 0 elseif rnd(40) == 1 then return -3 end
	if rnd(30) > 1 then ent(m, x, y, z, h, 9) end
	return 1
end
N["VISE::_ADD_CASH"] = function(where, n)
	if where == 0x545AA73A then world.bank += n; return world.bank end
	world.wallet = math.max(0, world.wallet + n)
	return world.wallet
end
N["VISE::_BANK_DEBIT"] = function(n) if rnd(15) == 1 then return -1 end; world.bank -= n; return n end
N["VISE::_BANK_CREDIT"] = function(n) if rnd(4) == 1 then return -1 end; world.bank += n; return n end
N["VISE::_GET_TEXT_LABEL"] = function() return 0 end
-- VISE shows 16 messages of a conversation. One more and the newest is there twice, in the place of the one before it.
local thread_n = 0
N["VISE::_SMS_SEND"] = function()
	thread_n += 1
	if thread_n > 16 then note_error("a text added to a full conversation: the phone shows it twice") end
	return 1
end
N["VISE::_SMS_CLEAR_THREAD"] = function() thread_n = 0; return true end
N["VISE::_SMS_POLL_REPLY"] = function() return if rnd(60) == 1 then 1 else 0, 0 end
N["VISE::_PHONE_NOTIFY"] = function() return if rnd(6) == 1 then 0 else 5 end
N["CAMERA::CREATE_CAMERA_WITH_PARAMS"] = function() cams += 1; return if rnd(25) == 1 then 0 else cams end
N["CAMERA::GET_GAMEPLAY_CAM_FOV"] = function() return 50 end
N["CAMERA::GET_GAMEPLAY_CAM_COORD"] = function() local e = ents[me]; return e.x, e.y - 4, e.z + 2 end
N["VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS"] = function() return 1 end
N["VEHICLE::_DOES_VEHICLE_HAVE_DOOR"] = function() return true end
N["ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME"] = function(_, b) return if b % 5 == 0 then -1 else b % 40 end
N["ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE"] = function(h, b) local e = ents[h]; return e.x + b % 3 - 1, e.y + b % 4 - 2, e.z + 0.3 end
-- the driver, and whether he can be seen: Rafi's camera inside the car hides him (the count: that it was tried at all)
local unseen: { [string]: boolean } = {}
local went_inside = 0
N["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(h, seat) return if h == inside and seat == -1 then me else NONE end
N["ENTITY::IS_ENTITY_VISIBLE"] = function(h) return not unseen[h] end
N["ENTITY::SET_ENTITY_VISIBLE"] = function(h, on)
	if not on then went_inside += 1 end
	unseen[h] = if on then nil else true
end
N["PED::SET_PED_INTO_VEHICLE"] = function(_, v) inside, last = v, v end
N["PAD::IS_CONTROL_PRESSED"] = function(_, c) return pressed_actions[c] == true end
N["MISC::_GET_PAUSE_STATE_FLAGS"] = function() return world.paused end
N["ENTITY::PIN_CLOSEST_MAP_ENTITY"] = function() return 77 end
N["ENTITY::IS_MAP_ENTITY_PINNED"] = function() return true end
N["ENTITY::_GET_PINNED_MAP_ENTITY"] = function() return me end
N["OBJECT::_GET_DOOR_FROM_ENTITY"] = function() return "0x00000000000000D0" end
N["OBJECT::_GET_DOOR_OPEN_RATIO"] = function() return if rnd(3) == 1 then 0.0 else 1.0 end
N["VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE"] = function(h) local m = Models[ents[h].model]; return m ~= nil and m[3] == "Emergency & Military" end
N["0xAC7E989CA0303B7A"] = slot_for
N["VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE"] = function(h, s) return ents[h].parts[s] or s end
N["VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE"] = function(h, x) if x % 11 ~= 0 then ents[h].parts[slot_for(x)] = x end end
N["VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE"] = function(h, x) local p = ents[h].parts; local s = slot_for(x); if p[s] == x then p[s] = nil end end
N["VEHICLE::_GET_MOD_ITEMS_ON_VEHICLE"] = function(h, out) put_array(out, by_slot(ents[h])) end
N["VEHICLE::_GET_MOD_SLOTS_FOR_VEHICLE"] = function(_, out) put_array(out, { SLOTS[1][1], SLOTS[2][1], 0x5FBD8E4D, 0xAABBCCDD,
	0x805D8F10, 0x07BE9004, 0xEFB569F5, 0x170C3D78, 0xA239AC32 }) end
N["VEHICLE::_GET_MOD_ITEMS_FOR_SLOT"] = function(_, s, _, out) put_array(out, shop_parts(s)) end
local function apply_preset(h: string, p: number)
	local e = ents[h]
	for i = 1, 12 do
		local x = (p + i * 7919) % 4294967296
		e.parts[slot_for(x)] = x
	end
	local m = Models[e.model]
	local v = if m then Versions.get(string.lower(m[1])) else nil
	if v and v.f[p] and p % 4 ~= 0 then for _, x in v.f[p] do e.parts[slot_for(x)] = x end end
	if p % 3 == 0 then e.parts[0x8C570222] = 0x8BC8BE8D; slot_of[0x8BC8BE8D] = 0x8C570222 end
end
N["VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH"] = apply_preset

local counts: { [string]: number } = {}
local function native(name: string, sig: string, ...: any): ...any
	counts[name] = (counts[name] or 0) + 1
	local args = {}
	for i = 1, select("#", ...) do table.insert(args, fmt((select(i, ...)))) end
	trace(name .. "(" .. table.concat(args, ",") .. ")")
	local f = N[name]
	local h = ...
	if f and type(h) == "string" and #h == 16 and h ~= me and not ents[h] and string.sub(sig, 1, 1) == "h" then f = nil end
	if f then
		local out = table.pack(f(...))
		if out.n > 0 then return unpack(out, 1, out.n) end
	end
	local ret = string.match(sig, "%->(.*)$")
	if ret == "" or ret == nil then return end
	if ret == "b" then return false elseif ret == "h" then return NONE elseif ret == "v3" then return 0, 0, 0
	elseif ret == "u64" then return "0x0000000000000000" end
	return 0
end

-- VISE -----------------------------------------------------------------------------------------------------------
local listeners: { [string]: { (any) -> () } } = {}
local later: { () -> () } = {}
local plugin = { keeps = SEED % 2 == 0, armor = SEED % 3 == 0, free = SEED % 7 == 0, times = ({ 1, 0.5, 1, 2.5 })[SEED % 4 + 1], host = SEED % 5 ~= 0, chat = SEED % 4 ~= 0, kit = SEED % 6 ~= 0 }
local function emit(name: string, p: any)
	for _, f in listeners[name] or {} do
		local ok, err = pcall(f, p)
		if not ok then note_error("listener " .. name .. ": " .. tostring(err)) end
	end
end
local replies = 0
local function from_script(name: string, p: any)
	trace("emit " .. name .. " " .. fmt(p))
	if name == "rgvi_phone.reply" then replies += 1 end
	if name == "rgvi.loadout.hello" and clock > 103 then
		table.insert(later, function() emit("rgvi.loadout.ready", { version = "2.3.0", on = true, keeps = plugin.keeps, armored_vehicles = plugin.armor, everything_free = plugin.free, price_multiplier = plugin.times })
			emit("rgvi.vehicles", { at = 1, of = 1, list = { { file = "simcar.ini", model = "simcar", name = "Simulated 100%", category = "Muscle", price = "750", pic = true, trunk_loadout = if SEED % 4 == 1 then "no" else "", trunk_loot_visible = if SEED % 2 == 0 then "no" else "" },
				{ file = "bad.ini", model = "simcar", name = "", price = "x" } } }) end)
	elseif name == "rgvi.story.ask" then
		-- the story changes for good late in some runs: a new game
		local id = if SEED % 3 == 1 and clock > 320 then "00000000DEADBEEF" elseif clock < 110 then "0000000000000000" else "1234567800000001"
		table.insert(later, function() emit("rgvi.story", { id = id }) end)
	elseif name == "rgvi.plate" then
		table.insert(later, function() emit("rgvi.plate.done", { car = p.car, result = if #p.text > 7 then 0 else 1 }) end)
	elseif name == "rgvi.plate.ask" then
		table.insert(later, function() emit("rgvi.plate.text", { car = p.car, shown = "MARV 01", kept = "MARV 01" }) end)
	elseif name == "rgvi.jammer.hello" then
		table.insert(later, function() emit("rgvi.jammer.ready", { version = "1.0.0" }) end)
	elseif name == "rgvi.perf.hello" then
		table.insert(later, function() emit("rgvi.perf.ready", { version = "1.0.0", on = true }) end)
	elseif name == "rgvi.perf.ask" then
		-- numbers that change from one ask to the next, now and then none
		local n = p.id
		table.insert(later, function()
			if n % 11 == 0 then emit("rgvi.perf.done", { id = n, ok = false }); return end
			local function six(k: number): { number } return { 500 + k, 780 + k, 710 - k, 640 + k, 900, 0.3 } end
			emit("rgvi.perf.done", { id = n, ok = true, now = six(n % 7), off = six(n % 5), stock = six(0), stock_off = if n % 2 == 0 then six(0) else nil })
		end)
	elseif name == "rgvi_phone.to_host" and plugin.host then
		table.insert(later, function() emit("rgvi_phone.host", { t = "apps", list = { { id = "sunshine" } } }) end)
	elseif name == "rgvi.create.preset" then
		table.insert(later, function()
			local r = rnd(8)
			if r > 2 then
				-- the model the preset is of, as the game does
				local ver, model = tonumber(p.preset, 16) :: number, ents[last or me].model
				for m, info in Models do
					if info[1] == "tempesta" or info[1] == "stanier" or info[1] == "buffalo" or info[1] == "polmav" then
						local v = Versions.get(info[1])
						if v and table.find(v.p, ver) then model = m end
					end
				end
				local w = ent(model, p.x, p.y, p.z, p.h, 9)
				apply_preset(w, ver)
			end
			emit("rgvi.create.done", { result = if r == 1 then 0 elseif r == 2 then -1 else 1, preset = p.preset })
		end)
	elseif name == "rgvi.delete" then
		local h = string.gsub(p.car, "%x%x", function(x) return string.char(tonumber(x, 16) :: number) end)
		table.insert(later, function() if ents[h] and rnd(3) > 1 and not ents[h].stuck then gone(h) end end)
	end
	emit(name, p)
end

local save: { gen: number?, text: string?, blobs: { [string]: string } } = { blobs = {} } -- text: the ledger's blob
local saves: { { [string]: string } } = {}
local function load_blobs(b: { [string]: string }) save.blobs = table.clone(b); save.text = b["Real Garages VI"] end
local storage: { [string]: { [string]: any } } = {}
local function clone(v: any): any
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in v do out[k] = clone(x) end
	return out
end
local exports: { [string]: (...any) -> ...any } = {}
local pads: { [string]: boolean } = {}
local keys: { [number]: boolean } = {}
local axes: { [string]: number } = {}

local function joaat(name: string): number
	local h = 0
	for i = 1, #name do
		h = bit32.band(h + string.byte(string.lower(name), i), 0xFFFFFFFF)
		h = bit32.band(h + bit32.lshift(h, 10), 0xFFFFFFFF)
		h = bit32.bxor(h, bit32.rshift(h, 6))
	end
	h = bit32.band(h + bit32.lshift(h, 3), 0xFFFFFFFF)
	h = bit32.bxor(h, bit32.rshift(h, 11))
	return bit32.band(h + bit32.lshift(h, 15), 0xFFFFFFFF)
end

local function traced(name: string, result: any): (...any) -> ...any
	return function(...)
		local a = {}
		for i = 1, select("#", ...) do table.insert(a, fmt((select(i, ...)))) end
		trace(name .. "(" .. table.concat(a, ",") .. ")")
		if type(result) == "function" then return result(...) end
		return result
	end
end

local ui_id = 1000
local GAME_UI = { update = function() end, remove_blip = traced("ui.remove_blip"), close_all = traced("ui.close_all"),
	map = { sprite = traced("ui.sprite", 5), style = traced("ui.style", function() ui_id += 1; return if SEED % 5 == 1 then nil else ui_id end) },
	blip = traced("ui.blip", function() ui_id += 1; return ui_id end) }
local kit_frames, kit_pieces, kit_texts, kit_worst, kit_worst_n = 0, 0, {} :: { string }, "", 390
local asked_letters: { [string]: boolean }, unasked = {}, {} :: { [string]: string } -- past plain English: asked VISE for, and drawn without
local function each_letter(s: string, f: (string) -> ()) for c in string.gmatch(s, "[\194-\244][\128-\191]+") do f(c) end end
local function kit_piece(name: string, many: ((any) -> number)?): any
	local f = traced(name)
	return function(...)
		kit_pieces += if many then many((...)) else 1
		if name == "kit.text" then
			local shown: string = (...)
			table.insert(kit_texts, shown)
			each_letter(shown, function(c) if not asked_letters[c] and not unasked[c] then unasked[c] = shown end end)
		end
		return f(...)
	end
end
local function letters(s: string): number local _, others = string.gsub(s, "[ \128-\191]", ""); return #s - others end -- (an accented one is two bytes)
-- without the game's own button pictures the kit builds a button from pieces: a disc 2 and its letters, a pill 14 and its letters (2026-12-26)
local BUTTON_COST: { [string]: number } = { btn_a = 3, btn_b = 3, btn_rs = 4, btn_lt = 16, btn_rt = 16 }
local KIT = { GAME = {}, need_text = function(s) each_letter(s, function(c) asked_letters[c] = true end); return true end, height = function() return 1080 end, width = function() return 1920 end, font_source = function() return if kit_frames > 30 then "game" else "kit" end,
	cap_size = function(c) return c * 1.4 end, rect = kit_piece("kit.rect"), line = kit_piece("kit.line"), text = kit_piece("kit.text", letters),
	measure = function(s, z) return #s * z * 0.5 end, line_height = function(z) return z * 1.2 end, shape = kit_piece("kit.shape"),
	button_size = function(_, z) return z, z end, icon = kit_piece("kit.icon", function(name) return BUTTON_COST[name] or 1 end), icon_size = function() return nil end, count = function() return kit_pieces end,
	backend = function() return if kit_frames < 3 then nil else "game" end,
	begin_frame = function() kit_frames += 1; kit_pieces = 0; table.clear(kit_texts) end,
	end_frame = function()
		if not OLD_MODULES and kit_pieces > 390 then note_error(string.format("Rafi's menu drew %d pieces, 390 fit", kit_pieces)) end
		if not OLD_MODULES and kit_pieces > kit_worst_n then kit_worst_n, kit_worst = kit_pieces, table.concat(kit_texts, " | ") end
	end }

local on_old = OLD_MODULES ~= nil -- (run.py --update-from) the scripts of the version before the update
local scripts: { any } = {}
local function make_script(name: string): any
	storage[name] = storage[name] or {}
	local self: any = { name = name, ticks = {}, unload = {}, hud = {} }
	local store = storage[name]
	local vise: any
	vise = {
		log = function(s) trace("log " .. tostring(s)); for _, w in { "tick", "call", "messages", "loadout", "sky", "shop", "bay", "jammer", "trip", "game" } do if string.find(s, w .. " failed", 1, true) then note_error(s) end end
			if string.find(s, "couldn't answer", 1, true) or string.find(s, "error: ", 1, true) then note_error(s) end end,
		joaat = joaat, mm3_64 = function(s) return if s == "simcar" then "0x00000000DEADBEEF" else "mm3:" .. s end, version = function() return { abi_minor = 8 } end,
		on_tick = function(f) table.insert(self.ticks, f) end, on_unload = function(f) table.insert(self.unload, f) end,
		time = { clock = function() return clock end },
		native = { call = native, available = function() return true end, handle_valid = function(h) return type(h) == "string" and #h == 16 and h ~= NONE end,
			resolve = function(n) if not plugin.chat and string.find(n, "_SMS_", 1, true) then return nil end; return n end },
		memory = { read = function(at, len)
			local b = heap[at]
			local off = 0
			if not b then b, off = heap[at - 0x28], 0x28 end
			if not b then return nil end
			local out = buffer.create(len)
			buffer.copy(out, 0, b, off, math.min(len, buffer.len(b) - off))
			return out
		end },
		storage = { get = function(k) return clone(store[k]) end, set = function(k, v) trace("store " .. k .. " " .. fmt(v)); store[k] = clone(v) end,
			delete = function(k) trace("unstore " .. k); store[k] = nil end, remove = function(k) trace("unstore " .. k); store[k] = nil end,
			keys = function() local out = {}; for k in store do table.insert(out, k) end; table.sort(out); return out end },
		events = { on = function(n, f)
			listeners[n] = listeners[n] or {}
			table.insert(listeners[n], f)
			table.insert(self.unload, function() local i = table.find(listeners[n], f); if i then table.remove(listeners[n], i) end end)
		end, emit = from_script },
		exports = { provide = function(n, f) exports[n] = f end, revoke = function(n) exports[n] = nil end, has = function(n) return exports[n] ~= nil end,
			call = function(n, ...)
				trace("call " .. n)
				local r = table.pack(exports[n](...)) -- copies, as between two real scripts
				return table.unpack(clone(r), 1, r.n)
			end },
		input = { pad_axis = function(a) return axes[a] or 0 end, is_key_down = function(k) return keys[k] == true end, just_pressed = function(k) return keys[k] == true end,
			pad_is_down = function(b) return pads[b] == true end, pad_just_pressed = function(b) return pads[b] == true end },
		ui = { available = function() return true end, on_hud = function(f) table.insert(self.hud, f) end, viewport_size = function() return 1920, 1080 end,
			load_font = function() return 1 end, draw_rect = traced("ui.rect"), draw_line = traced("ui.line"), draw_text = traced("ui.text"),
			measure_text = function(s) return #s * 9, 18 end },
		gameui = { available = function() return true end, notice = traced("notice", 3), picture_load = traced("picture", "0xAA"), picture_release = traced("unpicture"),
			texture_set = function() return true end, texture_set_release = traced("untexture"),
			save_get = function(name)
				if save.taken then return false, "out_of_memory" end
				if save.unreached then return false, "unavailable" end
				if save.refuse then return save.gen, nil, "not_read" end
				return save.gen, save.blobs[name]
			end,
			save_set = function(name, g, text)
				trace("save " .. g .. " " .. name .. " " .. (if string.sub(text, 1, 7) == "RGVI 1\n" then text else #text .. " bytes"))
				if #text > 4096 then note_error("a blob of " .. #text .. " bytes") end
				if save.taken then return false, "out_of_memory" end
				if save.refuse then return false, "not_found" end
				save.blobs[name] = text
				if name == "Real Garages VI" then save.text = text end
				return true
			end,
			phone = { is_open = function() return world.phone end, app_dot = function() end, contact_add = traced("contact_add", 9), contact_remove = traced("contact_remove"),
				contact_poll = function() return nil end } },
	}
	local cache: { [string]: any } = { game_ui = GAME_UI }
	if plugin.kit then cache.ui_kit_draw = KIT end
	local function req(n: string): any
		if cache[n] == nil then
			local f = (if on_old then OLD_MODULES else MODULES)[n] or MODULES[n] or error("no module " .. n)
			cache[n] = f(vise, req)
		end
		return cache[n]
	end
	self.req = req
	local run = (if on_old then OLD_SCRIPTS else SCRIPTS)[name]
	if run then run(vise, req) end -- (up to 0.9.0 there was no Rafi's Garage)
	return self
end

-- whether v is (or has in it) one of the mod's own lines, in the language it speaks now
local function says(v: any, english: string): boolean
	local mine = if (OLD_MODULES or MODULES)["real_garages_lang"] then scripts[1].req("real_garages_lang").t(english) else english
	return string.find(tostring(v), mine, 1, true) ~= nil
end
local missed: { [string]: boolean } = {} -- (run.py --lang) texts there are no words for
local function start()
	scripts = {}
	for _, n in { "real_garages", "real_garages_garage" } do table.insert(scripts, make_script(n)) end
	Data = Data or scripts[1].req("real_garages_data")
	Models = Models or scripts[1].req("real_garages_models")
	SLOTS = SLOTS or scripts[1].req("real_garages_slots")
	Versions = Versions or scripts[1].req("real_garages_versionlist")
	if LANG ~= 0x08659ED8 then for _, s in scripts do s.req("real_garages_lang").missed = missed end end
end
local function stop(why: string)
	trace("== unload " .. why)
	for _, s in scripts do
		for _, f in s.unload do
			local ok, err = pcall(f, why)
			if not ok then note_error("unload: " .. tostring(err)) end
		end
	end
end

local SCAN_MAX, most_scanned = 40000, 0 -- characters gone through by gsub, match and the like in one frame (run.py); the rest is for loops and calls
local function tick(dt: number)
	clock += dt
	local now = later
	later = {}
	for _, f in now do f() end
	for _, s in scripts do
		for _, f in s.ticks do
			SCANNED = 0
			local ok, err = pcall(f, dt)
			if not ok then note_error("tick: " .. tostring(err)) end
			most_scanned = math.max(most_scanned, SCANNED)
			if SCANNED > SCAN_MAX then note_error("one frame scanned over " .. SCAN_MAX .. " characters: VISE stops a script at 120,000 steps") end
		end
		for _, f in s.hud do
			local ok, err = pcall(f)
			if not ok then note_error("hud: " .. tostring(err)) end
		end
	end
	local p = ents[me]
	if inside and ents[inside] then
		local e = ents[inside]
		p.x, p.y, p.z, p.h = e.x, e.y, e.z, e.h
	end
	if heap_at > 0x8000000 then heap_at = 0x100000; table.clear(heap) end
end

-- What the pretend player does --------------------------------------------------------------------------------
local model_list: { string } = {}
local function init_models()
	for m, info in Models do
		if table.find({ "zorrusso", "mule", "torlan", "lazer", "valkyrie", "tempesta", "stanier", "zombieb", "maverick", "granger", "polmav", "buffalo" }, info[1]) then table.insert(model_list, m) end
	end
	table.sort(model_list)
	table.insert(model_list, "0x00000000DEADBEEF") -- one nobody knows
end

local function go(x: number, y: number, z: number, h: number?)
	local e = ents[inside or me]
	e.x, e.y, e.z, e.h = x + (rnd(5) - 3) * 0.3, y, z, h or e.h
	ents[me].x, ents[me].y, ents[me].z = e.x, e.y, e.z
end
local function call(fn: string, a: any, b: any?, c: any?, d: any?, e: any?)
	trace("== app " .. fn .. " " .. tostring(a))
	emit(if on_old and not listeners["rgvi_phone.call"] then "phone_kit.call" else "rgvi_phone.call", { id = clock, app = if string.sub(fn, 1, 8) == "ssr.dev_" then "ssr-dev" else "sunshine", fn = fn, args = { a, b, c, d, e } })
end
local function my_slot(): (any, { number })
	local lot = pick(Data.lots)
	return lot, pick(lot.slots)
end
local function nearest(): string?
	local p, best, best_d = ents[me], nil, 30
	for _, id in order do
		if id ~= me and ents[id] then
			local d = dist(ents[id], p.x, p.y, p.z)
			if d < best_d then best, best_d = id, d end
		end
	end
	return best
end
local wait_t = 0 -- ticks the player stands by, so that what was started finishes
local function my_cars(): { number }
	local out = {}
	for id in string.gmatch(save.text or "", "\ncar (%d+)") do table.insert(out, tonumber(id) :: number) end
	if string.sub(save.text or "", 1, 7) == "RGVI 2\n" then
		local s = scripts[1].req("real_garages_live").state
		for _, c in (if s then s.cars else {}) do table.insert(out, c.id) end
	end
	return out
end
local function car_id(): number
	local ids = my_cars()
	return if #ids > 0 and rnd(12) > 1 then pick(ids) else 99
end
-- near a vehicle of ours, wherever it stands
local function visit()
	local list = {}
	for _, id in order do if ents[id].pop == 9 or ents[id].mine then table.insert(list, id) end end
	if #list == 0 then return end
	inside = nil
	local e = ents[pick(list)]
	go(e.x + 6, e.y, e.z)
end
local function enter(id: string?)
	if id and ents[id] then
		if ents[id].pop == 9 then ents[id].mine = true end
		inside, last = id, id
		ents[id].pop = 8
	end
end

local function act()
	local r = rnd(56)
	if r > 50 then
		-- a vehicle of ours hurt or wrecked where it stands, and Sunshine asked for it from there or from afar
		visit()
		local id = nearest()
		if id then ents[id].eng, ents[id].body = pick({ 0, 0.6 }), pick({ 0, 0.5 }) end
		if rnd(3) == 1 then go(rnd(30) * 100 - 1500 + 3, rnd(2000), 5) end
		world.wanted = 0
		call("ssr.deliver", car_id())
		wait_t = 90
		return
	elseif r > 46 then visit(); return
	elseif r > 44 then wait_t = 220; return
	elseif r > 40 then return end
	if r <= 4 then local _, s = my_slot(); go(s[1], s[2], s[3], s[4])
	elseif r <= 6 then local _, s = my_slot(); go(s[1] + 30, s[2] + 20, s[3])
	elseif r == 7 then go(rnd(30) * 100 - 1500, rnd(4000) - 2000, 5)
	elseif r <= 11 then
		if inside then inside = nil end
		local p = ents[me]
		enter(ent(pick(model_list), p.x, p.y, p.z, p.h, 8))
		if rnd(4) == 1 then ents[inside :: string].parts[0x8C570222] = 0xBCD8A25F; slot_of[0xBCD8A25F] = 0x8C570222 end
		if rnd(6) == 1 then ents[inside :: string].game = true end
		if rnd(3) == 1 then
			local e = ents[inside :: string]
			local m = Models[e.model]
			local v = if m then Versions.get(string.lower(m[1])) else nil
			if v then apply_preset(e.id, pick(v.p)) end
		end
	elseif r <= 13 then inside = nil; ents[me].x += 4
	elseif r <= 15 then enter(nearest())
	elseif r == 16 then local e = ents[inside or nearest() or me]; if e.id ~= me then e.eng, e.body = 0.5, 0.4 end
	elseif r == 17 then local id = nearest(); if id then ents[id].eng, ents[id].body = 0, 0 end
	elseif r <= 20 then call("ssr.register")
	elseif r == 21 then call("ssr.form_llc")
	elseif r <= 23 then call("ssr.buy_lot", pick(Data.lots).id)
	elseif r <= 26 then call("ssr.deliver", car_id())
	elseif r == 27 then call(pick({ "ssr.gps", "ssr.gps" }), car_id())
	elseif r == 28 and rnd(3) == 1 then call("ssr.add_scuba", car_id())
	elseif r == 28 and rnd(2) == 1 then local id = car_id(); call("ssr.moves", id); call("ssr.move", id, pick(Data.lots).id, rnd(6))
	elseif r == 28 then call("ssr.gps_lot", pick(Data.lots).id)
	elseif r == 29 then call(if rnd(3) == 1 then "ssr.unregister" else "ssr.read_all", car_id())
	elseif r == 30 and rnd(2) == 1 then call("ssr.set_texts", pick({ "all", "all", "some", "none", "what" }))
	elseif r == 30 then call("ssr.hire_driver")
	elseif r <= 32 then call("ssr.status")
	elseif r == 33 then
		call(pick({ "ssr.dev_hide", "ssr.dev_mark", "ssr.dev_near", "ssr.dev_add_slot", "ssr.dev_reset_slots", "ssr.dev_bay_reset", "ssr.dev_replay_msgs", "ssr.dev_fire_driver", "ssr.dev_tools", "ssr.dev_nothing", "ssr.nothing" }))
	elseif r == 34 then
		local _, s = my_slot()
		ent(pick(model_list), s[1] + 1, s[2], s[3], 0, pick({ 6, 8 })) -- a street car on a space
	elseif r == 35 then
		-- the game puts a copy beside your car, or clears one
		local id = nearest()
		if id and rnd(2) == 1 then local e = ents[id]; local c = ent(e.model, e.x + 5, e.y, e.z, e.h, 8); ents[c].parts = table.clone(e.parts)
		elseif id and id ~= inside then gone(id) end
	elseif r == 36 then world.wanted = if rnd(3) == 1 then 2 else 0
	elseif r == 37 then world.hour = rnd(24) - 1; world.phone = rnd(3) == 1; axes.RY = if rnd(2) == 1 then 0.6 else 0
	elseif r == 38 then
		if save.text then table.insert(saves, table.clone(save.blobs)) end
		if rnd(3) == 1 then
			-- a save is loaded: a new world, without what the scripts made
			trace("== load")
			for _, id in table.clone(order) do if id ~= me and rnd(3) > 1 then gone(id) end end
			if #saves > 0 and rnd(4) > 1 then load_blobs(pick(saves)) end
			save.gen = (save.gen :: number) + 1
		end
	elseif r == 39 then
		if rnd(3) == 1 then emit("phone_kit.host", { t = "apps", list = { { id = "sunshine" } } }) end
		if rnd(3) == 1 then stop("reload"); start() end
	else
		-- to Rafi's, in something
		if not inside then visit(); enter(nearest()) end
		if not inside or rnd(4) == 1 then local p = ents[me]; enter(ent(pick(model_list), p.x, p.y, p.z, 0, 8)) end
		local d = if Data.garage and Data.garage.door then Data.garage.door else { x = 0, y = 0, z = 0 }
		go(d.x, d.y + 2, d.z, math.pi)
	end
end

local function in_shop(): boolean
	return type(storage.real_garages_garage.shop_open) == "table"
end
local function let_go()
	table.clear(keys); table.clear(pads); table.clear(axes); table.clear(pressed_actions)
	world.paused = false
end
local function wait(n: number, dt: number?) for _ = 1, n do tick(dt or 0.12) end end
local function tap(vk: number, n: number?)
	for _ = 1, n or 1 do
		if not in_shop() then return end
		keys[vk] = true; tick(0.05); keys[vk] = nil; tick(0.05)
	end
end
local DOWN, UP, ENTER, BACK = 0x28, 0x26, 0x0D, 0x08

-- A visit to Rafi's: a page, a row, a look at what's there, perhaps bought; then out, one way or another
local function rafi(pages: number)
	do -- a page numbers its nameless parts as it opens; one with a size is still called by its size (2026-12-26)
		local Names = scripts[2].req("real_garages_shop_names")
		Names.preset_label[0x36061667] = "Ride Height 1"
		if Names.part_name(0x36061667) ~= "Lower 11.8 in" then note_error("a ride height is called " .. Names.part_name(0x36061667)) end
	end
	if not (Data.garage and Data.garage.door) then return end -- an old version, before there was a door
	world.wanted, world.fade = 0, false
	local d = Data.garage.door
	go(d.x, d.y + 30, d.z, math.pi)
	wait(12)
	for m = 18, 4, -1 do go(d.x, d.y + m + 0.4, d.z, math.pi); wait(2) end
	go(d.x, d.y + 2, d.z, math.pi)
	wait(35)
	for _ = 1, pages do
		if not in_shop() then break end
		tap(UP, rnd(3) - 1)
		tap(DOWN, rnd(6) - 1)
		tap(ENTER)
		tap(DOWN, rnd(8) - 1)
		wait(6)
		tap(ENTER)
		wait(rnd(20))
		tap(DOWN, rnd(4) - 1)
		wait(7)
		for _ = 1, rnd(4) - 1 do tap(pick({ 0x45, 0x51, 0x59, 0x27, 0x25 })) end -- (a design's page: the finish, the shade, the color)
		wait(rnd(4))
		if rnd(3) == 1 then axes.RT, axes.RX, axes.RY = 0.8, 0.5, -0.5; wait(3); let_go() end
		if rnd(12) == 1 then world.paused = true; wait(2); let_go() end
		if rnd(2) == 1 then tap(ENTER); wait(14) end
		if rnd(9) == 1 then keys[0x4E] = true; wait(1); let_go() end
		tap(BACK, 2)
		wait(rnd(12))
		-- a fresh car is built in the dark
		local t = 0
		while not in_shop() and t < 80 do wait(1); t += 1 end
	end
	local how = rnd(6)
	if how == 1 then inside = nil; wait(5)
	elseif how == 2 then stop("reload"); start(); wait(30)
	elseif how == 3 then save.gen = (save.gen :: number) + 1; wait(60)
	else keys[BACK] = true; wait(14); let_go(); wait(40) end
	let_go()
	if not in_shop() and unseen[me] then note_error("after Rafi's the player is still hidden (way out " .. how .. ")") end
end

local function find_model(name: string): string
	for m, info in Models do if info[1] == name then return m end end
	error("no model " .. name)
end
local function bring(name: string, lot: number, slot: number, preset: boolean?): string
	local l = Data.lots[lot] or Data.lots[1] -- (an old version has fewer)
	local s = l.slots[slot] or l.slots[1]
	inside = nil
	ents[me].x, ents[me].y, ents[me].z = s[1] + 40, s[2], s[3]
	local id = ent(find_model(name), s[1], s[2], s[3], s[4], 8)
	if preset then local v = Versions.get(name); if v then apply_preset(id, pick(v.p)) end end
	enter(id)
	wait(2)
	return id
end
local function leave_car() inside = nil; ents[me].x += 5; wait(6) end
local function off(x: number?) inside = nil; go(x or 603, -800 + rnd(400), 5); wait(20) end
local function own(n: number): number return my_cars()[n] or 99 end
local function hurt(id: string?, eng: number, body: number) if id and ents[id] then ents[id].eng, ents[id].body = eng, body end end

-- Vehicles moved to other spaces from the app, standing beside them and from afar. No two may end up on one space, nor one stand in two places.
local function moves()
	local has, Move = pcall(scripts[1].req, "real_garages_move")
	if not has then return end -- (an old version)
	local L = scripts[1].req("real_garages_live")
	if not L.state or not scripts[1].req("real_garages_core").free_spaces then return end -- (players updating: the old version is the one running)
	local asked, moved = 0, 0
	for n = 1, 8 do
		local id = my_cars()[n]
		if not id then break end
		for round = 1, 2 do
			inside, world.wanted = nil, 0
			local car: any = nil
			for _, c in L.state.cars do if c.id == id then car = c end end
			if not car or car.state ~= "parked" then break end
			local s = L.LOTS[car.lot].slots[car.slot]
			if round == 1 then go(s[1] + 9, s[2], s[3]) else go(s[1] + 5000, s[2], 5) end
			wait(60)
			local places = Move.places(L.state, car)
			if #places == 0 then break end
			local to = places[if round == 1 then #places else 1]
			local slot = to.spaces[#to.spaces].i
			asked += 1
			call("ssr.moves", id)
			call("ssr.move", id, to.lot, slot, to.total + 1, to.free); wait(5)
			for _, c in L.state.cars do if c.id == id and (c.lot ~= car.lot or c.slot ~= car.slot) then note_error("moved at another price than the one shown") end end
			-- another of yours standing on that space: it isn't offered
			for _, o in L.state.cars do
				if o.id ~= id and o.state == "parked" then
					local at = L.LOTS[to.lot].slots[slot]
					o.state, o.pos = "out", { at[1], at[2], at[3], at[4] }
					local kept = L.run(o.id).car
					L.run(o.id).car = nil
					for _, p in Move.places(L.state, car) do
						for _, x in p.spaces do if p.lot == to.lot and x.i == slot then note_error("offered a space with one of yours on it") end end
					end
					o.state, o.pos, L.run(o.id).car = "parked", nil, kept
					break
				end
			end
			call("ssr.move", id, to.lot, slot, to.total, to.free); wait(60)
			for _, c in L.state.cars do
				if c.id == id and c.lot == to.lot and c.slot == slot then moved += 1 end
				for _, o in L.state.cars do
					if o.id ~= c.id and o.lot == c.lot and o.slot == c.slot then note_error("two vehicles on one space after a move") end
				end
			end
			local at = L.LOTS[to.lot].slots[slot]
			go(at[1] + 12, at[2], at[3]); wait(100)
		end
	end
	trace(string.format("== moves: %d of %d", moved, asked))
	if asked > 0 and moved == 0 then note_error("no vehicle could be moved") end
	print(string.format("moves: %d of %d", moved, asked))
end

-- What players do, in order; the random play comes after
local function story()
	local first = bring(pick({ "zorrusso", "tempesta", "granger" }), 1, 1, rnd(2) == 1)
	call("ssr.status"); wait(1); call("ssr.register"); wait(3)
	call("ssr.hire_driver"); wait(2)
	leave_car(); off(); go(-190, 2030, 2.3); wait(40); wait(40)
	bring("mule", 3, 1); call("ssr.register"); wait(3); leave_car()
	bring("torlan", 5, 1); call("ssr.register"); wait(3); leave_car(); off()
	bring("lazer", 7, 1); call("ssr.register"); wait(3); leave_car(); off()
	bring("valkyrie", 7, 2); call("ssr.register"); wait(3); leave_car()
	bring("granger", 4, 1, true); call("ssr.register"); wait(3); enter(inside)
	go(1000, 900, 5); wait(10); leave_car(); hurt(nearest(), 0.6, 0.5); wait(30)
	call("ssr.deliver", own(6)); wait(60) -- beside you and hurt: repaired there
	hurt(nearest(), 0, 0); wait(20); call("ssr.deliver", own(6)); wait(90) -- wrecked: replaced
	off(); call("ssr.deliver", own(1)); wait(110) -- brought by road
	enter(nearest()); wait(4); go(503, 300, 5); leave_car(); off(3000); off()
	call("ssr.deliver", own(2)); wait(110); enter(nearest()); wait(3); go(903, 300, 5); leave_car(); off(4000); wait(50)
	go(-900, -2450, 0.3); wait(30); call("ssr.deliver", own(3)); wait(120)
	-- parked cars hurt on their spaces, seen again later
	go(-2789, -4240, 3); wait(60); hurt(nearest(), 0, 0); wait(8); off(); call("ssr.deliver", own(4)); wait(40)
	go(-2789, -4240, 3); wait(80)
	go(-203, 2040, 2.3); wait(60); hurt(nearest(), 0.7, 0.45); wait(6)
	-- a load: everything in the world is made again
	table.insert(saves, table.clone(save.blobs))
	for _, id in table.clone(order) do if id ~= me then gone(id) end end
	save.gen = (save.gen :: number) + 1
	wait(60); go(-203, 2040, 2.3); wait(90); go(503, 306, 5); wait(200)
	-- cars where they shouldn't be
	off(); local s = (Data.lots[3] or Data.lots[1]).slots[2]
	moves()
	bring("buffalo", 3, 2, true); call("ssr.register"); wait(3); leave_car(); off(); ent(find_model("mule"), s[1], s[2], s[3], 0, 6)
	go(s[1] + 20, s[2], s[3]); wait(60)
	call("ssr.gps", own(2)); wait(1); call("ssr.unregister", own(2)); wait(3)
	-- a version on another mod kit (Valiant Tempesta): on its space again, brought, and brought again after a load
	off(); call("ssr.unregister", own(1)); wait(2)
	local kit = bring("tempesta", 1, 1); call("ssr.register"); wait(3)
	if exports["real_garages.set_version"] then exports["real_garages.set_version"](kit, 0x1F500350) end
	leave_car(); off(); go(-190, 2030, 2.3); wait(60); off(4000); wait(20)
	for _, id in my_cars() do if id >= 9 then call("ssr.deliver", id); wait(110) end end
	for _, id in table.clone(order) do if id ~= me then gone(id) end end
	save.gen = (save.gen :: number) + 1
	wait(60); for _, id in my_cars() do if id >= 9 then call("ssr.deliver", id); wait(110) end end
	stop("reload"); start(); wait(80)
end

start()
init_models()
trace("== start")
for _ = 1, 5 do tick(0.1) end
save.gen = 1
for _ = 1, 60 do tick(0.1) end
call("ssr.form_llc"); tick(0.1)
for _, l in Data.lots do call("ssr.buy_lot", l.id); tick(0.1) end
if SEED % 2 == 0 then story() end
-- The save as 0.20.0-beta.2 and before left it: the ledger as text, and every playthrough's looks and receipts in two shared files
local function make_old(lose: boolean?)
	local text, cars, book = save.text or "", {}, "none"
	if on_old then -- it writes its own
		for id, model in string.gmatch(text, "\ncar (%d+) (0x%x+)") do table.insert(cars, { id = id, model = model }) end
		book = string.match(text, "\nbook (%x+)") or book
	else
		local Live, Looks = scripts[1].req("real_garages_live"), scripts[1].req("real_garages_looks")
		local s = Live.state
		cars, book = s.cars, s.book or book
		for _, c in s.cars do
			local items = if c.look then Live.records.look(c.look) else nil
			if items and not (lose and rnd(2) == 1) then storage.real_garages["look:" .. c.look] = { s = 1, p = Looks.pack(items) } end
		end
		text = OLD_LEDGER(scripts[1].req("real_garages_core"), s)
	end
	local all = { ["other001:ss:1:tempesta"] = { spent = 5, cash = 0, log = {} } }
	for _, c in cars do
		local info = Models[c.model]
		if info then all[book .. ":ss:" .. c.id .. ":" .. info[1]] = { spent = 7000, cash = 100, log = { { "Hood: Old One", 7000 } } } end
	end
	storage.real_garages_garage.book = all
	load_blobs({ ["Real Garages VI"] = text })
	save.gen = (save.gen :: number) + 1
	wait(60)
end

-- the version before the update packs its save already (0.20.0-beta.3 and later): there's no ledger in text to read or to make old
local packed = on_old and OLD_MODULES["real_garages_records"] ~= nil
for n = 1, 5 do
	if n == 4 and SEED % 3 == 1 and not packed then make_old() end
	-- a registered car (or not) at Rafi's
	bring(pick({ "tempesta", "stanier", "granger", "zorrusso", "mule", "buffalo" }), pick({ 1, 3, 4 }), 1, rnd(3) == 1)
	if rnd(5) > 1 then call("ssr.register"); wait(3) end
	if rnd(4) == 1 and inside then ents[inside :: string].parts[0x8C570222] = 0xBCD8A25F; slot_of[0xBCD8A25F] = 0x8C570222 end
	-- the last visit, two sessions in three: no room in the save, and Rafi takes no money for what couldn't be kept
	local Live = if n == 5 and SEED % 3 ~= 0 and not on_old then scripts[1].req("real_garages_live") else nil
	local function spent(): number
		local all = 0
		for _, r in (if Live.state then Live.state.receipts else {}) do
			if not (SEED % 3 == 1 and r.spent == 7000) then all += r.spent end -- (make_old's receipts can come over during the visit: no sale)
		end
		return all
	end
	local before, room = if Live then spent() else 0, if Live then Live.records.room else nil
	if Live then Live.records.room = function() return false, "a test" end end
	rafi(if SEED % 2 == 0 then 3 else 12)
	if Live then
		if spent() > before then note_error("Rafi sold something the save had no room for") end
		Live.records.room = room
	end
end
if SEED % 3 == 1 and not on_old then
	local had = 0
	for _, x in scripts[1].req("real_garages_live").state.receipts do if x.spent == 7000 then had += 1 end end
	trace("== old receipts in the save: " .. tostring(had > 0))
end
-- The update: the game closed with the old version, the new scripts put in, the game started and that save loaded
local function update()
	for _ = 1, 40 do if not in_shop() then break end; keys[BACK] = true; tick(0.12); let_go(); tick(0.12) end
	inside = nil
	wait(30)
	local text = save.text or ""
	local looks, cars, receipts, want = storage.real_garages, {}, storage.real_garages_garage.book or {}, 0
	for line in string.gmatch(text, "\n(car [^\n]*)") do
		local id, _, _, _, _, look = string.match(line, "^car (%d+) (%S+) (%S+) (%S+) (%S+) (%S+)")
		cars[id] = { line = line, look = if look ~= "-" and looks["look:" .. look] then look else nil }
	end
	local book = string.match(text, "\nbook (%x+)")
	-- a packed one: what the old scripts themselves have on the books, taken before they stop
	local parts_of: { [string]: { any } } = {}
	local kept: { [string]: number } = {}
	if packed then
		local Was = scripts[1].req("real_garages_live")
		for _, x in (if Was.state then Was.state.cars else {}) do
			local items = if x.look then Was.records.look(x.look) else nil
			cars[tostring(x.id)] = { line = "car " .. x.id .. " " .. x.model .. " " .. x.lot .. " " .. x.slot, look = if items then x.look else nil }
			if items then parts_of[tostring(x.id)] = clone(items) end
		end
		for k, x in (if Was.state then Was.state.receipts else {}) do kept[k] = x.spent end
	end
	-- the last words of the old version aren't ours to judge
	table.clear(errors)
	stop("shutdown")
	table.clear(errors)
	print("UPDATE from " .. tostring(scripts[1].req("real_garages_data").version))
	on_old = false
	for _, id in table.clone(order) do if id ~= me then gone(id) end end
	Data, Models, SLOTS, Versions = nil, nil, nil, nil
	save.gen = (save.gen :: number) + 1
	start()
	wait(3)
	local Live = scripts[1].req("real_garages_live")
	local function whole(when: string, receipts_too: boolean)
		local n, l, r, s = 0, 0, 0, Live.state
		for id, c in cars do
			local now = nil
			for _, x in (if s then s.cars else {}) do if tostring(x.id) == id then now = x end end
			if not now or not string.find(c.line, now.model .. " " .. now.lot .. " " .. now.slot, 1, true) then note_error("update, " .. when .. ": lost " .. c.line); continue end
			n += 1
			if c.look then
				local had, has = parts_of[id], if now.look then Live.records.look(now.look) else nil
				if had and (not has or fmt(has) ~= fmt(had)) then note_error("update, " .. when .. ": another look on " .. c.line)
				elseif not had and not Live.records.look(c.look) and now.look == c.look then note_error("update, " .. when .. ": lost the look of " .. c.line) else l += 1 end
			end
			for key, b in receipts do
				local k = if book and string.sub(key, 1, #book + 1) == book .. ":" then string.sub(key, #book + 2) else nil
				if k and string.match(k, "^ss:(%d+):") == id and receipts_too then
					local got = s.receipts[k]
					if not got or got.spent ~= b.spent then note_error("update, " .. when .. ": lost the receipt " .. key) else r += 1 end
				end
			end
		end
		if receipts_too then
			for k, spent in kept do
				local got = if s then s.receipts[k] else nil
				if not got or got.spent ~= spent then note_error("update, " .. when .. ": lost the receipt " .. k) else r += 1 end
			end
		end
		print(string.format("UPDATE %s: %d vehicle(s), %d look(s)%s", when, n, l, if receipts_too then ", " .. r .. " receipt(s)" else ""))
	end
	whole("loaded", false)
	if not (Live.state and #Live.state.cars > 0) then return end
	-- Rafi's opens with the first vehicle of ours: the receipts come over
	local d = Data.garage.door
	for _ = 1, 4 do
		if Live.state.receipts_in then break end
		local list = {}
		for m, info in Models do if info[1] == "tempesta" then table.insert(list, m) end end
		enter(ent(list[1], d.x, d.y + 30, d.z, 0, 8))
		rafi(0) -- only in and out: nothing bought
		Live = scripts[1].req("real_garages_live") -- (the scripts may have been reloaded)
	end
	if not Live.state.receipts_in then note_error("update: Rafi never opened"); return end
	whole("after Rafi's", true)
	-- a receipt from before 0.14.0 had no playthrough in its key: it comes over when that car is at Rafi's with the part on
	do
		local Prices, Names = scripts[2].req("real_garages_shop_prices"), scripts[2].req("real_garages_shop_names")
		local one = Live.state.cars[1]
		local name = if Models[one.model] then Models[one.model][1] else "tempesta"
		local papers = { sunshine = one.id, model_name = name, book = Live.state.book }
		local h = ent(one.model, 9000, 9000, 0, 0, 8)
		ents[h].parts = { [0x8C570222] = 0xBCD8A25F }
		local key = "ss:" .. one.id .. ":" .. name
		local was = Live.state.receipts[key]
		Prices.book_put(key, { spent = 0, cash = 0 })
		local kept = table.clone(save.blobs)
		local all = clone(storage.real_garages_garage.book or {})
		if Live.state.book then all[Live.state.book .. ":" .. key] = nil end
		all[key] = { spent = 4321, cash = 21, log = { { "Hood: " .. Names.part_name(0xBCD8A25F), 4321 } } }
		storage.real_garages_garage.book = all
		for _, when in { "at first", "after going back to a save from before it" } do
			Prices.book_carry_over(h, papers, {}, nil)
			local got = Live.state.receipts[key]
			if not got or got.spent ~= 4321 or got.cash ~= 21 then note_error("update: a receipt from before 0.14.0 didn't come over " .. when) end
			load_blobs(kept)
			save.gen = (save.gen :: number) + 1
			wait(3)
			if Live.state.receipts[key] then note_error("update: a receipt didn't go back with the save") end
		end
		local other = table.clone(papers)
		other.book = "0badc0de"
		Prices.book_carry_over(h, other, {}, nil)
		if Live.state.receipts[key] then note_error("update: another playthrough took the receipt") end
		if was then Prices.book_put(key, was) end
		gone(h)
		print("UPDATE a receipt from before 0.14.0: tried")
	end
	-- the player saves, and the old shared files are gone at the next start
	stop("shutdown")
	storage.real_garages, storage.real_garages_garage = {}, {}
	local kept = table.clone(save.blobs)
	load_blobs(kept)
	save.gen = (save.gen :: number) + 1
	start()
	wait(3)
	Live = scripts[1].req("real_garages_live")
	whole("saved, and the old files gone", true)
end
if on_old then update() end

for i = 1, TICKS do
	-- one session in three: back to a save of an older version, with some of its looks gone from the shared file, so cars are made without one
	if SEED % 3 == 0 and i % 400 == 0 and not in_shop() then make_old(true) end
	-- one in four: a save VISE can't read, and then loaded again
	if SEED % 4 == 0 and i % 300 == 0 and not in_shop() then
		trace("== a save that can't be read")
		local was = save.text
		save.refuse = true
		save.gen = (save.gen :: number) + 1
		wait(3)
		if scripts[1].req("real_garages_live").state ~= nil then note_error("a save that can't be read was opened") end
		call("ssr.form_llc"); wait(1)
		if save.text ~= was then note_error("a save that can't be read was written to") end
		save.refuse = false
		save.gen = (save.gen :: number) + 1
		wait(3)
	end
	if in_shop() then
		keys[BACK] = i % 40 < 20
	else
		if wait_t > 0 then wait_t -= 1 elseif i % 8 == 0 then act() end
		if i % 8 == 1 then let_go() end
	end
	tick(if rnd(20) == 1 then 1.5 else 0.12)
	-- the game clears what's far off
	if #order > 45 then
		for _, id in table.clone(order) do
			if id ~= me and id ~= inside and #order > 30 and dist(ents[id], ents[me].x, ents[me].y, ents[me].z) > 300 and rnd(2) == 1 then gone(id) end
		end
	end
end
-- A design's page at Rafi's, button by button: its styles, colors, shades and finishes, and one bought
if not on_old and OLD_MODULES == nil and SEED % 4 == 1 and Data.garage and Data.garage.door then
	trace("== a livery")
	local function press(vk: number) tap(vk); wait(1) end -- (let go for longer than a bounce)
	for _ = 1, 60 do if not in_shop() then break end; keys[BACK] = true; tick(0.12); let_go(); tick(0.12) end
	let_go()
	world.wanted, world.fade, inside = 0, false, nil
	local d = Data.garage.door
	stocked[0x46268FEE] = { 0xFEB98E92, 0x7F131E67, 0x6CF2FC75, 0x4791107D, 0x21D79FC6 }
	stocked[0x805D8F10] = { 0x9013821F }
	for _, f in scripts[2].req("real_garages_wraps").finishes do for _, g in f[3] do for i, p in g[2] do if i <= 3 then table.insert(stocked[0x805D8F10], p) end end end end
	bring("aleutian", 1, 1)
	for _ = 1, 4 do -- (his door may still be shutting behind the last visit)
		if in_shop() then break end
		go(d.x, d.y + 90, d.z, math.pi); wait(60)
		go(d.x, d.y + 30, d.z, math.pi); wait(12)
		for m = 18, 4, -1 do go(d.x, d.y + m + 0.4, d.z, math.pi); wait(2) end
		go(d.x, d.y + 2, d.z, math.pi); wait(35)
	end
	local Now, Lang = scripts[2].req("real_garages_shop_now"), scripts[2].req("real_garages_lang")
	local function open(text: string): boolean
		for _ = 1, 40 do
			local v = Now.view
			if not v or not v.rows then return false end
			if v.rows[v.sel].text == Lang.t(text) or v.rows[v.sel].text == Lang.name(text) then press(ENTER); wait(6); return true end
			press(DOWN)
		end
		return false
	end
	if in_shop() then
		wait(60) -- (nothing is picked while its parts are still going on)
		if not (open("Paint & Wraps") and open("Livery Studio") and open("Customizable Livery") and open("Twin Stripe")) then 
			local names = {}
			for _, r in Now.view and Now.view.rows or {} do table.insert(names, r.text) end
			note_error("no way to Twin Stripe: " .. tostring(Now.view and Now.view.title) .. ": " .. table.concat(names, ", "))
		end
		local function strip(): any return Now.view and Now.view.strip or { tab = "?", name = "?", right = "?" } end
		local LB, RB, Y, LEFT, RIGHT = 0x51, 0x45, 0x59, 0x25, 0x27
		if #Now.view.rows ~= 3 or strip().tab ~= Lang.t("Gloss") then note_error("Twin Stripe's page: " .. #Now.view.rows .. " styles, " .. tostring(strip().tab)) end
		local first = strip().name
		press(RIGHT); wait(3)
		if strip().name == first then note_error("right: still " .. first) end
		press(LEFT); press(Y); press(Y); wait(3)
		if not string.find(strip().right, Lang.t("Blacks"), 1, true) then note_error("Y: " .. strip().right) end
		local color = strip().name
		press(DOWN); wait(8)
		press(RB); wait(8)
		if strip().tab ~= Lang.t("Matte") or strip().name ~= color or Now.view.sel ~= 2 then note_error("RB: " .. strip().tab .. " " .. strip().name .. ", not " .. color) end
		for _ = 1, 8 do press(RB); wait(2) end
		press(LB); wait(12)
		local s = Now.shop
		local p = s and s.pair
		if p then
			s.keeps = true -- (as a registered one: what is bought stays)
			press(ENTER); wait(30)
			if (p.wrap.original == 0 or p.slot.original ~= p.styles[2]) then note_error("the livery wasn't sold") end
			press(BACK); wait(6)
			if s.level ~= 10 then note_error("back from a design: level " .. s.level) end
			-- back through the Livery Studio, into a wrap by itself, and out to the paint shop
			press(BACK); wait(3)
			if s.level ~= 9 or not s.kinds[s.sel[9]].design then note_error("back from the designs: level " .. s.level) end
			if open("Gloss") then
				if s.level ~= 9 or not s.kinds_up then note_error("Gloss: level " .. s.level) end
				if open("Reds") then wait(6); if s.level ~= 3 or not s.pair or not s.pair.plain or s.pair.styles[1] ~= p.slot.original then note_error(string.format("Reds: level %d, pair %s, keeps %s, bought design %08X", s.level, tostring(s.pair ~= nil), tostring(s.keeps), p.slot.original)) end; press(BACK); wait(6) end
				press(BACK); wait(3)
			else note_error("no Gloss in the Livery Studio") end
			if s.level ~= 9 or s.kinds_up then note_error("back from Gloss: level " .. s.level) end
			press(BACK); wait(3)
			if s.level ~= 6 or Now.view.rows[Now.view.sel].text ~= Lang.t("Livery Studio") then note_error("back from the studio: level " .. s.level) end
			print("LIVERY checked")
		end
	else note_error("Rafi never let the Aleutian in") end
	for _ = 1, 60 do if not in_shop() then break end; keys[BACK] = true; tick(0.12); let_go(); tick(0.12) end
	inside = nil
	off()
end
-- The app's calls all at once: the game was paused with the app open, which asks for its status every 1.5 s (2026-12-24: the script was
-- stopped for good, with a delivery under way). Many vehicles, every message Marv has, a delivery asked for among them.
if not on_old then
	trace("== a pile of calls")
	for _ = 1, 60 do if not in_shop() then break end; keys[BACK] = true; tick(0.12); let_go(); tick(0.12) end
	inside = nil
	off()
	local req = scripts[1].req
	local Live, Core, Msgs, texts = req("real_garages_live"), req("real_garages_core"), req("real_garages_messages"), req("real_garages_marvtexts")
	Live.delivery, Live.job, Live.garage_hold, Live.sky = nil, nil, nil, nil
	world.wanted = 0
	local s = Core.new()
	s.llc, s.driver, s.next = true, true, 100
	for _, l in Data.lots do s.lots[l.id] = true end
	-- every space for a car taken, on every lot
	for _, l in Data.lots do
		if not Core.lot_takes(l, "land") then continue end
		for k = 1, #l.slots do
			table.insert(s.cars, { id = #s.cars + 1, model = find_model(pick({ "zorrusso", "granger", "buffalo", "stanier" })), lot = l.id, slot = k, state = "parked" })
		end
	end
	for _, id in { "house", "free_car", "pitch", "llc", "first_lot", "driver", "driver_hired", "rafi_garage", "fleet5", "armed_fighter", "armed_attack", "armed_gunship" } do
		table.insert(s.msgs, { id = id, read = "r", param = if id == "first_lot" then Data.lots[1].id else "Comet (1988)" })
	end
	for _, l in Data.lots do
		table.insert(s.msgs, { id = "full_" .. l.id, read = "r" })
		table.insert(s.msgs, { id = "listed_" .. l.id, read = "r" })
		-- and every slip, stand and pad
		if not Core.lot_takes(l, "land") then
			for k = 1, #l.slots do
				table.insert(s.cars, { id = #s.cars + 1, model = find_model(if Core.lot_takes(l, "water") then "inflatableflamingo" else "maverick"), lot = l.id, slot = k, state = "parked" })
			end
		end
	end
	for i = 1, 8 do Core.add_text(s, "T" .. i, i, "inflatableflamingo", "gellhorn", 8) end
	Live.state = s
	wait(2)
	local got: { [number]: any } = {}
	local heard = function(m) got[m.id] = m end
	listeners["rgvi_phone.reply"] = listeners["rgvi_phone.reply"] or {}
	table.insert(listeners["rgvi_phone.reply"], heard)
	local cars_of: { [string]: { string } }, biggest = {}, 0
	local heard_cars = function(m)
		if m.name ~= "ssr.cars" then return end
		biggest = math.max(biggest, #Core.json({ t = "event", name = m.name, v = m.v }))
		cars_of[m.v.at] = cars_of[m.v.at] or {}
		cars_of[m.v.at][m.v.i] = table.concat(m.v.text)
	end
	listeners["rgvi_phone.to_page"] = listeners["rgvi_phone.to_page"] or {}
	table.insert(listeners["rgvi_phone.to_page"], heard_cars)
	local function ask(id: number, fn: string, a: any) emit("rgvi_phone.call", { id = id, app = "sunshine", fn = fn, args = { a } }) end
	for i = 1, 25 do ask(9000 + i, "ssr.status") end
	ask(9100, "ssr.deliver", 3)
	for i = 1, 25 do ask(9200 + i, "ssr.status") end
	most_scanned = 0
	wait(4)
	print("PILE most characters scanned in a frame: " .. most_scanned)
	-- VISE drops an answer over 32 KiB of JSON, and the app closes: every space taken, every message there
	local size = if got[9225] then #Core.json({ t = "reply", id = 9225, ok = true, v = got[9225].v }) else 0
	print(string.format("STATUS with %d vehicles and %d messages: %d bytes", #s.cars, #s.msgs, size))
	print(string.format("CARS: %d bytes in the biggest message", biggest))
	if biggest == 0 or biggest > 30000 then note_error("the app's vehicles are " .. biggest .. " bytes in one message: VISE takes 32768") end
	local last = got[9225] and got[9225].v
	if not last or not cars_of[last.cars_at] or #cars_of[last.cars_at] ~= last.cars_of then note_error("the last status hasn't got all its vehicles") end
	if size == 0 or size > 30000 then note_error("the app's status is " .. size .. " bytes: VISE takes 32768") end
	if not (got[9100] and got[9100].ok) then note_error("a pile of calls: the delivery wasn't taken: " .. tostring(got[9100] and got[9100].v)) end
	if not (Live.delivery and Live.delivery.id == 3) then note_error("a pile of calls: nothing is on its way") end
	-- the page gives up on a call after 5 s, so the last four are the ones it still waits for
	for i = 22, 25 do if not (got[9200 + i] and got[9200 + i].ok and got[9200 + i].v.open) then note_error("a pile of calls: a status wasn't answered") end end
	if got[9200 + 25] and not string.find(table.concat(cars_of[got[9200 + 25].v.cars_at] or {}), '%[3,"[^"]*","[^"]*",%a+,%a+,"[^"]*",[^,]+,%d+,') then note_error("a pile of calls: a status from before the delivery") end
	table.remove(listeners["rgvi_phone.reply"], table.find(listeners["rgvi_phone.reply"], heard))
	table.remove(listeners["rgvi_phone.to_page"], table.find(listeners["rgvi_phone.to_page"], heard_cars))
	wait(20)
	-- the longest lot, full, from its middle: every car near enough comes, each on its space (but for those this world refuses)
	local long = Data.lots[1]
	for _, l in Data.lots do if #l.slots > #long.slots and Core.lot_takes(l, "land") then long = l end end
	local mid = long.marker or long.slots[1]
	Live.delivery, Live.job = nil, nil
	inside = nil
	-- cars left there by the random session aren't what this looks at: a space with someone's car on it stays empty, as it should
	for _, e in ents do
		if req("real_garages_books").claimed(e.id) then continue end
		for _, p in long.slots do
			if dist(e, p[1], p[2], p[3]) < 15 then e.x += 5000; break end
		end
	end
	go(mid[1], mid[2], mid[3])
	most_scanned = 0
	wait(1500)
	local here, refused, lost = 0, 0, 0
	for _, c in s.cars do
		local r = Live.R[c.id]
		local e = if c.lot == long.id and r and r.copy then ents[r.copy] else nil
		local p = long.slots[c.slot]
		if e and dist(e, p[1], p[2], p[3]) < 3 then
			here += 1
		elseif c.lot == long.id then
			local d = math.sqrt((p[1] - mid[1]) ^ 2 + (p[2] - mid[2]) ^ 2 + (p[3] - mid[3]) ^ 2)
			if r and r.stopped then refused += 1 elseif d < 118 then lost += 1 end
		end
	end
	print(string.format("LONG %s: %d of %d on their spaces, %d refused by the game, most characters scanned in a frame: %d", long.id, here, #long.slots, refused, most_scanned))
	-- some of them moved there from afar, as when one more goes out: they come down, also the ones that don't the first time
	local moved = {}
	for _, c in s.cars do
		local r = Live.R[c.id]
		if c.lot == long.id and r and r.copy and ents[r.copy] and #moved < 5 then
			local e, p = ents[r.copy], long.slots[c.slot]
			e.x, e.y, e.z, e.up, e.frozen, e.asleep = p[1], p[2], p[3] + 0.8, true, true, #moved % 3
			r.frozen, r.theirs = true, true
			table.insert(moved, { e, p[3] })
		end
	end
	wait(120)
	for _, m in moved do if m[1].z > m[2] or m[1].frozen then note_error("a car moved to its space still hangs above it") end end
	if #moved < 5 then note_error("no cars to move to their spaces") end
	if lost > 0 or here < 10 then note_error(string.format("a full long lot: %d of its vehicles never came", lost)) end
	-- a lot for after the story: nowhere before the ending, there after it, and yours for good once bought
	local late = nil :: any
	for _, l in Data.lots do if l.after_story then late = l end end
	if late then
		local got: { [number]: any } = {}
		local heard = function(m) got[m.id] = m end
		table.insert(listeners["rgvi_phone.reply"], heard)
		local n = 9300
		local function ask(fn: string, a: any): any
			n += 1
			emit("rgvi_phone.call", { id = n, app = "sunshine", fn = fn, args = { a } })
			wait(2)
			return got[n] or {}
		end
		local function listed(): boolean
			local r = ask("ssr.status")
			return r.v ~= nil and string.find(table.concat(r.v.lots), late.name, 1, true) ~= nil
		end
		local function told(): boolean return Core.msg(Live.state, "listed_" .. late.id) ~= nil end
		local function expect(on: boolean, when: string)
			if listed() ~= on then note_error("the lot for after the story, " .. when .. ": listed is " .. tostring(not on)) end
			if (Live.lot_blips[late.id] ~= nil) ~= on then note_error("the lot for after the story, " .. when .. ": marker is " .. tostring(not on)) end
			if ask("ssr.gps_lot", late.id).ok ~= on then note_error("the lot for after the story, " .. when .. ": the way there is " .. tostring(not on)) end
		end
		off()
		Live.delivery, Live.job = nil, nil
		world.story, world.bank, world.phone = 99, 90000000, false -- (his texts wait while the phone is out)
		wait(25)
		local s2 = Core.new()
		s2.llc = true
		Live.state = s2
		-- the company formed before the ending: the lots of that day are known
		Core.add_msg(s2, "llc", "r", nil)
		for _, id in Msgs.settles("llc", req("real_garages_mail").msg_ctx) do Core.add_msg(s2, id, "s", nil) end
		wait(25)
		expect(false, "before the ending")
		if told() then note_error("the lot for after the story is told of before the ending") end
		if ask("ssr.buy_lot", late.id).ok or Live.state.lots[late.id] then note_error("the lot for after the story is sold before the ending") end
		world.story = nil
		wait(25)
		expect(false, "with no answer from the game")
		world.story = 100
		wait(25)
		expect(true, "after the ending")
		wait(900)
		if not told() then note_error("Marv never tells of the lot for after the story") end
		local bought = ask("ssr.buy_lot", late.id)
		for _ = 1, 8 do -- BuckMe is busy now and then here
			if bought.ok or not says(bought.v, "BuckMe\'s busy. Try again in a moment.") then break end
			bought = ask("ssr.buy_lot", late.id)
		end
		if not bought.ok then note_error("the lot for after the story can't be bought after the ending: " .. tostring(bought.v)) end
		world.story = nil
		wait(25)
		expect(true, "bought, with no answer from the game")
		world.story = 100
		print("AFTER STORY checked")
		table.remove(listeners["rgvi_phone.reply"], table.find(listeners["rgvi_phone.reply"], heard))
	end
	-- Jason's Place has no marker while you're in the house beside it, and every other lot keeps its own
	do
		local L = req("real_garages_live")
		off(3000)
		local p = ents[me]
		local px, py, pz = p.x, p.y, p.z
		local s2 = Core.new()
		s2.llc, s2.lots.house = true, true
		L.state = s2
		local house = nil :: any
		for _, l in Data.lots do if l.hide_inside_m then house = l end end
		local at = house.slots[1]
		local function look(room: number, away: number, on: boolean, when: string)
			world.interior = room
			p.x, p.y, p.z = at[1] + away, at[2], at[3]
			wait(8) -- a second: sooner than the markers' own two
			if (L.lot_blips[house.id] ~= nil) ~= on then note_error("the marker beside the house, " .. when .. ": " .. tostring(not on)) end
			if not L.lot_blips["__garage"] then note_error("the marker beside the house, " .. when .. ": Rafi's is gone too") end
		end
		wait(25)
		look(0, 10, true, "outside")
		look(77, 10, false, "in the house")
		wait(25)
		look(78, 10, false, "in another room of it")
		look(0, 10, true, "outside again")
		look(77, 10, false, "in the house again")
		look(77, 500, true, "in a building far from it")
		world.interior = nil
		p.x, p.y, p.z = px, py, pz
		wait(8)
		print("INDOORS checked")
	end
	-- a delivery that was paid for, and a load or a script reload before it comes: the money is back once, and only where it was paid
	for _, eng in { 100, 0 } do -- some $100 in cash, and thousands with BuckMe
		local L = req("real_garages_live")
		local lot, answers = Data.lots[1], {}
		for _, l in Data.lots do if not l.after_story and #l.slots > 0 and Core.lot_takes(l, "land") then lot = l end end
		local listen = function(m) answers[m.id] = m end
		table.insert(listeners["rgvi_phone.reply"], listen)
		local where = if eng == 0 then "BuckMe" else "cash"
		local function money(): number return world.wallet + world.bank end
		local function load(blobs_: any, wallet: number, bank: number)
			load_blobs(blobs_); world.wallet, world.bank = wallet, bank
			save.gen = (save.gen :: number) + 1
			wait(400)
		end
		local function settled(want: number, when: string)
			local s3 = L.state
			if not s3 or s3.due or L.delivery then note_error("an order (" .. where .. "), " .. when .. ": still under way"); return end
			if money() ~= want then note_error(string.format("an order (%s), %s: $%d, not $%d", where, when, money(), want)) end
		end
		off(3000)
		L.delivery, L.job, L.sky = nil, nil, nil
		world.wanted, world.phone, world.wallet, world.bank = 0, false, 5000, 5000000
		plugin.free, L.options.free = false, false -- everything_free is on in some sessions
		local s3 = Core.new()
		s3.llc, s3.receipts_in, s3.book, s3.next, s3.story = true, true, "1a2b3c4d", 2, L.story
		s3.lots[lot.id] = true
		s3.cars = { { id = 1, model = find_model("zorrusso"), lot = lot.id, slot = 1, state = "parked", eng = if eng == 0 then 30 else nil, body = if eng == 0 then 30 else nil } }
		if not req("real_garages_books").commit(s3) then note_error("an order: no records to start from") end
		wait(20)
		local before, full = table.clone(save.blobs), money()
		local id = 9500
		local function order(): boolean
			for _ = 1, 12 do -- BuckMe is busy now and then here
				id += 1
				emit("rgvi_phone.call", { id = id, app = "sunshine", fn = "ssr.deliver", args = { 1 } })
				wait(2)
				if answers[id] and answers[id].ok then return true end
			end
			note_error("an order (" .. where .. ") wasn't taken: " .. tostring(answers[id] and answers[id].v))
			return false
		end
		if order() then
			local under_way, wallet, bank = table.clone(save.blobs), world.wallet, world.bank
			if (world.wallet < 5000) ~= (where == "cash") then note_error("an order (" .. where .. ") was paid the other way") end
			if money() >= full then note_error("an order (" .. where .. ") cost nothing") end
			load(under_way, wallet, bank)
			settled(full, "a save made while it was coming")
			if world.wallet ~= 5000 then note_error("an order (" .. where .. ") isn't paid back the way it was paid") end
			load(table.clone(save.blobs), world.wallet, world.bank)
			settled(full, "that one saved and loaded again")
			load(before, 5000, 5000000)
			settled(full, "a save from before it was paid")
			if order() then
				stop("reload")
				start()
				req = scripts[1].req
				L = req("real_garages_live")
				wait(400)
				settled(full, "the scripts reloaded")
			end
			world.wallet, world.bank = 5000, 5000000
			if order() then
				-- called off now and then by this world; then it's paid back too
				for _ = 1, 60 do if L.delivery then wait(40) end end
				wait(300) -- (a refund BuckMe was too busy for is tried again, for up to 30 s)
				local c = Core.car(L.state, 1)
				settled(if c and c.state == "out" then money() else full, "all the way")
				if c and c.state == "out" and money() >= full then note_error("an order (" .. where .. ") came and was paid back") end
				local paid = money()
				load(table.clone(save.blobs), world.wallet, world.bank)
				settled(paid, "a load after it came")
			end
		end
		table.remove(listeners["rgvi_phone.reply"], table.find(listeners["rgvi_phone.reply"], listen))
	end
	print("ORDERS checked")
	-- saved in a helicopter, quit and started again: the save says out, with no spot, and only the note outside the save knows where it
	-- was last seen. Nothing in the world: it has to come back to its lot, or nobody can get at it (a Buzzard, 2026-12-28)
	do
		local pad = nil :: any
		for _, l in Data.lots do if not pad and not l.after_story and #l.slots > 0 and Core.lot_takes(l, "heli") then pad = l end end
		local was_keeps = plugin.keeps
		for _, how in { "on foot", "in another car", "on foot, no plugin", "wrecked", "left standing" } do
			local L = req("real_garages_live")
			off(3000)
			L.delivery, L.job, L.sky = nil, nil, nil
			world.wanted, world.phone = 0, false
			local s4 = Core.new()
			s4.llc, s4.receipts_in, s4.book, s4.next, s4.story = true, true, "1a2b3c4d", 2, L.story
			s4.lots[pad.id] = true
			local x, y, z = 9000, 9000, 5
			local dead = if how == "wrecked" then 0 else nil
			s4.cars = { { id = 1, model = find_model("buzzard"), lot = pad.id, slot = 1, state = "out", eng = dead, body = dead,
				pos = if how == "left standing" then { x, y, z, 0 } else nil } }
			if not req("real_garages_books").commit(s4) then note_error("lost: no records to start from") end
			stop("quit")
			for _, h in table.clone(order) do if ents[h] and ents[h].model == find_model("buzzard") then gone(h) end end
			storage.real_garages.out_pos = { book = "1a2b3c4d", at = { ["1"] = { x, y, z } } }
			plugin.keeps = how ~= "on foot, no plugin"
			start()
			req = scripts[1].req
			L = req("real_garages_live")
			if how == "in another car" then enter(ent(find_model("zorrusso"), ents[me].x + 3, ents[me].y, ents[me].z, 0, 8)) end
			wait(60)
			local c = L.state and Core.car(L.state, 1)
			if not c or c.state ~= "out" then note_error("lost, " .. how .. ": sent home before it had time to turn up") end
			wait(400)
			c = L.state and Core.car(L.state, 1)
			-- without the plugin the game may bring your last one back itself: not until you've used another
			local want = if how == "on foot" or how == "in another car" then "parked" else "out"
			if not c or c.state ~= want then note_error(string.format("lost, %s: %s, not %s", how, tostring(c and c.state), want)) end
			inside = nil
		end
		plugin.keeps = was_keeps
	end
	print("LOST checked")
	-- scuba gear with a boat's registration: on the bill once and in the save with the boat; when the game won't fit it (NO), the
	-- registration is undone and all the money back. Bought later on the boat's page: then only the gear is
	if pcall(req, "real_garages_gear") then
		local L, Books = req("real_garages_live"), req("real_garages_books")
		local GEAR, CARGO, PRICE = Data.scuba.parts.marquis, 0xF225A922, Data.scuba.price
		local WAS = 0x30000001
		slot_of[GEAR], slot_of[WAS] = CARGO, CARGO
		local real_add = N["VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE"]
		local lot = nil :: any
		for _, l in Data.lots do if not lot and not l.after_story and #l.slots > 0 and Core.lot_takes(l, "water") then lot = l end end
		for _, case in { "yes", "no gear", "NO", "later", "later NO" } do
			local late = string.sub(case, 1, 5) == "later"
			off(3000)
			L.delivery, L.job, L.sky = nil, nil, nil
			world.wanted, world.phone, world.wallet, world.bank = 0, false, 0, 5000000
			plugin.free, L.options.free = false, false
			for _, id in table.clone(order) do if ents[id] and ents[id].model == find_model("marquis") then gone(id) end end
			L.R[1] = nil
			local s = Core.new()
			s.llc, s.receipts_in, s.book, s.next, s.story = true, true, "1a2b3c4d", 1, L.story
			s.lots[lot.id] = true
			if not Books.commit(s) then note_error("scuba: no records to start from") end
			local at = lot.slots[1]
			ents[me].x, ents[me].y, ents[me].z = at[1], at[2], at[3]
			local boat = ent(find_model("marquis"), at[1], at[2], at[3], at[4] or 0, 8)
			ents[boat].parts[CARGO] = WAS
			enter(boat)
			wait(3)
			N["VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE"] = function(h, x)
				if x == GEAR and (case == "NO" or case == "later NO") then return end
				if x == GEAR or x == WAS then ents[h].parts[CARGO] = x; return end
				return real_add(h, x)
			end
			local kept_at = 0 -- calls that keep the game making the cargo, after the part was on
			local count = function() if ents[boat] and ents[boat].parts[CARGO] == GEAR then kept_at += 1 end end
			listeners["rgvi.cargo"] = listeners["rgvi.cargo"] or {}
			table.insert(listeners["rgvi.cargo"], count)
			local answer = nil :: any
			local listen = function(m) if m.id == 9700 then answer = m end end
			table.insert(listeners["rgvi_phone.reply"], listen)
			local function order(fn: string, args: any)
				for _ = 1, 12 do -- BuckMe is busy now and then here
					answer = nil
					emit("rgvi_phone.call", { id = 9700, app = "sunshine", fn = fn, args = args })
					wait(1)
					if answer and (answer.ok or not says(answer.v, "BuckMe\'s busy. Try again in a moment.")) then break end
				end
			end
			order("ssr.register", if case == "no gear" or late then {} else { "scuba" })
			if late and answer and answer.ok then
				wait(20)
				ents[me].x += 500
				inside = nil
				order("ssr.add_scuba", { 1 })
				if not answer or answer.ok then note_error("scuba, " .. case .. ": bought from far away") end
				ents[me].x -= 500
				-- its build couldn't be read from the save: nothing sold, and what the save has is left alone
				do
					local real, look, money = L.records.look, Core.car(L.state, 1).look, world.bank
					L.records.look = function(id) if id == look then return nil end return real(id) end
					order("ssr.add_scuba", { 1 })
					L.records.look = real
					if not look then note_error("scuba, " .. case .. ": no look to lose") end
					if not answer or answer.ok or world.bank ~= money or Core.car(L.state, 1).look ~= look then note_error("scuba, " .. case .. ": sold for a boat whose build didn't load") end
				end
				order("ssr.add_scuba", { 1 })
			end
			table.remove(listeners["rgvi_phone.reply"], table.find(listeners["rgvi_phone.reply"], listen))
			if not answer or not answer.ok then
				note_error("scuba, " .. case .. ": not registered: " .. tostring(answer and answer.v))
			else
				local function in_save(x: number): boolean
					local car = Core.car(L.state, 1)
					return car ~= nil and table.find(Books.look(car.look) or {}, x) ~= nil
				end
				if case ~= "no gear" and (not in_save(GEAR) or in_save(WAS)) then note_error("scuba, " .. case .. ": a save made at once hasn't the gear, or the old cargo too") end
				wait(400)
				if (case == "yes" or case == "later") and kept_at < 50 then note_error("scuba: the game is kept making the gear for only " .. kept_at .. " frames") end
				local has, want = ents[boat].parts[CARGO], if case == "yes" or case == "later" then GEAR else WAS
				if has ~= want then note_error(string.format("scuba, %s: the boat has %08X, not %08X", case, has or 0, want)) end
				if case == "NO" then
					if #L.state.cars > 0 or L.R[1] then note_error("scuba, NO: the boat is still registered") end
					if (L.state.cost[1] or 0) ~= 0 then note_error("scuba, NO: the boat still has costs") end
				elseif not in_save(want) or in_save(if want == GEAR then WAS else GEAR) then note_error("scuba, " .. case .. ": the save has the wrong cargo") end
				local fee = select(1, req("real_garages_facts").fee_of(find_model("marquis"))) :: number
				local due = if case == "NO" then 0 else L.cost(fee) + (if case == "yes" or case == "later" then L.cost(PRICE) else 0) -- (some sessions have a price_multiplier)
				for _ = 1, 60 do if 5000000 - world.bank ~= due then wait(10) end end -- (a refund BuckMe is too busy for comes later)
				if 5000000 - world.bank ~= due then note_error(string.format("scuba, %s: paid %d, not %d", case, 5000000 - world.bank, due)) end
				if (L.state.paid.reg or 0) ~= due then note_error(string.format("scuba, %s: Spending says %d, not %d", case, L.state.paid.reg or 0, due)) end
			end
			table.remove(listeners["rgvi.cargo"], table.find(listeners["rgvi.cargo"], count))
			N["VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE"] = real_add
			inside = nil
		end
		off(3000)
		world.wallet, world.bank = 5000, 5000000
		print("SCUBA checked")
	end
	-- a race car the game calls a motorcycle, its maker a car: a car for its marker and limit, the game's last motorcycle for what it keeps
	do
		local Facts, Customs, L = req("real_garages_facts"), req("real_garages_customs"), req("real_garages_live")
		muted = true
		Facts.out_kind(find_model("zorrusso")) -- (asked once a session: in every version)
		if Facts.last_kind then -- (from 0.35.0 on)
			local real, was, rows = N["VEHICLE::IS_THIS_MODEL_A_BIKE"], L.last_id, Customs.rows
			local f1, comet = "0x00000000000000F1", find_model("zorrusso")
			N["VEHICLE::IS_THIS_MODEL_A_BIKE"] = function(m: any, ...: any) return if m == f1 then true elseif real then real(m, ...) else false end
			Customs.rows = { [f1] = { "f1", "F1", "Super", register = true, loadout = true, loot_visible = true } }
			if Facts.out_kind(f1) ~= "car" or Facts.last_kind(f1) ~= "bike" then note_error("last one: the race car is a " .. Facts.out_kind(f1) .. ", kept as a " .. Facts.last_kind(f1)) end
			L.last_id = { bike = 901, car = 902 } -- the race car left first, then a car of the game's
			if not Facts.used_last({ id = 901, model = f1 }) or not Facts.used_last({ id = 902, model = comet }) then note_error("last one: one the game still keeps would be made twice") end
			N["VEHICLE::IS_THIS_MODEL_A_BIKE"], L.last_id, Customs.rows = real, was, rows
		end
		muted = false
	end
	-- a parked one of ours that no delete native takes: let go first, then the plugin's delete, and it's put away
	do
		local L, Books = req("real_garages_live"), req("real_garages_books")
		local lot = nil :: any
		for _, l in Data.lots do if not lot and not l.after_story and #l.slots > 0 and Core.lot_takes(l, "land") then lot = l end end
		L.delivery, L.job, L.sky, L.last_id = nil, nil, nil, {}
		local spot = lot.slots[1]
		for _, id in table.clone(order) do -- nothing of the sessions' own may stand on the space
			local e = ents[id]
			if e and id ~= me and (e.model == find_model("zorrusso") or math.abs(e.x - spot[1]) + math.abs(e.y - spot[2]) < 30) then gone(id) end
		end
		L.R[1] = nil
		local s = Core.new()
		s.llc, s.receipts_in, s.book, s.next, s.story = true, true, "1a2b3c4d", 2, L.story
		s.lots[lot.id] = true
		s.cars = { { id = 1, model = find_model("zorrusso"), lot = lot.id, slot = 1, state = "parked" } }
		if not Books.commit(s) then note_error("stuck: no records to start from") end
		local at = lot.slots[1]
		inside, last = nil, nil
		go(at[1] + 20, at[2], at[3])
		for _ = 1, 80 do
			if L.R[1] and L.R[1].copy and L.R[1].made == L.R[1].copy and not L.job then break end
			if L.R[1] and L.R[1].stopped then L.R[1] = nil end -- this world lets a create fail now and then; the mod leaves it at that
			wait(20)
		end
		local copy = L.R[1] and L.R[1].copy
		if not copy or L.R[1].made ~= copy then
			note_error("stuck: no car of ours on the slot")
		else
			ents[copy].stuck = true
			local let_go, real = -1, N["ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED"]
			N["ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED"] = function(out)
				if buffer.readstring(out, 0, 16) == copy and let_go < 0 then let_go = clock end
				if real then return real(out) end
			end
			local function plugin_delete(p: any)
				local h = string.gsub(p.car, "%x%x", function(x) return string.char(tonumber(x, 16) :: number) end)
				if h == copy and ents[copy] and let_go > 0 and clock - let_go >= 0.9 then gone(copy) end
			end
			listeners["rgvi.delete"] = listeners["rgvi.delete"] or {}
			table.insert(listeners["rgvi.delete"], plugin_delete)
			go(at[1] + 3000, at[2], at[3])
			wait(300)
			if ents[copy] then note_error("stuck: a car the deletes don't take is still there") end
			if L.R[1].copy or L.R[1].theirs then note_error("stuck: it isn't put away in the books") end
			table.remove(listeners["rgvi.delete"], table.find(listeners["rgvi.delete"], plugin_delete))
			N["ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED"] = real
		end
		print("STUCK checked")
	end
	-- parts changed by a mod shop or another mod, whoever's: in the save about a second later, and gone from it once they're put back
	do
		local L, Books = req("real_garages_live"), req("real_garages_books")
		local COLOR, FINISH, SEAT = 0xFDB508CB, 0xC22B0BD3, 0x5BF3AA11
		local OWN = { [COLOR] = 0x10000001, [FINISH] = 0x10000003, [SEAT] = 0x10000005 }
		local NEW = { [COLOR] = 0x20000001, [FINISH] = 0x20000003, [SEAT] = 0x20000005 }
		for _, set in { OWN, NEW } do for slot, x in set do slot_of[x] = slot end end
		local lot = Data.lots[1]
		for _, l in Data.lots do if not l.after_story and #l.slots > 0 and Core.lot_takes(l, "land") then lot = l end end
		local car = ""
		local SOON = 60 -- ticks
		local function wear(set: any) for slot, x in set do ents[car].parts[slot] = x end end
		local function kept(set: any, when: string)
			local on = {}
			for _, x in Books.look(L.state.cars[1].look) or {} do on[x] = true end
			for slot, x in set do if not on[x] then note_error(string.format("new parts, %s: %08X isn't %08X in the save", when, slot, x)) end end
		end
		local function visit_shop()
			inside = nil
			off(3000)
			L.delivery, L.job, L.sky = nil, nil, nil
			world.wanted, world.phone, world.wallet, world.bank = 0, false, 5000, 5000000
			local s = Core.new()
			local before = L.R[1] and L.R[1].car -- the car on the books until now
			if before and ents[before] then gone(before) end
			-- nor any other one like it, left by the random session: with nothing known of the car, the mod may take that one for yours
			for _, id in table.clone(order) do if ents[id] and ents[id].model == find_model("zorrusso") then gone(id) end end
			L.R[1] = nil
			local p = ents[me]
			car = ent(find_model("zorrusso"), p.x + 3, p.y, p.z, 0, 8)
			wear(OWN)
			s.llc, s.receipts_in, s.book, s.next, s.story = true, true, "1a2b3c4d", 2, L.story
			s.lots[lot.id] = true
			s.cars = { { id = 1, model = find_model("zorrusso"), lot = lot.id, slot = 1, state = "out", look = L.records.hold(req("real_garages_game").read_look(car)) } }
			if not Books.commit(s) then note_error("new parts: no records to start from") end
			enter(car)
			wait(400)
			kept(OWN, "before")
		end
		visit_shop()
		wear(NEW)
		wait(SOON)
		kept(NEW, "bought, still in the car")
		wear(OWN)
		wait(SOON)
		kept(OWN, "only looked at, and put back")
		ents[car].parts[FINISH] = nil -- as the shop changes a paint
		ents[car].parts[COLOR] = NEW[COLOR]
		wait(400)
		kept(OWN, "a paint without its finish")
		visit_shop()
		wear(NEW)
		inside = nil
		wait(3)
		kept(NEW, "bought, and out of the car at once")
		-- a paint rested on, then the cheap respray: its own paint is what the respray covers
		local CHEAP = 0xC925E032
		slot_of[CHEAP] = FINISH
		visit_shop()
		ents[car].parts[COLOR], ents[car].parts[FINISH] = NEW[COLOR], NEW[FINISH]
		wait(SOON)
		ents[car].parts[COLOR], ents[car].parts[FINISH] = 0x20000001, CHEAP
		wait(SOON)
		kept(OWN, "a paint looked at, then the cheap respray")
		-- but a paint it was driven off with is its own
		visit_shop()
		wear(NEW)
		wait(SOON)
		ents[car].x += 60
		ents[me].x += 60
		ents[car].parts[FINISH] = CHEAP
		wait(SOON)
		kept(NEW, "a paint bought and driven, then the cheap respray")
		-- a part only looked at at Rafi's, bought elsewhere later
		visit_shop()
		local hold = exports["real_garages.garage_hold"]
		hold(car)
		wait(30)
		hold(nil, { NEW[SEAT] }, {})
		ents[car].parts[SEAT] = NEW[SEAT] -- one that wouldn't come off
		wait(400)
		local on = {}
		for _, x in Books.look(L.state.cars[1].look) or {} do on[x] = true end
		if on[NEW[SEAT]] then note_error("new parts: one only looked at at Rafi's is in the save") end
		ents[car].parts[SEAT] = OWN[SEAT]
		wait(400)
		ents[car].parts[SEAT] = NEW[SEAT]
		wait(SOON)
		kept({ [SEAT] = NEW[SEAT] }, "looked at at Rafi's, bought elsewhere")
		inside = nil
	end
	-- a tracker nobody knew, only that it's in the tracker slot (a Nimbus's preset, 2026-12-27): seen, off, and never in a look
	do
		local Game = req("real_garages_game")
		local NEVER_SEEN = 0x10000F07
		slot_of[NEVER_SEEN] = 0x8C570222
		for _, x in { NEVER_SEEN, 0x499DEBEC } do
			slot_of[x] = 0x8C570222
			local h = ent(find_model("zorrusso"), 9000, 9000, 0, 0, 8)
			ents[h].parts[0x8C570222] = x
			for _, y in Game.read_look(h) do if y == x then note_error("trackers: one in a look") end end
			if #Game.trackers_on(h) ~= 1 then note_error("trackers: one not seen") end
			Game.remove_trackers(h)
			if #Game.trackers_on(h) > 0 then note_error(string.format("trackers: %08X doesn't come off", x)) end
			if not table.find(Game.TRACKERS, x) then note_error("trackers: one not on the list") end
			gone(h)
		end
	end
	print("PARTS checked")
end
stop("shutdown")
stop("reload")
-- other mods took every name VISE has for the save: closed, with the reason, and nothing breaks
if not on_old then
	save.taken = true
	start()
	wait(20)
	local Live = scripts[1].req("real_garages_live")
	if Live.state or not string.find(Live.closed, "Other mods", 1, true) then note_error("no name left in the save, and it doesn't say so") end
	stop("shutdown")
	-- VISE can't reach the saves: "load a save" at first, what's really wrong once it has lasted, and open again when they're there
	save.taken, save.unreached = false, true
	start()
	Live = scripts[1].req("real_garages_live")
	wait(40, 0.5)
	if Live.state or not string.find(Live.closed, "Load a story save", 1, true) then note_error("saves out of reach: said too soon") end
	wait(40, 0.5)
	if Live.state or not string.find(Live.closed, "can't reach", 1, true) then note_error("saves out of reach, and it doesn't say so: " .. tostring(Live.closed)) end
	save.unreached = false
	wait(60, 0.5)
	if not Live.state then note_error("the saves are back, and it stays closed: " .. tostring(Live.closed)) end
	stop("shutdown")
end
-- the vehicle search: every item set given back, and never the game's own search (it hangs the game)
if world.open_sets() > 0 then note_error(world.open_sets() .. " item sets left behind") end
if counts["VEHICLE::GET_CLOSEST_VEHICLE"] and OLD_MODULES == nil then note_error("GET_CLOSEST_VEHICLE was called") end
if #lines > 0 then print(table.concat(lines, "\n")) end
for x in missed do print("MISSED " .. x) end
if LANG ~= 0x08659ED8 then for c, s in unasked do print("UNASKED " .. c .. " in " .. s) end end
if kit_worst ~= "" then note_error("its fullest page: " .. kit_worst) end
for e, n in errors do print("ERROR " .. n .. "x " .. e) end
print(string.format("END seed %d: %d calls traced, %d app answers, %d times inside a car", SEED, total, replies, went_inside))
