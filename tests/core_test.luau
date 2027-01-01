-- Offline tests: the rules on the ledger, prices, spending, messages and Rafi's. Run: luau tests/core_test.luau
-- (from the repo root; the save has its own: save_test.luau). See docs/TESTING.md.
-- luau is the Luau CLI (github.com/luau-lang/luau releases).

local Core = require("../mod/scripts/lib/real_garages_core")
local Data = require("../mod/scripts/lib/real_garages_data")
local Models = require("../mod/scripts/lib/real_garages_models")
local Fees = require("../mod/scripts/lib/real_garages_fees")
local Messages = require("../mod/scripts/lib/real_garages_messages")
local Marv = require("../mod/scripts/lib/real_garages_marv")
local MarvTexts = require("../mod/scripts/lib/real_garages_marvtexts") :: any
local Lang = require("../mod/scripts/lib/real_garages_lang")
Marv.load(MarvTexts, Lang)
Messages.load(Lang)
local Versions = require("../mod/scripts/lib/real_garages_versionlist")
local VersionData = require("../mod/scripts/lib/real_garages_versions")
local Extras = require("../mod/scripts/lib/real_garages_extras")
local Buttons = require("../mod/scripts/lib/real_garages_buttons")
local Views = require("../mod/scripts/lib/real_garages_views")
local Refit = require("../mod/scripts/lib/real_garages_refit")
local BodyParts = require("../mod/scripts/lib/real_garages_bodyparts") :: any
local SlotList = require("../mod/scripts/lib/real_garages_slots") :: any
local Pretend = require("./pretend_save")
local ledger, from_old, saved = Pretend.ledger, Pretend.from_old, Pretend.saved

local failed, passed = 0, 0
local function check(cond: boolean, what: string)
	if cond then passed += 1 else failed += 1; print("FAIL: " .. what) end
end

-- Rafi's pages: sizes said in words, and the order of a page
-- the settings file's price_multiplier
do
	local C = require("../mod/scripts/lib/real_garages_core")
	check(C.times(25000, 0.5) == 12500 and C.times(2250, 0.5) == 1125 and C.times(400, 2) == 800 and C.times(75, 0.5) == 38, "prices times the multiplier, in whole dollars")
	check(C.times(1150, 1) == 1150 and C.times(0, 3) == 0 and C.times(20, 0.01) == 1 and C.times(20, 0) == 0, "1 changes nothing, free stays free, and only 0 makes it free")
	check(C.multiplier(0.5) == 0.5 and C.multiplier(0) == 0 and C.multiplier(10) == 10, "0 to 10 counts")
	check(C.multiplier(-1) == 1 and C.multiplier(50) == 1 and C.multiplier(nil) == 1 and C.multiplier("0.5") == 1 and C.multiplier(0 / 0) == 1, "anything else is 1")
end

do
	local Order = require("../mod/scripts/lib/real_garages_order")
	local Sizes = require("../mod/scripts/lib/real_garages_sizes") :: any
	Order.load(Sizes)
	check(Order.size_name(0x597180F7) == "Raise 11.8 in" and Order.size_name(0x5AAC579B) == "Lower 0.4 in", "a part is called by how far it raises or lowers")
	check(Order.has_air(0x2E337EAA) and Order.has_air(0x6D067DAF) and not Order.has_air(0xF865130E) and not Order.has_air(0x5AAC579B) and not Order.has_air(0),
		"air suspension from Lower 2.0 in down, not at 1.6")
	check(Order.size_name(0x9E590AD1) == nil, "a part without a size has no size name")
	check(Order.size_name(0xC98DBEA6) == nil and Order.size_name(0x296A6730) ~= nil and Order.size_name(0x05F79872) == "Race Disc 4", "brake parts have a kind or a number")
	local n, longest = 0, 0
	for p, e in Sizes.parts do n += 1; longest = math.max(longest, #e[2]) end
	check(n > 850 and longest <= 32, "sizes and kinds: " .. n .. " parts, the longest name has " .. longest .. " letters")
	for p in Sizes.hide do if Sizes.parts[p] and Sizes.parts[p][1] < 1 then check(false, "a hidden part without a place") end end
	local page_test = { 0x71A9CFC1, 0x51F996F6, 0x4E2760A3 } -- the two twins of Wheel Width, and one narrower
	Order.arrange(page_test, function() return "" end, function() return false end, function(p) return Sizes.hide[p] == true end)
	check(#page_test == 3 and page_test[1] == 0x4E2760A3, "a twin that's on the car stays on its page")
	Order.arrange(page_test, function() return "" end, function() return false end)
	check(#page_test == 2, "a twin that isn't is left out")

	-- parts that do nothing aren't sold, and a page of nothing else is gone
	do
		local kits = require("../mod/scripts/lib/real_garages_kitparts_0") :: { string }
		local function page_of(slot: string, on: number): (number, number)
			local shown, gone = 0, 0
			for _, list in kits do
				if string.sub(list, 1, 8) == slot then
					local _, kit = Order.worth_selling({}, { list }, on)
					if kit then shown += 1 else gone += 1 end
				end
			end
			return shown, gone
		end
		for _, slot in { "3A25339A", "473253EA", "2B3E2378", "3BE36A74", "895FE9CB", "EFF9F698", "8A9ADBB6", "53964537", "6D5207FA", "21637767" } do
			local shown, gone = page_of(slot, 0)
			check(shown == 0 and gone > 0, "no page left of " .. slot)
		end
		local shown, gone = page_of("4C41A65E", 0)
		check(shown == 1 and gone == 1, "Steering Rack where one works")
		shown, gone = page_of("845694EE", 0)
		check(shown > 0 and gone == 0, "Intake Manifold stays")
		local parts, kit = Order.worth_selling({ 0x831D42B5, 0x14D18E6B, 0xAE9699A7 }, nil, 0)
		check(#parts == 2 and kit == nil, "of the racks, the two that work")
		check(#Order.worth_selling({ 0x831D42B5, 0x14D18E6B }, nil, 0x14D18E6B) == 2, "one that's on is still listed beside them")
		check(#Order.worth_selling({ 0x14D18E6B, 0x7F9363ED }, nil, 0x14D18E6B) == 0, "but makes no page of its own")
		check(#Order.worth_selling({ 0x4D055823, 0xA3D0BA5D, 0xA0ED5DD8 }, nil, 0) == 2, "a Weight that isn't proven to do nothing stays")
		check(#Order.worth_selling({ 0x5ECA4156 }, nil, 0) == 0 and #Order.worth_selling({ 0x5ECA4156 }, nil, 0x5ECA4156) == 0
			and #Order.worth_selling({ 0x5ECA4156 }, nil, 0xB17479D5) == 1, "the empty Exterior Prop only where it can take one off")
	end

	local page = { 0x597180F7, 0x5AAC579B, 0xDEADBEEF, 0x36061667, 0xA43DC78E }
	local dents, called = { 1, 2, 3, 4 }, { "Damaged Hood 1", "Vented Hood", "Damaged Hood 2", "Carbon Hood" }
	Order.arrange(dents, function(p) return called[p] end, function() return false end)
	check(table.concat(dents, " ") == "4 2 1 3", "a page: dented ones last")
	local one = Order.arrange(page, function() return "" end, function() return false end)
	check(one and table.concat(page, " ") == table.concat({ 0x36061667, 0x5AAC579B, 0xA43DC78E, 0x597180F7, 0xDEADBEEF }, " "),
		"heights run from the lowest up, one price, a part without one last")

	local word = { "Grip 20", "Grip 1", "Our own", "Grip 14", "Grip 3", "Ball Hitch", "Winch" }
	page = { 1, 2, 3, 4, 5, 6, 7 }
	one = Order.arrange(page, function(p) return word[p] end, function(p) return p == 3 end)
	check(not one and table.concat(page, " ") == "6 2 3 5 4 1 7", "by name, 3 before 14, ours stays in its place: " .. table.concat(page, " "))
	word = { "Same 2", "Same 2", "9", "Same" }
	page = { 1, 2, 3, 4 }
	Order.arrange(page, function(p) return word[p] end, function() return false end)
	check(table.concat(page, " ") == "3 4 1 2", "equal names keep their order, a name that's only a number works: " .. table.concat(page, " "))
	page = table.create(601, 0)
	for i = 1, 601 do page[i] = 602 - i end
	Order.arrange(page, function(p) return tostring(p) end, function() return false end)
	check(page[1] == 601, "a very long page is left as it is")
end

-- vehicles left out: the order they were used in, where they stand, and which one goes home
do
	local s = Core.new()
	for i = 1, 4 do
		table.insert(s.cars, { id = i, model = "0xC5DFEB180225A12A", lot = "airstrip", slot = i, state = if i == 4 then "parked" else "out" })
	end
	s.next = 5
	check(Core.next_home(s, 3, 0) == nil and (Core.next_home(s, 3, 1) :: any).id == 1, "room for three, a fourth sends one home")
	check(Core.touch(s, s.cars[1]) and not Core.touch(s, s.cars[1]), "touch: once, then it's already the last used")
	check((Core.next_home(s, 2, 0) :: any).id == 2, "never touched goes first")
	Core.touch(s, s.cars[2]); Core.touch(s, s.cars[3])
	check((Core.next_home(s, 2, 0) :: any).id == 1, "then the one used longest ago")
	check((Core.next_home(s, 2, 0, 1) :: any).id == 2, "never the one you're in")
	local odd = function(c) return c.id % 2 == 1 end
	check(Core.next_home(s, 2, 0, nil, odd) == nil and (Core.next_home(s, 1, 0, nil, odd) :: any).id == 1, "each kind has its own count")
	check(Core.next_home(s, 0, 0, nil) ~= nil and Core.next_home(s, 5, 0) == nil, "limits")
	Core.touch(s, s.cars[1])
	s.cars[1].pos = { -1157.54, 89.45, 1.1, 3.14 }
	local t = saved(s)
	local order = {}
	for _, c in Core.out_cars(t) do table.insert(order, c.id) end
	check(table.concat(order, ",") == "2,3,1", "the order survives the save")
	local p = t.cars[1].pos :: any
	check(p and math.abs(p[1] + 1157.5) < 0.11 and math.abs(p[4] - 3.14) < 0.004 and t.cars[2].pos == nil, "where it stands survives the save")
	check(ledger(saved(t)) == ledger(t), "and doesn't creep when it's saved again")
	for _, h in { 0, 0.01, 1.57, 3.14, -1.57, 3.1415, 6.28 } do
		s.cars[1].pos = { 9000.1, -9000.1, 1200.5, h }
		local q = saved(s).cars[1].pos
		local d = (q[4] - h) % (2 * math.pi)
		check(math.min(d, 2 * math.pi - d) < 0.004 and math.abs(q[1] - 9000.1) < 0.06 and math.abs(q[2] + 9000.1) < 0.06 and math.abs(q[3] - 1200.5) < 0.06, "a heading of " .. h)
	end
	local u = Core.copy(t)
	check((u.cars[1].pos :: any)[2] == p[2] and u.cars[1].pos ~= p and u.cars[1].used == t.cars[1].used, "copied")
	t.cars[1].state = "parked"
	check(saved(t).cars[1].pos == nil and saved(t).cars[1].used == nil, "a parked one has none")
end

-- spending: totals, per car, refunds, the list keeps the last TX_KEEP, and it all round-trips
do
	local s = Core.new()
	s.day = 3
	table.insert(s.cars, { id = 1, model = "0xE2DB600C92AC9F01", lot = "a", slot = 1, state = "parked" })
	Core.charge(s, "reg", 87400, "Zorrusso", 1)
	Core.charge(s, "delivery", 55, "Zorrusso", 1)
	Core.charge(s, "repair", 360, "Zorrusso", 1)
	Core.charge(s, "lot", 300000, "Ocean Beach Parking, Level 2")
	Core.charge(s, "delivery", 0, "nothing")
	check(#s.tx == 4, "a $0 payment isn't booked")
	check(s.cost[1] == 87815 and s.paid.lot == 300000 and s.cost[2] == nil, "totals by kind and by car")
	Core.charge(s, "delivery", -55, "Zorrusso", 1)
	check(s.paid.delivery == 0 and s.cost[1] == 87760 and s.tx[#s.tx].amount == -55, "a refund books back")
	local t = saved(s)
	check(ledger(t) == ledger(s), "spending round trip is exact")
	check(t.tx[4].what == "Ocean Beach Parking, Level 2" and t.tx[1].day == 3 and t.paid.delivery == nil, "payment names and days, and a kind back to $0 isn't written")
	local c = Core.copy(t)
	Core.charge(c, "reg", 1, "x", 1)
	check(t.cost[1] == 87760 and #t.tx == 5, "a copy doesn't share the books")
	for i = 1, Core.TX_KEEP + 5 do Core.charge(c, "reg", i, "car " .. i) end
	check(#c.tx == Core.TX_KEEP and c.tx[#c.tx].what == "car " .. (Core.TX_KEEP + 5), "the list keeps the newest")
	Core.remove_car(c, 1)
	check(c.cost[1] == nil and c.paid.reg > 87400, "a cancelled car drops its cost, the totals keep it")
	local nl = Core.new()
	Core.charge(nl, "reg", 1, "two\nlines")
	check(saved(nl).tx[1].what == "two lines", "a name with a line break in it")
	Core.add_msg(nl, "intro", "r", nil); Core.add_text(nl, "T1", 1, nil, nil, 8)
	check(Core.give_way(nl) and #nl.tx == 0 and nl.paid.reg == 1 and #nl.msgs == 2 and Core.give_way(nl) and #nl.msgs == 1 and nl.msgs[1].id == "intro" and not Core.give_way(nl),
		"when there's no room: the oldest payments go, then his oldest texts, never the story")
end

-- a delivery that never came: paid back once, in what paid it, and off the books
do
	local s = Core.new()
	s.cars = { { id = 4, model = "0x1", lot = "x", slot = 1, state = "parked" } } :: any
	Core.charge(s, "delivery", 80, "Zorrusso", 4)
	Core.charge(s, "repair", 900, "Zorrusso", 4)
	s.due = { id = 4, delivery = 80, repair = 900, cash = true, free = false }
	local t = Core.copy(s)
	local amount, cash = Core.take_back(t, "Zorrusso")
	check(amount == 980 and cash == 980 and t.due == nil and t.cost[4] == 0 and t.paid.delivery == 0 and t.paid.repair == 0, "an order that never came is paid back, in cash if it was")
	check(Core.take_back(t, "Zorrusso") == 0 and s.due ~= nil, "and only once")
	t = Core.copy(s)
	t.cars = {}
	t.cost = {}
	amount = Core.take_back(t, "the vehicle")
	check(amount == 980 and next(t.cost) == nil, "also when the vehicle is gone, with nothing left behind for it")
	s.runs, s.due = 2, { id = 4, delivery = 0, repair = 0, cash = false, free = true }
	amount = Core.take_back(s, "Zorrusso")
	check(amount == 0 and s.runs == 1, "a free run comes back as a free run")
end

-- delivery pricing: $20 + $30 a mile, repairs at 5% of the registration fee per unit of damage, Rafi's free runs
do
	local s = Core.new()
	local clean = { id = 1, model = "0x1", lot = "a", slot = 1, state = "parked" }
	local total, del, rep, free = Core.delivery_cost(s, clean, Data, 87400, 1.2)
	check(total == 56 and del == 56 and rep == 0 and not free, "an undamaged car: $20 + $30 x 1.2 mi")
	local hurt = { id = 1, model = "0x1", lot = "a", slot = 1, state = "parked", eng = 59, body = 80 }
	check(math.abs(Core.damage(hurt) - 0.41) < 1e-9, "damage is the worse of engine and body")
	total, del, rep = Core.delivery_cost(s, hurt, Data, 87400, 0)
	check(del == 20 and rep == 1792 and total == 1812, "repairs: 41% x 5% x $87,400")
	local wreck = { id = 1, model = "0x1", lot = "a", slot = 1, state = "parked", eng = 0, body = 0 }
	_, _, rep = Core.delivery_cost(s, wreck, Data, 87400, 0)
	check(rep == 4370, "a wreck is fully damaged: 5% of the fee")
	total, del, rep = Core.delivery_cost(s, hurt, Data, 87400, nil)
	check(del == 0 and rep == 1792 and total == 1792, "fixed where it stands: the repair alone")
	s.driver = true
	total, _, _, free = Core.delivery_cost(s, wreck, Data, 87400, 9)
	check(total == 0 and free, "with Rafi, a free run covers delivery and repairs")
	s.runs = Data.driver.free_per_day
	total, _, _, free = Core.delivery_cost(s, wreck, Data, 87400, 0)
	check(total == 4390 and not free, "out of free runs: you pay again")
	-- moving: the delivery rate between lots, nothing within one, and that never takes a free run
	local cost, run = Core.move_cost(s, Data, 1.2)
	check(cost == 56 and not run, "moving to another lot: $20 + $30 x 1.2 mi")
	cost, run = Core.move_cost(s, Data, nil)
	check(cost == 0 and not run, "moving within a lot costs nothing")
	s.runs = 0
	cost, run = Core.move_cost(s, Data, 1.2)
	check(cost == 0 and run, "with a free run left, moving takes one")
	cost, run = Core.move_cost(s, Data, nil)
	check(cost == 0 and not run, "but not within a lot")
	s.runs = Data.driver.free_per_day
	local r = saved(s) :: Core.State
	check(r.driver and r.runs == Data.driver.free_per_day, "the driver and runs used round-trip")
	local h = saved(({ llc = false, lots = {}, cars = { hurt }, next = 2, msgs = {}, said = {}, receipts = {}, driver = false,
		day = 0, runs = 0, paid = {}, cost = {}, tx = {} })) :: Core.State
	check(h.cars[1].eng == 59 and h.cars[1].body == 80, "car health round-trips")
	check(Data.driver.price == 25000 and Data.driver.free_per_day == 5, "Rafi: $25,000, 5 runs a day")
end

-- custom vehicles: the makers' files
do
	local Customs = require("../mod/scripts/lib/real_garages_customs")
	local row, wrong = Customs.read({ file = "a.ini", model = "My_Car", name = " Ünïcode ~r~<b>{x} 100% ", category = "super", price = "1200", register = "No", pic = true })
	check(row ~= nil and row[1] == "my_car" and row[2] == "Ünïcode rbx 100%" and row[3] == "Super" and row.price == 1200 and row.register == false
		and row.pic == "custom_my_car" and #wrong == 0, "a whole file")
	row, wrong = Customs.read({ file = "a.ini", model = "car", name = "Car", category = "Spaceship", price = "$5", register = "maybe", other = "colour", bad_pic = true })
	check(row ~= nil and row[3] == "Unknown" and row.price == nil and row.register == true and row.pic == nil and #wrong == 5, "bad lines are skipped, not the file")
	check(Customs.read({ model = "car", name = "" }) == nil and Customs.read({ model = "", name = "Car" }) == nil and Customs.read({}) == nil, "model and name are needed")
	check(Customs.read({ model = "../car", name = "Car" }) == nil and Customs.read({ model = string.rep("a", 41), name = "Car" }) == nil, "a model's name and nothing else")
	check(Customs.read({ model = "car", name = string.rep("é", 32) }) ~= nil and Customs.read({ model = "car", name = string.rep("é", 33) }) == nil, "32 characters, not bytes")
	check(Customs.read({ model = "car", name = "a" .. string.rep(" ", 190) .. "b" }) == nil, "a very long name is refused before it's looked through")
	for _, p in { "-1", "1.5", "10000001", "1e3", "999999999999" } do
		check((Customs.read({ model = "car", name = "Car", price = p }) :: any).price == nil, "no such price: " .. p)
	end
	check((Customs.read({ model = "car", name = "Car", price = "0" }) :: any).price == 0, "free is a price")

	row, wrong = Customs.read({ model = "car", name = "Car" })
	check((row :: any).loadout == true and (row :: any).loot_visible == true and #wrong == 0, "a trunk like any other without the lines")
	row, wrong = Customs.read({ model = "car", name = "Car", trunk_loadout = "No", trunk_loot_visible = "no" })
	check((row :: any).loadout == false and (row :: any).loot_visible == false and #wrong == 0, "no Loadout, no crate")
	row, wrong = Customs.read({ model = "car", name = "Car", trunk_loadout = "maybe", trunk_loot_visible = "0" })
	check((row :: any).loadout == true and (row :: any).loot_visible == true and #wrong == 2, "yes or no")

	local function trunk(loadout: string?, seen: string?): string
		return Customs.trunk((Customs.read({ model = "t", name = "T", trunk_loadout = loadout, trunk_loot_visible = seen })))
	end
	check(trunk() == "full" and trunk("no") == "none" and trunk(nil, "no") == "bare" and trunk("no", "no") == "hide" and Customs.trunk(nil) == "full", "what a trunk gets")
	local function lists(trunk_is: string, bike: boolean): string return table.concat(Customs.lists(trunk_is, bike), "+") end
	check(lists("full", false) == "cars" and lists("bare", false) == "bare" and lists("hide", false) == "hide" and lists("none", false) == "", "a car's lists")
	check(lists("full", true) == "bikes" and lists("bare", true) == "bikes+hide" and lists("hide", true) == "hide" and lists("none", true) == "", "the maker's lines also count for what the game calls a motorcycle")

	local function hash(s: string): string return "key:" .. s end
	local game = { ["key:elegy"] = { "elegy", "Elegy", "Sports" } }
	Customs.take({ at = 1, of = 2, list = { { file = "a.ini", model = "one", name = "One" }, { file = "b.ini", model = "elegy", name = "Mine" } } })
	check(Customs.work(9, game, hash) == nil and next(Customs.rows) == nil, "waits for the rest")
	Customs.take({ at = 2, of = 2, list = { { file = "c.ini", model = "ONE", name = "Again" }, { file = "d.ini", model = "two", name = "Two" } } })
	check(Customs.work(1, game, hash) == nil, "a few a frame")
	local said = Customs.work(9, game, hash)
	check(said ~= nil and #said == 3 and Customs.rows["key:one"][2] == "One" and Customs.rows["key:two"][2] == "Two" and Customs.rows["key:elegy"] == nil,
		"the first file of a model counts, never one of the game's own")
	check(Customs.work(9, game, hash) == nil, "told once")
	Customs.take({ at = 1, of = 1, list = {} })
	said = Customs.work(9, game, hash)
	check(said ~= nil and #said == 0 and next(Customs.rows) == nil, "no files any more")

	local function custom(r: any, armed: string?): (any, any) return Core.custom_fee(Data, r, armed) end
	local f, tag = custom(nil)
	check(f == 500 and tag == "custom", "no file: $500, no estimate")
	check(custom({ price = 0 }) == 0 and custom({ price = 9000 }) == 9000, "its maker's price")
	check(custom({ price = 5 }, "gunship") == Data.armed.classes.gunship.fee, "guns cost what they do")
	f, tag = custom({ register = false, price = 5 })
	check(f == nil and tag == Data.refused.custom, "register=no")
end

-- fees
do
	local zorrusso = Models["0xE2DB600C92AC9F01"]
	check(zorrusso ~= nil and zorrusso[1] == "zorrusso" and zorrusso[3] == "Super", "model table has the Zorrusso")
	local f, exact = Core.fee(Data, zorrusso, "0xE2DB600C92AC9F01")
	check(f == 87400 and exact == true, "the Zorrusso's fee is the game's own")
	local plane
	for _, m in Models do if m[3] == "Planes" then plane = m; break end end
	local pl, why = Core.fee(Data, plane)
	check(pl == Data.aircraft.Planes.unknown and why == false, "a plane with no length is an estimate")
	local tr, twhy = Core.fee(Data, { "freight", "", "Trailers & Trains" })
	check(tr == nil and type(twhy) == "string", "trains refused")
	local u, ux = Core.fee(Data, nil, "0x0000000000000001")
	check(u == Data.fee_unknown and ux == false, "unknown model is an estimate")
	local banshee
	for _, m in Models do if m[1] == "banshee" then banshee = m end end
	check(Core.fee(Data, banshee, nil, Fees) == 24500, "a fee from the site table")
	local est, ex = Core.fee(Data, banshee, nil, nil)
	check(est == Data.category_fees.Sports and ex == false, "without the site table it's an estimate")
	local data = table.clone(Data)
	data.fees = { ["0x0000000000000001"] = 2650 }
	check(Core.fee(data, nil, "0x0000000000000001") == 2650, "a fee by model key")
	-- the scanner's prices win over the site's list, and work vehicles with no price are off the books at 3x
	for _, pair in { { "emerus", 59900 }, { "tempesta", 38750 }, { "furia", 66250 } } do
		local m
		for _, x in Models do if x[1] == pair[1] then m = x end end
		check(m ~= nil and Core.fee(Data, m, nil, Fees) == pair[2], pair[1] .. " costs the scanner's price")
	end
	local ob = Core.fee(Data, { "nosuchtruck", "", "Industrial & Utility" }, nil, Fees)
	local _, kind = Core.fee(Data, { "nosuchtruck", "", "Industrial & Utility" }, nil, Fees)
	check(ob == Data.category_fees["Industrial & Utility"] * 3 and kind == "off_books", "a work vehicle is off the books")
	local sup, skind = Core.fee(Data, { "nosuchcar", "", "Super" }, nil, Fees)
	check(sup == Data.category_fees.Super and skind == false, "an unknown supercar is an estimate, not off the books")
	for cat in Data.off_books do check(Data.category_fees[cat] ~= nil, cat .. " has a category fee") end
end

-- JSON for the app's packed lists
do
	check(Core.json({ 1, 2.5, "a\"b\\c\n", true }) == '[1,2.5000,"a\\"b\\\\c\\n",true]', "json list and escapes")
	check(Core.json({ b = 1, a = { x = false } }) == '{"a":{"x":false},"b":1}', "json object, sorted keys")
	check(Core.json("a\"b") == '"a\\"b"' and Core.json("a\"b") == '"a\\"b"', "the same text twice")
	check(Core.json({}) == "{}" and Core.json(nil) == "null" and Core.json(0 / 0) == "null", "json empties")
	check(Core.json("\1") == '"\\u0001"', "json control character")
	local long = string.rep("Dino Golf. ", 10)
	check(Core.json(long) == '"' .. long .. '"', "a long text with nothing to escape")
	check(Core.json(long .. '"a\\\n\1' .. long) == '"' .. long .. '\\"a\\\\\\n\\u0001' .. long .. '"', "a long text's escapes")
end

-- boats: priced by length, $500 a foot, rounded to $50; kept at marinas
do
	local Boats = require("../mod/scripts/lib/real_garages_boats")
	local shasa
	for _, m in Models do if m[1] == "shasa" then shasa = m end end
	local f, kind = Core.fee(Data, shasa, nil, Fees, Boats.shasa)
	check(f == 19500 and kind == "boat", "the Shasa (11.9 m, 39 ft) costs $19,500")
	check(Core.fee(Data, { "inflatabletowring", "", "Boats" }, nil, Fees, Boats.inflatabletowring) == 3000, "a towring (6 ft) costs $3,000")
	check(Core.fee(Data, { "tinyboat", "", "Boats" }, nil, Fees, 1.0) == Data.boats.min_fee, "a tiny boat costs the minimum")
	local u, ux = Core.fee(Data, { "nosuchboat", "", "Boats" }, nil, Fees, nil)
	check(u == Data.boats.unknown and ux == false, "a boat with no length is an estimate")
	local n = 0
	for _, m in Models do
		if m[3] == "Boats" then
			n += 1
			check(Boats[m[1]] ~= nil, m[1] .. " has a measured length")
			local bf = Core.fee(Data, m, nil, Fees, Boats[m[1]])
			check(bf ~= nil and bf >= Data.boats.min_fee and bf % 50 == 0, m[1] .. " has a round boat fee")
		end
	end
	check(n == 31, "31 boats in the model list")
	check(Core.kind(shasa) == "water" and Core.kind({ "x", "", "Super" }) == "land" and Core.kind(nil) == "land", "vehicle kinds")
	check(Core.feet(11.9) == 39, "metres to feet")
	local marinas, lots = 0, 0
	for _, lot in Data.lots do
		if Core.lot_takes(lot, "water") then
			marinas += 1
			check(not Core.lot_takes(lot, "land"), lot.id .. " takes boats only")
			check(lot.space_names == nil or #lot.space_names == #lot.slots, lot.id .. " names every slip")
		elseif not (Core.lot_takes(lot, "heli") or Core.lot_takes(lot, "plane")) then
			lots += 1
			check(Core.lot_takes(lot, "land"), lot.id .. " takes land vehicles")
		end
	end
	check(marinas >= 1 and lots >= 4, "a marina and the lots")
	check(Core.lot_takes({}, "land") and not Core.lot_takes({}, "water"), "a lot with no kinds takes land vehicles")
end

-- land vehicles by size, and the space each gets
do
	local size = function(name, l, w, h) return Core.land_size(Data, name, l, w, h) end
	check(size("sandking_4dr", 7.0, 2.97, 2.17) == 1 and size("swamp", 7.0, 3.35, 3.48) == 2 and size("marshall", 7.0, 4.01, 3.55) == 3, "standard, large, oversize")
	check(size("airbus", 13.25, 3.23, 3.44) == 3 and size("rhino", 10.64, 4.4, 3.19) == 3 and size("dump", 11.2, 7.32, 5.55) == 4 and size("crane", 17.89, 6.1, 19.42) == 4, "the giants")
	check(size("hauler", 6.9, 3.33, 4.38) == 3 and size("telehandler", 1, 1, 1) == 3 and size("forklift", 3.8, 1.3, 2.7) == 1, "too tall for a door; by hand")
	check(size(nil) == 1, "a size the game won't give is standard")
	local lot = { id = "x", size = 2, slots = { {}, {}, {} }, slot_info = { {}, { size = 1 }, { kinds = { "heli" } } } }
	local s = Core.new()
	check(Core.pick_land(s, lot, 3, 1) == 2 and Core.pick_land(s, lot, 3, 2) == 1, "a car leaves the big space free")
	local at, why, most = Core.pick_land(s, lot, 3, 3)
	check(at == nil and why == "big" and most == 2, "oversize doesn't fit")
	table.insert(s.cars, { id = 1, model = "m", lot = "x", slot = 1, state = "parked" })
	at, why, most = Core.pick_land(s, lot, 3, 2)
	check(at == nil and why == "big" and most == 1, "the big one's taken")
	table.insert(s.cars, { id = 2, model = "m", lot = "x", slot = 2, state = "parked" })
	at, why = Core.pick_land(s, lot, 3, 1)
	check(at == nil and why == "full", "full, the helipad doesn't count")
	check(Core.sizes_text(lot, 3, Lang.t) == "1 large, 1 standard" and Core.sizes_text({ kinds = { "water" } }, 2, Lang.t) == nil and Core.sizes_text({}, 2, Lang.t) == "standard size", "what the listing says")
	local yard = { id = "y", size = 3, slot_info = { { size = 4 } } }
	check(table.concat(Core.free_spaces(s, yard, 2, "land", 3, nil), ",") == "1,2" and table.concat(Core.free_spaces(s, yard, 2, "land", 4, nil), ",") == "1", "moving: only to spaces big enough")
	check(Core.pick_land(s, yard, 2, 3) == 2 and Core.pick_land(s, yard, 2, 4) == 1 and Core.sizes_text(yard, 2, Lang.t) == "1 giant, 1 oversize", "a bus leaves the giant space free")
	check(Core.sizes_text({ size = 3 }, 2, Lang.t) == "up to oversize" and Core.sizes_text({ size = 4 }, 2, Lang.t) == "any size", "one size throughout")
	local dump, touch = { 0, 0, 0, 11.2, 7.32 }, Core.boxes_touch
	check(touch(dump, { 5, 0, 0, 9.4, 3.5 }) and not touch(dump, { 5.5, 0, 0, 9.4, 3.5 }), "a semi beside a Dump")
	check(touch(dump, { 0, 11, math.pi, 12.4, 3.5 }) and not touch(dump, { 0, 12, math.pi, 12.4, 3.5 }), "a trailer behind it")
	check(touch(dump, { 7, 0, math.pi / 2, 9.4, 3.5 }) and not touch(dump, { 6.5, 8.5, math.pi / 4, 4, 2 }), "one across, one at an angle off the corner")
end

-- aircraft: priced by length like boats, per category; kept at helipads (helicopters) and hangars (both)
do
	local Air = require("../mod/scripts/lib/real_garages_aircraft")
	local f, tag = Core.fee(Data, { "maverick", "", "Helicopters" }, nil, Fees, 13.4) -- 44 ft
	check(f == 44 * Data.aircraft.Helicopters.per_foot and tag == "air", "a 44 ft helicopter costs its rate a foot")
	local p, ptag = Core.fee(Data, { "dodo", "", "Planes" }, nil, Fees, 1.0)
	check(p == Data.aircraft.Planes.min_fee and ptag == "air", "a tiny plane costs the minimum")
	check(Core.kind({ "x", "", "Helicopters" }) == "heli" and Core.kind({ "x", "", "Planes" }) == "plane", "aircraft kinds")
	check(Core.is_air("heli") and Core.is_air("plane") and not Core.is_air("water") and not Core.is_air("land"), "is_air")
	local n = 0
	for _, m in Models do
		if m[3] == "Planes" or m[3] == "Helicopters" then
			n += 1
			if Air[m[1]] then
				local af = Core.fee(Data, m, nil, Fees, Air[m[1]])
				check(af ~= nil and af % 50 == 0, m[1] .. " has a round aircraft fee")
			end
		end
	end
	check(n == 18, "18 aircraft in the model list")
	local hangar, helipad = { kinds = { "plane", "heli" } }, { kinds = { "heli" } }
	check(Core.lot_takes(hangar, "plane") and Core.lot_takes(hangar, "heli") and not Core.lot_takes(hangar, "land"), "a hangar takes aircraft")
	check(Core.lot_takes(helipad, "heli") and not Core.lot_takes(helipad, "plane"), "a helipad takes helicopters only")
	for _, lot in Data.lots do
		if Core.lot_takes(lot, "plane") then check(Core.lot_takes(lot, "heli"), lot.id .. ": a hangar takes helicopters too") end
		if lot.slot_info then check(#lot.slot_info == #lot.slots, lot.id .. ": slot_info for every space") end
	end
	-- the game's answer wins over the category: a Cargobob (Emergency & Military) is a helicopter, priced by size
	-- times the off-the-books 3
	local bob = { "cargobob", "Cargobob", "Emergency & Military" }
	check(Core.kind(bob, "heli") == "heli" and Core.kind(bob, nil) == "land", "the game says what it is")
	local bf, btag = Core.fee(Data, bob, nil, Fees, 13.4, "heli")
	check(bf == 44 * Data.aircraft.Helicopters.per_foot * 3 and btag == "air", "a military helicopter: size price x3")
	-- armed aircraft: a flat fee by weapons class, over the size price; an armed one missing from the list is charged
	-- as `unlisted` when the game says it has weapons
	local lz, ltag = Core.fee(Data, { "lazer", "P-996 LAZER", "Emergency & Military" }, nil, Fees, 15.0, "plane")
	check(lz == 2000000 and ltag == "armed", "the LAZER costs a fighter jet's fee")
	local un, utag = Core.fee(Data, { "nosuchheli", "", "Helicopters" }, nil, Fees, 13, "heli", true)
	check(un == Data.armed.classes[Data.armed.unlisted].fee and utag == "armed", "an unlisted armed helicopter")
	check(Core.fee(Data, { "nosuchheli", "", "Helicopters" }, nil, Fees, 13, "heli", false) == 43000, "unarmed: by size (43 ft)")
	local dw = { "duster", "Duster", "Planes" }
	check(Core.armed_class(Data, dw, true) == nil and Core.fee(Data, dw, nil, Fees, 9, "plane", true) == Core.fee(Data, dw, nil, Fees, 9, "plane", false),
		"a crop duster is never armed: by size")
	for model, class in Data.armed.models do check(Data.armed.classes[class] ~= nil, model .. " has a known class") end
	check(Data.armed.classes[Data.armed.unlisted] ~= nil, "the unlisted class exists")
	local TURRET, LIGHT = 0xF77D2A3E, 0xA3F3538A
	check(Core.has_guns(Data, true, { [TURRET] = 1 }) and Core.has_guns(Data, true, { [TURRET] = 1, [LIGHT] = 1 }), "a door gun, with or without a searchlight")
	check(not Core.has_guns(Data, true, { [LIGHT] = 1 }) and not Core.has_guns(Data, false, {}), "a searchlight alone is no gun, nor is nothing")
	check(Core.has_guns(Data, true, {}), "built-in weapons: what the game says")
	local guns, all = 0, require("../mod/scripts/lib/real_garages_versions") :: any
	for preset in Data.armed.builds do
		guns += 1
		local found = false
		for _, m in { "buzzard", "valkyrie", "seasparrow" } do if string.find(string.split(all[m], ";")[1], string.format("%08X", preset), 1, true) then found = true end end
		check(found, string.format("%08X is one of their presets", preset))
	end
	check(guns == 23 and not Data.armed.builds[0xDBC51ECB] and not Data.armed.builds[0x640B6A8B], "15 of the Buzzard's, 7 of the Valkyrie's, one Sea Sparrow; not the factory look, nor one with a searchlight")
	for _, spot in Data.workshop.spots do check(spot.rate == (if spot.takes and spot.takes[1] == "land" then 0.8 else nil), spot.name .. ": 20% off for cars only")
		check(not spot.water or not (table.find(spot.takes, "heli") or table.find(spot.takes, "plane")), "no aircraft on the water: a fresh one would go on the seabed") end
	local lit = 0
	for preset in Data.armed.lit do
		lit += 1
		local found = false
		for _, m in { "buzzard", "cargobob", "polmav", "volatus", "maverick", "dzy200" } do if string.find(string.split(all[m], ";")[1], string.format("%08X", preset), 1, true) then found = true end end
		check(found and not Data.armed.builds[preset], string.format("%08X is a preset of theirs, without guns", preset))
	end
	check(lit == 18 and not Data.armed.lit[0xDBC51ECB], "18 with only a searchlight; not the Buzzard's factory look")
	local vk = { "valkyrie", "Valkyrie", "Emergency & Military" }
	local vf, vt = Core.fee(Data, vk, nil, Fees, 13, "heli", true)
	check(vf == 1000000 and vt == "armed", "an armed Valkyrie: an attack helicopter's fee")
	vf, vt = Core.fee(Data, vk, nil, Fees, 13, "heli", false)
	check(vt == "air" and (vf :: number) < 200000, "a passenger one goes by size: " .. tostring(vf))
	-- Southpoint: a plane stand (22 m) and a helicopter-only pad
	local sp
	for _, lot in Data.lots do if lot.id == "southpoint" then sp = lot end end
	local st = Core.new()
	check(Core.pick_slot(st, sp, 2, "plane", 20.6) == 1, "a Shamal gets the stand")
	check(table.concat(Core.free_spaces(st, sp, 2, "plane", nil, 20.6), ",") == "1" and #Core.free_spaces(st, sp, 2, "plane", nil, 30) == 0, "moving: a plane only to a stand it fits")
	check(table.concat(Core.free_spaces(st, sp, 2, "heli", nil, 13), ",") == "1,2" and #Core.free_spaces(st, sp, 2, "land", 1, nil) == 0, "moving: a helicopter to either, a car to neither")
	local p2, why2 = Core.pick_slot(st, sp, 2, "plane", 30)
	check(p2 == nil and why2 == "big", "a jet is too big")
	check(Core.pick_slot(st, sp, 2, "heli", 26) == 2, "a big helicopter skips the stand for the pad")
	check(Core.pick_slot(st, sp, 2, "heli", 13) == 1, "a small helicopter takes the first free space")
	table.insert(st.cars, { id = 1, model = "x", lot = "southpoint", slot = 1, state = "parked" })
	local p3, why3 = Core.pick_slot(st, sp, 2, "plane", 20)
	check(p3 == nil and why3 == "full", "with the stand taken, a plane finds it full")
	check(not Core.slot_takes(sp, 2, "plane") and Core.slot_takes(sp, 2, "heli"), "the pad takes helicopters only")
end

-- Marv's texts about what you do: how they're saved, what fits what, and that every one can be shown
do
	local old = from_old("RGVI 1\nmsg intro r -\nmsg first_lot u oceanbeach\nmsg first_car r Patriot%20%281992%29\nmsg listed_a s -") :: Core.State
	check(#old.msgs == 4 and old.msgs[2].read == "u" and old.msgs[3].param == "Patriot (1992)" and old.msgs[4].read == "s",
		"0.15.1's messages still read")
	local text = ledger(old)
	check(string.find(text, "msgs intro +first_lot:oceanbeach first_car:Patriot%20%281992%29 ~listed_a", 1, true) ~= nil, "and are written short")
	check(ledger(from_old(text)) == text, "round trip")

	local s = Core.new()
	Core.add_msg(s, "intro", "r", nil)
	for i = 1, 5 do Core.add_text(s, "T" .. i, i * 7, "mule", if i == 5 then "oceanbeach" else nil, 3) end
	check(#s.msgs == 4 and s.msgs[1].id == "intro" and s.msgs[2].id == "T3", "the oldest texts go, the story stays")
	check(s.said[7] and s.said[35] and not s.said[8], "what he sent is remembered")
	local t = saved((s)) :: Core.State
	check(t.said[7] and t.said[14] and t.said[35] and not t.said[1] and not t.said[36], "and survives the save")
	check(t.msgs[4].param == "mule" and t.msgs[4].lot == "oceanbeach" and t.msgs[3].lot == nil, "with what it was about")
	Core.add_text(t, "T4", 28, "biff", nil, 3)
	check(t.msgs[4].id == "T4" and #t.msgs == 4 and Core.copy(t).msgs[4].param == "biff" and Core.copy(t).said[28], "one sent again moves to the end")
	Core.add_text(t, "C5", 40, nil, "oceanbeach", 3)
	local c5 = (saved((t)) :: Core.State).msgs[4]
	check(c5.id == "C5" and c5.param == nil and c5.lot == "oceanbeach", "a lot without a vehicle")

	-- the list: ids, places, and every text shown with nothing left unfilled
	check(MarvTexts[1][1] == "T1" and MarvTexts[8][1] == "V1" and MarvTexts[110][1] == "Y15", "the texts keep their places")
	local seen, bad = {}, {}
	local about = { car = "Airbus", year = 1985, fee = "$4,000" }
	for _, x in MarvTexts do
		if seen[x[1]] or not string.match(x[1], "^%u%d+$") then table.insert(bad, x[1]) end
		seen[x[1]] = true
		local full = Marv.text(x[1], about, "Lot A") or "{"
		local p = Marv.preview(full)
		if string.find(full, "[{}]") or #p > Marv.PREVIEW + 3 or #p < 5 then table.insert(bad, x[1]) end
	end
	check(#bad == 0, "every text can be shown (" .. table.concat(bad, ",") .. ")")
	check(string.find(Marv.text("O2", about, nil) :: string, "^An Airbus%.") ~= nil, "an before a vowel")
	check(Marv.text("T1", nil, nil) == nil and Marv.text("Y6", { car = "Mule" }, "x") == nil, "nothing is shown half filled")

	local Models = require("../mod/scripts/lib/real_garages_models") :: any
	local names = {}
	for _, m in Models do
		if string.match(m[1], "^%x%x%x%x%x%x%x%x$") then table.insert(bad, m[1]) end
	end
	check(#bad == 0, "no model's name looks like a preset's hash")
	local version_data = require("../mod/scripts/lib/real_garages_versions") :: any
	Versions.load(version_data)
	for k in version_data do
		for _, n in (Versions.get(k) :: any).n do names[n] = true end
	end
	for n in Marv.NAMED do if not names[n] then table.insert(bad, n) end end
	check(#bad == 0, "every standout with a text is in the game (" .. table.concat(bad, ",") .. ")")

	local tn, tname = Versions.find(0x1F500350)
	check(tn == "tempesta" and tname == "Valiant Tempesta" and Versions.find(0x12345678) == nil, "a standout found by its hash alone")

	-- what the save holds, back to names: a standout by its own name, not its model's (0.16.0's first try said "Elegy")
	local sub, key = Marv.subject("CBDEC502", Models, Versions.find)
	check(sub ~= nil and sub.car == "Venturas BLVD Elegy" and sub.model == "Elegy" and sub.year == 1990 and Models[key][1] == "elegy",
		"a standout keeps its name in a text")
	check(string.find(Marv.text("R3", sub, nil) :: string, "So the Venturas BLVD Elegy started out as a regular Elegy.", 1, true) == 1, "and Rafi's work names both")
	check((Marv.subject("benson", Models, Versions.find) :: any).car == "Benson" and Marv.subject("nosuch", Models, Versions.find) == nil
		and Marv.subject("12345678", Models, Versions.find) == nil, "a plain model, and one nobody knows")
	local wrong = {}
	for k in version_data do
		for ver, n in (Versions.get(k) :: any).n do
			local x = Marv.subject(string.format("%08X", ver), Models, Versions.find)
			if not x or x.car ~= n then table.insert(wrong, n) end
		end
	end
	check(#wrong == 0, "every standout is found by its hash (" .. table.concat(wrong, ",") .. ")")

	-- what fits what
	local zero = function() return 0 end
	local high = function() return 0.99 end
	local function v(name: string, over: any?): any
		for _, m in Models do
			if m[1] == name then
				local out = { name = name, cat = m[3], kind = if m[3] == "Boats" then "water" elseif m[3] == "Helicopters" then "heli"
					elseif m[3] == "Planes" then "plane" else "land", year = tonumber(string.match(m[2], "%((%d+)%)$") or "") }
				for k, x in over or {} do out[k] = x end
				return out
			end
		end
		error("no model " .. name)
	end
	local function first(name: string, over: any?): string? return Marv.pick("reg", v(name, over), {}, {}, zero) end
	for _, x in { { "mule", "T1" }, { "boxville", "V1" }, { "taco", "V5" }, { "coach", "V4" }, { "rhino", "M1" }, { "ambulance", "P3" },
		{ "bulldozer", "E1" }, { "caddy", "E5" }, { "golfcarthotrod", "Y1" }, { "bmx", "B3" }, { "sanchez", "B1" }, { "squalo", "W1" },
		{ "shamal", "A1" }, { "maverick", "A2" }, { "zorrusso", "F1" }, { "futo", "Y8" }, { "wheelchair", "O1" }, { "benson", "Y12" } } do
		check(first(x[1]) == x[2], x[1] .. " gets " .. x[2] .. " (" .. tostring(first(x[1])) .. ")")
	end
	check(first("boxville", { standout = "Cherry Popper Boxville" }) == "S1", "the ice cream van only when it is one")
	check(first("banshee", { standout = "DriveShaft Banshee" }) == "G4" and first("banshee", { standout = "DriveShaft Banshee", again = true }) == "G1",
		"another DriveShaft only when there's one already")
	check(first("polmav", { kind = "heli" }) == "P1" and first("buzzard", { armed = true }) == "M4", "police and armed aircraft")
	-- a Boxville or a Mule never gets a text that says what's on it
	for _, name in { "boxville", "mule", "benson", "packer" } do
		for _, p in Marv.pools(v(name)) do
			for _, id in p.ids do if string.match(id, "^[SG]") then table.insert(bad, name .. id) end end
		end
	end
	check(#bad == 0, "a plain work truck gets no standout's text")
	-- everything registrable gets a pool, and every text can come up
	local reach = {}
	for _, m in Models do
		if m[3] ~= "Trailers & Trains" then
			if #Marv.pools(v(m[1])) == 0 then table.insert(bad, m[1]) end
			for _, p in Marv.pools(v(m[1], { damaged = true })) do for _, id in p.ids do reach[id] = true end end
			for _, p in Marv.pools(v(m[1])) do for _, id in p.ids do reach[id] = true end end
		end
	end
	check(#bad == 0, "every vehicle has texts (" .. table.concat(bad, ",") .. ")")
	for n in names do
		for _, p in Marv.pools({ name = "x", cat = "Sports", kind = "land", standout = n, again = true }) do for _, id in p.ids do reach[id] = true end end
	end
	for _, id in { "R1", "R2", "R3", "R4", "R5", "R6", "R7", "C1", "C2", "C3", "C4", "C5", "C6" } do reach[id] = true end
	for _, x in MarvTexts do if not reach[x[1]] then table.insert(bad, x[1]) end end
	check(#bad == 0, "every text can come up (" .. table.concat(bad, ",") .. ")")

	-- how often: the first of a sort always, then one in four, never the same until they're used up
	local said, shown = {}, {}
	local blista = v("jugular") -- no year, an ordinary car
	check(Marv.pick("reg", blista, said, shown, high) ~= nil, "the first ordinary car gets one")
	said[Marv.number("O1")] = true
	check(Marv.pick("reg", blista, said, shown, high) == nil and Marv.pick("reg", blista, said, shown, zero) == "O2", "then one in four, a new one")
	for i = 1, 6 do said[Marv.number("O" .. i)] = true end
	shown.O1 = true
	check(Marv.pick("reg", blista, said, shown, zero) == "O2", "all used: one again, not one still on screen")
	local all = {}
	for i = 1, #MarvTexts do all[i] = true end
	check(Marv.pick("tracker", nil, all, {}, zero) == nil and Marv.pick("tracker", nil, {}, {}, zero) == "R1", "Rafi's first jobs come once")
	local built = v("tempesta", { standout = "Valiant Tempesta" })
	check(Marv.pick("preset", v("tempesta"), {}, {}, zero) == "R2" and Marv.pick("preset", built, {}, {}, zero) == "R3", "Rafi's builds")
	check(Marv.pick("preset", built, { [Marv.number("R3")] = true }, {}, zero) == nil, "a car he built wasn't stolen")
	check(Marv.pick("preset", v("coquette", { standout = "Enforcer Coquette" }), { [Marv.number("R3")] = true }, {}, zero) == "S2", "but its name counts")

	-- the company's milestones
	local lots = { { id = "a" }, { id = "b" } }
	local b = Core.new()
	local function due(): string
		local out = {}
		for _, d in Marv.due(b, lots, function(m) return m end, function(m) return m == "tank" end) do table.insert(out, d.id .. (d.lot or "")) end
		return table.concat(out, ",")
	end
	check(due() == "", "nothing to say about nothing")
	for i, m in { "land", "water", "heli", "tank", "tank" } do table.insert(b.cars, { id = i, model = m, lot = "a", slot = i, state = "parked" }) end
	b.lots.a, b.lots.b, b.paid.lot = true, true, 1000000
	check(due() == "C2,C3,C4,C5a", "a million, land sea and air, every lot, a lot full of trouble (" .. due() .. ")")
	Core.add_text(b, "C5", Marv.number("C5"), nil, "a", 8)
	check(due() == "C2,C3,C4", "each once")
	check(Marv.preview("Short one.") == "Short one." and #Marv.preview(string.rep("word ", 60)) <= Marv.PREVIEW, "previews fit")
	local cut = Marv.preview(Marv.text("F1", { car = "Zorrusso" }, nil) :: string)
	check(string.find(cut, "[%w\"'%?!]%.%.%.$") ~= nil and #cut > 80, "a cut one says there's more (" .. cut .. ")")
end

-- Marv's messages: records, when they're due, what forming the LLC settles
do
	local s = Core.new()
	check(Core.add_msg(s, "first_car", "u", "'90 Elegy RH8"), "message added")
	check(not Core.add_msg(s, "first_car", "r", nil), "a message arrives once")
	check(not Core.add_msg(s, "bad id", "u", nil), "message ids are one word")
	local text = ledger(s)
	check(string.find(text, "msgs +first_car:%2790%20Elegy%20RH8", 1, true) ~= nil, "parameter escaped to one word")
	local t = from_old(text) :: Core.State
	check(t.msgs[1].param == "'90 Elegy RH8" and t.msgs[1].read == "u", "message decodes")
	check(ledger(t) == text, "message round trip is exact")
	check(from_old("RGVI 1\nmsg x q -") ~= nil, "an unknown read flag is skipped, not fatal")

	local lots = { { id = "a", name = "Lot A", blurb = "Nice." }, { id = "b", name = "Lot B" } }
	local ctx = { lots = lots, slots = function(_l) return 1 end, title = function(_m) return "Zorrusso" end }
	local function ids(due) local out = {} for _, d in due do table.insert(out, d.id) end return table.concat(out, ",") end
	local n = Core.new()
	-- the starter deal: the free space and registration, then the LLC once BuckMe can pay for it
	do
		local rich = false
		local c = { lots = { { id = "h", name = "House", starter = true }, lots[1] }, slots = ctx.slots, title = ctx.title, can_form = function() return rich end }
		local p = Core.new()
		check(not Core.in_business(p) and ids(Messages.due(p, c)) == "house", "a new player gets the free space only")
		Core.add_msg(p, "house", "u", nil)
		check(Messages.grants("house", p, c) and p.lots.h and p.gift and not p.lots.a and Core.in_business(p), "the text gives the space and a free registration")
		local again = saved((Core.copy(p))) :: Core.State
		check(again.gift and again.lots.h, "both save")
		for id, how in { house_too = "ur", pitch = "ur", driver = "ur", rafi_garage = "ur", ["listed_" .. lots[1].id] = "ur", ["full_" .. lots[1].id] = "ur",
			fleet5 = "ss", first_car = "ss", armed_fighter = "ss", nothing = "ss" } do
			check(Messages.filed_as(id, nil, c) == "u" and Messages.filed_as(id, "some", c) .. Messages.filed_as(id, "none", c) == how, "Marv's texts, by the setting: " .. id)
		end
		rich = true
		check(ids(Messages.due(p, c)) == "", "no pitch before the free registration is used")
		p.gift = false
		table.insert(p.cars, { id = 1, model = "0x1", lot = "h", slot = 1, state = "parked" })
		check(not (saved((p)) :: Core.State).gift and ids(Messages.due(p, c)) == "free_car,pitch", "then a text about the car and the LLC, no driver, garage or full lot yet")
		rich = false
		check(ids(Messages.due(p, c)) == "free_car", "the LLC only when BuckMe has the money")
		local fc = Messages.render({ id = "free_car", read = "u", param = "Feroci" }, c)
		check(fc ~= nil and string.find(fc.text, "The Feroci is on file.", 1, true) == 1, "it names the car")
		local co = Core.copy(p)
		co.llc = true
		check(string.find(ids(Messages.due(co, c)), "first_car", 1, true) ~= nil, "with the LLC first, it's company property")
		Core.add_msg(co, "free_car", "r", "Feroci")
		check(string.find(ids(Messages.due(co, c)), "_car", 1, true) == nil, "never both")
		local from17 = Core.new()
		Core.add_msg(from17, "intro", "r", nil)
		check(not Messages.tidy(from17) and #from17.msgs == 1, "his old first text stays until he has introduced himself")
		Core.add_msg(from17, "house", "u", nil)
		check(Messages.tidy(from17) and #from17.msgs == 1 and from17.msgs[1].id == "house", "then it goes")
		local old = Core.new()
		old.llc = true
		Core.add_msg(old, "llc", "r", nil)
		Core.add_msg(old, "listed_a", "s", nil)
		check(ids(Messages.due(old, c)) == "house_too" and Messages.grants("house_too", old, c) and old.lots.h and not old.gift, "an older company gets the space, no free registration")
		check(not Messages.grants("llc", old, c), "other texts give nothing")
		local h = Messages.render({ id = "house", read = "u" }, c)
		check(h ~= nil and h.link == "lot/house", "the first text opens the space")
	end
	Core.add_msg(n, "house", "r", nil)
	n.llc = true
	Core.add_msg(n, "house_too", "r", nil)
	check(ids(Messages.due(n, ctx)) == "llc,listed_a,listed_b", "LLC formed: the LLC message (and listings)")
	Core.add_msg(n, "llc", "u", nil)
	for _, id in Messages.settles("llc", ctx) do Core.add_msg(n, id, "s", nil) end
	check(ids(Messages.due(n, ctx)) == "", "lots on the market at the LLC aren't announced as new")
	do -- a lot that waits for the end of the story
		local late = { id = "late", name = "Late", blurb = "", after_story = true, slots = {} }
		local c2 = table.clone(ctx) :: any
		c2.lots = table.clone(ctx.lots)
		table.insert(c2.lots, late)
		check(ids(Messages.due(n, c2)) == "" and table.find(Messages.settles("llc", c2), "listed_late") == nil, "a lot for after the story isn't told of before it")
		c2.open = function() return true end
		check(ids(Messages.due(n, c2)) == "listed_late", "and is, once it's over")
		late.name = string.rep("n", 60)
		check(#Messages.bubbles((Messages.render({ id = "listed_late", read = "u" }, c2) :: any).text, 240) == 1, "in one bubble")
	end
	do -- a lot with Marv's own words for its listing
		local real = table.clone(ctx)
		real.lots = Data.lots
		for _, lot in Data.lots do
			if lot.told then
				local text = (Messages.render({ id = "listed_" .. lot.id, read = "u" }, real) :: any).text
				print("  Marv (" .. #text .. "): " .. text)
				check(string.find(text, lot.name, 1, true) ~= nil and not string.find(text, "[{}]"), lot.id .. ": his own words name the lot")
				check(#Messages.bubbles(text, 240) == 1, lot.id .. ": in one bubble")
			end
		end
	end
	n.lots.a = true
	table.insert(n.cars, { id = 1, model = "0x1", lot = "a", slot = 1, state = "parked" })
	local due = Messages.due(n, ctx)
	check(ids(due) == "first_lot,first_car,driver,rafi_garage,full_a", "first lot, first car, full lot (" .. ids(due) .. ")")
	check(due[1].param == "a" and due[2].param == "Zorrusso", "parameters: the lot id, the car's name")
	local m = Messages.render({ id = "first_lot", read = "u", param = "a" }, ctx)
	check(m ~= nil and m.link == "lot/a" and string.find(m.text, "Lot A", 1, true) ~= nil, "first lot names and links the lot")
	local f = Messages.render({ id = "full_a", read = "r", param = nil }, ctx)
	check(f ~= nil and f.preview == "Lot A is full..." and f.read, "full lot message")
	check(Messages.render({ id = "gone", read = "u" }, ctx) == nil, "an unknown message isn't shown")
	local l = Messages.render({ id = "listed_a", read = "u" }, ctx)
	check(l ~= nil and string.find(l.text, "Lot A. Nice. Details", 1, true) ~= nil, "a listing carries the lot's blurb")

	-- the phone's own conversation: bubbles of at most 240 bytes, nothing lost, the newest 16
	check(#Messages.bubbles("Short.", 240) == 1, "a short text is one bubble")
	local drv = Messages.render({ id = "driver", read = "u" }, ctx)
	local parts = Messages.bubbles(drv.text, 240)
	local fits, ends = true, true
	for i, p in parts do
		if #p > 240 then fits = false end
		if i < #parts and not string.find(p, "[%.%?!]$") then ends = false end
	end
	check(#parts >= 3 and fits and ends, "a long text breaks after sentences")
	check(table.concat(parts, " ") == drv.text, "and loses nothing")
	check(#Messages.bubbles(string.rep("x", 500), 240) == 3, "a text without spaces still fits")
	local many = {}
	for i = 1, 20 do table.insert(many, "Text " .. i .. ".") end
	local th = Messages.thread(many, 240, 16)
	check(#th == 16 and th[1] == "Text 5." and th[16] == "Text 20.", "a conversation keeps the newest, in order")
	table.insert(many, drv.text)
	th = Messages.thread(many, 240, 16)
	check(#th <= 16 and th[#th] == parts[#parts] and string.sub(th[1], 1, 5) == "Text ", "and whole messages only")
	check(#Messages.thread({}, 240, 16) == 0, "no messages, no conversation")
end


-- versions (0.13.0): every preset of a model, the standouts named, a second kit marked, fingerprints known
do
	Versions.load(VersionData)
	local t = Versions.get("tempesta") :: Versions.Model
	check(t ~= nil and #t.p >= 20, "tempesta has its presets")
	check(t.n[0x1F500350] == "Valiant Tempesta" and t.n[0x6A3806D9] == "Gold Rush Tempesta"
		and t.n[0x144530D7] == "Raul's Tempesta" and t.n[0x352265CC] == "Mojito Tempesta", "the four Tempesta standouts named")
	local first4 = {}
	for i = 1, 4 do first4[t.p[i]] = true end
	check(first4[0x1F500350] and first4[0x6A3806D9] and first4[0x144530D7] and first4[0x352265CC], "standouts listed first")
	check(t.k[0x1F500350] == 0xBADBDC96 and t.k[0x6A3806D9] == nil, "the Valiant is on the police kit, Gold Rush on the own kit")
	check(Versions.standout_of(t, { 0x11111111, 0xBCAE8FE5, 0xD892273A, 0xF61E7BB8 }) == 0x1F500350, "a Valiant known by its parts")
	check(Versions.standout_of(t, { 0xBCAE8FE5, 0xD892273A }) == nil, "two of three parts isn't enough")
	check(Versions.standout_of(t, {}) == nil and Versions.standout_of(nil, { 1 }) == nil, "no parts, no model: no standout")
	-- names from the name part (2026-12-29): every standout, and characters' own cars, which aren't standouts
	local jug, cara = Versions.get("jugular") :: any, Versions.get("caracara4x4") :: any
	check(jug.n[0x81836FD3] == "Bloodless Jugular" and not jug.o[0x81836FD3], "a standout whose item has no text")
	check(cara.n[0x558DEF6D] == "Brian's Caracara 4x4" and cara.o[0x558DEF6D] == true, "a character's car: named, not a standout")
	local last = 0
	for i, p in cara.p do if cara.n[p] and not cara.o[p] then last = i end end
	check(last > 0 and last < (table.find(cara.p, 0x558DEF6D) :: number), "standouts before characters' cars")
	check(Versions.get("no_such_model") == nil and Versions.get(nil) == nil, "unknown model has no presets")
	local named, models = 0, 0
	for name in VersionData do
		local m = Versions.get(name) :: Versions.Model
		models += 1
		for _ in m.n do named += 1 end
		for p in m.f do check(m.n[p] ~= nil, "fingerprints only for named versions (" .. name .. ")") end
	end
	check(models > 300 and named >= 200, string.format("%d models, %d named versions", models, named))
	local p = Versions.parse("0000000A,0000000B;0000000B=000000FF;0000000A=00000001.00000002;0000000A;0000000A=Odd; Name|0000000B=Plain")
	check(#p.p == 2 and p.k[0xB] == 0xFF and #p.f[0xA] == 2 and p.s[0xA] and p.n[0xA] == "Odd; Name" and p.n[0xB] == "Plain",
		"parse: every field, a ';' in a name kept")
end

-- Rafi's book: one per playthrough, and entries from before that carried over only where they fit
do
	local a, old = Core.book_key("aaaa0001", 22, false, "mule")
	local b = Core.book_key("bbbb0002", 22, false, "mule")
	check(a == "aaaa0001:ss:22:mule" and old == "ss:22:mule", "book key and the old one")
	check(a ~= b, "the same car number and model in two playthroughs: two books")
	check(Core.book_key("aaaa0001", nil, true, "comet") == "aaaa0001:game:comet", "a car on the game's books")
	check(Core.book_key("aaaa0001", nil, false, "comet") == nil, "a car on nobody's books has none")
	local none, was = Core.book_key(nil, nil, true, "comet")
	check(none == nil and was == "game:comet", "no playthrough id: no key yet")

	local entry = { spent = 5900, log = { { "Truck Bed: Truck Bed 11", 950 }, { "Rim Size: Sizing: 23", 400 } } }
	local all: any = { ["ss:22:mule"] = entry }
	check(not Core.book_claim(all, b :: string, "ss:22:mule", { ["Stock Bumper"] = true }) and all["ss:22:mule"] == entry,
		"an old entry whose parts aren't on the car stays put")
	check(not Core.book_claim(all, b :: string, "ss:22:mule", { ["Truck Bed"] = true }), "a slot's name alone is no match")
	check(Core.book_claim(all, a :: string, "ss:22:mule", { ["Truck Bed 11"] = true }), "one whose part is on the car moves")
	check(all[a :: string] == entry and all["ss:22:mule"] == nil, "moved, not copied")
	check(not Core.book_claim(all, b :: string, "ss:22:mule", { ["Truck Bed 11"] = true }), "and only once")
	check(Core.book_matches(entry.log, { ["Sizing: 23"] = true }), "a part name with a colon in it")
	check(Core.book_matches({ { "Preset: Tempesta", 9000 } }, { Tempesta = true }), "a preset by its name")
	all["ss:22:mule"] = { spent = 1, log = entry.log }
	check(not Core.book_claim(all, a :: string, "ss:22:mule", { ["Truck Bed 11"] = true }) and all[a :: string] == entry,
		"never over an entry that's there")

	-- a playthrough with no Sunshine car yet keeps an id made for Rafi
	local s = Core.new()
	s.book = "1a2b3c4d"
	local t = saved((s)) :: Core.State
	check(#t.cars == 0 and t.book == "1a2b3c4d", "the id saves without any car")
end

-- the game's id of a story, folded, kept in the ledger
do
	check(Core.story_id("1234567800000001") == "12345679" and Core.story_id("0000000000000000") == nil and Core.story_id("12") == nil
		and Core.story_id(nil) == nil and Core.story_id("FFFFFFFF00000000") == "FFFFFFFF", "the story's id")
	local s = Core.new()
	s.story = "0A1B2C3D"
	local t = saved((Core.copy(s))) :: Core.State
	check(t.story == "0A1B2C3D" and (from_old("RGVI 1\nstory nope") :: Core.State).story == nil, "is saved with it")
end

-- small bills in cash, BuckMe from $1,000 and when the pocket is short
check(Core.in_cash(999, 999) and Core.in_cash(25, 407) and not Core.in_cash(1000, 20000) and not Core.in_cash(25, 24)
	and not Core.in_cash(25, -1) and not Core.in_cash(0, 500), "what's paid in cash")

-- armour's flat prices: all over BuckMe silver's $100,000, dearer with every level, the top one the same as tires and glass
do
	local a = Data.garage.prices.armor
	local rising = #a.body == 4 and a.body[1] > 100000
	for i = 2, #a.body do if a.body[i] <= a.body[i - 1] then rising = false end end
	check(rising and a.body[4] == 150000 and a.tires == 150000 and a.glass == 150000, "armour prices")
end

-- what Rafi offers beyond the shop's lists (generated)
do
	local n, bad = 0, 0
	for _, s in Extras do
		n += 1
		if not string.match(s, "^E?T?$") then bad += 1 end
	end
	check(n > 80 and bad == 0, string.format("extras: %d models, %d malformed", n, bad))
	check(Extras.shifter == nil and Extras.mule == "ET" and Extras.patriot3 == "E" and Extras.raiden == "E",
		"extras: engine and gearbox stages where the shop has none, no gearbox on an electric car")
	check(Extras.bmx == nil and Extras.marquis == nil, "extras: no engines on pedal bikes or boats")
end

-- every part a vehicle's own kit takes that no shop lists (generated)
do
	local shared: any, models = require("../mod/scripts/lib/real_garages_kitparts_0"), {} :: { [string]: string }
	local files = { require("../mod/scripts/lib/real_garages_kitparts_m0") :: any, require("../mod/scripts/lib/real_garages_kitparts_m1") :: any }
	check(shared.model_files == #files, "kit parts: Rafi is told of every file of models")
	local twice = 0
	for _, f in files do for model, s in f do if models[model] then twice += 1 end; models[model] = s end end
	check(twice == 0, "kit parts: every model is in one file")
	local n, bad = 0, 0
	local function well(s: string)
		local dash = string.find(s, "-", 1, true)
		return dash ~= nil and dash % 8 == 1 and (#s - dash) % 8 == 0 and dash >= 9 and #s > 9
	end
	for _, s in shared do if type(s) == "string" and not well(s) then bad += 1 end end
	local function count(model: string, slot: string): number
		local c = 0
		for word in string.gmatch(models[model] or "", "%S+") do
			local list = if #word < 8 then shared[tonumber(word)] else word
			if not list or not well(list) then bad += 1 elseif string.sub(list, 1, 8) == slot then c += (#list - 9) // 8 end
		end
		return c
	end
	for model in models do n += 1; count(model, "") end
	check(n > 300 and bad == 0, string.format("kit parts: %d models, %d malformed", n, bad))
	check(count("shifter", "805D8F10") >= 71, "kit parts: the Shifter's hidden liveries")
	check(count("cheetah2", "07BE9004") > 300 and count("cheetah2", "75705483") >= 1 and count("bmx", "75705483") == 0,
		"kit parts: a Cheetah's center caps and the roll cage no shop has, none for a BMX")
	check(count("jugular", "CD3C05E8") > 100 and count("marquis", "31168094") > 0 and count("bison", "F665AA7A") > 0 and count("bison", "4ACFF0EB") > 0,
		"kit parts: rear rims, signs on a boat, body stickers and things on the seats (0.34.0)")
	check(count("jugular", "57F3C1F7") == 0, "kit parts: not the parts that only name a build")
	local Twins: { [number]: number } = require("../mod/scripts/lib/real_garages_twins")
	local twins, own = 0, 0
	for rear, front in Twins do twins += 1; if rear == front or Twins[front] then own += 1 end end
	check(twins == 560 and own == 0, "a rear rim's twin is a rim of the Rims page")
	check(count("cheetah2", "FDB508CB") == 0 and count("cheetah2", "2A69584D") == 0, "kit parts: no pieces of paint, no wear")
end

-- the phone's buttons: one press each, whatever sends it (GitHub issue 4)
do
	-- plays what the keyboard and the pad hold, tick by tick (30 a second): "k" the key, "p" the pad, "b" both, "." neither
	local function play(id: string, ticks: string, at_open: boolean?): string
		local bt = Buttons.new()
		local now = "."
		local function held(b: any) return b.id == id and now ~= "." end
		if at_open then now = string.sub(ticks, 1, 1); bt:reset(held) end
		local out = ""
		for i = 1, #ticks do
			now = string.sub(ticks, i, i)
			for _, p in bt:step(100 + i / 30, held) do out ..= if p.r then "r" else p.b end
		end
		return out
	end
	check(play("a", "..kkk...") == "a" and play("a", "..ppp...") == "a", "buttons: a key or a pad button is one press")
	check(play("a", "..bbb...") == "a", "buttons: both at once is one press")
	check(play("a", "..kbbp..") == "a" and play("a", "..pbbk..") == "a", "buttons: one a tick behind the other is one press")
	check(play("a", "..k.p...") == "a", "buttons: a tick of neither between them is still one press")
	check(play("down", "..kk...kk...") == "downdown", "buttons: two quick presses are two")
	check(play("a", string.rep("b", 60)) == "a", "buttons: a held Enter doesn't repeat")
	check(string.match(play("down", string.rep("b", 30)), "^downr+$") ~= nil, "buttons: a held arrow repeats")
	local spot = Buttons.spot()
	local function row(place: string, what: string): boolean return Buttons.slid(spot, place, what, 0.1) end
	check(not row("6 1 1", "Remove Tracker") and not row("6 1 1", "Remove Tracker"), "second press: a row that stays put can be picked")
	check(row("6 1 1", "Repair Vehicle") and row("6 1 1", "Repair Vehicle"), "second press: another row slid under the highlight, not bought")
	for _ = 1, 6 do row("6 1 1", "Repair Vehicle") end
	check(not row("6 1 1", "Repair Vehicle"), "second press: a moment later it can be")
	Buttons.again(spot)
	check(row("6 1 1", "Repair Vehicle"), "second press: on a panel just paid for, not taken off")
	check(not row("6 1 2", "Hood"), "second press: the next row down can be picked at once")
	check(play("a", "bbb..", true) == "" and play("a", "bbb...bb", true) == "a", "buttons: the press that opened the app isn't passed on")
	check(#Buttons.new({ Buttons.LIST[1] }):step(1, function() return true end) == 1, "buttons: a menu can take only some")
	local seen = {}
	for _, b in Buttons.LIST do
		for _, vk in b.keys do check(not seen[vk], "buttons: key used twice"); seen[vk] = true end
	end
	check(seen[0x26] and seen[0x28] and seen[0x0D] and seen[0x08], "buttons: arrows, Enter and Backspace")
	for _, b in Buttons.LIST do
		check(#b.actions == (if b.id == "x" or b.id == "y" then 0 else 3), "buttons: " .. b.id .. " follows the game's own actions")
	end
end

-- Rafi's camera: the right side of the car for the part
do
	local function is(group: string, name: string, want: string?)
		check(Views.of(group, name) == (if want then Views.VIEWS[want] else nil), "views: " .. name)
	end
	is("Body", "Tow Charm (Front)", "front"); is("Body", "Tow Charm", "rear")
	is("Body", "Fender (Right)", "side_right"); is("Body", "Fender (Left)", "side"); is("Body", "Doors (Rear)", "side"); is("Body", "Trunk Material", "boot")
	is("Rafi's Services", "Tires Wear", "wheel_front"); is("Rafi's Services", "Interior Wear", "interior"); is("Rafi's Services", "Paintwork Wear", nil)
	is("Body", "Front Bumper", "front"); is("Body", "Rear Bumper", "rear"); is("Body", "Aero", "front"); is("Body", "Hood", "bonnet")
	is("Body", "Spoiler", "boot"); is("Body", "Side Skirts", "side"); is("Body", "Roof", "roof"); is("Body", "Exhaust", "exhaust")
	is("Wheels & Tires", "Rims", "wheel_front"); is("Wheels & Tires", "Rim Size (Rear)", "wheel_rear")
	is("Performance", "Brakes", "wheel_front"); is("Performance", "Steering Rack", "wheel_front"); is("Body", "Weight", nil); is("Paint & Wraps", "Primary Paint", nil)
	is("Paint & Wraps", "Livery / Wrap", nil); is("Lights", "Headlights", "headlights"); is("Lights", "Tail Light Tint", "rear")
	is("Windows & Interior", "Windscreen Tint", "windscreen"); is("Windows & Interior", "Seats", "seats")
	is("Windows & Interior", "Steering Wheel", "steering"); is("Windows & Interior", "Door Props", "door_inside"); is("Windows & Interior", "Shifter Head", "console")
	is("Plates", "Plate Style", "plate"); is("Body", "Skid Plate", "front"); is("Body", "Rear Mudguard", "wheel_rear"); is("Body", "Mirrors", "windscreen"); is("Plates", "Plate Position", "plate"); is("Body", "Unnamed 1234: Carbon Canards", "front")
	for _, r in SlotList do
		local v = Views.of(r[2], r[3])
		check(v == nil or (v.dist >= 1.4 and v.pitch >= 0), "views: " .. r[3])
	end
	for h = 0, 23 do
		for _, night in { true, false } do
			check((Views.shop_hour(h, night) or h) <= h, "shop hour: never later than " .. h)
		end
		local n = Views.shop_hour(h, true) or h
		check(n >= 21 or n <= 1, "shop hour: dark for the lights at " .. h)
	end
	check(not Views.moves_radio(7 * 3600 + 40, 7 * 3600) and not Views.moves_radio(43200, 43499) and Views.moves_radio(43200, 43500)
		and Views.moves_radio(19 * 3600, 43200) and Views.moves_radio(43200, 19 * 3600), "clock: the radio is only held for a jump that moves it")
	check(Views.shop_hour(15, false) == 12 and Views.shop_hour(9, false) == nil, "shop hour: noon in the afternoon, a morning stays")
	-- a car facing +y, then turned a quarter to the left: its front goes from +y to -x
	local mn, mx = { -1, -2, -0.5 }, { 1, 2, 1 }
	local x, y = Views.place(Views.VIEWS.front, mn, mx, 0)
	check(math.abs(x) < 0.01 and y > 1.5, "views: the front is ahead")
	x, y = Views.place(Views.VIEWS.front, mn, mx, math.pi / 2)
	check(x < -1.5 and math.abs(y) < 0.01, "views: the front turns with the car")
	-- from inside: a driver on the left, half a metre behind the middle
	local lx, ly, lz, facing = Views.look({ yaw = 90, pitch = 0 }, { -0.4, -0.5, 0.6 }, 90, 0)
	check(math.abs(lx + 0.4) < 0.01 and math.abs(ly + 0.5) < 0.01 and lz == 0.6, "views: inside, the camera is at the eyes")
	check(math.abs(facing - math.pi / 2) < 0.01, "views: inside, over 0 looks left")
	lx, ly = Views.look(Views.VIEWS.seats.inside :: any, { -0.4, -0.5, 0.6 }, 180, math.pi / 2)
	check(math.abs(ly) < 0.01 and math.abs(lx - 0.05) < 0.01, "views: the seats from between them, turned with the car")
	check(Views.first_look({ yaw = 70, pitch = 0 }, -0.4) == 70 and Views.first_look({ yaw = 70, pitch = 0 }, 0.4) == -70, "views: the driver's own door on either side")
	check(math.abs(Views.short_way(350, 10) - 370) < 0.01 and math.abs(Views.short_way(10, 350) + 10) < 0.01, "views: the short way round")
end

-- the VISE our plugins need: 0.6.0 has ABI 1.7, 0.7.0 has 1.8, 0.9.8 has 1.10
do
	local need = Data.vise_abi_minor
	check(Core.vise_too_old({ abi_major = 1, abi_minor = 7 }, need), "vise: 0.6.0 is too old")
	check(not Core.vise_too_old({ abi_major = 1, abi_minor = 8 }, need), "vise: 0.7.0 is enough")
	check(not Core.vise_too_old({ abi_major = 1, abi_minor = 10 }, need), "vise: 0.9.8 is enough")
	check(not Core.vise_too_old(nil, need) and not Core.vise_too_old({}, need), "vise: unknown isn't too old")
end

-- what a visit to Rafi's leaves out of a car's look
do
	local function sets(slots: { any }, gone: { number }, built: { [number]: boolean }): ({ [number]: boolean }, { [number]: boolean })
		local skipped, kept = Core.visit_parts(slots, gone, built, { 900 })
		local a, b = {}, {}
		for _, x in skipped do a[x] = true end
		for _, x in kept do b[x] = true end
		return a, b
	end
	local out, back = sets({ { on = 2, tried = { [1] = true, [2] = true, [3] = true } } }, {}, {})
	check(out[1] and out[3] and not out[2] and back[2], "visit: parts only looked at are left out, the bought one is kept")
	check(out[900] and not back[900], "visit: a tracker is always left out")
	out, back = sets({}, { 10, 11 }, { [20] = true })
	check(out[10] and out[11] and back[20], "visit: what the factory look took off is left out")
	out, back = sets({}, { 10, 11 }, { [10] = true, [20] = true })
	check(not out[10] and back[10] and out[11], "visit: a preset after it puts its own parts back in the look")
	out, back = sets({ { on = 5, tried = { [10] = true, [5] = true } } }, {}, { [10] = true, [900] = true })
	check(out[10] and not back[10] and back[5], "visit: a part of the build swapped for another is left out")
	check(out[900] and not back[900], "visit: a tracker the preset brought is left out")
	out, back = sets({ { on = 0, tried = { [7] = true } } }, {}, {})
	check(out[7] and next(back) == nil, "visit: a slot back to nothing keeps nothing")

	-- a color (30) looked at in one visit and bought in the next as part of a bundle (3): it's in the look (it was lost by a load)
	local unwanted = {}
	local function visit(...)
		local skipped, kept = Core.visit_parts(...)
		for _, x in skipped do unwanted[x] = true end
		for _, x in kept do unwanted[x] = nil end
	end
	visit({ { on = 0, tried = { [3] = true } } }, { 30, 31 }, {}, { 900 })
	check(unwanted[30] and unwanted[31], "visit: what a bundle brought and wasn't bought is left out")
	visit({ { on = 3, tried = { [3] = true } } }, {}, {}, { 900 }, { [30] = true, [900] = true })
	check(not unwanted[30] and unwanted[31] and unwanted[900], "visit: bought in the next one, it's in; a tracker never is")
	visit({}, { 31 }, {}, { 900 }, {}, { 31 })
	check(not unwanted[31], "visit: bought a moment ago and not on yet, it's in too")
end

-- the cheap respray of the game's shops: a car's saved look keeps its real paint (the parts from vise.log, 2026-12-25)
do
	local Respray = require("../mod/scripts/lib/real_garages_respray")
	local SLOT = { [0xF2FCE65A] = 0xFDB508CB, [0xC925E032] = 0xC22B0BD3, [0x42C71996] = 0xACE68306, [0x7999E0FF] = 0x96853611, [0xC2F7B9F7] = 0x1FD596CB, [0x2193AFD6] = 0x7F520968,
		[0x4A253578] = 0x5A3D8325, [0xEF776D46] = 0xDD9E4400, [0x44611986] = 0x05271C29,
		[0xB68ADF1B] = 0xFDB508CB, [0xD7D4FABA] = 0xC22B0BD3, [0xCDD1153B] = 0xACE68306, [0xB4518A72] = 0x96853611, [0xE82E4E98] = 0x1FD596CB, [0xB89A4097] = 0x7F520968,
		[0x2CF34AA8] = 0x5A3D8325, [0x147395C8] = 0xDD9E4400, [0x13BFC8EB] = 0x05271C29, [0xC1227D5B] = 0xAD04B881, [0x77] = 0x805D8F10, [0xFB76CEB1] = 0xC22B0BD3 }
	local function slot_of(x: number): number return SLOT[x] or 0 end
	local own = { 0xB68ADF1B, 0xD7D4FABA, 0xCDD1153B, 0xB4518A72, 0xE82E4E98, 0xB89A4097, 0x2CF34AA8, 0x147395C8, 0x13BFC8EB, 0xC1227D5B }
	local cheap = { 0xF2FCE65A, 0xC925E032, 0x42C71996, 0x7999E0FF, 0xC2F7B9F7, 0x2193AFD6, 0x4A253578, 0xEF776D46, 0x44611986, 0xC1227D5B }
	local function same(a: { number }, b: { number }): boolean
		a, b = table.clone(a), table.clone(b); table.sort(a); table.sort(b)
		return table.concat(a, " ") == table.concat(b, " ")
	end
	local paint = Respray.paint_of(own, slot_of) :: { number }
	check(#paint == 9, "respray: nine parts of real paint, the hood's material isn't one")
	check(same(Respray.without(cheap, paint, slot_of), own), "respray: the look keeps the paint it had")
	check(Respray.paint_of(cheap, slot_of) == nil, "respray: a look saved with it on has no real paint to give")
	check(same(Respray.without(own, paint, slot_of), own), "respray: a car without one is left alone")
	local body = table.clone(cheap); body[2] = 0xFB76CEB1
	local mixed = Respray.without(body, paint, slot_of)
	check(table.find(mixed, 0xFB76CEB1) ~= nil and table.find(mixed, 0xF2FCE65A) ~= nil and table.find(mixed, 0xB4518A72) ~= nil and not table.find(mixed, 0xC2F7B9F7), "respray: a paint done again since stays")
	-- the game's shop: read halfway through the change, and while another paint is only looked at (2026-12-25, a Cheetah that went black)
	local half = { 0xF2FCE65A, 0x42C71996, 0x7999E0FF, 0x2193AFD6, 0x4A253578, 0x44611986, 0xC1227D5B }
	check(same(Respray.keep(half, own, slot_of), own), "respray: colors without finishes are never the car's paint")
	check(same(Respray.keep({ 0xC1227D5B }, own, slot_of), own), "respray: nor is no paint at all")
	check(Respray.paint_of(half, slot_of) == nil, "respray: a look like that has nothing to give back")
	check(same(Respray.keep(cheap, own, slot_of), own), "respray: with the cheap one on, the look has its own")
	local other = table.clone(own); other[2] = 0xFB76CEB1
	check(same(Respray.keep(other, own, slot_of), other), "respray: another whole paint is the car's")
	check(same(Respray.keep(other, { 0xC1227D5B }, slot_of), other), "respray: a look that lost its paint takes the next one")
	-- a carbon finish has no color under it (a Zorrusso's Preset 5, 2026-12-26: the paint from before it was kept, and the carbon hood gone)
	do
		local SLOTS = { [0x602B7B9F] = 0xC22B0BD3, [0x4E8161C3] = 0xC22B0BD3, [0x48BFC8DF] = 0x1FD596CB, [0x06FFD598] = 0x1FD596CB, [0x3B5236A3] = 0xDD9E4400, [0x807D555D] = 0xDD9E4400,
			[0x3FEFF3E4] = 0xFDB508CB, [0x3B9EEA1D] = 0x96853611, [0xFB63DEDA] = 0x5A3D8325, [0x8904FF5B] = 0x5A3D8325, [0xC1227D5B] = 0xAD04B881, [0xC925E032] = 0xC22B0BD3 }
		local function of(x: number): number return SLOTS[x] or 0 end
		local before = { 0x602B7B9F, 0x48BFC8DF, 0x3B5236A3, 0x3FEFF3E4, 0x3B9EEA1D, 0xFB63DEDA, 0xC1227D5B }
		local carbon = { 0x4E8161C3, 0x06FFD598, 0x807D555D, 0x8904FF5B, 0xC1227D5B }
		table.sort(before); table.sort(carbon)
		check(same(Respray.keep(carbon, before, of), carbon), "respray: a finish without a color is a paint too")
		local cheap_on = { 0xC925E032, 0x3FEFF3E4, 0x06FFD598, 0x807D555D, 0x8904FF5B, 0xC1227D5B }
		check(same(Respray.keep(cheap_on, carbon, of), carbon), "respray: and what a cheap one over it covers")
	end
	local extra = table.clone(own); table.insert(extra, 0x99)
	check(same(Respray.keep(extra, own, slot_of), extra), "respray: other parts are kept as they are")
	local with = table.clone(own); table.insert(with, 0x77)
	check(table.find(Respray.without(cheap, Respray.paint_of(with, slot_of) :: any, slot_of), 0x77) ~= nil, "respray: the livery it took off is kept too")
end

-- bringing back body parts after a repair
do
	local BUMPER, WING, HANGS, PAINT, NEVER = 0x86DC1A2A, 0x67E3C6A3, 501, 502, 503
	check(BodyParts[BUMPER] and BodyParts[WING] and not BodyParts[0xFB34BC59], "refit: bodywork is on the list, a caliper isn't")
	local on, gone, calls, said = {}, false, 0, ""
	local lag = {} :: { [number]: number }
	local clock = 0
	local refit = Refit.new({
		exists = function() return not gone end,
		parts_on = function()
			local out = {}
			for x in on do if (lag[x] or 0) <= clock then table.insert(out, x) end end
			return out
		end,
		add_part = function(_, x) calls += 1; if x ~= NEVER then on[x] = true; lag[x] = clock + 0.2 end end,
		drop_part = function(_, x) calls += 1; on[x] = nil; if x == BUMPER then on[HANGS] = nil; on[NEVER] = nil end end,
		say = function(s) said = s end,
		slot_of = function(x) return x end,
	}, BodyParts, {})
	local function run(s: number) for _ = 1, s / 0.05 do clock += 0.05; refit.tick(0.05) end end
	local function fill(list) table.clear(on); table.clear(lag); for _, x in list do on[x] = true end; calls = 0; said = "" end

	fill({ PAINT })
	refit.start("car")
	check(not refit.busy("car"), "refit: nothing to do without body parts")
	fill({ BUMPER, WING, HANGS, PAINT })
	refit.start("car")
	run(0.3)
	check(refit.busy("car") and calls == 0, "refit: waits for the repair first")
	run(0.5)
	check(on[BUMPER] == nil and on[HANGS] == nil and on[PAINT], "refit: body parts come off, paint stays")
	run(2)
	check(not refit.busy("car") and on[BUMPER] and on[WING] and on[HANGS] and on[PAINT], "refit: all back, also one that hung on another")
	check(string.find(said, "didn't come back") == nil, "refit: says nothing is missing")
	-- a light bar taken off at Rafi's isn't on the car's list when the repair comes, so it stays off
	local BAR = 0xEA9E88A1
	fill({ BUMPER, WING, BAR })
	on[BAR] = nil
	refit.start("car")
	run(3)
	check(not refit.busy("car") and on[BUMPER] and on[BAR] == nil, "refit: a part removed earlier doesn't come back")
	fill({ BUMPER, NEVER })
	refit.start("car")
	run(6)
	check(not refit.busy("car") and on[BUMPER] and string.find(said, "1 of the car's parts didn't come back: 000001F7", 1, true) ~= nil, "refit: gives up on a part the game refuses, and says so")
	fill({ BUMPER, HANGS })
	refit.start("car")
	run(0.7)
	refit.flush("other")
	check(refit.busy("car"), "refit: another car's flush leaves it")
	refit.flush()
	check(not refit.busy("car") and on[BUMPER] and on[HANGS], "refit: stopping halfway puts everything back")
	fill({ BUMPER })
	refit.start("car")
	gone = true
	run(0.1)
	check(not refit.busy("car") and calls == 0, "refit: a car that's gone is dropped")
end

-- a wing brings "Painted" for its material slot if that's free: put on in one go, the vehicle's carbon was under it (user, 2026-12-30)
do
	local Hosted = require("../mod/scripts/lib/real_garages_hosted")
	local WING, MATERIAL, PAINTED, CARBON, HOOD, LIGHT = 0x017832A4, 0x1B5879F1, 0x2128BE35, 0x6E9EE3B3, 0xF73ED528, 77
	check(BodyParts[WING] and table.find(Hosted[MATERIAL], PAINTED) ~= nil and table.find(Hosted[0x138DFF3F], 0x8B1EA617) ~= nil and Hosted[0xAD04B881] == nil,
		"hosted: the wing's and the roof's material slots, not the hood's")
	local slots = { [PAINTED] = MATERIAL, [CARBON] = MATERIAL, [HOOD] = 0xAD04B881, [WING] = 0x8CB81681, [LIGHT] = 5 }
	local list: { number }, queue: { () -> () }, said = {}, {}, ""
	local function drop(x: number) local i = table.find(list, x); if i then table.remove(list, i) end end
	local game = {
		exists = function() return true end, parts_on = function() return table.clone(list) end, say = function(s) said = s end,
		slot_of = function(x) return slots[x] or 0 end,
		drop_part = function(_, x) table.insert(queue, function()
			drop(x)
			if x == WING then drop(CARBON); drop(PAINTED) end -- (its slot is shut again)
		end) end,
		add_part = function(_, x)
			-- whether a slot is free is asked before what's queued has run
			local free = not table.find(list, PAINTED) and not table.find(list, CARBON)
			table.insert(queue, function()
				if x == CARBON and not table.find(list, WING) then return end
				if not table.find(list, x) then table.insert(list, x) end
				if x == WING and free then table.insert(list, PAINTED) end
			end)
		end,
	}
	local function run(refit: any)
		for _ = 1, 200 do refit.tick(0.05); local q = queue; queue = {}; for _, f in q do f() end end
	end
	local look = { WING, CARBON, HOOD, LIGHT }
	local function made() list = {}; for _, x in look do game.add_part("car", x) end end
	made()
	local bare = Refit.new(game, BodyParts, {})
	bare.again("car", look)
	run(bare)
	check(table.find(list, PAINTED) ~= nil and table.find(list, CARBON) ~= nil, "hosted: without it the paint is on with the carbon")
	made()
	local refit = Refit.new(game, BodyParts, Hosted)
	refit.again("car", look)
	check(refit.busy("car"), "hosted: nobody reads the look meanwhile")
	run(refit)
	check(not refit.busy("car") and table.find(list, PAINTED) == nil and #list == 4 and table.find(list, CARBON) ~= nil, "hosted: a new car ends with its own carbon only: " .. said)
	refit.start("car")
	run(refit)
	check(not refit.busy("car") and table.find(list, PAINTED) == nil and #list == 4 and table.find(list, CARBON) ~= nil, "hosted: and after a repair: " .. said)
	table.insert(list, 1, PAINTED) -- one made by an older version: both are on
	refit.start("car")
	run(refit)
	check(table.find(list, PAINTED) == nil and table.find(list, CARBON) ~= nil, "hosted: of two, the paint that was brought goes")
	refit.again("car", look) -- the script stops right after the carbon was told to come off
	for _ = 1, 40 do refit.tick(0.05); if #queue > 0 then break end end
	refit.flush()
	for _, f in queue do f() end
	queue = {}
	check(not refit.busy("car") and table.find(list, CARBON) ~= nil, "hosted: stopping halfway leaves the carbon on")
	refit.again("car", { HOOD, LIGHT })
	check(not refit.busy("car"), "hosted: nothing to do without such a part")
	list = { WING, PAINTED }
	refit.again("car", { WING, PAINTED })
	run(refit)
	check(#list == 2 and table.find(list, PAINTED) ~= nil, "hosted: a wing in the body's paint stays so")
end

-- an exhaust brings its own sound beside the one that was bought, and sets the pops: the last one on counts (2026-12-30)
do
	local Hosted = require("../mod/scripts/lib/real_garages_hosted")
	local EXHAUST, OWN, BOUGHT, POPS = 0xF2618D5E, 0xFE29CE9E, 0x2B5AA90B, 0x042C0E3E
	local BUMPER = next(BodyParts) :: number -- (a repair does nothing without body parts; an exhaust is none)
	local slots = { [EXHAUST] = 0x80116E55, [OWN] = 0x08D0C216, [BOUGHT] = 0x08D0C216, [POPS] = 0x7F8A045B, [BUMPER] = 1 }
	local on, queue, sound, pops = {} :: { [number]: boolean }, {} :: { () -> () }, 0, 0
	local function fit(x: number)
		if on[x] then return end
		on[x] = true
		if x == OWN or x == BOUGHT then sound = x elseif x == POPS then pops = x elseif x == EXHAUST then pops = 0; fit(OWN) end
	end
	local game = {
		exists = function() return true end, say = function() end, slot_of = function(x) return slots[x] end,
		parts_on = function() local out = {}; for x in on do table.insert(out, x) end; return out end,
		shown = function(_, slot) return if slot == 0x08D0C216 and on[BOUGHT] then BOUGHT else 0 end,
		add_part = function(_, x) table.insert(queue, function() fit(x) end) end,
		drop_part = function(_, x) table.insert(queue, function()
			if on[x] then on[x] = nil; if x == OWN or x == BOUGHT then sound = 0 elseif x == POPS then pops = 0 end end
		end) end,
	}
	local refit = Refit.new(game, BodyParts, Hosted)
	local function run() for _ = 1, 200 do refit.tick(0.05); local q = queue; queue = {}; for _, f in q do f() end end end
	local look = { BOUGHT, POPS, EXHAUST }
	for _, x in look do fit(x) end
	check(sound == OWN and pops == 0, "sound: without it a load ends with the exhaust's own")
	refit.again("car", look)
	run()
	check(sound == BOUGHT and pops == POPS and not on[OWN] and on[EXHAUST], "sound: the bought level and pops count after a load")
	fit(BUMPER)
	refit.start("car")
	run()
	check(sound == BOUGHT and pops == POPS and not on[OWN] and on[EXHAUST], "sound: and after a repair")
end

do -- one part a slot in a look
	local Looks = require("../mod/scripts/lib/real_garages_looks")
	local function slot_of(x: number): number return x // 100 end
	local function same(a: { number }, b: { number }): boolean return table.concat(a, " ") == table.concat(b, " ") end
	local none = function() return nil end
	check(same(Looks.one_a_slot({ 101, 201, 301 }, slot_of, none), { 101, 201, 301 }), "looks: one a slot stays as it is")
	check(same(Looks.one_a_slot({ 101, 102, 201 }, slot_of, function() return 101 end), { 101, 201 }), "looks: of two in a slot, the one that shows")
	check(same(Looks.one_a_slot({ 101, 102, 201 }, slot_of, none), { 101, 201 }), "looks: neither shows, the one named first")
	check(same(Looks.one_a_slot({ 1, 2, 101 }, slot_of, none), { 1, 2, 101 }), "looks: parts whose slot isn't known all stay")
end

-- where a delivery is left (real_garages_spots), with a pretend world
do
	local Spots = require("../mod/scripts/lib/real_garages_spots")
	type W = { found: any, free: any?, hidden: any?, side: any?, walked: any?, me: any?, start: any?, done: any?, ground: any? }
	local function run(w: W): (string, any, any, { number })
		local asked, stopped, radii, n = 0, 0, {}, 0
		local kinds: { [number]: number } = {}
		local walks, ended = 0, 0
		local S = Spots.new({
			me = function() return if w.me then table.clone(w.me) else { x = 0, y = 0, z = 0, vx = 0, vy = 0, vz = 0, driving = false } end,
			start = function(a)
				if w.start then w.start(a) end
				n += 1; asked += 1
				kinds[n] = a.kind
				if radii[#radii] ~= a.radius then table.insert(radii, a.radius) end
				return n
			end,
			done = function(id) return w.done == nil or w.done(id) end,
			found = function(id) return w.found[kinds[id]] end,
			stop = function() stopped += 1 end,
			side = w.side or function() return nil, nil, nil, nil end,
			ground = w.ground or function(_, _, z) return z end,
			free = w.free or function() return true end,
			hidden = w.hidden or function() return true end,
			walk = function() walks += 1; return if w.walked then walks else nil end,
			walked = function(id) return (w.walked :: any)(id) end,
			walk_end = function() ended += 1 end,
		} :: any, 2)
		for _ = 1, 3000 do
			local says, s = S.tick(0.05)
			if says ~= "busy" then
				S.stop()
				check(stopped >= asked and (not w.walked or ended >= walks), "spots: every search and way asked for is ended")
				return says, s, S, radii
			end
		end
		return "stuck", nil, S, radii
	end
	local function at(x: number, y: number, z: number, way: number?): any return { x = x, y = y, z = z, dx = 0, dy = 1, way = way or 0 } end

	local says, s = run({ found = { [0] = { at(20, 0, 0) }, [2] = { at(60, 0, 0) } } })
	check(says == "here" and s.kind == 2, "spots: a parking space further off beats a road's side near by")
	says, s = run({ found = { [2] = { at(60, 0, 0), at(30, 0, 0) } } })
	check(says == "here" and s.x == 30, "spots: the nearer of two alike")
	says, s = run({ found = { [2] = { at(5, 0, 0), at(30, 0, 0) } } })
	check(s.x == 5, "spots: right beside you is fine, as in the game")
	says, s = run({ found = { [2] = { at(5, 0, 0), at(30, 0, 0) } }, free = function(q) return q.x > 6, "person" end })
	check(s.x == 30, "spots: not where someone stands")
	says, s = run({ found = { [1] = { at(0, 15, 0), at(0, 45, 0) } }, me = { x = 0, y = 0, z = 0, vx = 0, vy = 10, vz = 0, driving = true } })
	check(s.y == 45, "spots: not right ahead of you while you drive")
	says, s = run({ found = { [2] = { at(30, 0, 4), at(50, 0, 0) } } })
	check(s.x == 50, "spots: no parking space a floor up")
	says, s = run({ found = { [2] = { at(30, 0, 0, 90), at(50, 0, 0, 50) } } })
	check(s.x == 50, "spots: the way by road counts")
	says, s = run({ found = { [2] = { at(30, 0, 0), at(50, 0, 0) } }, free = function(q) return q.x > 40 end })
	check(s.x == 50, "spots: a taken one is passed over")
	local says2, s2, S2, radii = run({ found = { [2] = { at(30, 0, 0) } }, hidden = function() return false end })
	check(says2 == "here" and s2.x == 30 and S2.try == 2 and radii[1] == 100 and radii[2] == 125, "spots: in your sight only from the second try")
	says, s, S2, radii = run({ found = {} })
	check(says == "none" and #radii == 5 and radii[5] == 500, "spots: nothing in five tries, then it's given up")
	says = run({ found = {}, done = function() return false end })
	check(says == "none", "spots: an engine that never answers doesn't hold it up for good")
	says, s = run({ found = { [2] = { at(30, 0, 0), at(50, 0, 0) } }, walked = function(id) return id > 1 end })
	check(says == "here" and s.x == 50, "spots: one you can't walk to is passed over")
	says, s = run({ found = { [2] = { at(30, 0, 0) } }, walked = function() return nil end })
	check(says == "here" and s.x == 30, "spots: no answer about the way there counts as a yes")
	says = run({ found = { [2] = { at(30, 0, 0), at(50, 0, 0) } }, walked = function() return false end })
	check(says == "none", "spots: nowhere you can walk to")
	says, s = run({ found = { [0] = { at(30, 0, 0) } }, side = function(x, y, z, h) return x + 4, y, z, h end })
	check(says == "here" and math.abs(s.x - 32.5) < 0.001 and s.h == 0, "spots: at a road's edge, in by half the car")
	local where = { x = 0, y = 0, z = 0, vx = 0, vy = 0, vz = 0, driving = false }
	local first_way = true
	says, s = run({ found = { [2] = { at(30, 0, 0) } }, me = where, walked = function()
		if first_way then first_way = false; where.x = 5000 end
		return true
	end })
	check(says == "none", "spots: not where you were before you were carried off")
	says, s = run({ found = { [2] = { at(30, 0, 0) } }, ground = function() return nil end })
	check(says == "none", "spots: no dry ground")
	local first: any
	run({ found = {}, me = { x = 0, y = 0, z = 0, vx = 0, vy = 20, vz = 0, driving = true }, start = function(a) first = first or a end })
	check(first.y == 100 and first.dy == 1 and first.radius == 120 and first.kind == 1, "spots: driving fast, it's looked for on the road ahead")

	local T = Spots.touch
	check(T(0, 0, 0, 1, 2.5, 1.5, 0, 0, 1, 2.5) and not T(0, 0, 0, 1, 2.5, 2.5, 0, 0, 1, 2.5), "spots: side by side, touching or not")
	check(not T(0, 0, 0, 1, 2.5, 3.0, 0, 0, 1, 2.5) and T(0, 0, 0, 1, 2.5, 3.0, 0, math.pi / 2, 1, 2.5), "spots: turned across, it's in the way")
	check(not T(0, 0, math.pi / 4, 1, 2.5, 2.2, 2.2, math.pi / 4, 1, 2.5) == true, "spots: beside each other in slanted spaces")
end

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then error("tests failed") end
