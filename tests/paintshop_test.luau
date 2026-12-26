-- Rafi's paint shop: the pages follow what the car has and what was picked. Counted with paint_test's.
do
	local function check(ok: boolean, what: string)
		if ok then PAINT_PASSED += 1 else PAINT_FAILED += 1; print("FAILED: paint shop: " .. what) end
	end
	local names: { [number]: string } = {}
	PAINT.label(names)
	local mods: any = {
		real_garages_game = { N = function(_, _, _, slot) return slot == 0x138DFF3F end }, -- the roof is locked, as on a Cheetah
		real_garages_shop_now = { say = function() end }, real_garages_shop_parts = { ordered = function() return false end },
		real_garages_shop_names = { part_name = function(x) return names[x] or "?" end }, real_garages_shop_paint = PAINT, real_garages_shop_restore = RESTORE, real_garages_respray = RESPRAY,
		real_garages_shop_slots = { won_t_fit = {} }, real_garages_shop_prices = { tag = function(n) return "$" .. n end, price_of = function() return 650 end, repair_price = function() return 450 end, money = function(n) return "$" .. n end, book_get = function() return { spent = 1200, cash = 0 } end, tracker_price = function() return 1500 end },
	}
	local Shop = PAINTSHOP(function(name) return mods[name] end)
	local function car(paints: number): any
		local list = {}
		for _, page in PAINT.PAGES do
			if page.paint <= paints then table.insert(list, { hash = page.hash, name = page.name, parts = PAINT.list(page), original = PAINT.list(page)[1], paint = page }) end
		end
		table.insert(list, { hash = 0x45080836, name = "Factory Paint", parts = {}, original = 0 })
		table.insert(list, { hash = 0x805D8F10, name = "Livery / Wrap", parts = { 1, 2 }, original = 0 })
		local s = { car = "CAR", by_group = { ["Paint & Wraps"] = list, Body = {
			{ hash = 0xAD04B881, name = "Hood Material", parts = { 0x8F6C99F0, 0xC1227D5B, 0xA2D740C5 }, original = 0x8F6C99F0 },
			{ hash = 0x138DFF3F, name = "Roof Material", parts = { 0x8B1EA617, 0x9DCCCB73 }, original = 0x8B1EA617 },
		} }, sel = {}, top = {}, base = {} }
		Shop.open(s)
		return s
	end
	local function texts(s: any): string
		local out = {}
		for _, r in (Shop.rows(s)) do table.insert(out, r.text) end
		return table.concat(out, ", ")
	end
	local function pick(s: any, text: string): any
		for i, r in (Shop.rows(s)) do if r.text == text then s.sel[6] = i; return Shop.pick(s) end end
		error("no row " .. text .. " in " .. texts(s))
	end
	local s = car(3)
	check(s.level == 6 and texts(s) == "Whole Car, Body, Two-Tone, Accent, Livery & Stickers", "the first page: " .. texts(s))
	check((Shop.rows(s))[3].right == "On no panel", "two-tone says it's on nothing yet")
	check(texts(car(1)) == "Whole Car, Body, Livery & Stickers", "a car with one paint has no two-tone")
	pick(s, "Two-Tone")
	check(texts(s) == "Color, Finish, Hood", "two-tone: its look, and the panels that aren't locked: " .. texts(s))
	s.sel[6] = 3
	local slot, item = Shop.aim(s)
	check(slot ~= nil and slot.hash == 0xAD04B881 and item == 0xC1227D5B, "the highlighted panel is shown in it")
	local row = pick(s, "Hood")
	check(row.panel.off == 0x8F6C99F0 and row.right == "$650", "the hood, with its price")
	row.panel.slot.original = row.panel.on
	check((Shop.rows(s))[3].right == "ON" and (Shop.rows(s))[3].tick, "it says ON when it is")
	check((function() Shop.back(s); return (Shop.rows(s))[3].right end)() == names[s.paint.own[2].color.original] .. ", 1 panel", "the first page counts the panels")
	pick(s, "Accent")
	check((Shop.rows(s))[3].right == "In Two-Tone", "accent says the hood is in the other one")
	-- a panel goes back to what it had, not just to the body's paint
	local hood = row.panel
	check(Shop.before(hood) == 0x8F6C99F0, "nothing remembered: the body's paint")
	table.insert(hood.slot.parts, 0x77777777)
	hood.slot.original = 0x77777777; Shop.remember(s, hood.slot)
	hood.slot.original = hood.on; Shop.remember(s, hood.slot)
	check(Shop.before(hood) == 0x77777777, "carbon before, carbon after, also by way of the other paint")
	Shop.back(s); pick(s, "Body")
	check(texts(s) == "Color, Finish, Put Panels Back" and #pick(s, "Put Panels Back").all_back == 1, "body can take every panel back: " .. texts(s))
	Shop.back(s); pick(s, "Two-Tone")
	local finish = PAINT.PAGES[0x1FD596CB]
	for _, x in PAINT.list(finish) do if names[x] == "Flip" then s.base[x] = true end end
	check(texts(s) == "Color, Finish, Shift Color, Hood", "a flip has a shift color to pick: " .. texts(s))
	pick(s, "Color")
	check(string.find(texts(s), "Reds, ", 1, true) ~= nil and string.find(texts(s), "All, A to Z", 1, true) ~= nil, "colors by family")
	check((Shop.rows(s))[s.sel[6]].tick == true, "starting on the family of the one that's on")
	row = pick(s, "Reds")
	check(row.list.paint.paint == 2 and #row.only > 10 and names[row.only[1]] ~= nil, "a family is a short list of the second paint's colors")
	check(Shop.back(s) and Shop.back(s) and texts(s) == "Whole Car, Body, Two-Tone, Accent, Livery & Stickers" and s.sel[6] == 3 and not Shop.back(s), "back the way it came")
	-- restoration: how worn each place is, and what's like new isn't sold again
	RESTORE.label(names)
	local r = car(1)
	r.by_group[RESTORE.GROUP] = RESTORE.slots({ [0x4CC73B1C] = true, [0x15A00281] = true, [0x16F1EE64] = true, [0x1296D630] = true, [0x999] = true })
	Shop.open_restore(r)
	local AREAS = "Whole Car, Paintwork, Engine, Tires, Interior"
	local function rights(t: any): string
		local out = {}
		for _, x in (Shop.rows(t)) do table.insert(out, x.right or "-") end
		return table.concat(out, ", ")
	end
	check(texts(r) == "Restore Everything, " .. AREAS and rights(r) == "$1300, -, WORN OUT, USED, GOOD, LIKE NEW", "services: " .. texts(r) .. " / " .. rights(r))
	check(Shop.aim(r) == nil, "everything at once isn't shown first")
	-- places the kit has wear for but the car came without (a police car)
	local bare = car(1)
	bare.by_group[RESTORE.GROUP] = RESTORE.slots({ [0x4CC73B1C] = true }, "PBE")
	Shop.open_restore(bare)
	check(texts(bare) == "Whole Car, Paintwork, Body Panels, Engine" and rights(bare) == "-, AS BUILT, AS BUILT, USED", "a place with no wear part is there: " .. texts(bare) .. " / " .. rights(bare))
	pick(bare, "Paintwork")
	check(bare.sel[6] == 2 and #(Shop.rows(bare)) == 6 and not string.find(rights(bare), "ON", 1, true), "its page starts on Good, and none is on: " .. bare.sel[6] .. " " .. rights(bare))
	row = pick(r, "Restore Everything")
	check(#row.wear == 2 and row.wear[1].item == 0x0BAF33D1, "only what's worn is restored, not what's good")
	check(pick(r, "Engine") == nil and texts(r) == "Like New, Good, Used, Worn, Badly Worn, Worn Out" and r.sel[6] == 3 and (Shop.rows(r))[3].right == "ON", "a place's page has every level, and starts on its own: " .. rights(r))
	r.sel[6] = 6
	local r_slot, r_item = Shop.aim(r)
	check(r_slot ~= nil and r_slot.hash == 0x2A69584D and r_item == 0x860437F9, "the highlighted level is shown")
	r.sel[6] = 3
	r_slot, r_item = Shop.aim(r)
	check(r_slot ~= nil and r_item == 0x4CC73B1C, "on its own level it's as it is")
	row = pick(r, "Worn Out")
	check(#row.wear == 1 and row.wear[1].item == 0x860437F9 and row.level == 5 and row.right == "$650", "and can be bought")
	check(Shop.back(r) and texts(r) == "Restore Everything, " .. AREAS, "back to his services")
	pick(r, "Whole Car")
	check(rights(r) == "$1950, $1950, $1950, $2600, $2600, $1950" and Shop.aim(r) == nil, "the whole car: what's at that level already isn't charged: " .. rights(r))
	row = pick(r, "Worn Out")
	for _, x in row.wear do x.slot.original = x.item end
	check((Shop.rows(r))[6].right == "ON" and #(Shop.rows(r))[6].wear == 0, "a rust bucket")
	Shop.back(r)
	for _, x in pick(r, "Restore Everything").wear do x.slot.original = x.item end
	check(texts(r) == AREAS and rights(r) == "-, LIKE NEW, LIKE NEW, LIKE NEW, LIKE NEW", "and all of it back: " .. rights(r))
	r.damaged, r.tracker = true, true
	check(texts(r) == "Remove Tracker, Repair Vehicle, " .. AREAS and (Shop.rows(r))[2].service == "repair", "his other jobs come first: " .. texts(r))
	r.damaged, r.tracker = false, false
	r.base, r.old_paint = { [0xC925E032] = true }, { 1 }
	check(Shop.resprayed(r) and texts(r) == "Restore Paint, " .. AREAS, "a cheap respray can come off: " .. texts(r))
	r.old_paint = nil
	check(not Shop.resprayed(r) and texts(r) == AREAS, "not when nobody knows what was under it")
	r.factory = 0xA522BFCD
	local last = (Shop.rows(r))[6]
	check(texts(r) == AREAS .. ", Back to Factory Look" and last.service == "factory" and string.find(last.right, "1200") ~= nil, "the factory look is his service too, at the end: " .. texts(r))
	check(not Shop.back(r), "back from it is the first page")
	-- wheels: their color, finish and layout are here, not under Wheels & Tires
	local w = car(3)
	local rims = { hash = PAINT.RIM, name = "Rim Colorway", parts = PAINT.family_list(PAINT.RIM, 4), original = 0 }
	for _, slot in { rims, { hash = PAINT.RIM_TYPE, name = "Rim Paint Type", parts = { 0x11B191F9 }, original = 0x11B191F9 }, { hash = PAINT.RIM_LAYOUT, name = "Factory Rims", parts = { 0x0F87719E }, original = 0 } } do
		table.insert(w.by_group["Paint & Wraps"], slot)
	end
	Shop.open(w)
	check(texts(w) == "Whole Car, Body, Two-Tone, Accent, Wheels, Livery & Stickers" and (Shop.rows(w))[5].right == "As Fitted", "wheels on the first page: " .. texts(w))
	pick(w, "Wheels")
	check(texts(w) == "Color, Finish, Color Layout", "the wheels' page: " .. texts(w))
	check(pick(w, "Finish").list.hash == PAINT.RIM_TYPE, "the wheels' finishes are a list")
	pick(w, "Color")
	row = pick(w, "Reds")
	check(row.list == rims and #row.only > 10 and PAINT.swatch(row.only[1]) ~= nil, "wheel colors come in the same families, with swatches")
	local w_seen, w_n = {}, 0
	for i in PAINT.families() do for _, x in PAINT.family_list(PAINT.RIM, i) do if not w_seen[x] then w_n += 1 end; w_seen[x] = true end end
	check(w_n == 250, "250 wheel colors in families")
	-- every color is in one family, once, on every page
	for _, page in PAINT.PAGES do
		if page.kind ~= "finish" then
			local seen, n = {}, 0
			for i in PAINT.families() do for _, x in PAINT.family_list(page.hash, i) do if not seen[x] then n += 1 end; seen[x] = true end end
			check(n == 250, page.name .. ": 250 colors in families")
		end
	end
	check(PAINT.swatch(0x6111A819) == nil and #(PAINT.swatch(0x35DB9151) or PAINT.swatch(0x2D25E1B9)) == 3, "a color has a swatch")
end
