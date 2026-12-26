-- Rafi's paint pages: which named color or finish is on, read from what it brought. swap_test.py puts the module in front of this, as PAINT.
local PAINT_PASSED, PAINT_FAILED = 0, 0
do
	local function check(ok: boolean, what: string)
		if ok then PAINT_PASSED += 1 else PAINT_FAILED += 1; print("FAILED: " .. what) end
	end
	local names: { [number]: string } = {}
	PAINT.label(names)
	local pages = 0
	for own, page in PAINT.PAGES do
		pages += 1
		local list = PAINT.list(page)
		check(#list == (if page.kind == "finish" then 18 else 250), page.name .. ": everything the shops sell")
		check(PAINT.is_bundle(page.hash) == (page.hash ~= own), page.name .. ": bundles where the game has them")
		local right, seen = 0, {}
		for _, b in list do
			local main = PAINT.main(b)
			if (main == b or PAINT.on(page.hash, { [main] = true }) == b) and names[b] and names[b] == names[main] and not seen[names[b]] then right += 1 end
			seen[names[b] or ""] = true
		end
		check(right == #list, page.name .. ": each is known from what it puts on, by a name of its own")
		check(PAINT.on(page.hash, {}) == 0 and PAINT.on(page.hash, { [0x12345678] = true }) == 0, page.name .. ": none")
	end
	check(pages == 10, "color, finish and shift for three paints, and the fourth's color")
	-- Sour Lemon as the game sells it: all three paints. Two of three isn't it.
	local lemon = { [0x2D25E1B9] = true, [0x2A66BB19] = true, [0xFB481C27] = true }
	local factory = PAINT.on(0x45080836, lemon)
	check(factory ~= 0 and PAINT.main(factory) == 0x2D25E1B9, "a Factory Paint is on when its three colors are")
	lemon[0x2A66BB19] = nil
	check(PAINT.on(0x45080836, lemon) == 0, "not with another second paint")
	check(names[0x0AFF3F59] == "Cheap Respray" and names[0xC925E032] == "Cheap Respray" and PAINT.on(0x1B060A0C, { [0xC925E032] = true, [0xC2F7B9F7] = true, [0xEF776D46] = true }) == 0x0AFF3F59, "the game's cheap paint job has a name")
	-- the wheels: which color, finish and layout is on, from the parts those put there
	local function on_after(slot: number, item: number): number
		local set = {}
		for _, x in PAINT.brings(slot, item) do set[x] = true end
		return PAINT.on(slot, set)
	end
	local bad = 0
	for i = 1, #PAINT.families() do for _, x in PAINT.family_list(PAINT.RIM, i) do if on_after(PAINT.RIM, x) ~= x then bad += 1 end end end
	check(bad == 0, "each of the 250 wheel colors is known again: " .. bad .. " aren't")
	for _, x in { 0x11B191F9, 0x1859188F, 0xC3771857, 0x902033B9, 0x10A365C5, 0x1D81117E, 0x3D0E5521 } do check(on_after(PAINT.RIM_TYPE, x) == x and #PAINT.brings(PAINT.RIM_TYPE, x) == 3, "each wheel finish is known again") end
	for _, x in { 0x7ADD2418, 0x34A53123, 0x0F87719E, 0x50F87D7A, 0xC9F7FD03, 0x3DBB7747 } do check(on_after(PAINT.RIM_LAYOUT, x) == x, "each layout is known again") end
	check(PAINT.on(PAINT.RIM_LAYOUT, { [0x13DFA405] = true, [0xE4B53D8D] = true }) == 0, "a factory layout is none of the shop's (a Cheetah's own)")
	check(PAINT.on(PAINT.RIM, {}) == 0 and PAINT.on_wheels(PAINT.CALIPER) and not PAINT.on_wheels(0x975AC445), "no wheel color, no answer; rims themselves stay with the wheels")
	check(#PAINT.wheel_parts(PAINT.RIM, { 0xE530C734, 0xCE309292 }) == 1, "the factory colorway without a name isn't listed")

	-- what bundles bring: these were on the car after buying them (vise.log, 2026-12-25)
	local function brings(slot: number, item: number, ...: number)
		local set, n = {}, 0
		for _, x in PAINT.brings(slot, item) do set[x] = true; n += 1 end
		for _, x in { ... } do if not set[x] then return false end end
		return n
	end
	local crocodile = 0
	for _, x in PAINT.list(PAINT.PAGES[0x0EE0D415] or { kind = "color", paint = 2 }) do if brings(0x0EE0D415, x, 0x033EE829, 0x9C54A6DC) == 2 then crocodile += 1 end end
	check(crocodile == 1, "one second paint brings Crocodile's color and shift, and nothing else")
	local blossom = 0
	for i = 1, #PAINT.families() do for _, x in PAINT.family_list(0x45080836, i) do if brings(0x45080836, x, 0xA2045CD1, 0xA0616F47, 0xE6711A4D, 0xBF792317, 0x09A48901, 0xFEF1C4F4) == 6 then blossom += 1 end end end
	check(blossom == 1, "one factory paint brings Blossom's three colors and shifts")
	check(#PAINT.brings(0x1B060A0C, 0x0A79A368) == 3 and brings(0x1B060A0C, 0x0A79A368, 0xC66B774D, 0x9B841B5B, 0x807D555D) == 3, "a paint type brings its three finishes")
	check(#PAINT.brings(0xAD04B881, 0xA2D740C5) == 0 and #PAINT.brings(0x1B060A0C, 0) == 0, "a material, or nothing, brings nothing")
	check(names[0x9B841B5B] == "Flip" and names[0xC66B774D] == "Flip", "a finish has the name the shops sell it by")
	check(names[0x9CAF0498] == "Sour Lemon" and names[0xC3837B48] == "Absinthe's Shift", "the fourth paint and the shifts have names")
	check(names[0x2276EB8B] == "In the Secondary Paint" and names[0x8F6C99F0] == "In the Primary Paint", "a panel's material says which paint it takes")
	-- a car with a second and a third paint, in the hood's page: only those two are offered, after the first
	local two = { [0x2A66BB19] = true, [0xFB481C27] = true }
	local hood = { 0x11111111, 0x8F6C99F0, 0x22222222 }
	check(PAINT.add_materials(0xAD04B881, hood, two) == 2 and hood[3] == 0xC1227D5B and hood[4] == 0xA2D740C5 and #hood == 5, "the hood can take the second and third paint")
	check(PAINT.add_materials(0xAD04B881, hood, two) == 0, "not listed twice")
	check(PAINT.add_materials(0xAD04B881, { 0x8F6C99F0 }, {}) == 0 and PAINT.add_materials(0x18EC47FB, { 0x8F6C99F0 }, two) == 0, "no such paint, or another page: nothing added")
	local pearl = { [0x84E6741C] = true }
	check(PAINT.on(0x1B060A0C, pearl) == 0, "a Paint Type is on when all three finishes are")
	for own, page in PAINT.PAGES do
		if page.kind == "finish" then for _, x in PAINT.list(page) do if names[x] == "Chrome" then pearl[x] = true end end end
	end
	pearl[0x84E6741C] = nil
	check(PAINT.on(0x1B060A0C, pearl) == 0xD6911BC0, "Chrome is known from its finishes")
	check(PAINT.shifts(1, { [0x84E6741C] = true }) and not PAINT.shifts(1, { [0xFB76CEB1] = true }) and not PAINT.shifts(2, { [0x84E6741C] = true }), "pearl shows its own paint's shift, gloss none")
end
