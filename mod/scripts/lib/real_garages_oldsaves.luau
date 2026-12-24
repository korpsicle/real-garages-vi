-- Real Garages VI: reading what versions up to 0.20.0-beta.2 left behind. All of the mod's care for older saves is in this file: the
-- first time such a save is loaded, everything goes over into real_garages_records' format, and nothing here is written.
--
-- Those versions kept three things in three places: the ledger in the save, as text; every vehicle's look in one file for all
-- playthroughs (.data/real_garages.json); and Rafi's receipts in another (.data/real_garages_garage.json). The files stay as they are,
-- so a save from back then can be loaded at any time.
--
-- Format, one record a line, fields separated by spaces:
--   RGVI 1
--   llc
--   book <id>                   this playthrough's id (8 hex digits, 0.10.3): Rafi's receipts were filed under it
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
--   tx <day> <kind> <dollars> <what>   a recent payment (the last few), oldest first; what is the rest of
--                               the line, plain text (escaping doubled a lot's name; 0.6.0's first entries were
--                               %-escaped and still read). A negative amount is a refund.
-- p = parked at its lot, o = out in the world. A message is read, or + unread (u), or ~ settled without being sent (s: a listing that was
-- already on the market when the LLC was formed). Its parameter (a lot or vehicle name) is %-escaped to one word.
-- No game calls here: tests/save_test.luau runs it (so real_garages_core is handed in, not required).

local function unescape(s: string): string
	return (string.gsub(s, "%%(%x%x)", function(h) return string.char(tonumber(h, 16) :: number) end))
end

local function word_ok(s: string): boolean
	return string.match(s, "^[%w_%-]+$") ~= nil
end

local Old = {}

-- The ledger of a save an older version wrote, or nil and why not. Core: real_garages_core.
function Old.ledger(Core: any, payload: string): (any, string?)
	local s = Core.new()
	local lines = string.split(payload, "\n")
	local outs = {}
	if lines[1] ~= "RGVI 1" then return nil, "not a Real Garages VI ledger: " .. string.sub(lines[1], 1, 20) end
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
			if not string.find(what, " ", 1, true) and string.find(what, "%%%x%x") then what = unescape(what) end
			table.insert(s.tx, { day = tonumber(f[2]) :: number, kind = f[3], amount = tonumber(f[4]) :: number,
				what = what })
		elseif kind == "msg" and #f >= 3 and word_ok(f[2]) and (f[3] == "u" or f[3] == "r" or f[3] == "s") then
			if not Core.msg(s, f[2]) then
				table.insert(s.msgs, { id = f[2], read = f[3], param = if f[4] and f[4] ~= "-" then unescape(f[4]) else nil })
			end
		elseif kind == "msgs" then
			for k = 2, #f do
				local flag, id, rest = string.match(f[k], "^([%+~]?)([%w_%-]+)(.*)$")
				if id and not Core.msg(s, id) then
					local param, lot = string.match(rest :: string, "^:([%w%%]*):?([%w_%-]*)$")
					table.insert(s.msgs, { id = id, read = if flag == "+" then "u" elseif flag == "~" then "s" else "r",
						param = if param and param ~= "" then unescape(param) else nil,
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

local DEC = {}
for i = 1, 64 do DEC[string.byte("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", i)] = i - 1 end

local function unpack_look(packed: string): { number }?
	local bytes = {}
	for i = 1, #packed, 4 do
		local q = { string.byte(packed, i, i + 3) }
		if #q < 4 then return nil end
		local v, pad = 0, 0
		for k = 1, 4 do
			local d = DEC[q[k]]
			if q[k] == 61 then d = 0; pad += 1 elseif d == nil then return nil end
			v = v * 64 + d
		end
		table.insert(bytes, bit32.rshift(v, 16))
		if pad < 2 then table.insert(bytes, bit32.band(bit32.rshift(v, 8), 255)) end
		if pad < 1 then table.insert(bytes, bit32.band(v, 255)) end
	end
	if #bytes % 4 ~= 0 then return nil end
	local items = {}
	for i = 1, #bytes, 4 do
		table.insert(items, bytes[i] + bytes[i + 1] * 256 + bytes[i + 2] * 65536 + bytes[i + 3] * 16777216)
	end
	return items
end

-- A look by its id, from the file all playthroughs shared. store: vise.storage of the main script.
function Old.look(store: any, id: string): { number }?
	local e = store.get("look:" .. id)
	return if type(e) == "table" and type(e.p) == "string" then unpack_look(e.p) else nil
end

-- Rafi's receipts were filed under "<playthrough>:<key>" (0.15.0 on; before that, with no playthrough: Core.book_claim). all: what
-- was in his file. Gives this playthrough's, by key. What each purchase was is only used by book_claim; the refund goes by the sum.
function Old.receipts(all: any, book: string?): { [string]: any }
	local out = {}
	if type(all) ~= "table" or not book then return out end
	for k, b in all do
		if type(k) == "string" and string.sub(k, 1, #book + 1) == book .. ":" and type(b) == "table" and tonumber(b.spent) then
			out[string.sub(k, #book + 2)] = { spent = tonumber(b.spent), cash = tonumber(b.cash) or 0 }
		end
	end
	return out
end

return Old
