-- Real Garages VI: what's worn on a vehicle, for the page Rafi's Services. No game calls: tests/paintshop_test.luau tests it.
--
-- Every car has seven wear slots, each with a part that says how worn its place looks, 0 (like new) to 5. 1 is what a car comes with, factory look
-- and all: good, and not something to sell a repair of (user, 2026-12-25: "this isn't in perfect condition?").
-- Restoring is fitting the 0 (docs/research/mod-parts.md, "Restoring worn parts"). The game's shops also sell single panels
-- (Restore Hood, Doors, ...): those only take a panel out of the body's wear, which "Body Panels" does for all of them.

local Restore = {}

Restore.GROUP = "Rafi's Services"

-- slot, the row's name, the like-new part, then the parts by how worn they are, 1 to 5; key: its letter in _wear
local PLACES: { any } = {
	{ 0xFDE34AD2, "Paintwork", 0x0BAF33D1, key = "P", { { 0x6F2FDC35 }, { 0x6E9491E1, 0xBCAE4D03, 0xA3D6FC65, 0x6E7F91B3 }, { 0xDEC53F71, 0x6BA50E80, 0x95FF6334, 0x8832C79B }, { 0xC69B18CD, 0x1ADBA7CF, 0xE82AC26A, 0xF416DA62 }, { 0x15A00281 } } },
	{ 0x75939B79, "Body Panels", 0x008B11DB, key = "B", { { 0xF3228B66 }, { 0xF57EAB20, 0xCB1DFF12, 0xACE2C29C, 0x2B974003 }, { 0x0E5AF301, 0x6E35B2F8, 0x3B7D4D7C, 0x253B20F8 }, { 0x7AF55E8B, 0x92091CD8, 0x66F5C6CA, 0xA370BFA7, 0xED75F80A }, { 0x2559ECCB } } },
	{ 0x2A69584D, "Engine", 0xF9C270BB, key = "E", { { 0x73070847 }, { 0x4CC73B1C }, { 0x1A082A9E }, { 0x0E5202D6 }, { 0x860437F9 } } },
	{ 0x082BEB2B, "Exhaust", 0x1DFB7DD6, key = "X", { { 0x9AA0F688 }, { 0x477493A9 }, { 0xC3598EA2 }, { 0x78AC1836 }, { 0x3E25131A } } },
	{ 0x369585AA, "Wheels", 0x94B4B4BC, key = "W", { { 0xE04DB9F2 }, { 0x7984F91E }, { 0x1B4F4A9E }, { 0x8EE67F1F }, { 0xA32522B1 } } },
	{ 0x2C29EA96, "Tires", 0x94DD81F3, key = "T", { { 0x16F1EE64 }, { 0x312FCC96 }, { 0x00FCE4AB }, { 0xA61BD29C }, { 0x6147EAC3 } } },
	{ 0x542B6530, "Interior", 0x1296D630, key = "I", { { 0x2B2C47F5 }, { 0xFA5A1089 }, { 0x4F3402E4 }, { 0x49CA24E4 }, { 0x853BB5C3 } } },
}
local WORDS = { [0] = "Like New", "Good", "Used", "Worn", "Badly Worn", "Worn Out" }

local level_of: { [number]: number } = {}
for _, p in PLACES do
	level_of[p[3]] = 0
	for level, parts in p[4] do for _, x in parts do level_of[x] = level end end
end

-- Their names: the game has none for most, and "Restore Engine" says what to do, not how it is.
function Restore.label(into: { [number]: string })
	for x, level in level_of do into[x] = WORDS[level] end
end

function Restore.is_wear(slot: number): boolean
	for _, p in PLACES do if p[1] == slot then return true end end
	return false
end

-- How worn, 0 to 5, and in words; nil for a part that says nothing about it.
function Restore.level(item: number): (number?, string?)
	local l = level_of[item]
	return l, if l then WORDS[l] else nil
end

Restore.WORDS = WORDS
Restore.WORST = 5

-- The wear slots of a car with these parts, as the shop's slots. takes: the places its kit has wear for (_wear), nil when not
-- known. Many cars come with no wear part in some places (a police car): those are offered too (user, 2026-12-25), original 0.
function Restore.slots(on_car: { [number]: boolean }, takes: string?): { any }
	local out = {}
	for _, p in PLACES do
		local on = if on_car[p[3]] then p[3] else 0
		for _, parts in p[4] do for _, x in parts do if on_car[x] then on = x end end end
		if on ~= 0 or (takes and string.find(takes, p.key, 1, true)) then
			-- (some levels have several parts; one each is enough to choose from)
			local parts = { p[3] }
			for _, same in p[4] do table.insert(parts, same[1]) end
			table.insert(out, { hash = p[1], name = p[2] .. " Wear", place = p[2], group = Restore.GROUP, parts = parts, original = on, on = on,
				no_stock = true, one_price = true, tried = {}, sweeps = {}, extra = false })
		end
	end
	return out
end

return Restore
