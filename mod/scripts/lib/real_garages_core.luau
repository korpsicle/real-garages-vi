-- Real Garages VI core: the ledger kept in each story save, and the rules on it. No game calls here, so it runs
-- (and is tested) outside the game: tests/core_test.luau.
--
-- The ledger is the save blob (vise.gameui.save_get/save_set, at most 4096 bytes). It reverts with the save: a fee
-- paid and then a quit without saving gives back both the cash (the game) and the record (us). It holds what must
-- roll back with the save: the LLC, owned lots, registered vehicles (model, lot, slot, state, look id). Looks
-- themselves are too big for it and live in the mod's own storage (real_garages_looks).
--
-- Format, one record a line, fields separated by spaces:
--   RGVI 1
--   llc
--   book <id>                   this playthrough's id (8 hex digits): the mod's look store remembers, per book, the
--                               looks its cars use, so playing another save never drops them (0.10.3)
--   story <id>                  the game's id of the story this ledger belongs to, folded to 8 hex digits (Core.story_id)
--   gift                        Marv's free registration, not used yet (the starter deal)
--   lot <lot id>
--   next <next vehicle id>
--   car <id> <model 0x...> <lot id> <slot> <p|o> <look id or -> [<engine>/<body> health, 0-100, or ->]
--       [<version>]             the model preset it was last made into (8 hex digits, Rafi's Presets or a standout
--                               registered as it was found): its name (Valiant Tempesta) is the car's (0.13.0)
--   out <car id> [<x> <y> <z> <heading>]   a vehicle that's out, least recently used first, and where it stands if you
--                               left it somewhere (whole metres would be too coarse: 0.1 m, heading 0.01 rad)
--   msgs <message> <message>... Marv's messages that have arrived, in the order they came (0.16.0), each
--                               [+|~]<message id>[:<parameter>[:<lot id>]]
--   said <hex>                  which of his texts about what you do he has sent (their numbers, four to a digit)
--   msg <message id> <u|r|s> <parameter or ->   how up to 0.15.1 wrote a message: still read
--   driver                      the personal driver & mechanic is hired
--   runs <day> <used>           the in-game day count, and the driver's free runs used that day
--   paid <kind> <dollars>       what's been spent on each kind (llc, lot, reg, delivery, repair, driver), all time
--   cost <car id> <dollars>     what's been spent on one registered vehicle (registration, deliveries, repairs)
--   tx <day> <kind> <dollars> <what>   a recent payment (the last Core.TX_KEEP), oldest first; what is the rest of
--                               the line, plain text (escaping doubled a lot's name; 0.6.0's first entries were
--                               %-escaped and still read). A negative amount is a refund.
-- p = parked at its lot, o = out in the world. A message is read, or + unread (u), or ~ settled without being sent (s: a listing that was
-- already on the market when the LLC was formed). Its parameter (a lot or vehicle name) is %-escaped to one word.

local Core = {}

export type Car = { id: number, model: string, lot: string, slot: number, state: string, look: string?,
	eng: number?, body: number?, ver: number?,
	used: number?, -- while out: the higher, the more recently it was used (nil: before all that have one)
	pos: { number }? } -- while out and left standing: x, y, z, heading
-- health 0-100; nil is undamaged. ver: the preset it was made into
export type Msg = { id: string, read: string, param: string?, lot: string? }
export type Tx = { day: number, kind: string, amount: number, what: string }
export type State = { llc: boolean, gift: boolean, lots: { [string]: boolean }, cars: { Car }, next: number, msgs: { Msg },
	driver: boolean, day: number, runs: number, book: string?, story: string?, paid: { [string]: number }, cost: { [number]: number }, tx: { Tx },
	said: { [number]: boolean } }

Core.MAX_BYTES = 4096
Core.TX_KEEP = 6 -- (9 until the free space at the house and the story's id, 2026-12-23) recent payments kept in the save (the totals are kept for good); was 20 until the 17th space made the worst case too big (2026-12-19), 12 until the vehicles left out were written down (2026-12-22)

function Core.new(): State
	return { llc = false, gift = false, lots = {}, cars = {}, next = 1, msgs = {}, driver = false, day = 0, runs = 0, paid = {},
		cost = {}, tx = {}, said = {} }
end

local function word_ok(s: string): boolean
	return string.match(s, "^[%w_%-]+$") ~= nil
end

-- A parameter as one word: anything but letters and digits becomes %XX.
function Core.escape(s: string): string
	return (string.gsub(s, "[^%w]", function(ch) return string.format("%%%02X", string.byte(ch)) end))
end

function Core.unescape(s: string): string
	return (string.gsub(s, "%%(%x%x)", function(h) return string.char(tonumber(h, 16) :: number) end))
end

function Core.encode(s: State): string
	local out = { "RGVI 1" }
	if s.llc then table.insert(out, "llc") end
	if s.gift then table.insert(out, "gift") end
	if s.book then table.insert(out, "book " .. s.book) end
	if s.story then table.insert(out, "story " .. s.story) end
	local ids = {}
	for id in s.lots do table.insert(ids, id) end
	table.sort(ids)
	for _, id in ids do table.insert(out, "lot " .. id) end
	table.insert(out, "next " .. tostring(s.next))
	if s.driver then table.insert(out, "driver") end
	if s.day > 0 or s.runs > 0 then table.insert(out, string.format("runs %d %d", s.day, s.runs)) end
	local kinds = {}
	for k in s.paid do table.insert(kinds, k) end
	table.sort(kinds)
	for _, k in kinds do if s.paid[k] ~= 0 then table.insert(out, string.format("paid %s %d", k, s.paid[k])) end end
	local cids = {}
	for id in s.cost do table.insert(cids, id) end
	table.sort(cids)
	for _, id in cids do if s.cost[id] ~= 0 then table.insert(out, string.format("cost %d %d", id, s.cost[id])) end end
	for _, t in s.tx do
		local what = string.gsub(t.what, "[%c]", " ")
		table.insert(out, string.format("tx %d %s %d %s", t.day, t.kind, t.amount, what))
	end
	for _, c in s.cars do
		local health = if c.eng or c.body then string.format("%d/%d", c.eng or 100, c.body or 100) else "-"
		table.insert(out, string.format("car %d %s %s %d %s %s %s%s", c.id, c.model, c.lot, c.slot,
			if c.state == "parked" then "p" else "o", c.look or "-", health,
			if c.ver then string.format(" %08X", c.ver) else ""))
	end
	for _, c in Core.out_cars(s) do
		if c.pos then
			table.insert(out, string.format("out %d %.1f %.1f %.1f %.2f", c.id, c.pos[1], c.pos[2], c.pos[3], c.pos[4] or 0))
		elseif c.used then
			table.insert(out, "out " .. c.id)
		end
	end
	local msgs = {}
	for _, m in s.msgs do
		-- a settled listing of a lot you own by now can never come up again: not worth its bytes
		local settled = if m.read == "s" then string.match(m.id, "^listed_(.+)$") else nil
		if settled and s.lots[settled] then continue end
		table.insert(msgs, (if m.read == "u" then "+" elseif m.read == "s" then "~" else "") .. m.id
			.. (if m.param or m.lot then ":" .. (if m.param then Core.escape(m.param) else "") else "")
			.. (if m.lot then ":" .. m.lot else ""))
	end
	if #msgs > 0 then table.insert(out, "msgs " .. table.concat(msgs, " ")) end
	local top, hex = 0, {}
	for n in s.said do top = math.max(top, n) end
	for at = 1, top, 4 do
		local d = 0
		for i = 0, 3 do if s.said[at + i] then d += bit32.lshift(1, i) end end
		table.insert(hex, string.format("%x", d))
	end
	if top > 0 then table.insert(out, "said " .. table.concat(hex)) end
	return table.concat(out, "\n")
end

-- nil payload (a save from before the mod, or one it never touched) is a fresh ledger.
function Core.decode(payload: string?): (State?, string?)
	local s = Core.new()
	if payload == nil or payload == "" then return s, nil end
	-- the M0 field test's notes ("test note #1, written in load generation 3") came before the ledger
	if string.sub(payload, 1, 11) == "test note #" then return s, nil end
	local lines = string.split(payload, "\n")
	local outs = {}
	if lines[1] ~= "RGVI 1" then return nil, "not a Real Garages VI ledger (or a newer version): " .. string.sub(lines[1], 1, 20) end
	for i = 2, #lines do
		local f = string.split(lines[i], " ")
		local kind = f[1]
		if kind == "llc" then
			s.llc = true
		elseif kind == "gift" then
			s.gift = true
		elseif kind == "book" and f[2] and word_ok(f[2]) then
			s.book = f[2]
		elseif kind == "story" and f[2] and string.match(f[2], "^%x%x%x%x%x%x%x%x$") then
			s.story = f[2]
		elseif kind == "lot" and f[2] and word_ok(f[2]) then
			s.lots[f[2]] = true
		elseif kind == "next" then
			s.next = math.max(s.next, tonumber(f[2]) or 1)
		elseif kind == "driver" then
			s.driver = true
		elseif kind == "runs" then
			s.day, s.runs = math.max(0, tonumber(f[2]) or 0), math.max(0, tonumber(f[3]) or 0)
		elseif kind == "car" and #f >= 7 then
			local id, slot = tonumber(f[2]), tonumber(f[5])
			if not (id and slot and string.match(f[3], "^0x%x+$") and word_ok(f[4])) then
				return nil, "bad car record on line " .. i
			end
			local eng, body = nil, nil
			if f[8] and f[8] ~= "-" then
				local e, b = string.match(f[8], "^(%d+)/(%d+)$")
				if e then eng, body = math.clamp(tonumber(e) :: number, 0, 100), math.clamp(tonumber(b) :: number, 0, 100) end
				if eng == 100 and body == 100 then eng, body = nil, nil end
			end
			local ver = if f[9] and string.match(f[9], "^%x%x%x%x%x%x%x%x$") then tonumber(f[9], 16) else nil
			table.insert(s.cars, {
				id = id, model = "0x" .. string.upper(string.sub(f[3], 3)), lot = f[4], slot = slot,
				state = if f[6] == "p" then "parked" else "out", look = if f[7] == "-" then nil else f[7],
				eng = eng, body = body, ver = if ver and ver ~= 0 then ver else nil,
			})
			s.next = math.max(s.next, id + 1)
		elseif kind == "out" and tonumber(f[2]) then
			table.insert(outs, f) -- the car records may come after
		elseif kind == "paid" and f[2] and word_ok(f[2]) and tonumber(f[3]) then
			s.paid[f[2]] = tonumber(f[3]) :: number
		elseif kind == "cost" and tonumber(f[2]) and tonumber(f[3]) then
			s.cost[tonumber(f[2]) :: number] = tonumber(f[3]) :: number
		elseif kind == "tx" and #f >= 5 and tonumber(f[2]) and word_ok(f[3]) and tonumber(f[4]) then
			local what = table.concat(f, " ", 5)
			if not string.find(what, " ", 1, true) and string.find(what, "%%%x%x") then what = Core.unescape(what) end
			table.insert(s.tx, { day = tonumber(f[2]) :: number, kind = f[3], amount = tonumber(f[4]) :: number,
				what = what })
		elseif kind == "msg" and #f >= 3 and word_ok(f[2]) and (f[3] == "u" or f[3] == "r" or f[3] == "s") then
			if not Core.msg(s, f[2]) then
				table.insert(s.msgs, { id = f[2], read = f[3], param = if f[4] and f[4] ~= "-" then Core.unescape(f[4]) else nil })
			end
		elseif kind == "msgs" then
			for k = 2, #f do
				local flag, id, rest = string.match(f[k], "^([%+~]?)([%w_%-]+)(.*)$")
				if id and not Core.msg(s, id) then
					local param, lot = string.match(rest :: string, "^:([%w%%]*):?([%w_%-]*)$")
					table.insert(s.msgs, { id = id, read = if flag == "+" then "u" elseif flag == "~" then "s" else "r",
						param = if param and param ~= "" then Core.unescape(param) else nil,
						lot = if lot and lot ~= "" then lot else nil })
				end
			end
		elseif kind == "said" and f[2] and string.match(f[2], "^%x+$") then
			for k = 1, #f[2] do
				local d = tonumber(string.sub(f[2], k, k), 16) :: number
				for b = 0, 3 do if bit32.btest(d, bit32.lshift(1, b)) then s.said[(k - 1) * 4 + b + 1] = true end end
			end
		elseif kind ~= "" and kind ~= nil then
			-- a record kind from a newer version: ignored, never fatal
		end
	end
	for i, f in outs do
		local c = Core.car(s, tonumber(f[2]) :: number)
		if c and c.state == "out" then
			c.used = i
			local x, y, z, h = tonumber(f[3]), tonumber(f[4]), tonumber(f[5]), tonumber(f[6])
			if x and y and z and h then c.pos = { x, y, z, h } end
		end
	end
	return s, nil
end

function Core.copy(s: State): State
	local t = Core.new()
	t.llc, t.gift, t.next, t.driver, t.day, t.runs, t.book, t.story = s.llc, s.gift, s.next, s.driver, s.day, s.runs, s.book, s.story
	for id, v in s.lots do t.lots[id] = v end
	for _, c in s.cars do
		table.insert(t.cars, { id = c.id, model = c.model, lot = c.lot, slot = c.slot, state = c.state, look = c.look,
			eng = c.eng, body = c.body, ver = c.ver, used = c.used, pos = if c.pos then table.clone(c.pos) else nil })
	end
	for _, m in s.msgs do table.insert(t.msgs, { id = m.id, read = m.read, param = m.param, lot = m.lot }) end
	for n in s.said do t.said[n] = true end
	for k, v in s.paid do t.paid[k] = v end
	for k, v in s.cost do t.cost[k] = v end
	for _, x in s.tx do table.insert(t.tx, { day = x.day, kind = x.kind, amount = x.amount, what = x.what }) end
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
		if c.id == id then table.remove(s.cars, i); s.cost[id] = nil; return true end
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
local function json_str(x: string): string
	return '"' .. string.gsub(x, '[%c"\\]', function(ch)
		if ch == '"' then return '\\"' elseif ch == "\\" then return "\\\\" elseif ch == "\n" then return "\\n" end
		return string.format("\\u%04x", string.byte(ch))
	end) .. '"'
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

-- The first free space of a lot for a vehicle of this kind and size (size nil: fits anywhere), or nil and why:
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
-- What an aircraft is armed with: its class id in data.armed (by model name), else data.armed.unlisted when the game
-- says it has weapons (armed_game), else nil.
function Core.armed_class(data: any, info: { string }?, armed_game: boolean?): string?
	local a = data.armed
	if not a then return nil end
	local listed = info and a.models[info[1]]
	if listed then return listed end
	if info and a.never and a.never[info[1]] then return nil end
	if armed_game then return a.unlisted end
	return nil
end

-- armed_game (optional): the game says this vehicle has weapons. An armed aircraft costs its class's flat fee,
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

-- Books a payment on the ledger: the kind's total, the vehicle's (car_id), and a recent entry (the oldest dropped
-- past TX_KEEP). A refund is a negative amount. kind is one word: llc, lot, reg, delivery, repair, driver.
function Core.charge(s: State, kind: string, amount: number, what: string, car_id: number?)
	if amount == 0 then return end
	s.paid[kind] = (s.paid[kind] or 0) + amount
	if car_id then s.cost[car_id] = (s.cost[car_id] or 0) + amount end
	table.insert(s.tx, { day = s.day, kind = kind, amount = amount, what = what })
	while #s.tx > Core.TX_KEEP do table.remove(s.tx, 1) end
end

-- The Spending list gives way first: past the blob's size, its oldest entries are dropped (the totals stay), so the
-- list can never stand in the way of a registration. Then Marv's oldest texts about what you did. Returns how many went.
function Core.make_room(s: State): number
	local n = 0
	while #s.tx > 0 and #Core.encode(s) > Core.MAX_BYTES do
		table.remove(s.tx, 1)
		n += 1
	end
	local i = 1
	while i <= #s.msgs and #Core.encode(s) > Core.MAX_BYTES do
		if is_text(s.msgs[i].id) then table.remove(s.msgs, i); n += 1 else i += 1 end
	end
	return n
end

-- A plain check that the ledger fits the save blob.
function Core.fits(s: State): (boolean, number)
	local n = #Core.encode(s)
	return n <= Core.MAX_BYTES, n
end

-- Rafi's book ------------------------------------------------------------------------------------------------------
-- What's been spent on each car at Rafi's, for the refund, is in his script's own storage. Its keys carry the
-- playthrough's id, so another save's car with the same number and model has its own. nil: nothing to book under yet
-- (no playthrough id, or a car on nobody's books). The second value is the key it had up to 0.14.0, without the id.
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
function Core.visit_parts(slots: { any }, gone: { number }, built: { [number]: boolean }, never: { number }): ({ number }, { number })
	local skipped, kept, out = {}, {}, {}
	local function skip(x: number)
		if not out[x] then out[x] = true; table.insert(skipped, x) end
	end
	for _, slot in slots do
		for x in slot.tried do if x ~= slot.on then skip(x) end end
	end
	for _, x in never do skip(x) end
	for x in built do if not out[x] then table.insert(kept, x) end end
	for _, x in gone do if not built[x] then skip(x) end end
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
