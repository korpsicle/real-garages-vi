-- Real Garages VI: a save's records, packed into the save itself. Every save has all of its own; nothing is shared between them.
--
-- VISE keeps blobs of 4096 bytes in each story save, 16 names for all mods together. So everything is written in as few bits as it
-- takes (real_garages_bits, real_garages_lookcodes), and goes in one blob for as long as it fits, which is about 30 vehicles:
--
--   Real Garages VI              "RGVI 2\n", a check (u32: FNV-1a of the rest, four bytes at a time), then the parts
--   Real Garages VI 2, 3 ...     only when the first is full: "RGVL 1\n", then looks: id (u32), length (u16), the look. 40 or more each.
--                                "-" when it isn't needed any more
--
-- A part is a number (u8), its length in bytes (u16) and its bits:
--   1  the company: LLC, starter deal, driver, receipts brought over; book, story; next vehicle, day, runs; lots; totals spent
--   2  the vehicles, with their health, version, costs and what Rafi had; then those that are out, the last used last, and where they stand
--   3  the looks they wear, in the order the vehicles name them: id, and the look itself when it's in this blob; and how many blobs of looks there are
--   4  Marv's messages, and which of his texts he has sent
--   5  the Spending list
--   6  Rafi's receipts for cars that aren't Sunshine's
--   7  the license plates with a text of their own, by the vehicle's number (its place changes when an older version takes one away)
--   8  a delivery or repair that's paid for and not done yet: the vehicle's number, free run, in cash, the two fees
--   9  which of Marv's texts are wanted: 1 what matters, 2 none (no part: all)
--   10 the bags in the vehicles' trunks, by the vehicle's number: for each its loot (place in real_garages_loot's list, how many)
--   11 linked trailers, by the vehicle's number: 64-bit model hash (e.g. muckspreader)
--
-- WHAT A PART SAYS NEVER CHANGES: something new gets a part of its own, with the next number. A version that doesn't know a part writes it
-- back as it was, unless its number is 128 or more: that means the save makes no sense without it, and then an older version
-- of the mod says so and leaves the save alone. That's all the care for other versions there has to be from here on
-- (real_garages_oldsaves has it for those up to 0.20.0-beta.2).
--
-- The game can save between any two of our writes. The first blob is written in one go and is always whole; so looks go in the others
-- before it speaks of them, and leave them only once it doesn't any more. A look goes by its id, a hash of its parts, so one that's
-- left over from another time or another playthrough can do no harm.
--
-- No game calls here: tests/save_test.luau runs it (so the modules it needs are handed in, not required).

local Records = {}

Records.BYTES = 4096 -- VISE's limit for a blob
Records.PAGES = 12 -- blobs of looks at most: with the first full of vehicles, that's more than there can be
Records.MARK, Records.PAGE_MARK, Records.EMPTY = "RGVI 2\n", "RGVL 1\n", "-"
Records.ROOM = 1000 -- with less room left than this, the next blob is asked for: first asked for later, it can be refused until the next load
Records.BACK = 600 -- the looks come back into the first blob when there's this much room to spare, so they don't go to and fro
Records.TRUNKS_MOST = 600 -- bytes of the first blob for what's in the trunks, some 40 vehicles with two full bags: past it the last vehicles' isn't kept
Records.NEWER = "they're from a newer version of the mod"
Records.FULL = "Sunshine's records are full."
Records.TAKEN = "No save space left: other mods use it."

local COMPANY, CARS, LOOKS, MAIL, SPENDING, OTHERS, PLATES, DUE, TEXTS, TRUNKS, TRAILERS = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11
local LETTERS = " ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789" -- of a plate, 6 bits each
local MUST_KNOW = 128
local WANTED = { some = 1, none = 2 }
local HAS_WANTED = { "some", "none" }
local READ = { r = 0, u = 1, s = 2 }
local HAS_READ = { [0] = "r", "u", "s" }

local function check_of(text: string, from: number): number
	local h, b, n = 2166136261, buffer.fromstring(text), #text
	for i = from - 1, n - 1, 4 do
		local v = if i + 4 <= n then buffer.readu32(b, i) else buffer.readbits(b, i * 8, (n - i) * 8)
		h = bit32.bxor(h, v)
		h = ((h * 403) % 4294967296 + bit32.lshift(h, 24)) % 4294967296 -- h * 16777619 mod 2^32
	end
	return h
end

-- kit: { Core, Bits, Codes, Looks, Old (the modules), codec (LookCodes.new), old_look = (id) -> parts or nil (the file all playthroughs shared) }
-- get(name) -> generation, text, why (vise.gameui.save_get); set(name, generation, text) -> ok, why. name: "" is the first blob, else " 2"...
function Records.new(kit: any, get: (string) -> (any, any, any), set: (string, number, string) -> (any, any))
	local Core, Bits, Codes, Looks = kit.Core, kit.Bits, kit.Codes, kit.Looks
	local put, num, flag = Bits.put, Bits.num, Bits.flag
	local self = {
		unread = false, -- a blob couldn't be read at this load: the looks in it are still in the save, and nothing is written over them
		old = false, -- an older version wrote this save: it isn't in this format yet
	}

	local word_at, model_at, name_at = {}, {}, {}
	for i, w in Codes.words do word_at[w] = i end
	for i, m in Codes.models do model_at[m[1]] = i; name_at[m[2]] = i end

	-- The pieces ----------------------------------------------------------------------------------------------------
	-- A word: from the list, a model's name, 8 hex digits, or in full.
	local function word(w: any, s: string)
		if word_at[s] then put(w, 2, 1); num(w, word_at[s] - 1)
		elseif name_at[s] then put(w, 2, 2); num(w, name_at[s] - 1)
		elseif #s == 8 and string.match(s, "^[%dA-F]+$") then put(w, 2, 3); put(w, 32, tonumber(s, 16))
		else put(w, 2, 0); Bits.str(w, s) end
	end
	local function get_word(r: any): string
		local from = Bits.get(r, 2)
		if from == 0 then return Bits.get_str(r) end
		if from == 3 then return string.format("%08X", Bits.get(r, 32)) end
		local i = Bits.get_num(r) + 1
		if from == 1 then return Codes.words[i] or error(Records.NEWER, 0) end
		return (Codes.models[i] or error(Records.NEWER, 0))[2]
	end

	-- An id of 8 hex digits, small or capital; or any other text, or none.
	local function id8(w: any, s: string?)
		if not s then put(w, 2, 0); return end
		local case = if #s ~= 8 then 3 elseif string.match(s, "^[%da-f]+$") then 1 elseif string.match(s, "^[%dA-F]+$") then 2 else 3
		put(w, 2, case)
		if case == 3 then Bits.str(w, s) else put(w, 32, tonumber(s, 16)) end
	end
	local function get_id8(r: any): string?
		local case = Bits.get(r, 2)
		if case == 0 then return nil end
		if case == 3 then return Bits.get_str(r) end
		return string.format(if case == 1 then "%08x" else "%08X", Bits.get(r, 32))
	end

	local function sorted_keys(t: any): { any }
		local out = {}
		for k in t do table.insert(out, k) end
		table.sort(out)
		return out
	end

	-- Rafi's receipt of a car of ours goes with the car.
	local function receipt_key(c: any): string?
		local m = model_at[c.model]
		return if m then "ss:" .. c.id .. ":" .. Codes.models[m][2] else nil
	end

	-- The parts, each as its bytes, and back ------------------------------------------------------------------------
	-- Every lot there's something about: yours, and any other a vehicle is at. The vehicles name theirs by its place here.
	local function lots_of(s: any): { string }
		local all = table.clone(s.lots)
		for _, c in s.cars do all[c.lot] = true end
		return sorted_keys(all)
	end

	local function company(s: any, lots: { string }): string
		local w = Bits.writer()
		flag(w, s.llc); flag(w, s.gift); flag(w, s.driver); flag(w, s.receipts_in)
		id8(w, s.book); id8(w, s.story)
		num(w, s.next); num(w, s.day); num(w, s.runs)
		num(w, #lots)
		for _, id in lots do flag(w, s.lots[id]); word(w, id) end
		local paid = {}
		for k, v in s.paid do if v ~= 0 then paid[k] = v end end
		local kinds = sorted_keys(paid)
		num(w, #kinds)
		for _, k in kinds do word(w, k); Bits.money(w, paid[k]) end
		return Bits.text(w)
	end
	local function get_company(text: string, s: any): { string }
		local r = Bits.reader(text)
		s.llc, s.gift, s.driver, s.receipts_in = Bits.get_flag(r), Bits.get_flag(r), Bits.get_flag(r), Bits.get_flag(r)
		s.book, s.story = get_id8(r), get_id8(r)
		s.next, s.day, s.runs = Bits.get_num(r), Bits.get_num(r), Bits.get_num(r)
		local lots = {}
		for i = 1, Bits.get_num(r) do
			local mine = Bits.get_flag(r)
			lots[i] = get_word(r)
			if mine then s.lots[lots[i]] = true end
		end
		for _ = 1, Bits.get_num(r) do
			local k = get_word(r)
			s.paid[k] = Bits.get_money(r)
		end
		return lots
	end

	-- The vehicles; second, the looks they wear, each once.
	local function cars(s: any, lots: { string }): (string, { string })
		local w = Bits.writer()
		local lot_at, look_at, looks, place = {}, {}, {}, {}
		for i, id in lots do lot_at[id] = i - 1 end
		num(w, #s.cars)
		local last = 0
		for i, c in s.cars do
			place[c.id] = i - 1
			Bits.int(w, c.id - last - 1)
			last = c.id
			local m = model_at[c.model]
			if flag(w, m and m <= 1024) then put(w, 10, m - 1)
			else
				local hex = string.rep("0", 18 - #c.model) .. string.sub(c.model, 3)
				put(w, 32, tonumber(string.sub(hex, 1, 8), 16)); put(w, 32, tonumber(string.sub(hex, 9), 16))
			end
			Bits.one(w, lot_at[c.lot], #lots)
			num(w, math.max(1, c.slot) - 1)
			flag(w, c.state ~= "parked")
			local eng, body = math.clamp(math.round(c.eng or 100), 0, 100), math.clamp(math.round(c.body or 100), 0, 100)
			if flag(w, eng ~= 100 or body ~= 100) then put(w, 7, eng); put(w, 7, body) end
			if flag(w, c.ver) then put(w, 32, c.ver) end
			local cost = s.cost[c.id] or 0
			if flag(w, cost ~= 0) then Bits.money(w, cost) end
			local key = receipt_key(c)
			local b = if key then s.receipts[key] else nil
			if flag(w, b) then Bits.money(w, b.spent); Bits.money(w, b.cash) end
			-- the look: none, the next new one, or one an earlier vehicle has too
			local look = if c.look and #c.look == 8 and tonumber(c.look, 16) then c.look else nil
			if flag(w, look) then
				local at = look_at[look]
				if flag(w, at) then num(w, at - 1) else table.insert(looks, look); look_at[look] = #looks end
			end
		end
		local out = {}
		for _, c in Core.out_cars(s) do if c.used or c.pos then table.insert(out, c) end end
		num(w, #out)
		for _, c in out do
			Bits.one(w, place[c.id], #s.cars)
			local p = c.pos
			if flag(w, p) then
				put(w, 20, math.clamp(math.round(p[1] * 10) + 524288, 0, 1048575)) -- 0.1 m, 52 km either way
				put(w, 20, math.clamp(math.round(p[2] * 10) + 524288, 0, 1048575))
				put(w, 16, math.clamp(math.round(p[3] * 10) + 32768, 0, 65535))
				put(w, 10, math.round((p[4] or 0) / math.pi * 512) % 1024) -- a third of a degree
			end
		end
		return Bits.text(w), looks
	end
	local function get_cars(text: string, s: any, lots: { string }, looks: { string })
		local r = Bits.reader(text)
		local last, new = 0, 0
		for i = 1, Bits.get_num(r) do
			local c: any = { id = last + 1 + Bits.get_int(r) }
			last = c.id
			if Bits.get_flag(r) then c.model = (Codes.models[Bits.get(r, 10) + 1] or error(Records.NEWER, 0))[1]
			else c.model = string.format("0x%08X", Bits.get(r, 32)) .. string.format("%08X", Bits.get(r, 32)) end
			c.lot = lots[Bits.get_one(r, #lots) + 1]
			c.slot = Bits.get_num(r) + 1
			c.state = if Bits.get_flag(r) then "out" else "parked"
			if Bits.get_flag(r) then c.eng = Bits.get(r, 7); c.body = Bits.get(r, 7) end
			if Bits.get_flag(r) then c.ver = Bits.get(r, 32) end
			if Bits.get_flag(r) then s.cost[c.id] = Bits.get_money(r) end
			if Bits.get_flag(r) then
				local spent = Bits.get_money(r)
				s.receipts[receipt_key(c) or ""] = { spent = spent, cash = Bits.get_money(r) }
			end
			if Bits.get_flag(r) then
				if Bits.get_flag(r) then c.look = looks[Bits.get_num(r) + 1] else new += 1; c.look = looks[new] end
			end
			s.cars[i] = c
		end
		for i = 1, Bits.get_num(r) do
			local c = s.cars[Bits.get_one(r, #s.cars) + 1]
			c.used = i
			if Bits.get_flag(r) then
				local x, y, z, h = Bits.get(r, 20), Bits.get(r, 20), Bits.get(r, 16), Bits.get(r, 10)
				c.pos = { (x - 524288) / 10, (y - 524288) / 10, (z - 32768) / 10, h * math.pi / 512 }
			end
		end
	end

	local function mail(s: any): string
		local w = Bits.writer()
		local list = {}
		for _, m in s.msgs do
			-- a settled listing of a lot you own by now can never come up again: not worth its bits
			local settled = if m.read == "s" then string.match(m.id, "^listed_(.+)$") else nil
			if not (settled and s.lots[settled]) then table.insert(list, m) end
		end
		num(w, #list)
		for _, m in list do
			put(w, 2, READ[m.read] or 0)
			local letter, n = string.match(m.id, "^(%u)(%d+)$")
			local full, listed = string.match(m.id, "^full_(.+)$"), string.match(m.id, "^listed_(.+)$")
			if letter and tostring(tonumber(n)) == n then put(w, 2, 1); put(w, 5, string.byte(letter) - 65); num(w, tonumber(n))
			elseif full then put(w, 2, 2); word(w, full)
			elseif listed then put(w, 2, 3); word(w, listed)
			else put(w, 2, 0); word(w, m.id) end
			if flag(w, m.param) then word(w, m.param) end
			if flag(w, m.lot) then word(w, m.lot) end
		end
		local said, top = {}, 0
		for n in s.said do table.insert(said, n - 1); top = math.max(top, n) end
		table.sort(said)
		num(w, top)
		Bits.set(w, said, top)
		return Bits.text(w)
	end
	local function get_mail(text: string, s: any)
		local r = Bits.reader(text)
		for i = 1, Bits.get_num(r) do
			local m: any = { read = HAS_READ[Bits.get(r, 2)] or "r" }
			local kind = Bits.get(r, 2)
			if kind == 1 then m.id = string.char(65 + Bits.get(r, 5)) .. Bits.get_num(r)
			else m.id = (if kind == 2 then "full_" elseif kind == 3 then "listed_" else "") .. get_word(r) end
			if Bits.get_flag(r) then m.param = get_word(r) end
			if Bits.get_flag(r) then m.lot = get_word(r) end
			s.msgs[i] = m
		end
		for _, n in Bits.get_set(r, Bits.get_num(r)) do s.said[n + 1] = true end
	end

	-- A payment for the same thing as an earlier one in the list names that one.
	local function spending(s: any): string
		local w = Bits.writer()
		local last, at, n = 0, {}, 0
		num(w, #s.tx)
		for _, t in s.tx do
			Bits.int(w, t.day - last)
			last = t.day
			word(w, t.kind)
			Bits.money(w, t.amount)
			local what = string.gsub(t.what, "%c", " ")
			if flag(w, at[what]) then Bits.one(w, at[what], n) else word(w, what); at[what] = n; n += 1 end
		end
		return Bits.text(w)
	end
	local function get_spending(text: string, s: any)
		local r = Bits.reader(text)
		local last, names = 0, {}
		for i = 1, Bits.get_num(r) do
			local t: any = {}
			t.day = last + Bits.get_int(r)
			last = t.day
			t.kind = get_word(r)
			t.amount = Bits.get_money(r)
			if Bits.get_flag(r) then t.what = names[Bits.get_one(r, #names) + 1] else t.what = get_word(r); table.insert(names, t.what) end
			s.tx[i] = t
		end
	end

	-- nil when there are none
	local function others(s: any): string?
		local w, here, list = Bits.writer(), {}, {}
		for _, c in s.cars do
			here[tostring(c.id)] = true
			local key = receipt_key(c)
			if key then here[key] = true end
		end
		for _, key in sorted_keys(s.receipts) do
			local id = string.match(key, "^ss:(%d+):")
			if not here[key] and (id == nil or here[id]) then table.insert(list, key) end
		end
		if #list == 0 then return nil end
		num(w, #list)
		for _, key in list do
			local name = string.match(key, "^game:(.+)$")
			flag(w, name)
			word(w, name or key)
			Bits.money(w, s.receipts[key].spent); Bits.money(w, s.receipts[key].cash)
		end
		return Bits.text(w)
	end
	local function get_others(text: string, s: any)
		local r = Bits.reader(text)
		for _ = 1, Bits.get_num(r) do
			local game = Bits.get_flag(r)
			local key = (if game then "game:" else "") .. get_word(r)
			local spent = Bits.get_money(r)
			s.receipts[key] = { spent = spent, cash = Bits.get_money(r) }
		end
	end

	-- nil when there are none
	local function plates(s: any): string?
		local w, list = Bits.writer(), {}
		for _, c in s.cars do
			if c.plate and #c.plate <= 8 and string.match(c.plate, "^[A-Z0-9 ]+$") then table.insert(list, c) end
		end
		if #list == 0 then return nil end
		num(w, #list)
		local last = 0
		for _, c in list do
			Bits.int(w, c.id - last - 1)
			last = c.id
			put(w, 3, #c.plate - 1)
			for i = 1, #c.plate do put(w, 6, (string.find(LETTERS, string.sub(c.plate, i, i), 1, true) :: number) - 1) end
		end
		return Bits.text(w)
	end
	local function get_plates(text: string, s: any)
		local r, by_id, last = Bits.reader(text), {}, 0
		for _, c in s.cars do by_id[c.id] = c end
		for _ = 1, Bits.get_num(r) do
			last += 1 + Bits.get_int(r)
			local out = {}
			for i = 1, Bits.get(r, 3) + 1 do
				local at = Bits.get(r, 6) + 1
				out[i] = string.sub(LETTERS, at, at)
			end
			if by_id[last] then by_id[last].plate = table.concat(out) end
		end
	end

	-- nil when there's none
	local function due(s: any): string?
		local d = s.due
		if not d then return nil end
		local w = Bits.writer()
		num(w, d.id); flag(w, d.free); flag(w, d.cash)
		Bits.money(w, d.delivery); Bits.money(w, d.repair)
		return Bits.text(w)
	end
	local function get_due(text: string, s: any)
		local r = Bits.reader(text)
		local id, free, cash = Bits.get_num(r), Bits.get_flag(r), Bits.get_flag(r)
		local delivery = Bits.get_money(r)
		s.due = { id = id, free = free, cash = cash, delivery = delivery, repair = Bits.get_money(r) }
	end

	-- nil when all of them are
	local function texts(s: any): string?
		if not WANTED[s.texts or ""] then return nil end
		local w = Bits.writer()
		put(w, 2, WANTED[s.texts])
		return Bits.text(w)
	end
	local function get_texts(text: string, s: any)
		s.texts = HAS_WANTED[Bits.get(Bits.reader(text), 2)]
	end

	-- nil when they're all empty
	local function trunks(s: any): string?
		local w, last, any = Bits.writer(), 0, false
		for _, c in s.cars do
			if not c.trunk or #c.trunk == 0 then continue end
			local bits = 80
			for _, bag in c.trunk do
				bits += 8
				for _, x in bag do bits += Bits.num_size(x[1]) + Bits.num_size(x[2]) end
			end
			if w.n + bits > Records.TRUNKS_MOST * 8 then break end
			any = flag(w, true)
			Bits.int(w, c.id - last - 1)
			last = c.id
			num(w, #c.trunk)
			for _, bag in c.trunk do
				num(w, #bag)
				for _, x in bag do num(w, x[1] - 1); num(w, x[2]) end
			end
		end
		flag(w, false)
		return if any then Bits.text(w) else nil
	end
	local function get_trunks(text: string, s: any)
		local r, by_id, last = Bits.reader(text), {}, 0
		for _, c in s.cars do by_id[c.id] = c end
		while Bits.get_flag(r) do
			last += 1 + Bits.get_int(r)
			local bags = {}
			for i = 1, Bits.get_num(r) do
				local bag = {}
				for k = 1, Bits.get_num(r) do
					local kind = Bits.get_num(r) + 1
					bag[k] = { kind, Bits.get_num(r) }
				end
				bags[i] = bag
			end
			if by_id[last] then by_id[last].trunk = bags end
		end
	end

	-- nil when no vehicle has a linked trailer
	local function trailers(s: any): string?
		local w, list = Bits.writer(), {}
		for _, c in s.cars do
			if type(c.trailer) == "string" and #c.trailer >= 3 and #c.trailer <= 18 and string.match(c.trailer, "^0[xX]%x+$") then
				table.insert(list, c)
			end
		end
		if #list == 0 then return nil end
		num(w, #list)
		local last = 0
		for _, c in list do
			Bits.int(w, c.id - last - 1)
			last = c.id
			local hex = string.rep("0", 18 - #c.trailer) .. string.sub(c.trailer, 3)
			put(w, 32, tonumber(string.sub(hex, 1, 8), 16) :: number)
			put(w, 32, tonumber(string.sub(hex, 9), 16) :: number)
		end
		return Bits.text(w)
	end
	local function get_trailers(text: string, s: any)
		local r, by_id, last = Bits.reader(text), {}, 0
		for _, c in s.cars do by_id[c.id] = c end
		for _ = 1, Bits.get_num(r) do
			last += 1 + Bits.get_int(r)
			local tr = string.format("0x%08X", Bits.get(r, 32)) .. string.format("%08X", Bits.get(r, 32))
			if by_id[last] then by_id[last].trailer = tr end
		end
	end

	-- The looks -----------------------------------------------------------------------------------------------------
	local items: { [string]: any } = {} -- the parts of a look, as asked for; false: it's there but can't be made out
	local bodies: { [string]: string } = {} -- the same, packed
	local pages: { any } = {} -- the other blobs, those asked for since the load: { ok = may be written, looks = id -> packed, text, add }
	local named: { [string]: boolean } = {} -- the looks the save's first blob names and hasn't got in it
	local used = 0 -- how many other blobs it says there are
	local text_now: string? = nil -- what the first blob holds
	local last_list: { string } = {}
	local waiting: { any } = {} -- of a save from an older version: its vehicles whose looks haven't been brought over yet

	-- a packed look from the blob it's in, and which
	local function in_page(id: string): (string?, number?)
		for i, p in pages do if p.looks[id] then return p.looks[id], i end end
		return nil, nil
	end

	local function body_of(id: string): string?
		if not bodies[id] and items[id] then bodies[id] = kit.codec.pack(items[id]) end
		return bodies[id] or in_page(id)
	end

	-- Takes a look (its parts) to be saved with the vehicle that wears it, and gives its id.
	function self.hold(parts: { number }): string
		local list = table.clone(parts)
		table.sort(list)
		for i = #list, 2, -1 do if list[i] == list[i - 1] then table.remove(list, i) end end
		local id = Looks.id(Looks.pack(list))
		if items[id] == false then bodies[id] = nil end
		if not items[id] then items[id] = list end
		return id
	end

	-- The parts of a look, or nil when it isn't there, or can't be made out.
	function self.look(id: string): { number }?
		if items[id] == nil then
			local body = body_of(id)
			if not body then return nil end
			local list = kit.codec.unpack(body)
			-- the id is a hash of the parts: whatever comes back is right, or it isn't used
			items[id] = if list and Looks.id(Looks.pack(list)) == id then list else false
		end
		return items[id] or nil
	end

	-- Whether the save has this look and it just can't be used now: then the vehicle, made without it, mustn't lose it.
	function self.guarded(id: string): boolean
		if self.look(id) then return false end
		return items[id] == false or (self.unread and named[id] == true)
	end

	-- The other blobs, asked for one after another as they're needed: a name can't be given back until the game is closed.
	local function page(i: number, gen: number): any
		if pages[i] then return pages[i] end
		local g, text, why = get(" " .. (i + 1))
		local p = { ok = g == gen and why ~= "not_read", taken = type(g) ~= "number", looks = {}, text = nil :: string?, add = nil :: any }
		pages[i] = p
		if p.ok and type(text) == "string" then
			p.text = text
			if string.sub(text, 1, #Records.PAGE_MARK) == Records.PAGE_MARK then
				local b, at = buffer.fromstring(text), #Records.PAGE_MARK
				while at + 6 <= #text do
					local n = buffer.readu16(b, at + 4)
					if at + 6 + n > #text then break end
					p.looks[string.format("%08x", buffer.readu32(b, at))] = buffer.readstring(b, at + 6, n)
					at += 6 + n
				end
			end
		end
		return p
	end

	-- how full a blob of looks is once those nobody names any more are left out
	local function page_size(p: any, want: { [string]: boolean }): number
		local n = #Records.PAGE_MARK
		for id, body in p.looks do if want[id] or named[id] then n += 6 + #body end end
		for _, body in p.add or {} do n += 6 + #body end
		return n
	end

	local function ahead(gen: number, room: number)
		for i = 1, Records.PAGES do
			if room >= Records.ROOM then return end
			local asked = pages[i] ~= nil
			local p = page(i, gen)
			if not asked or (not p.ok and i > used) then return end
			if p.ok then room += Records.BYTES - page_size(p, {}) end
		end
	end

	-- The first blob ------------------------------------------------------------------------------------------------
	local function looks_part(list: { string }, inside: { [string]: boolean }, count: number): string
		local w = Bits.writer()
		num(w, count)
		num(w, #list)
		for _, id in list do
			put(w, 32, tonumber(id, 16))
			if flag(w, inside[id]) then
				local body = body_of(id) :: string
				num(w, #body)
				Bits.bytes(w, body)
			end
		end
		return Bits.text(w)
	end

	local function read(text: string): any
		local at = #Records.MARK
		local b = buffer.fromstring(text)
		if #text < at + 4 or buffer.readu32(b, at) ~= check_of(text, at + 5) then error("they're damaged", 0) end
		local s, parts = Core.new(), {}
		at += 4
		while at < #text do
			local kind, n = buffer.readu8(b, at), buffer.readu16(b, at + 1)
			local body = buffer.readstring(b, at + 3, n)
			if kind >= COMPANY and kind <= TRAILERS then parts[kind] = body
			elseif kind >= MUST_KNOW then error(Records.NEWER, 0)
			else
				s.extra = s.extra or {}
				table.insert(s.extra :: any, { kind, body })
			end
			at += 3 + n
		end
		local lots = get_company(parts[COMPANY], s)
		local r = Bits.reader(parts[LOOKS])
		used = Bits.get_num(r)
		local list = {}
		for i = 1, Bits.get_num(r) do
			local id = string.format("%08x", Bits.get(r, 32))
			list[i] = id
			if Bits.get_flag(r) then bodies[id] = Bits.get_bytes(r, Bits.get_num(r)) else named[id] = true end
		end
		get_cars(parts[CARS], s, lots, list)
		last_list = list -- so the first change after a load can be taken back: the looks it replaces are kept until the next one
		get_mail(parts[MAIL], s)
		get_spending(parts[SPENDING], s)
		if parts[OTHERS] then get_others(parts[OTHERS], s) end
		if parts[PLATES] then get_plates(parts[PLATES], s) end
		if parts[DUE] then get_due(parts[DUE], s) end
		if parts[TEXTS] then get_texts(parts[TEXTS], s) end
		if parts[TRUNKS] then get_trunks(parts[TRUNKS], s) end
		if parts[TRAILERS] then get_trailers(parts[TRAILERS], s) end
		return s
	end

	-- A save was loaded: its records, from what its first blob holds (nil: there's none). nil and why when they can't be read;
	-- nothing may be written then, until the next load. Third: how many of its looks are lost. After a save from an older version
	-- (self.old), bring() first.
	function self.load(gen: number, text: string?): (any, string?, number)
		items, bodies, pages, named, used, text_now, last_list, waiting = {}, {}, {}, {}, 0, nil, {}, {}
		self.unread, self.old = false, false
		-- (the first field test's notes came before there were any records)
		if text == nil or text == "" or string.sub(text, 1, 11) == "test note #" then
			local s = Core.new()
			s.receipts_in = true -- nothing older to bring over
			return s, nil, 0
		end
		if string.match(text, "^[^\n]*") == "RGVI 1" then
			local s, err = kit.Old.ledger(Core, text)
			if not s then return nil, err, 0 end
			self.old = true
			for _, c in s.cars do if c.look then table.insert(waiting, c) end end
			return s, nil, 0
		end
		if string.sub(text, 1, #Records.MARK) ~= Records.MARK then
			return nil, if string.match(text, "^RGVI %d+\n") then Records.NEWER else "they aren't Sunshine's", 0
		end
		local ok, s = pcall(read, text)
		if not ok then return nil, tostring(s), 0 end
		text_now = text
		for i = 1, math.min(used, Records.PAGES) do if not page(i, gen).ok then self.unread = true end end
		local lost = 0
		for id in named do if not self.unread and not in_page(id) then lost += 1 end end
		ahead(gen, Records.BYTES - #text)
		return s, nil, lost
	end

	-- An older version's looks are packed a few at a time: one takes some 4000 steps, and VISE allows a script 120,000 a frame. Call
	-- it until the first is true: they're all here, and the save can be written. Second: how many weren't in the old file any more.
	function self.bring(most: number): (boolean, number)
		local lost = 0
		for _ = 1, most do
			local c = table.remove(waiting)
			if not c then break end
			local parts = kit.old_look(c.look)
			if parts then
				c.look = self.hold(parts)
				body_of(c.look)
			else
				lost += 1
			end
		end
		return #waiting == 0, lost
	end

	-- What goes where: the first blob's parts, the looks the vehicles name, those in it and those elsewhere (in p.add, the ones a blob
	-- has yet to get). nil and why when it doesn't fit, with `spare` bytes to be left. When there's no room, the oldest payments in the
	-- Spending list go (Core.give_way changes s).
	local function plan(gen: number, s: any, spare: number): (any, any, any, any)
		local lots = lots_of(s)
		local car_part, list = cars(s, lots)
		local parts: { [number]: string? } = { [COMPANY] = company(s, lots), [CARS] = car_part, [MAIL] = mail(s), [SPENDING] = spending(s), [OTHERS] = others(s), [PLATES] = plates(s), [DUE] = due(s), [TEXTS] = texts(s), [TRUNKS] = trunks(s), [TRAILERS] = trailers(s) }
		for _, p in pages do p.add = nil end

		-- how big it gets with every look in it
		local inside, want = {}, {} -- the looks that go in it, and those that go elsewhere
		local bits = 8 + Bits.num_size(#list)
		local function look_bits(id: string): number
			local n = #(body_of(id) :: string)
			return Bits.num_size(n) + n * 8
		end
		for _, id in list do
			bits += 33
			if body_of(id) then inside[id] = true; bits += look_bits(id) else want[id] = true end
		end
		local function total(): number
			local n = #Records.MARK + 4 + 3 + math.ceil(bits / 8) + spare
			for _, body in parts do n += 3 + #(body :: string) end
			for _, x in s.extra or {} do n += 3 + #x[2] end
			return n
		end
		local function out(id: string)
			bits -= look_bits(id)
			inside[id], want[id] = nil, true
		end

		local why_full = Records.FULL
		if total() > Records.BYTES - (if used > 0 then Records.BACK else 0) then
			for _, id in list do if inside[id] and in_page(id) then out(id) end end
			-- the first blob of looks with room for it takes it
			local function move(id: string): boolean
				local body = body_of(id) :: string
				for i = 1, Records.PAGES do
					local p = page(i, gen)
					if p.ok and page_size(p, want) + 6 + #body <= Records.BYTES then
						p.add = p.add or {}
						p.add[id] = body
						return true
					end
					if not p.ok and i > used then
						if p.taken then why_full = Records.TAKEN end
						return false
					end
				end
				return false
			end
			for i = #list, 1, -1 do
				if total() <= Records.BYTES then break end
				if inside[list[i]] then
					if not move(list[i]) then break end
					out(list[i])
				end
			end
		end
		while total() > Records.BYTES do
			if not Core.give_way(s) then return nil, why_full, nil, nil end
			parts[MAIL], parts[SPENDING] = mail(s), spending(s)
		end
		return parts, list, inside, want
	end

	-- Whether `spare` more bytes would fit: asked before something is paid for that can only be written down afterwards. Writes nothing.
	function self.room(gen: number, s: any, spare: number): (boolean, string?)
		local parts, why = plan(gen, Core.copy(s), spare)
		for _, p in pages do p.add = nil end
		if parts then return true, nil end
		return false, why
	end

	-- Writes them. False and why when the save didn't take them: the change doesn't count then.
	function self.save(gen: number, s: any): (boolean, string?)
		local parts, list, inside, want = plan(gen, s, 0)
		if not parts then return false, list end

		-- A look that comes back from another blob is known only from there, and that blob is emptied below: kept here, or the next
		-- save has nothing to write for it (2026-12-29: 27 looks gone after vehicles were given up one by one).
		for id in inside do bodies[id] = body_of(id) :: string end

		-- the looks first
		for i, p in pages do
			if not p.add then continue end
			local looks, order = p.add, {}
			for id, body in p.looks do if want[id] or named[id] then looks[id] = body end end
			for id in looks do table.insert(order, id) end
			table.sort(order)
			local out_text = { Records.PAGE_MARK }
			for _, id in order do table.insert(out_text, string.pack("<I4I2", tonumber(id, 16) :: number, #looks[id]) .. looks[id]) end
			local text = table.concat(out_text)
			if not set(" " .. (i + 1), gen, text) then
				-- not this one, then: once more without it
				p.ok = false
				return self.save(gen, s)
			end
			p.looks, p.text, p.add = looks, text, nil
		end

		local count = if self.unread then used else 0
		for i, p in pages do for id in p.looks do if want[id] then count = math.max(count, i); break end end end
		parts[LOOKS] = looks_part(list, inside, count)
		local whole = {}
		for kind = COMPANY, TRAILERS do
			if parts[kind] then table.insert(whole, string.pack("<BI2", kind, #(parts[kind] :: string)) .. parts[kind] :: string) end
		end
		for _, x in s.extra or {} do table.insert(whole, string.pack("<BI2", x[1], #x[2]) .. x[2]) end
		local rest = table.concat(whole)
		local text = Records.MARK .. string.pack("<I4", check_of(rest, 1)) .. rest
		if text ~= text_now then
			local ok, why = set("", gen, text)
			if not ok then return false, "Couldn't write Sunshine's records (" .. tostring(why) .. ")." end
		end
		text_now, named, used, self.old = text, want, count, false

		-- blobs not needed any more, now that nothing names what's in them
		for i, p in pages do
			if i > used and p.ok and p.text and p.text ~= Records.EMPTY and set(" " .. (i + 1), gen, Records.EMPTY) then p.text, p.looks = Records.EMPTY, {} end
		end
		-- looks nobody has worn since the write before this one (that one, for a change that's taken back)
		local keep = {}
		for _, id in list do keep[id] = true end
		for _, id in last_list do keep[id] = true end
		for id in items do if not keep[id] then items[id] = nil end end
		for id in bodies do if not keep[id] then bodies[id] = nil end end
		last_list = list
		ahead(gen, Records.BYTES - #text)
		return true, nil
	end

	return self
end

return Records
