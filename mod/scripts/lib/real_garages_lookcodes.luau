-- Real Garages VI: a vehicle's look in as few bytes as it takes, for the save (about 90; 4 bytes a part would be 570).
--
-- Every part the mod knows of has a place in one list (real_garages_partcodes, made so that parts that go on the same vehicles are
-- close together), and a look is the set of those places (Bits.set). A part that isn't in the list is written in full, so any look can
-- be saved. The list only ever grows at the end: a look says how long it was (its edition), so it always reads the same.
--
-- A look: its edition (num), the places (set), how many parts more (num), and those (32 bits each).
-- No game calls here: tests/save_test.luau runs it.

local LookCodes = {}

local DEC = table.create(128, 0)
for i = 1, 64 do DEC[string.byte("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", i)] = i - 1 end

-- Bits: real_garages_bits. first, rest: real_garages_partcodes_0 and _1.
function LookCodes.new(Bits: any, first: string, rest: any)
	local self = {}
	local places: string, sorted: string, editions: { number } = first .. rest.more, rest.sorted, rest.editions
	local count = #places // 6
	assert(editions[#editions] == count and #sorted == count * 3, "the list of parts is damaged")

	-- the part at a place (0 is the first)
	local function part_at(i: number): number
		local p = i * 6
		return ((((DEC[string.byte(places, p + 1)] * 64 + DEC[string.byte(places, p + 2)]) * 64 + DEC[string.byte(places, p + 3)]) * 64
			+ DEC[string.byte(places, p + 4)]) * 64 + DEC[string.byte(places, p + 5)]) * 64 + DEC[string.byte(places, p + 6)]
	end
	self.part_at = part_at

	-- a part's place. They're spread evenly, so where it is among the sorted ones can nearly be told from its size: 3 or 4 looks
	-- instead of 16. (VISE counts every step of a loop and every call, so part_at's work is done here once more.)
	local function place_of(x: number): number?
		local lo, hi, from, to = 0, count - 1, 0, 4294967295
		local tries = 0
		while lo <= hi do
			tries += 1
			local k = if tries > 12 then (lo + hi) // 2 else lo + (x - from) * (hi - lo) // (to - from + 1)
			local q = k * 3
			local i = (DEC[string.byte(sorted, q + 1)] * 64 + DEC[string.byte(sorted, q + 2)]) * 64 + DEC[string.byte(sorted, q + 3)]
			local p = i * 6
			local v = ((((DEC[string.byte(places, p + 1)] * 64 + DEC[string.byte(places, p + 2)]) * 64 + DEC[string.byte(places, p + 3)]) * 64
				+ DEC[string.byte(places, p + 4)]) * 64 + DEC[string.byte(places, p + 5)]) * 64 + DEC[string.byte(places, p + 6)]
			if v == x then return i end
			if v < x then lo, from = k + 1, v + 1 else hi, to = k - 1, v - 1 end
			if from > x or to < x then return nil end
		end
		return nil
	end
	self.place_of = place_of

	function self.pack(items: { number }): string
		local known, others, top = {}, {}, 0
		for _, x in items do
			local i = place_of(x)
			if i then table.insert(known, i); top = math.max(top, i) else table.insert(others, x) end
		end
		table.sort(known)
		-- the oldest edition that has them all: an older version of the mod can read that too
		local edition = 1
		while editions[edition] <= top do edition += 1 end
		local w = Bits.writer()
		Bits.num(w, edition)
		Bits.set(w, known, editions[edition])
		Bits.num(w, #others)
		for _, x in others do Bits.put(w, 32, x) end
		return Bits.text(w)
	end

	-- The parts, sorted; nil when it can't be read (a newer edition, or damaged).
	function self.unpack(text: string): { number }?
		local ok, items = pcall(function(): { number }?
			local r = Bits.reader(text)
			local limit = editions[Bits.get_num(r)]
			if not limit then return nil end
			local list = Bits.get_set(r, limit)
			for k, i in list do list[k] = part_at(i) end
			for _ = 1, Bits.get_num(r) do table.insert(list, Bits.get(r, 32)) end
			table.sort(list)
			return list
		end)
		return if ok then items else nil
	end

	return self
end

return LookCodes
