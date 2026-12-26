-- Real Garages VI: vehicle looks (every fitted mod part: paint, livery, wheels, tints, body parts...).
--
-- A look is the list of part hashes fitted in the car's mod slots, sorted, and its id is a hash of that list: the same parts,
-- the same id. The save holds the looks of its own vehicles (real_garages_records), so loading an older save brings back
-- each car as it was then.
--
-- No game calls here (tests/core_test.luau).

local Looks = {}

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

-- As text: base64 of the u32 hashes. Only for the id, which was made from this text when looks were stored that way.
function Looks.pack(items: { number }): string
	local n = #items
	local b = buffer.create(n * 4)
	for i, h in items do buffer.writeu32(b, (i - 1) * 4, h) end
	local out = table.create(math.ceil(n * 4 / 3))
	local len = n * 4
	for i = 0, len - 1, 3 do
		local a = buffer.readu8(b, i)
		local c1 = if i + 1 < len then buffer.readu8(b, i + 1) else 0
		local c2 = if i + 2 < len then buffer.readu8(b, i + 2) else 0
		local v = a * 65536 + c1 * 256 + c2
		local s1, s2 = bit32.rshift(v, 18), bit32.band(bit32.rshift(v, 12), 63)
		local s3, s4 = bit32.band(bit32.rshift(v, 6), 63), bit32.band(v, 63)
		table.insert(out, string.sub(B64, s1 + 1, s1 + 1) .. string.sub(B64, s2 + 1, s2 + 1)
			.. (if i + 1 < len then string.sub(B64, s3 + 1, s3 + 1) else "=")
			.. (if i + 2 < len then string.sub(B64, s4 + 1, s4 + 1) else "="))
	end
	return table.concat(out)
end

-- FNV-1a, 32 bits, as 8 hex digits.
function Looks.id(packed: string): string
	local h = 2166136261
	for i = 1, #packed do
		h = bit32.bxor(h, string.byte(packed, i))
		-- h * 16777619 mod 2^32 without losing bits in a double
		h = ((h * 403) % 4294967296 + bit32.lshift(h, 24)) % 4294967296
	end
	return string.format("%08x", h)
end

-- A slot holds one part, but the game's list can name two for it (a Venturas BLVD Elegy fresh from its preset, 2026-12-25: two in
-- its engine bay). Put back on, they took turns until the time was up. Keeps the one that shows, else the one named first:
-- the game names the part it shows, then the one it replaced.
-- slot_of: a part's slot, 0 when it isn't known (those all stay). shows: which of these parts the car has in that slot, if any.
function Looks.one_a_slot(items: { number }, slot_of: (number) -> number, shows: (number, { number }) -> number?): { number }
	local by, twice = {}, false
	for _, x in items do
		local slot = slot_of(x)
		if slot ~= 0 then
			if by[slot] then table.insert(by[slot], x); twice = true else by[slot] = { x } end
		end
	end
	if not twice then return items end
	local drop = {}
	for slot, list in by do
		if #list > 1 then
			local keep = shows(slot, list) or list[1]
			for _, x in list do if x ~= keep then drop[x] = true end end
		end
	end
	local out = {}
	for _, x in items do if not drop[x] then table.insert(out, x) end end
	return out
end

return Looks
