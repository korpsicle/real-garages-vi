-- Real Garages VI core: the ledger kept in each story save, and the rules on it. No game calls here, so it runs
-- (and is tested) outside the game: tests/core_test.luau.
--
-- The ledger is a table (Core.State) made from the save as it loads and written back with every change (real_garages_records), so it
-- reverts with the save: a fee paid and then a quit without saving gives back both the cash (the game) and the record (us).
-- It holds what must roll back with the save: the LLC, lots, vehicles, messages, spending, what each car had done at Rafi's.

local Core = {}

export type Car = { id: number, model: string, lot: string, slot: number, state: string, look: string?,
	eng: number?, body: number?, ver: number?,
	used: number?, -- while out: the higher, the more recently it was used (nil: before all that have one)
	plate: string?, -- the text on its license plate, bought at Rafi's: A-Z, 0-9 and spaces, 8 at most
	pos: { number }?, -- while out and left standing: x, y, z, heading
	trunk: { { { number } } }?, -- the bags in its trunk (real_garages_loot); a list is never changed, only replaced
	trailer: string? } -- linked trailer model hash (e.g. muckspreader)
-- health 0-100; nil is undamaged. ver: the preset it was made into
export type Msg = { id: string, read: string, param: string?, lot: string? }
export type Tx = { day: number, kind: string, amount: number, what: string }
export type State = { llc: boolean, gift: boolean, lots: { [string]: boolean }, cars: { Car }, next: number, msgs: { Msg },
	driver: boolean, day: number, runs: number, book: string?, story: string?, paid: { [string]: number }, cost: { [number]: number }, tx: { Tx },
	said: { [number]: boolean },
	-- Rafi's, for the refund: "ss:<car id>:<model name>" (or "game:<model name>" for a car only the game registered) -> what was
	-- spent on it and how much of that was cash. receipts_in: an older save's have been brought over (real_garages_shop_prices)
	receipts: { [string]: Receipt }, receipts_in: boolean?,
	texts: string?, -- which of Marv's texts you want: nil all, "some" what matters, "none"
	due: Due?, -- what was paid for a delivery or repair that isn't done yet
	extra: { any }? } -- what a newer version of the mod put in the save and this one doesn't know: written back as it was
-- cash: paid in cash, not with BuckMe. free: one of Rafi's free runs
export type Due = { id: number, delivery: number, repair: number, cash: boolean, free: boolean }
export type Receipt = { spent: number, cash: number }

Core.TX_KEEP = 20 -- recent payments kept in the save (the totals are kept for good)

function Core.new(): State
	return { llc = false, gift = false, lots = {}, cars = {}, next = 1, msgs = {}, driver = false, day = 0, runs = 0, paid = {},
		cost = {}, tx = {}, said = {}, receipts = {} }
end

local function word_ok(s: string): boolean
	return string.match(s, "^[%w_%-]+$") ~= nil
end

function Core.copy(s: State): State
	local t = Core.new()
	t.llc, t.gift, t.next, t.driver, t.day, t.runs, t.book, t.story = s.llc, s.gift, s.next, s.driver, s.day, s.runs, s.book, s.story
	for id, v in s.lots do t.lots[id] = v end
	for _, c in s.cars do
		table.insert(t.cars, { id = c.id, model = c.model, lot = c.lot, slot = c.slot, state = c.state, look = c.look,
			eng = c.eng, body = c.body, ver = c.ver, plate = c.plate, used = c.used, trunk = c.trunk, trailer = c.trailer, pos = if c.pos then table.clone(c.pos) else nil })
	end
	for _, m in s.msgs do table.insert(t.msgs, { id = m.id, read = m.read, param = m.param, lot = m.lot }) end
	for n in s.said do t.said[n] = true end
	for k, v in s.paid do t.paid[k] = v end
	for k, v in s.cost do t.cost[k] = v end
	for _, x in s.tx do table.insert(t.tx, { day = x.day, kind = x.kind, amount = x.amount, what = x.what }) end
	-- a receipt is never changed, only replaced
	t.receipts, t.receipts_in, t.extra, t.due, t.texts = table.clone(s.receipts), s.receipts_in, s.extra, s.due, s.texts
	return t
end

function Core.msg(s: State, id: string): Msg?
	for _, m in s.msgs do if m.id == id then return m end end
	return nil
end

-- Adds a message that has arrived (read: "u", "r" or "s"); an id already there is left as it is.
function Core.add_msg(s: State, id: string, read: string, param: string?): boolean
	if Core.msg(s, id) or not word_ok(id) then return false end
	table.insert(s.msgs, { id = id, read = read, param = param })
	return true
end

-- One of Marv's texts about what you did: an id like T1 (real_garages_marv), its number, the vehicle and lot it names.
-- One he sent before comes again at the end; past keep, the oldest go.
local function is_text(id: string): boolean
	return string.match(id, "^%u%d+$") ~= nil
end

function Core.add_text(s: State, id: string, number: number, param: string?, lot: string?, keep: number): boolean
	if not is_text(id) or (lot and not word_ok(lot)) then return false end
	for i, m in s.msgs do if m.id == id then table.remove(s.msgs, i); break end end
	table.insert(s.msgs, { id = id, read = "u", param = param, lot = lot })
	s.said[number] = true
	local n = 0
	for i = #s.msgs, 1, -1 do
		if is_text(s.msgs[i].id) then
			n += 1
			if n > keep then table.remove(s.msgs, i) end
		end
	end
	return true
end

function Core.car(s: State, id: number): Car?
	for _, c in s.cars do if c.id == id then return c end end
	return nil
end

function Core.remove_car(s: State, id: number): boolean
	for i, c in s.cars do
		if c.id == id then
			table.remove(s.cars, i)
			s.cost[id] = nil
			for k in table.clone(s.receipts) do if string.match(k, "^ss:(%d+):") == tostring(id) then s.receipts[k] = nil end end
			return true
		end
	end
	return false
end

-- The vehicles that are out, the one you've gone longest without using first.
function Core.out_cars(s: State): { Car }
	local list = {}
	for _, c in s.cars do if c.state == "out" then table.insert(list, c) end end
	table.sort(list, function(a, b)
		local ua, ub = a.used or 0, b.used or 0
		return if ua ~= ub then ua < ub else a.id < b.id
	end)
	return list
end

-- Marks a vehicle as the one used last. False if it already was (nothing to write).
function Core.touch(s: State, c: Car): boolean
	local top = 0
	for _, o in s.cars do if o.id ~= c.id and o.state == "out" then top = math.max(top, o.used or 0) end end
	if c.used and c.used > top then return false end
	c.used = top + 1
	return true
end

-- With at most `keep` vehicles out, the one that goes home next, or nil if there's room. extra: how many more are about
-- to go out; skip: never this one (you're in it); of: counts only the vehicles it says yes to (nil: all of them).
function Core.next_home(s: State, keep: number, extra: number, skip: number?, of: ((Car) -> boolean)?): Car?
	local list = {}
	for _, c in Core.out_cars(s) do if of == nil or of(c) then table.insert(list, c) end end
	if #list + extra <= math.max(1, keep) then return nil end
	for _, c in list do if c.id ~= skip then return c end end
	return nil
end

-- Who has a slot: the car assigned to it (parked or out; an out car keeps its slot until it parks elsewhere).
function Core.slot_owner(s: State, lot: string, slot: number): Car?
	for _, c in s.cars do if c.lot == lot and c.slot == slot then return c end end
	return nil
end

function Core.used_slots(s: State, lot: string): number
	local n = 0
	for _, c in s.cars do if c.lot == lot then n += 1 end end
	return n
end

function Core.free_slot(s: State, lot: string, slots: number): number?
	for i = 1, slots do
		if not Core.slot_owner(s, lot, i) then return i end
	end
	return nil
end

-- JSON text for a plain value (tables of strings, numbers, booleans; a table with [1] is a list, an empty one {}).
-- The app's status goes out with its big lists packed as text: VISE counts every value in an event (512 at most),
-- and 13 vehicles with their fields went over (2026-12-18). One text is one value, up to 16 KiB.
-- Each text is kept as it went out: gsub costs a step of VISE's 120,000 a frame for every character, and the app's status is
-- mostly the same names and messages every time (2026-12-24).
local JSON_KEEP = 1000
local json_kept: { [string]: string }, json_n = {}, 0
local ESCAPED = { '"', "\\", "\127" }
for i = 0, 31 do table.insert(ESCAPED, string.char(i)) end
-- Whether a text has anything to escape. A long one is looked through with plain finds, which cost a step each however long it is: with
-- every lot full, Marv's messages alone took the first status past what we allow in a frame (2026-12-29).
local function escapes(x: string): boolean
	if #x < 2 * #ESCAPED then return true end
	for _, ch in ESCAPED do if string.find(x, ch, 1, true) then return true end end
	return false
end
local function json_str(x: string): string
	local kept = json_kept[x]
	if kept then return kept end
	local out = if not escapes(x) then '"' .. x .. '"' else '"' .. string.gsub(x, '[%c"\\]', function(ch)
		if ch == '"' then return '\\"' elseif ch == "\\" then return "\\\\" elseif ch == "\n" then return "\\n" end
		return string.format("\\u%04x", string.byte(ch))
	end) .. '"'
	if json_n >= JSON_KEEP then json_kept, json_n = {}, 0 end
	json_kept[x] = out
	json_n += 1
	return out
end

function Core.json(v: any): string
	local t = type(v)
	if t == "nil" then return "null" end
	if t == "boolean" then return if v then "true" else "false" end
	if t == "number" then
		if v ~= v or v == math.huge or v == -math.huge then return "null" end
		if v == math.floor(v) and math.abs(v) < 2 ^ 53 then return string.format("%d", v) end
		return string.format("%.4f", v)
	end
	if t == "string" then return json_str(v) end
	if t == "table" then
		local out = {}
		if v[1] ~= nil then
			for i = 1, #v do out[i] = Core.json(v[i]) end
			return "[" .. table.concat(out, ",") .. "]"
		end
		local keys = {}
		for k in v do table.insert(keys, tostring(k)) end
		table.sort(keys)
		for _, k in keys do table.insert(out, json_str(k) .. ":" .. Core.json(v[k])) end
		return "{" .. table.concat(out, ",") .. "}"
	end
	return "null"
end

-- A price with the player's price_multiplier: whole dollars, and never free unless the multiplier is 0.
function Core.times(n: number, x: number): number
	if x == 1 or n <= 0 then return n end
	if x <= 0 then return 0 end
	return math.max(1, math.floor(n * x + 0.5))
end

-- What the settings file's price_multiplier counts as: 0 to 10; anything else is 1, so a slip never charges fifty times the price.
function Core.multiplier(v: any): number
	return if type(v) == "number" and v >= 0 and v <= 10 then v else 1
end

-- Metres to whole feet (lengths the player reads).
function Core.feet(m: number): number
	return math.floor(m * 3.28084 + 0.5)
end

-- Where a vehicle of this category is kept: "water" (boats, at a marina), "heli" (helipads and hangars), "plane"
-- (hangars), else "land". A lot lists the kinds it takes (data lots' `kinds`; a lot without the list takes land
-- vehicles).
-- game: what the game says the model is ("heli", "plane", "boat"; VEHICLE::IS_THIS_MODEL_A_*), which wins over the
-- category: a Cargobob or a Police Maverick is filed under Emergency & Military but is a helicopter.
function Core.kind(info: { string }?, game: string?): string
	if game == "boat" then return "water" end
	if game == "heli" or game == "plane" then return game end
	local cat = if info then info[3] else nil
	if cat == "Boats" then return "water" end
	if cat == "Helicopters" then return "heli" end
	if cat == "Planes" then return "plane" end
	return "land"
end

-- Aircraft fly in and are never delivered.
function Core.is_air(kind: string): boolean
	return kind == "heli" or kind == "plane"
end

-- A vehicle's name for a short notice: without its year ("Patriot (1992)" -> "Patriot").
function Core.short_title(t: string): string
	local short = string.gsub(t, "%s*%(%d%d%d%d%)$", "")
	return short
end

function Core.lot_takes(lot: any, kind: string): boolean
	for _, k in lot.kinds or { "land" } do if k == kind then return true end end
	return false
end

-- One space of a lot: what it takes and the biggest it takes (metres, by length or wingspan; nil: no limit).
-- A lot may set them per space (slot_info[i] = { kinds = {...}, max_len_m = n }), else the lot's own apply.
function Core.slot_takes(lot: any, i: number, kind: string): boolean
	local si = lot.slot_info and lot.slot_info[i]
	if si and si.kinds then
		for _, k in si.kinds do if k == kind then return true end end
		return false
	end
	return Core.lot_takes(lot, kind)
end

function Core.slot_max(lot: any, i: number): number?
	local si = lot.slot_info and lot.slot_info[i]
	if si then return si.max_len_m end
	return lot.max_len_m
end

-- A land vehicle's size by its length, width and height in metres (nil: the game didn't say, so standard): 1 standard, 2 large, 3 oversize, 4 giant.
Core.SIZES = { "standard", "large", "oversize", "giant" }
function Core.land_size(data: any, name: string?, l: number?, w: number?, h: number?): number
	local v = data.vehicle_sizes
	if name and v.models[name] then return v.models[name] end
	for i = 1, #v do
		if (l or 0) <= v[i][1] and (w or 0) <= v[i][2] and (h or 0) <= v[i][3] then return i end
	end
	return #v + 1
end

-- Whether two vehicles standing at these places touch, seen from above: each { x, y, heading, length, width }.
function Core.boxes_touch(a: { number }, b: { number }): boolean
	local dx, dy = b[1] - a[1], b[2] - a[2]
	for _, h in { a[3], a[3] + math.pi / 2, b[3], b[3] + math.pi / 2 } do
		local ux, uy = -math.sin(h), math.cos(h)
		local reach = 0
		for _, o in { a, b } do
			local c, s = math.abs(math.cos(o[3] - h)), math.abs(math.sin(o[3] - h))
			reach += (o[4] * c + o[5] * s) / 2
		end
		if math.abs(dx * ux + dy * uy) >= reach then return false end
	end
	return true
end

-- The biggest land vehicle a space takes, by the same sizes.
function Core.slot_size(lot: any, i: number): number
	local si = lot.slot_info and lot.slot_info[i]
	return (si and si.size) or lot.size or 1
end

-- The first free space for a land vehicle of this size, the smallest that takes it, so a car leaves the big ones free. Else nil and why, as
-- pick_slot: with "big", the biggest size there is a free space for.
function Core.pick_land(s: State, lot: any, n: number, size: number): (number?, string?, number?)
	local best, best_size, biggest = nil, #Core.SIZES + 1, nil
	for i = 1, n do
		if Core.slot_takes(lot, i, "land") and not Core.slot_owner(s, lot.id, i) then
			local takes = Core.slot_size(lot, i)
			biggest = math.max(biggest or 0, takes)
			if takes >= size and takes < best_size then best, best_size = i, takes end
		end
	end
	if best then return best, nil, nil end
	return nil, if biggest then "big" else "full", biggest
end

-- The free spaces of a lot that take a vehicle of this kind, land size (nil: not a land vehicle) and length (nil: not known, or a land one).
function Core.free_spaces(s: State, lot: any, n: number, kind: string, land: number?, size: number?): { number }
	local out = {}
	for i = 1, n do
		local m = Core.slot_max(lot, i)
		if Core.slot_takes(lot, i, kind) and not Core.slot_owner(s, lot.id, i) and (not land or Core.slot_size(lot, i) >= land)
			and (not size or not m or size <= m) then table.insert(out, i) end
	end
	return out
end

-- What a lot's listing says about size: nil for one without spaces for land vehicles.
-- say: puts words in the player's language (Lang.t)
function Core.sizes_text(lot: any, n: number, say: (string) -> string): string?
	local count, all = { 0, 0, 0, 0 }, 0
	for i = 1, n do
		if Core.slot_takes(lot, i, "land") then count[Core.slot_size(lot, i)] += 1; all += 1 end
	end
	if all == 0 then return nil end
	if count[1] == all then return say("standard size") end
	if count[2] == all then return say("up to large") end
	if count[3] == all then return say("up to oversize") end
	if count[4] == all then return say("any size") end
	local out = {}
	for i = #count, 1, -1 do if count[i] > 0 then table.insert(out, count[i] .. " " .. say(Core.SIZES[i])) end end
	return table.concat(out, ", ")
end

-- The first free space of a lot for a boat or aircraft of this kind and size (size nil: fits anywhere), or nil and why:
-- "full" (no free space takes it) or "big" (a free space takes it, but none is big enough; with the biggest limit).
function Core.pick_slot(s: State, lot: any, n: number, kind: string, size: number?): (number?, string?, number?)
	local any_free, best_max = false, nil
	for i = 1, n do
		if Core.slot_takes(lot, i, kind) and not Core.slot_owner(s, lot.id, i) then
			any_free = true
			local m = Core.slot_max(lot, i)
			if not size or not m or size <= m then return i, nil, nil end
			if not best_max or m > best_max then best_max = m end
		end
	end
	return nil, if any_free then "big" else "full", best_max
end

-- The registration fee for a model, from the data tables: fee, exact (the game's own fee, not an estimate), or
-- nil and why it can't be registered. info is the model's row from real_garages_models: { name, display name,
-- category } (nil if unknown); key is the model key ("0x..."); site: real_garages_fees (model name -> fee).
-- Returns (fee, true) for a known price, (fee, false) for an estimate, (fee, "off_books") for a vehicle the game
-- won't register, or (nil, why) for one Sunshine refuses.
-- Boats: the state doesn't register them, so Sunshine prices them by length (len_m, the model's length in metres),
-- data.boats.per_foot a foot, rounded to $50; returned as (fee, "boat"). Aircraft the same way with their
-- category's rates in data.aircraft, returned as (fee, "air").
-- kind (optional): Core.kind's answer, when the game says what the model is: a helicopter or plane filed under
-- another category is priced as an aircraft, a boat as a boat; in an off_books category, times off_books_x.
-- What an aircraft is armed with: its class id in data.armed (by model name), else, when the game says it has weapons
-- (armed_game), its class in if_armed or data.armed.unlisted, else nil.
function Core.armed_class(data: any, info: { string }?, armed_game: boolean?): string?
	local a = data.armed
	if not a then return nil end
	local listed = info and a.models[info[1]]
	if listed then return listed end
	if info and a.never and a.never[info[1]] then return nil end
	if armed_game then return (info and a.if_armed and a.if_armed[info[1]]) or a.unlisted end
	return nil
end

-- Whether an aircraft carries guns: what the game says (weapons), but for a searchlight alone, which it counts as one. slots: the slots
-- something is fitted in.
function Core.has_guns(data: any, weapons: boolean, slots: { [number]: any }): boolean
	if not weapons then return false end
	for slot in data.armed.slots do if slots[slot] then return true end end
	return slots[data.armed.light] == nil
end

-- armed_game (optional): the vehicle has guns (Core.has_guns). An armed aircraft costs its class's flat fee,
-- returned as (fee, "armed"), over every other price.
function Core.fee(data: any, info: { string }?, key: string?, site: { [string]: number }?, len_m: number?, kind: string?, armed_game: boolean?): (number?, boolean | string)
	local cat = if info then info[3] else nil
	if cat and data.refused[cat] then return nil, data.refused[cat] end
	local armed = Core.armed_class(data, info, armed_game)
	if armed and data.armed.classes[armed] then return data.armed.classes[armed].fee, "armed" end
	local exact = (info and data.fees[info[1]]) or (key and data.fees[key]) or (info and site and site[info[1]])
	if exact then return exact, true end
	local rate, tag = nil, nil
	if (cat == "Boats" or kind == "water") and data.boats then rate, tag = data.boats, "boat" end
	if data.aircraft then
		if kind == "heli" then rate, tag = data.aircraft["Helicopters"], "air"
		elseif kind == "plane" then rate, tag = data.aircraft["Planes"], "air"
		elseif cat and data.aircraft[cat] then rate, tag = data.aircraft[cat], "air" end
	end
	if rate then
		local x = if cat and data.off_books and data.off_books[cat] then (data.off_books_x or 1) else 1
		if not len_m or len_m <= 0 then return rate.unknown * x, false end
		local raw = rate.per_foot * Core.feet(len_m)
		return math.max(rate.min_fee, math.floor(raw / 50 + 0.5) * 50) * x, tag
	end
	local base = (cat and data.category_fees[cat]) or data.fee_unknown
	if cat and data.off_books and data.off_books[cat] then
		return math.floor(base * (data.off_books_x or 1)), "off_books"
	end
	return base, false
end

-- The same for a custom vehicle: (fee, "custom"), whatever its category or size; only guns cost what they always do. row: from
-- real_garages_customs, nil when it has no file.
function Core.custom_fee(data: any, row: any, armed: string?): (number?, boolean | string)
	if row and row.register == false then return nil, data.refused.custom end
	if armed and data.armed.classes[armed] then return data.armed.classes[armed].fee, "armed" end
	return (row and row.price) or data.fee_unknown, "custom"
end

-- How damaged a car is, 0 (as new) to 1 (wrecked): the worse of engine and body.
function Core.damage(c: Car): number
	return 1 - math.min(c.eng or 100, c.body or 100) / 100
end

-- What a delivery costs: (total, delivery, repair, free). With the driver hired and a free run left it's free.
-- reg_fee is the car's registration fee; miles from where the car is to you (nil: fixed where it stands, no delivery).
function Core.delivery_cost(s: State, c: Car, data: any, reg_fee: number, miles: number?): (number, number, number, boolean)
	local d = data.delivery
	if s.driver and s.runs < data.driver.free_per_day then return 0, 0, 0, true end
	local delivery = if miles then math.floor(d.base_fee + d.per_mile * miles + 0.5) else 0
	local repair = math.floor(Core.damage(c) * d.repair_pct * reg_fee + 0.5)
	return delivery + repair, delivery, repair, false
end

-- What moving a parked vehicle to another space costs: (total, whether it's one of the driver's free runs). miles nil: within its lot, for nothing.
function Core.move_cost(s: State, data: any, miles: number?): (number, boolean)
	if not miles then return 0, false end
	if s.driver and s.runs < data.driver.free_per_day then return 0, true end
	return math.floor(data.delivery.base_fee + data.delivery.per_mile * miles + 0.5), false
end

-- Books a payment on the ledger: the kind's total, the vehicle's (car_id), and a recent entry (the oldest dropped
-- past TX_KEEP). A refund is a negative amount. kind is one word: llc, lot, reg, delivery, repair, driver.
function Core.charge(s: State, kind: string, amount: number, what: string, car_id: number?)
	if amount == 0 then return end
	s.paid[kind] = (s.paid[kind] or 0) + amount
	if car_id then s.cost[car_id] = (s.cost[car_id] or 0) + amount end
	table.insert(s.tx, { day = s.day, kind = kind, amount = amount, what = what })
	while #s.tx > Core.TX_KEEP do table.remove(s.tx, 1) end
end

-- Takes back what's due, for a delivery or repair that never came: off the books, or the free run given back. Returns what to refund,
-- and how much of it in cash.
function Core.take_back(s: State, what: string): (number, number)
	local due = s.due
	s.due = nil
	if not due then return 0, 0 end
	local d = due :: Due
	if d.free then s.runs = math.max(0, s.runs - 1); return 0, 0 end
	local there = false
	for _, c in s.cars do if c.id == d.id then there = true end end
	local id = if there then d.id else nil
	Core.charge(s, "delivery", -d.delivery, what, id)
	Core.charge(s, "repair", -d.repair, what, id)
	local total = d.delivery + d.repair
	return total, if d.cash then total else 0
end

-- Makes the ledger smaller when the save has no room for it: the Spending list gives way first, oldest first (the totals stay), so
-- it can never stand in the way of a registration. Then Marv's oldest texts about what you did. False when there's nothing left to drop.
function Core.give_way(s: State): boolean
	if #s.tx > 0 then table.remove(s.tx, 1); return true end
	for i, m in s.msgs do if is_text(m.id) then table.remove(s.msgs, i); return true end end
	return false
end

-- Rafi's book ------------------------------------------------------------------------------------------------------
-- What's been spent on each car at Rafi's, for the refund, goes in the save (real_garages_records) under the second value; nil
-- for a car on nobody's books. The first is the key it had in the one file every playthrough shared (0.15.0 to 0.20.0-beta.2),
-- with the playthrough's id; up to 0.14.0 that file had it without.
function Core.book_key(book: string?, sunshine: any, game: boolean?, model: string?): (string?, string?)
	local old = if sunshine then "ss:" .. tostring(sunshine) .. ":" .. tostring(model)
		elseif game then "game:" .. tostring(model) else nil
	return if old and book then book .. ":" .. old else nil, old
end

-- Whether a car's log ({ { "Slot: Part name", price }, ... }) speaks of anything that's on the car now.
function Core.book_matches(log: any, on_car: { [string]: boolean }): boolean
	if type(log) ~= "table" then return false end
	for _, e in log do
		local text = if type(e) == "table" and type(e[1]) == "string" then e[1] else ""
		-- both a slot's name and a part's can hold a ": " of its own, so every tail is tried
		local at = string.find(text, ": ", 1, true)
		while at do
			if on_car[string.sub(text, at + 2)] then return true end
			at = string.find(text, ": ", at + 2, true)
		end
	end
	return false
end

-- An entry from before the id was in the key doesn't say whose it is, and it's worth a refund: it moves to this
-- playthrough only if something in its log is on the car. True when it moved (all is changed).
function Core.book_claim(all: any, key: string, old: string, on_car: { [string]: boolean }): boolean
	local b = all[old]
	if all[key] ~= nil or type(b) ~= "table" or not Core.book_matches(b.log, on_car) then return false end
	all[key], all[old] = b, nil
	return true
end

-- Whether this VISE is too old for our plugins, from what vise.version() gave. False when it can't be told.
function Core.vise_too_old(v: any, need: number): boolean
	return type(v) == "table" and v.abi_major == 1 and type(v.abi_minor) == "number" and v.abi_minor < need
end

-- What a visit to Rafi's leaves out of a car's look, and what belongs in it again (both go to Sunshine as he closes).
-- slots: the ones looked at, what's on each and what was tried. gone: what Back to Factory Look took off. built: what the
-- last preset or factory look bought put on. never: trackers. A part of the build is never left out for having been taken
-- off before it, in this visit or an earlier one: a car came back from a load without them (2026-12-23).
-- own: every part that became the car's own in this visit, also what a bundle brought: a paint's color, finish and shift,
-- looked at in an earlier visit, stayed left out and a load lost the paint (user, 2026-12-25). sure: what a bundle bought
-- a moment ago brings, on the car yet or not.
function Core.visit_parts(slots: { any }, gone: { number }, built: { [number]: boolean }, never: { number },
	own: { [number]: boolean }?, sure: { number }?): ({ number }, { number })
	local skipped, kept, out = {}, {}, {}
	local function skip(x: number)
		if not out[x] then out[x] = true; table.insert(skipped, x) end
	end
	for _, slot in slots do
		for x in slot.tried do if x ~= slot.on then skip(x) end end
	end
	for _, x in never do skip(x) end
	local mine: { [number]: boolean } = own or {}
	for x in built do if not out[x] then table.insert(kept, x) end end
	for x in mine do if not out[x] then table.insert(kept, x) end end
	for _, x in sure or {} do table.insert(kept, x) end -- (what's kept wins over what's left out: garage_hold)
	for _, x in gone do if not built[x] and not mine[x] then skip(x) end end
	for _, slot in slots do if slot.on ~= 0 then table.insert(kept, slot.on) end end
	return skipped, kept
end

-- The game's id of a story (16 hex digits, from rgvi-loadout) as the ledger keeps it; nil when the game has none to give.
function Core.story_id(hex: any): string?
	if type(hex) ~= "string" or not string.match(hex, "^%x+$") or #hex ~= 16 or not string.find(hex, "[^0]") then return nil end
	return string.format("%08X", bit32.bxor(tonumber(string.sub(hex, 1, 8), 16) :: number, tonumber(string.sub(hex, 9), 16) :: number))
end

-- Whether Marv takes registrations from you: with the LLC, or with any space of yours (the free one, before it).
function Core.in_business(s: State): boolean
	return s.llc or next(s.lots) ~= nil
end

-- How the game takes money (user, 2026-12-23): $1 to $999 in cash, or with BuckMe when your pocket is short; $1,000 and up
-- always with BuckMe. True when this one is paid in cash.
Core.CASH_BELOW = 1000
function Core.in_cash(amount: number, wallet: number): boolean
	return amount > 0 and amount < Core.CASH_BELOW and wallet >= amount
end

return Core
