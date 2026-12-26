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
local function trace(s: string)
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
local world = { next = 1, wanted = 0, hour = 12, minute = 0, paused = false, bank = 90000000, wallet = 4000, phone = false, fade = false }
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
local function shop_parts(slot: number): { number }
	local out = {}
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

N["ENTITY::DOES_ENTITY_EXIST"] = function(h) return ents[h] ~= nil end
N["PLAYER::PLAYER_PED_ID"] = function() return me end
N["ENTITY::GET_ENTITY_COORDS"] = function(h) local e = ents[h] or error("bad entity"); return e.x, e.y, e.z end
N["ENTITY::GET_ENTITY_HEADING"] = function(h) return (ents[h] or error("bad entity")).h end
N["ENTITY::GET_ENTITY_MODEL"] = function(h) return (ents[h] or error("bad entity")).model end
N["PED::IS_PED_IN_ANY_VEHICLE"] = function() return inside ~= nil end
N["PED::GET_VEHICLE_PED_IS_USING"] = function() return inside or NONE end
N["PLAYER::GET_PLAYERS_LAST_VEHICLE"] = function() return last or NONE end
N["CAMERA::IS_SCREEN_FADED_OUT"] = function() return world.fade end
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
N["MISC::_GET_VEHICLE_FROM_INDEXED_ITEM"] = function(i) return items[i] end
N["ENTITY::_GET_ENTITIES_NEAR_POINT"] = function(x, y, z, r, s, kind)
	assert(kind == 2, "vehicles only")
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
	if (e.stubborn and e.asked < 3) or h == inside then return end
	gone(h)
end
N["ENTITY::DELETE_ENTITY"] = delete
N["VEHICLE::DELETE_VEHICLE"] = delete
N["ENTITY::SET_ENTITY_COORDS_NO_OFFSET"] = function(h, x, y, z) local e = ents[h]; e.x, e.y, e.z = x, y, z end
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
	local l = if k == "boat" then 12 elseif k == "plane" then 15 elseif k == "heli" then 11 elseif string.byte(m, 6) % 4 == 0 then 8.5 else 4.6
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
N["PLAYER::GET_PLAYER_WANTED_LEVEL"] = function() return world.wanted end
N["PLAYER::PLAYER_ID"] = function() return 0 end
N["MAP::BLIP_ADD_FOR_COORDS"] = function() blips += 1; return blips end
N["MAP::SET_BLIP_COORDS"] = function() return true end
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
N["VISE::_SMS_SEND"] = function() return 1 end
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
local plugin = { keeps = SEED % 2 == 0, armor = SEED % 3 == 0, free = SEED % 7 == 0, host = SEED % 5 ~= 0, chat = SEED % 4 ~= 0, kit = SEED % 6 ~= 0 }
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
		table.insert(later, function() emit("rgvi.loadout.ready", { version = "2.3.0", on = true, keeps = plugin.keeps, armored_vehicles = plugin.armor, everything_free = plugin.free }) end)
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
		table.insert(later, function() if ents[h] and rnd(3) > 1 then gone(h) end end)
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
local kit_frames, kit_pieces = 0, 0
local function kit_piece(name: string, many: ((any) -> number)?): any
	local f = traced(name)
	return function(...) kit_pieces += if many then many((...)) else 1; return f(...) end
end
local function letters(s: string): number local _, spaces = string.gsub(s, " ", ""); return #s - spaces end
local KIT = { GAME = {}, height = function() return 1080 end, width = function() return 1920 end, font_source = function() return if kit_frames > 30 then "game" else "kit" end,
	cap_size = function(c) return c * 1.4 end, rect = kit_piece("kit.rect"), line = kit_piece("kit.line"), text = kit_piece("kit.text", letters),
	measure = function(s, z) return #s * z * 0.5 end, line_height = function(z) return z * 1.2 end, shape = kit_piece("kit.shape"),
	button_size = function(_, z) return z, z end, icon = kit_piece("kit.icon"), count = function() return kit_pieces end,
	backend = function() return if kit_frames < 3 then nil else "game" end,
	begin_frame = function() kit_frames += 1; kit_pieces = 0 end,
	end_frame = function()
		if not OLD_MODULES and kit_pieces > 390 then note_error(string.format("Rafi's menu drew %d pieces, 390 fit", kit_pieces)) end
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
		joaat = joaat, mm3_64 = function(s) return "mm3:" .. s end, version = function() return { abi_minor = 8 } end,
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

local function start()
	scripts = {}
	for _, n in { "real_garages", "real_garages_garage" } do table.insert(scripts, make_script(n)) end
	Data = Data or scripts[1].req("real_garages_data")
	Models = Models or scripts[1].req("real_garages_models")
	SLOTS = SLOTS or scripts[1].req("real_garages_slots")
	Versions = Versions or scripts[1].req("real_garages_versionlist")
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
local function call(fn: string, a: any)
	trace("== app " .. fn .. " " .. tostring(a))
	emit(if on_old and not listeners["rgvi_phone.call"] then "phone_kit.call" else "rgvi_phone.call", { id = clock, app = if string.sub(fn, 1, 8) == "ssr.dev_" then "ssr-dev" else "sunshine", fn = fn, args = { a } })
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
	elseif r == 28 then call("ssr.gps_lot", pick(Data.lots).id)
	elseif r == 29 then call(if rnd(3) == 1 then "ssr.unregister" else "ssr.read_all", car_id())
	elseif r == 30 then call("ssr.hire_driver")
	elseif r <= 32 then call("ssr.status")
	elseif r == 33 then
		call(pick({ "ssr.dev_mark", "ssr.dev_near", "ssr.dev_add_slot", "ssr.dev_reset_slots", "ssr.dev_bay_reset", "ssr.dev_replay_msgs", "ssr.dev_fire_driver", "ssr.dev_tools", "ssr.dev_nothing", "ssr.nothing" }))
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

for n = 1, 5 do
	if n == 4 and SEED % 3 == 1 then make_old() end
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
				if not Live.records.look(c.look) and now.look == c.look then note_error("update, " .. when .. ": lost the look of " .. c.line) else l += 1 end
			end
			for key, b in receipts do
				local k = if book and string.sub(key, 1, #book + 1) == book .. ":" then string.sub(key, #book + 2) else nil
				if k and string.match(k, "^ss:(%d+):") == id and receipts_too then
					local got = s.receipts[k]
					if not got or got.spent ~= b.spent then note_error("update, " .. when .. ": lost the receipt " .. key) else r += 1 end
				end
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
-- The app's calls all at once: the game was paused with the app open, which asks for its status every 1.5 s (2026-12-24: the script was
-- stopped for good, with a delivery under way). Many vehicles, every message Marv has, a delivery asked for among them.
if not on_old then
	trace("== a pile of calls")
	for _ = 1, 60 do if not in_shop() then break end; keys[BACK] = true; tick(0.12); let_go(); tick(0.12) end
	inside = nil
	off()
	local req = scripts[1].req
	local Live, Core, Msgs, texts = req("real_garages_live"), req("real_garages_core"), req("real_garages_messages"), req("real_garages_marvtexts")
	Live.delivery, Live.job, Live.garage_hold = nil, nil, nil
	world.wanted = 0
	local s = Core.new()
	s.llc, s.driver, s.next = true, true, 100
	for _, l in Data.lots do s.lots[l.id] = true end
	for i = 1, 14 do table.insert(s.cars, { id = i, model = find_model(pick({ "zorrusso", "granger", "buffalo", "stanier" })), lot = Data.lots[1].id, slot = i, state = "parked" }) end
	for _, id in { "house", "free_car", "pitch", "llc", "first_lot", "driver", "driver_hired", "rafi_garage", "fleet5", "armed_fighter", "armed_attack", "armed_gunship" } do
		table.insert(s.msgs, { id = id, read = "r", param = if id == "first_lot" then Data.lots[1].id else "Comet (1988)" })
	end
	for _, l in Data.lots do table.insert(s.msgs, { id = "full_" .. l.id, read = "r" }) end
	Live.state = s
	wait(2)
	local got: { [number]: any } = {}
	local heard = function(m) got[m.id] = m end
	listeners["rgvi_phone.reply"] = listeners["rgvi_phone.reply"] or {}
	table.insert(listeners["rgvi_phone.reply"], heard)
	local function ask(id: number, fn: string, a: any) emit("rgvi_phone.call", { id = id, app = "sunshine", fn = fn, args = { a } }) end
	for i = 1, 25 do ask(9000 + i, "ssr.status") end
	ask(9100, "ssr.deliver", 3)
	for i = 1, 25 do ask(9200 + i, "ssr.status") end
	most_scanned = 0
	wait(4)
	print("PILE most characters scanned in a frame: " .. most_scanned)
	if not (got[9100] and got[9100].ok) then note_error("a pile of calls: the delivery wasn't taken: " .. tostring(got[9100] and got[9100].v)) end
	if not (Live.delivery and Live.delivery.id == 3) then note_error("a pile of calls: nothing is on its way") end
	-- the page gives up on a call after 5 s, so the last four are the ones it still waits for
	for i = 22, 25 do if not (got[9200 + i] and got[9200 + i].ok and got[9200 + i].v.open) then note_error("a pile of calls: a status wasn't answered") end end
	if got[9200 + 25] and not string.find(table.concat(got[9200 + 25].v.cars), '"coming":', 1, true) then note_error("a pile of calls: a status from before the delivery") end
	table.remove(listeners["rgvi_phone.reply"], table.find(listeners["rgvi_phone.reply"], heard))
	wait(20)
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
end
-- the vehicle search: every item set given back, and never the game's own search (it hangs the game)
if world.open_sets() > 0 then note_error(world.open_sets() .. " item sets left behind") end
if counts["VEHICLE::GET_CLOSEST_VEHICLE"] and OLD_MODULES == nil then note_error("GET_CLOSEST_VEHICLE was called") end
if #lines > 0 then print(table.concat(lines, "\n")) end
for e, n in errors do print("ERROR " .. n .. "x " .. e) end
print(string.format("END seed %d: %d calls traced, %d app answers, %d times inside a car", SEED, total, replies, went_inside))
