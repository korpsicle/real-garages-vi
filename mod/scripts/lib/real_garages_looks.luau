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

return Looks
