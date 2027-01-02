-- Offline tests: how the records are written into the save, how older versions' come over, and players with many saves. Run:
-- luau tests/save_test.luau (from the repo root). See docs/TESTING.md.

local Core = require("../mod/scripts/lib/real_garages_core")
local Looks = require("../mod/scripts/lib/real_garages_looks")
local Bits = require("../mod/scripts/lib/real_garages_bits")
local Codes = require("../mod/scripts/lib/real_garages_codes") :: any
local LookCodes = require("../mod/scripts/lib/real_garages_lookcodes")
local PARTS_0, PARTS_1 = require("../mod/scripts/lib/real_garages_partcodes_0") :: any, require("../mod/scripts/lib/real_garages_partcodes_1") :: any
local Old = require("../mod/scripts/lib/real_garages_oldsaves")
local Records = require("../mod/scripts/lib/real_garages_records")
local Data = require("../mod/scripts/lib/real_garages_data")
local Models = require("../mod/scripts/lib/real_garages_models")
local Marv = require("../mod/scripts/lib/real_garages_marv")
local MarvTexts = require("../mod/scripts/lib/real_garages_marvtexts") :: any
local Pretend = require("./pretend_save")
local codec, ledger, from_old, list_of, count = Pretend.codec, Pretend.ledger, Pretend.from_old, Pretend.list_of, Pretend.count
local blobs, saved = Pretend.blobs, Pretend.saved

local failed, passed = 0, 0
local function check(cond: boolean, what: string)
	if cond then passed += 1 else failed += 1; print("FAIL: " .. what) end
end

-- A vehicle's parts, made up but like real ones: most from a stretch of the list, some common ones, now and then one nobody knows.
local made: { [string]: { number } } = {}
local function build(n: number, unknown: number?): { number }
	local name = n .. " " .. tostring(unknown)
	if made[name] then return table.clone(made[name]) end
	local r, seen, out = n * 7919 % 2147483647 + 1, {}, {}
	local function rnd(k: number): number r = r * 48271 % 2147483647; return r % k end
	local at = 2000 + rnd(36000)
	for i = 1, 90 + rnd(80) do
		local x = codec.part_at(if i % 4 == 0 then rnd(700) else at + rnd(700))
		if not seen[x] then seen[x] = true; table.insert(out, x) end
	end
	for i = 1, unknown or rnd(3) do table.insert(out, 1000003 * i + n) end
	table.sort(out)
	made[name] = table.clone(out)
	return out
end
-- n vehicles, each with a build of its own, a price paid and something done at Rafi's
local function garage(b: any, n: number, first: number?): any
	local s = Core.new()
	s.llc, s.receipts_in, s.book, s.lots.airstrip = true, true, "1a2b3c4d", true
	for i = first or 1, (first or 1) + n - 1 do
		table.insert(s.cars, { id = i, model = "0xC5DFEB180225A12A", lot = "airstrip", slot = i, state = "parked", look = b.rec.hold(build(i)) })
		s.cost[i] = 87000 + 50 * i
		s.receipts["ss:" .. i .. ":tempesta"] = { spent = 4500 + 50 * i, cash = 0 }
	end
	s.next = (first or 1) + n
	return s
end
-- whether a save gives back this ledger, its receipts and every vehicle's look (made by build from the vehicle's number)
local function whole(b: any, want: any, plain: boolean?): (boolean, any)
	local c = blobs()
	c.has, c.unread = b.has, b.unread
	local t = c.rec.load(1, c.has[""])
	if not t or ledger(t) ~= ledger(want) or count(t.receipts) ~= count(want.receipts) then return false, c end
	for k, x in want.receipts do if not t.receipts[k] or t.receipts[k].spent ~= x.spent or t.receipts[k].cash ~= x.cash then return false, c end end
	for _, car in t.cars do if not plain and list_of(c.rec.look(car.look)) ~= list_of(build(car.id)) then return false, c end end
	return true, c
end

-- Looks in another blob come back into the first when vehicles go, and are still there after the saves that follow (up to 0.25.0 the second
-- save lost them, 2026-12-29). All but a few at once, and one by one; the kept ones are those whose looks are elsewhere.
do
	for _, at_once in { true, false } do
		local b = blobs()
		assert(b.rec.save(1, garage(b, 60)))
		local c = blobs()
		c.has = b.has
		local s = assert(c.rec.load(1, c.has[""]))
		check(c.has[" 2"] ~= nil, "60 builds need another blob")
		local ok, left = true, #s.cars
		while left > 3 do
			left = if at_once then 3 else left - 1
			local t = Core.copy(s)
			while #t.cars > left do
				local car = table.remove(t.cars, 1)
				t.cost[car.id], t.receipts["ss:" .. car.id .. ":tempesta"] = nil, nil
			end
			for _ = 1, 3 do ok = ok and c.rec.save(1, t) and (whole(c, t)) end
			s = t
		end
		check(ok, "looks kept when vehicles go, " .. (if at_once then "all at once" else "one by one"))
	end
end

-- The first change after a load, taken back (a payment refused): the look it replaced is written again.
do
	local b = blobs()
	assert(b.rec.save(1, garage(b, 3)))
	local c = blobs()
	c.has = b.has
	local s = assert(c.rec.load(1, c.has[""]))
	local t = Core.copy(s)
	t.cars[2].look = c.rec.hold(build(99))
	check(c.rec.save(1, t) and c.rec.save(1, s) and (whole(c, s)), "the first change after a load, taken back, keeps the look")
end

-- numbers, words and sets, in bits
do
	local w = Bits.writer()
	local nums = { 0, 7, 8, 63, 64, 511, 512, 4096, 87450, 99999999, 2 ^ 32, 2 ^ 40 }
	for _, v in nums do Bits.num(w, v); Bits.int(w, -v); Bits.int(w, v); Bits.money(w, v); Bits.money(w, -v) end
	Bits.str(w, "Valiant Tempesta"); Bits.str(w, "caf\195\169"); Bits.str(w, ""); Bits.bytes(w, "\0\255abcde")
	for n = 1, 9 do for v = 0, n - 1 do Bits.one(w, v, n) end end
	local sets: { any } = { { {}, 0 }, { {}, 50 }, { { 0 }, 1 }, { { 0, 1, 2 }, 3 }, { { 3, 4, 5, 9 }, 10 }, { { 0, 39449 }, 39450 }, { { 17, 18, 19, 20000 }, 39450 } }
	for _, x in sets do Bits.set(w, x[1], x[2]) end
	local r, ok = Bits.reader(Bits.text(w)), true
	for _, v in nums do
		if Bits.get_num(r) ~= v or Bits.get_int(r) ~= -v or Bits.get_int(r) ~= v or Bits.get_money(r) ~= v or Bits.get_money(r) ~= -v then ok = false end
	end
	check(ok, "numbers, below zero too, and dollars")
	check(Bits.get_str(r) == "Valiant Tempesta" and Bits.get_str(r) == "caf\195\169" and Bits.get_str(r) == "" and Bits.get_bytes(r, 7) == "\0\255abcde", "text and bytes")
	for n = 1, 9 do for v = 0, n - 1 do if Bits.get_one(r, n) ~= v then ok = false end end end
	check(ok, "one of so many")
	for _, x in sets do if list_of(Bits.get_set(r, x[2])) ~= list_of(x[1]) then ok = false end end
	check(ok, "sets, empty and full ones too")
	check(not pcall(Bits.get, r, 32) and not pcall(Bits.get_bytes, Bits.reader("ab"), 3), "past the end is an error, not nonsense")
	w = Bits.writer(); Bits.set(w, { 5, 6, 7, 8, 9, 10 }, 40000)
	check(#Bits.text(w) <= 8, "numbers side by side take next to nothing")
end

-- looks: every part finds its place, and comes back; what isn't in the list is written in full
do
	local ok, bytes, parts = true, 0, 0
	for n = 1, 200 do
		local list = build(n)
		local text = codec.pack(list)
		bytes += #text; parts += #list
		if list_of(codec.unpack(text)) ~= list_of(list) then ok = false end
	end
	check(ok, string.format("200 looks of %d parts come back, %d bytes each", parts // 200, bytes // 200))
	for i = 0, PARTS_1.editions[#PARTS_1.editions] - 1, 7 do if codec.place_of(codec.part_at(i)) ~= i then ok = false end end
	check(ok and codec.place_of(0) == nil and codec.place_of(4294967295) == nil and codec.place_of(12345) == nil, "a part's place, and none for one that isn't listed")
	check(list_of(codec.unpack(codec.pack({}))) == "" and list_of(codec.unpack(codec.pack({ 1, 2, 4294967295 }))) == "1,2,4294967295", "no parts, and only unknown ones")
	local w = Bits.writer(); Bits.num(w, 60); Bits.num(w, 0); Bits.num(w, 0)
	check(codec.unpack(Bits.text(w)) == nil and codec.unpack("") == nil and codec.unpack("\255\255") == nil, "a newer list, or junk, isn't guessed at")
	-- what every save is written with: these may only grow at the end (tools/gen_partcodes.py)
	local first = 39450
	check(PARTS_1.editions[1] == first and Looks.id(string.sub(PARTS_0, 1, first * 6)) == "f070c53a", "THE LIST OF PARTS HAS CHANGED: saves can't be read with it")
	local words, models = table.concat(Codes.words, " ", 1, 27), {}
	for i = 1, 327 do models[i] = Codes.models[i][1] .. Codes.models[i][2] end
	check(Looks.id(words) == "29043d0d" and Looks.id(table.concat(models)) == "66818688", "THE LIST OF WORDS OR MODELS HAS CHANGED: saves can't be read with it")
	check(#Codes.models <= 1024, "a model's number fits its 10 bits")
	check(PARTS_1.editions[2] == 39472 and Looks.id(string.sub(PARTS_0, first * 6 + 1, 39472 * 6)) == "e88e51c0"
		and PARTS_1.editions[3] == 44618 and Looks.id(string.sub(PARTS_0 .. PARTS_1.more, 39472 * 6 + 1, 44618 * 6)) == "13fa2eef"
		and PARTS_1.editions[4] == 53827 and Looks.id(string.sub(PARTS_1.more, (44618 - #PARTS_0 // 6) * 6 + 1, (53827 - #PARTS_0 // 6) * 6)) == "4d941c1c", "THE LIST OF PARTS HAS CHANGED: saves from 0.30.0 on can't be read with it")
	-- an edition added later: old looks read the same, new parts have a place
	local grown = PARTS_1.editions[#PARTS_1.editions]
	local more = { editions = table.clone(PARTS_1.editions), more = "AAAAAB" .. "AAAAAC", sorted = nil :: string? }
	table.insert(more.editions, grown + 2)
	more.more = PARTS_1.more .. more.more
	local all = PARTS_0 .. more.more
	local at, order = {}, {}
	local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	for i = 0, grown - 1 do at[i] = codec.part_at(i); order[i + 1] = i end
	at[grown], at[grown + 1], order[grown + 1], order[grown + 2] = 1, 2, grown, grown + 1
	table.sort(order, function(x, y) return at[x] < at[y] end)
	for k, i in order do
		order[k] = string.sub(B64, i // 4096 + 1, i // 4096 + 1) .. string.sub(B64, i // 64 % 64 + 1, i // 64 % 64 + 1) .. string.sub(B64, i % 64 + 1, i % 64 + 1)
	end
	more.sorted = table.concat(order :: any)
	local newer = LookCodes.new(Bits, PARTS_0, more)
	local new_look = build(3, 0)
	table.insert(new_look, 1, 2); table.insert(new_look, 1, 1)
	check(#all // 6 == grown + 2 and list_of(newer.unpack(codec.pack(build(3)))) == list_of(build(3)), "a list that has grown reads what was written before")
	check(newer.pack(build(3, 0)) == codec.pack(build(3, 0)) and #newer.pack(new_look) < #codec.pack(new_look)
		and list_of(newer.unpack(newer.pack(new_look))) == list_of(new_look), "and writes the same, unless it needs the new parts")
	check(codec.unpack(newer.pack(new_look)) == nil, "which an older version of the mod knows it can't read")
	check(Looks.id("") == "811c9dc5" and Looks.id("a") == "e40c292c" and Looks.id("foobar") == "bf9cf968", "FNV-1a 32 matches the reference")
end

-- the ledger
do
	local s = Core.new()
	check(ledger(saved(s)) == ledger(s), "an empty ledger")
	s.llc = true
	s.lots.airstrip = true
	table.insert(s.cars, { id = 1, model = "0xE2DB600C92AC9F01", lot = "airstrip", slot = 2, state = "parked", look = "0a1b2c3d" })
	table.insert(s.cars, { id = 2, model = "0x4892BE1F9E76DE37", lot = "airstrip", slot = 1, state = "out" })
	s.next = 3
	local t = saved(s)
	check(t.llc and t.lots.airstrip and #t.cars == 2 and t.next == 3 and ledger(t) == ledger(s), "comes back exactly")
	check(t.cars[1].state == "parked" and t.cars[2].state == "out" and t.cars[2].look == nil, "states and missing look")
	check(Core.slot_owner(t, "airstrip", 2).id == 1, "slot owner")
	check(Core.free_slot(t, "airstrip", 4) == 3, "first free slot")
	check(Core.free_slot(t, "airstrip", 2) == nil, "no free slot")
	check(Core.used_slots(t, "airstrip") == 2, "used slots")
	local c = Core.copy(t)
	c.cars[1].slot = 4
	check(t.cars[1].slot == 2, "copy is deep")
	check(Core.remove_car(c, 1) and #c.cars == 1 and Core.car(c, 2) ~= nil, "remove car")
	-- everything at once, in odd ways: a vehicle at a lot you don't own, one of a model nobody lists, ids out of order, words that aren't in the list
	s = from_old("RGVI 1\nllc\ngift\nbook 1a2b3c4d\nstory 0A1B2C3D\nlot noveltease\nlot some_new-lot\nnext 71\ndriver\nruns 412 3\npaid delivery -20\npaid lot 300000\npaid tolls 77\n"
		.. "cost 3 87431\ncost 60 -5\ntx 1 reg 87400 Zorrusso\ntx 2 delivery -20 Ocean Beach Parking, Level 2\ntx 1 lot 300000 chips\ntx 9 tolls 77 Zorrusso\n"
		.. "car 60 0xE2DB600C92AC9F01 noveltease 1 p 0a1b2c3d 50/60 1F500350\ncar 3 0xFFFFFFFF00000001 elsewhere 200 o 0a1b2c3d 100/0\ncar 4 0xC5DFEB180225A12A some_new-lot 2 o -\n"
		.. "out 4 -1234.5 30.0 -4.1 3.14\nout 3\nmsgs intro +first_car:Patriot%20%281992%29 +T1:mule:noveltease T30:1F500350 full_chips ~listed_tenth +listed_brand-new made_up\nsaid 2010000000000000000000000001")
	s.receipts, s.receipts_in = { ["ss:4:tempesta"] = { spent = 9500, cash = 501 }, ["game:elegy"] = { spent = 60, cash = 60 }, ["game:not_a_model"] = { spent = 1, cash = 0 },
		["ss:3:odd"] = { spent = 7, cash = 7 }, ["ss:99:tempesta"] = { spent = 5, cash = 5 } }, true
	t = saved(s)
	check(ledger(t) == ledger(s), "a ledger with everything in it comes back exactly")
	check(t.receipts["ss:4:tempesta"].spent == 9500 and t.receipts["ss:4:tempesta"].cash == 501 and t.receipts["game:elegy"].cash == 60
		and t.receipts["game:not_a_model"].spent == 1 and t.receipts["ss:3:odd"].spent == 7 and count(t.receipts) == 4 and t.receipts_in, "and the receipts, but for a car that's gone")
	check(ledger(saved(t)) == ledger(t) and count(saved(t).receipts) == 4, "and again")
	-- a vehicle that goes takes its receipt with it
	local gone = Core.copy(t)
	Core.remove_car(gone, 4)
	check(gone.receipts["ss:4:tempesta"] == nil and t.receipts["ss:4:tempesta"] ~= nil, "a vehicle taken off the books takes its receipt with it, only in that copy")
end

-- what isn't ours, is damaged, or comes from a newer version is left alone; what a newer version added is kept
do
	local b = blobs()
	check(b.rec.load(1, nil).receipts_in and b.sets == 0 and count(b.has) == 0, "a save without records: nothing to bring over, nothing written")
	local m0 = b.rec.load(1, "test note #1, written in load generation 3")
	check(m0 ~= nil and not m0.llc, "the first field test's note reads as a fresh ledger")
	check(b.rec.load(1, "something else entirely") == nil, "a foreign one is refused")
	local none, why = b.rec.load(1, "RGVI 3\nwhatever")
	check(none == nil and why == Records.NEWER, "one from a newer version too, and says so")
	local s = garage(b, 6)
	b.rec.save(1, s)
	local text = b.has[""]
	local refused = 0
	for i = 1, #text, 13 do
		local bad = string.sub(text, 1, i - 1) .. string.char((string.byte(text, i) + 1) % 256) .. string.sub(text, i + 1)
		if blobs().rec.load(1, bad) == nil then refused += 1 end
	end
	check(refused == math.ceil(#text / 13) and blobs().rec.load(1, string.sub(text, 1, -2)) == nil, "a damaged one is refused, wherever the damage is")
	local function check_of(x: string): number
		local h, k = 2166136261, buffer.fromstring(x)
		for i = 0, #x - 1, 4 do
			h = bit32.bxor(h, if i + 4 <= #x then buffer.readu32(k, i) else buffer.readbits(k, i * 8, (#x - i) * 8))
			h = ((h * 403) % 4294967296 + bit32.lshift(h, 24)) % 4294967296
		end
		return h
	end
	local function with(kind: number, body: string): string
		local rest = string.sub(text, 12) .. string.pack("<BI2", kind, #body) .. body
		return "RGVI 2\n" .. string.pack("<I4", check_of(rest)) .. rest
	end
	check(with(1, "") ~= text and #with(100, "abc") == #text + 6, "(a part added to a save)")
	none, why = blobs().rec.load(1, with(130, "abc"))
	check(none == nil and why == Records.NEWER, "a part that has to be understood closes the records")
	local c = blobs()
	local t = c.rec.load(1, with(100, "something newer"))
	check(t and ledger(t) == ledger(s), "one that doesn't is passed over")
	local changed = Core.copy(t)
	changed.day = 77
	check(c.rec.save(1, changed) and string.find(c.has[""], "something newer", 1, true) ~= nil and blobs().rec.load(1, c.has[""]).day == 77, "and written back as it was")
	-- an older version of the mod (up to 0.20.0-beta.2) looks for a first line "RGVI 1" and, without it, stays closed and writes nothing
	check(string.split(text, "\n")[1] == "RGVI 2" and from_old(text) == nil, "an older version of the mod leaves it alone")
	check(not blobs().rec.load(2, nil).llc, "(and a new game is a new game)")
end

-- the old text: unknown records are skipped, ids keep going up
do
	local t = from_old("RGVI 1\nllc\nfuture thing 1 2\ncar 7 0xe2db600c92ac9f01 airstrip 1 o -\nnext 2")
	check(t ~= nil and t.next == 8 and t.cars[1].model == "0xE2DB600C92AC9F01", "unknown records skipped, next >= id+1, hex upper")
	check(from_old("RGVI 1\ncar x 0x1 airstrip 1 p -") == nil, "bad car record refused")
	local old = from_old("RGVI 1\ncar 4 0xC5DFEB180225A12A airstrip 1 p 0a1b2c3d 50/60")
	check(old.cars[1].ver == nil and old.cars[1].eng == 50, "a 0.12 car line has no version")
	local junk = from_old("RGVI 1\ncar 4 0xC5DFEB180225A12A airstrip 1 p - - nothex!!")
	check(junk ~= nil and junk.cars[1].ver == nil, "a bad version is ignored, the car kept")
	old = from_old("RGVI 1\ncar 4 0xC5DFEB180225A12A airstrip 1 o - -\nout 9 1 2 3 4\nout x")
	check(old.cars[1].state == "out" and old.cars[1].used == nil, "an older ledger, and out records for no car, read fine")
	check(from_old("RGVI 1\ntx 1 reg nope x\npaid reg\ncost x 5") ~= nil, "bad spending records are skipped")
	check(from_old("RGVI 1\ntx 2 reg 59900 Ocean%20Beach%20Parking%2C%20Level%202").tx[1].what == "Ocean Beach Parking, Level 2", "0.6.0's escaped entries still read")
end

-- a save of every version there was (the text each one's own code writes) goes over into today's format with everything in it, also
-- when the game saves after any one of the writes
do
	local HEAD = "RGVI 1\nllc\n"
	local LOTS = "lot noveltease\nlot oceanbeach\nnext 8\n"
	local MONEY = "driver\nruns 12 3\npaid delivery -20\npaid reg 5000\ncost 3 87400\ntx 1 reg 87400 Zorrusso\ntx 2 delivery -20 Ocean Beach Parking, Level 2\n"
	local MSG = "msg intro r -\nmsg first_car u Patriot%20%281992%29"
	local MSGS = "msgs intro +first_car:Patriot%20%281992%29 +T1:mule:noveltease\nsaid 201"
	local look = build(3)
	local id = Looks.id(Looks.pack(look))
	local C3, C7 = "car 3 0xE2DB600C92AC9F01 noveltease 1 p " .. id, "car 7 0xC5DFEB180225A12A oceanbeach 2 o -"
	local OUT = "out 7 -12.5 30.0 4.1 1.57\n"
	local old: { { string } } = {
		{ "0.2 to 0.4", HEAD .. LOTS .. C3 .. "\n" .. C7 .. "\n" .. MSG },
		{ "0.5", HEAD .. LOTS .. "driver\nruns 12 3\n" .. C3 .. " 50/60\n" .. C7 .. " -\n" .. MSG },
		{ "0.6 to 0.10.2", HEAD .. LOTS .. MONEY .. C3 .. " 50/60\n" .. C7 .. " -\n" .. MSG },
		{ "0.10.3 to 0.12", HEAD .. "book 1a2b3c4d\n" .. LOTS .. MONEY .. C3 .. " 50/60\n" .. C7 .. " -\n" .. MSG },
		{ "0.13 to 0.15", HEAD .. "book 1a2b3c4d\n" .. LOTS .. MONEY .. C3 .. " 50/60 1F500350\n" .. C7 .. " -\n" .. OUT .. MSG },
		{ "0.16 to 0.20.0-beta.2", HEAD .. "gift\nbook 1a2b3c4d\nstory 0A1B2C3D\n" .. LOTS .. MONEY .. C3 .. " 50/60 1F500350\n" .. C7 .. " -\n" .. OUT .. MSGS },
	}
	for _, v in old do
		local name, text = v[1], v[2]
		local want = ledger(from_old(text))
		local b = blobs({ ["look:" .. id] = { s = 1, p = Looks.pack(look) } })
		b.has[""] = text
		local s = b.rec.load(1, text)
		local done, lost = b.rec.bring(4)
		check(ledger(s) == want and #s.cars == 2 and s.next == 8 and not s.receipts_in and b.sets == 0 and b.rec.old and done and lost == 0, name .. ": read whole, nothing written by reading")
		local moments, all = { table.clone(b.has) }, true
		b.wrote = function() table.insert(moments, table.clone(b.has)) end
		check(b.rec.save(1, s) and not b.rec.old, name .. ": written")
		s = Core.copy(s)
		s.receipts["ss:3:zorrusso"], s.receipts_in = { spent = 900, cash = 0 }, true
		check(b.rec.save(1, s), name .. ": and the receipt from Rafi's own file")
		for i, m in moments do
			local b2 = blobs(if i == 1 then { ["look:" .. id] = { s = 1, p = Looks.pack(look) } } else nil)
			local t = b2.rec.load(1, m[""])
			b2.rec.bring(4)
			if not t or ledger(t) ~= want or list_of(b2.rec.look(id)) ~= list_of(look) then all = false end
			-- the receipt is there, or the save still asks for it from the old file
			if t and t.receipts_in and not t.receipts["ss:3:zorrusso"] then all = false end
		end
		check(#moments == 3 and all and count(b.has) == 1, name .. ": whole in a save made at any moment, in one blob, and the old file isn't needed any more")
	end
	-- looks that weren't sorted, or had a part twice, get their proper id; one that's gone from the old file is said to be
	local odd = { 900, 5, 77, 77, 6 }
	local odd_id = Looks.id(Looks.pack(odd))
	local b = blobs({ ["look:" .. odd_id] = { s = 1, p = Looks.pack(odd) }, ["look:0badbad0"] = { p = "!" } })
	local s = b.rec.load(1, HEAD .. LOTS .. string.gsub(C3, id, odd_id) .. "\n" .. string.gsub(C7, "%-$", odd_id) .. "\ncar 8 0xC5DFEB180225A12A oceanbeach 3 p 0badbad0")
	local calls, lost, done = 0, 0, false
	while not done do
		local gone
		done, gone = b.rec.bring(1)
		calls += 1
		lost += gone
	end
	check(calls == 3 and lost == 1, "brought over a few at a time, and the lost one counted")
	check(s.cars[1].look == s.cars[2].look and list_of(b.rec.look(s.cars[1].look)) == "5,6,77,900" and lost == 1, "an old look out of order is put in order")
	b.rec.save(1, s)
	local c = blobs()
	local t = c.rec.load(1, b.has[""])
	check(list_of(c.rec.look(t.cars[2].look)) == "5,6,77,900" and t.cars[3].look == "0badbad0" and c.rec.look("0badbad0") == nil and not c.rec.guarded("0badbad0"),
		"and saved so; a lost one can be replaced by what the car has on")
end

-- one blob for as long as it fits, then looks in others; every moment the game could save at is whole
do
	local b = blobs()
	local n = 0
	repeat
		n += 1
		b.rec.save(1, garage(b, n))
	until b.has[" 2"]
	check(n > 30, string.format("%d vehicles fit in one blob, with their looks, costs and receipts", n - 1))
	print(string.format("  one blob holds %d vehicles like these", n - 1))
	b = blobs()
	b.rec.save(1, garage(b, 18))
	check(count(b.asked) == 1, "with every space there is today taken, one name is all it asks for")
	check(b.rec.save(1, garage(b, 18)) and b.sets == 1, "saving the same again writes nothing")

	-- vehicles come and go, one at a time and many at once; the state before or after, whichever the first blob in the save says
	b = blobs()
	local before, now: any, wrong, moments, most = Core.new(), nil, 0, 0, 0
	b.wrote = function(name)
		moments += 1
		if not whole(b, if name == "" then now else before) then wrong += 1 end
		if name == "" then before = now end
	end
	for i, k in { 10, 30, 36, 37, 60, 61, 62, 100, 99, 70, 130, 45, 38, 37, 36, 35, 34, 33, 20, 90, 5, 200, 201, 1, 0 } do
		now = garage(b, k, 1 + i % 3 * 7)
		if not b.rec.save(1, now) then wrong += 1 end
		most = math.max(most, count(b.has))
	end
	check(wrong == 0 and moments > 40, string.format("whole at each of %d moments the game could save at (%d wrong)", moments, wrong))
	check(most <= 9, string.format("201 vehicles take %d names", most))
	check(count(b.has) > 3 and b.has[" 2"] == "-", "and what isn't needed any more is emptied")

	-- one more look at a time never moves the others about
	b = blobs()
	local s = garage(b, 60)
	b.rec.save(1, s)
	local sets = b.sets
	for i = 1, 20 do
		s = Core.copy(s)
		s.cars[i * 3].look = b.rec.hold(build(500 + i))
		b.rec.save(1, s)
	end
	check(b.sets - sets <= 45, string.format("20 builds changed: %d writes", b.sets - sets))
	-- a change that's taken back
	local was = Core.copy(s)
	s = Core.copy(s)
	s.cars[1].look = b.rec.hold(build(900))
	b.rec.save(1, s); b.rec.save(1, was)
	local c = blobs()
	c.has = b.has
	check(list_of(c.rec.look((c.rec.load(1, c.has[""]) :: any).cars[1].look)) == list_of(build(1)), "a change that's taken back brings the old look back")
end

-- blobs that aren't to be had
do
	-- other mods took the names: everything still goes in one, for as long as it fits, and then it says why
	local b = blobs()
	b.left = 1
	local n, ok, why = 0, true, nil :: string?
	local last: any
	while ok do n += 1; local s = garage(b, n); for i = 1, 20 do Core.charge(s, "delivery", i, "Vehicle " .. i) end; ok, why = b.rec.save(1, s); if ok then last = s end end
	check(n > 31 and why == Records.TAKEN, string.format("no other name left: %d vehicles, then it says why", n - 1))
	check(whole(b, last) and #last.tx < 20 and last.paid.delivery == 210, "and all of those are there; the Spending list made room, its totals stay")
	-- asked beforehand whether there's room: a yes always holds, for the biggest look and a receipt; it writes and changes nothing
	for _, left in { 1, 2, 3 } do
		b = blobs(); b.left = left
		local k, yes, broken = 0, 0, 0
		while k < 200 do
			k += 4
			local g = garage(b, k)
			for i = 1, 20 do Core.charge(g, "delivery", i, "Vehicle " .. i) end
			if not b.rec.save(1, g) then break end
			local was, sets, tx = table.clone(b.has), b.sets, #g.tx
			local room = b.rec.room(1, g, 460)
			for name, text in b.has do if was[name] ~= text then broken += 1 end end
			if b.sets ~= sets or #g.tx ~= tx then broken += 1 end
			if room then
				yes = k
				local h = Core.copy(g)
				local parts = build(5000 + k, 21)
				for i = 1, 207 - #parts do table.insert(parts, codec.part_at((k * 911 + i * 37) % 39450)) end
				h.cars[1].look = b.rec.hold(parts)
				h.receipts["game:inflatableflamingo" .. k] = { spent = 999999, cash = 99999 }
				if not b.rec.save(1, h) then broken += 1 end
			end
		end
		check(broken == 0 and yes >= 24 * left and k - yes <= 16 and k < 200, string.format("%d name(s): room for more at Rafi's up to %d vehicles, and %d is full", left, yes, k))
	end
	b = blobs(); b.left = 2
	local s = garage(b, 60)
	check(b.rec.save(1, s) and whole(b, s), "one other name left: 60 vehicles")
	-- a name first asked for late, and refused until the next load
	b = blobs(); b.unread[" 2"] = true; b.unread[" 3"] = true
	check(b.rec.save(1, garage(b, 20)) and not b.rec.save(1, garage(b, 60)) and whole(b, garage(b, 20)), "a blob that's refused: the change doesn't count, what was there stays")
	-- asked for in time
	b = blobs(); b.rec.save(1, garage(b, 32))
	check(b.asked[" 2"] and not b.has[" 2"], "the next name is asked for before it's needed")
	-- the first blob isn't taken
	b = blobs(); b.rec.save(1, garage(b, 5)); b.fail = ""
	check(not b.rec.save(1, garage(b, 6)) and whole(b, garage(b, 5)), "a ledger that isn't taken: the change doesn't count")
	-- a blob of looks refuses one write: they go in the next
	b = blobs(); s = garage(b, 60); b.rec.save(1, s); b.fail = " 2"
	s = garage(b, 75)
	check(b.rec.save(1, s) and whole(b, s), "one blob refused: the others take its looks")

	local t: any
	-- one that can't be read at a load: those vehicles keep the looks they have in the save, whatever they wear now
	for _, which in { " 2", " 3" } do
	b = blobs(); s = garage(b, 80); b.rec.save(1, s)
	check(b.has[" 3"] ~= nil and b.has[" 4"] == nil, "(80 vehicles take three names)")
	local c = blobs(); c.has = table.clone(b.has); c.unread[which] = true
	t = c.rec.load(1, c.has[""])
	local hidden, shown = 0, 0
	for _, car in t.cars do
		if c.rec.look(car.look) then shown += 1; if c.rec.guarded(car.look) then hidden = -999 end elseif c.rec.guarded(car.look) then hidden += 1 end
	end
	check(c.rec.unread and hidden > 0 and hidden + shown == 80, string.format("a blob that can't be read hides %d looks, and they're guarded", hidden))
	t.cars[80].slot = 99
	t.cars[1].look = c.rec.hold(build(777))
	check(c.rec.save(1, t), "the rest can be written")
	c.unread = {}
	local d = blobs(); d.has = c.has
	local u = d.rec.load(1, d.has[""])
	local missing = 0
	for i, car in u.cars do if list_of(d.rec.look(car.look)) ~= list_of(build(if i == 1 then 777 else car.id)) then missing += 1 end end
	check(missing == 0 and u.cars[80].slot == 99 and not d.rec.unread, "and at the next load every look is there")
	-- the same, and every vehicle whose look can be read is sold: the first blob has room again, and still says where the others are
	c = blobs(); c.has = table.clone(b.has); c.unread[which] = true
	t = c.rec.load(1, c.has[""])
	for i = #t.cars, 1, -1 do if not c.rec.guarded(t.cars[i].look) then table.remove(t.cars, i) end end
	local left = #t.cars
	check(left == hidden and c.rec.save(1, t), "the vehicles that can be read are sold")
	d = blobs(); d.has = c.has
	local u2, _, gone = d.rec.load(1, d.has[""])
	missing = 0
	for _, car in u2.cars do if list_of(d.rec.look(car.look)) ~= list_of(build(car.id)) then missing += 1 end end
	check(#u2.cars == left and missing == 0 and gone == 0, string.format("and the %d left have their looks at the next load", left))
	end
	-- a look this version can't make out (a newer list of parts) is kept as it is
	b = blobs(); s = garage(b, 3); b.rec.save(1, s)
	local blind = Records.new({ Core = Core, Bits = Bits, Codes = Codes, Looks = Looks, Old = Old, old_look = function() return nil end,
		codec = { pack = codec.pack, unpack = function() return nil end } }, function(name) return 1, b.has[name] end, function(name, _, text) b.has[name] = text; return true end)
	t = blind.load(1, b.has[""])
	check(blind.look(t.cars[1].look) == nil and blind.guarded(t.cars[1].look), "a look that can't be made out is guarded")
	t.cars[1].slot = 50
	check(blind.save(1, t) and list_of(b.rec.look(s.cars[1].look)) == list_of(build(1)) and whole(b, t), "and written back as it was")
end

-- Players with many saves. VISE's rules for blobs (save_blob.cpp), several playthroughs over the same slots, and everything
-- people do with them: load any, save over any, start the game again, copy and swap save folders, play with the mod off, other
-- mods that took the names, blobs refused, the game saving halfway through ours. What a slot was saved with is what it loads with.
do
	local pool: { any } = {}
	for i = 1, 300 do
		local parts = build(10000 + i)
		pool[i] = { parts = parts, id = Looks.id(Looks.pack(parts)), text = list_of(parts) }
	end
	local text_of = {}
	for _, p in pool do text_of[p.id] = p.text end
	local function machine(seed: number)
		local r = seed
		local function rnd(n: number): number r = (r * 1103515245 + 12345) % 2147483648; return (r // 65536) % n + 1 end
		local m: any = { rnd = rnd, slots = {}, others = 0, start = 0, refuse = false, midway = nil, now = nil, rec = nil }
		local parked: { [number]: any } = {}
		local entries, gen, from = {} :: any, 0, nil :: any
		local written: any = nil -- what the first blob now says
		local function entry(name: string): any
			if entries[name] then return entries[name] end
			if count(entries) + m.others >= 16 then return nil end
			local e = { known = from == nil or not m.refuse, data = nil }
			if from and e.known then e.data = from.blobs[name] end
			entries[name] = e
			return e
		end
		local function get(name: string): (any, any, any)
			local e = entry("SS" .. name)
			if not e then return false, "out_of_memory" end
			return gen, e.data, if e.known then nil else "not_read"
		end
		local function set(name: string, g: number, text: string): (any, any)
			local e = entry("SS" .. name)
			if not e then return false, "out_of_memory" end
			if g ~= gen or not e.known then return false, "not_found" end
			assert(#text <= 4096 and #text > 0, "a blob of " .. #text)
			e.data = text
			if name == "" then written = Core.copy(m.now) end
			if m.midway then m.midway() end
			return true, nil
		end
		local function read_save()
			local _: any, text: any, why: any = get("")
			m.lost = 0
			if why == "not_read" then m.now = nil else m.now, _, m.lost = m.rec.load(gen, text) end
			written = if m.now then Core.copy(m.now) else nil
		end
		local function start() -- the scripts, on what's loaded
			m.rec = Records.new({ Core = Core, Bits = Bits, Codes = Codes, Looks = Looks, Old = Old, codec = codec, old_look = function() return nil end }, get, set)
			read_save()
		end
		function m.load(slot: any)
			from = slot
			gen += 1
			for name, e in entries do e.known, e.data = true, slot.blobs[name] end
			read_save() -- the scripts stay as they are
		end
		function m.save(at: number, mod_off: boolean?)
			local s = m.slots[at] or { blobs = {} }
			local kept = table.clone(s.blobs) -- a blob of a name nobody asked for stays in the slot, whoever's it was
			if not mod_off then
				for name, e in entries do if e.data ~= nil then kept[name] = e.data elseif e.known then kept[name] = nil end end
			end
			m.slots[at] = { blobs = kept, want = if mod_off then nil else written }
		end
		function m.commit(t: any): boolean
			local was = m.now
			m.now = t
			local ok, why = m.rec.save(gen, t)
			if not ok then m.now, m.why = was, why end
			return ok
		end
		local story_n = 0
		function m.new_game()
			story_n += 1
			local t = Core.new()
			t.llc, t.receipts_in, t.story = true, true, string.format("%08X", story_n)
			for i = 1, m.start do
				local look = pool[rnd(#pool)]
				table.insert(t.cars, { id = i, model = "0xC5DFEB180225A12A", lot = "airstrip", slot = i, state = "parked", look = look.id })
				m.rec.hold(look.parts)
			end
			t.next = m.start + 1
			m.commit(t)
		end
		function m.restart(slot: any) entries, gen, from = {}, 0, slot; start() end
		function m.same(want: any): boolean
			local now = m.now
			if not now or ledger(now) ~= ledger(want) or count(now.receipts) ~= count(want.receipts) then return false end
			for k, b in want.receipts do local g = now.receipts[k]; if not g or g.spent ~= b.spent or g.cash ~= b.cash then return false end end
			if m.lost ~= 0 or m.rec.unread then return false end -- none missing; and each load a few made out, one in eight all of them
			local step = if rnd(8) == 1 then 1 else 12
			for i = rnd(step), #now.cars, step do
				local c = now.cars[i]
				if list_of(m.rec.look(c.look)) ~= text_of[c.look] then return false end
			end
			return true
		end
		function m.swap()
			local t = table.clone(m.slots)
			table.clear(m.slots)
			for k, v in parked do m.slots[k] = v end
			parked = t
		end
		-- a car on or off the books, a build, something bought at Rafi's
		function m.play(most: number): boolean
			local s = Core.copy(m.now)
			local k = rnd(5)
			if k <= 2 and #s.cars < most then
				local look = pool[rnd(#pool)]
				table.insert(s.cars, { id = s.next, model = "0xC5DFEB180225A12A", lot = "airstrip", slot = s.next, state = "parked", look = look.id })
				m.rec.hold(look.parts)
				s.next += 1
			elseif k == 3 and #s.cars > 0 then Core.remove_car(s, s.cars[rnd(#s.cars)].id)
			elseif #s.cars > 0 then
				local c = s.cars[rnd(#s.cars)]
				local key = "ss:" .. c.id .. ":tempesta"
				local was = s.receipts[key] or { spent = 0, cash = 0 }
				s.receipts[key] = { spent = was.spent + 500, cash = was.cash + 5 }
				Core.charge(s, "repair", rnd(900), "Tempesta", c.id)
				local look = pool[rnd(#pool)]
				m.rec.hold(look.parts)
				c.look = look.id
			end
			return m.commit(s)
		end
		return m
	end
	local loads, bad, saves, no_room, halfway = 0, 0, 0, 0, 0
	for seed = 1, 36 do
		local m = machine(seed * 7919)
		-- a third of them have few vehicles, a third many, a third many and hardly a name left
		local most = if seed % 3 == 0 then 15 else 90
		if seed % 3 == 2 then m.others = 12 + seed % 4; m.start = 34 elseif seed % 3 == 1 then m.start = seed end
		m.restart(nil)
		m.new_game()
		-- now and then the game saves in the middle of our writes
		m.midway = function() if m.rnd(60) == 1 then m.save(m.rnd(8)); halfway += 1 end end
		for _ = 1, 120 do
			local a = m.rnd(20)
			if a <= 9 then
				for _ = 1, m.rnd(12) do
					if not m.play(most) then no_room += 1; if m.why ~= Records.TAKEN then bad += 1 end end
				end
			elseif a <= 13 then m.save(m.rnd(8)); saves += 1
			elseif a <= 18 then
				local list = {}
				for _, x in m.slots do if x.want then table.insert(list, x) end end
				if #list > 0 then
					local x = list[m.rnd(#list)]
					if m.rnd(3) == 1 then m.restart(x) else m.load(x) end
					loads += 1
					if not m.same(x.want) then bad += 1 end
				end
			elseif a == 19 then
				-- the folder swapped for another set, the game closed: then one of those, or a new game
				m.swap()
				local any = nil
				for _, x in m.slots do if x.want then any = x end end
				m.restart(any)
				if any then loads += 1; if not m.same(any.want) then bad += 1 end else m.new_game() end
			else m.new_game() end
		end
	end
	check(bad == 0 and loads > 700, string.format("%d loads of %d saves over 8 slots and two folders: all as they were saved (%d wrong)", loads, saves, bad))
	check(no_room > 50 and halfway > 100, string.format("with %d changes refused for lack of room, and %d saves made halfway through ours", no_room, halfway))

	-- a slot of another playthrough, saved over: what's left of the old one's blobs is never taken for ours
	local function fill(m: any, n: number)
		local s = Core.copy(m.now)
		for i = 1, n do
			table.insert(s.cars, { id = i, model = "0xC5DFEB180225A12A", lot = "airstrip", slot = i, state = "parked", look = pool[i].id })
			m.rec.hold(pool[i].parts)
			s.receipts["ss:" .. i .. ":tempesta"] = { spent = i, cash = 0 }
		end
		s.next = n + 1
		return m.commit(s)
	end
	local m = machine(5)
	m.restart(nil); m.new_game()
	check(fill(m, 90), "(a big playthrough)")
	m.save(1)
	m.restart(nil); m.new_game(); m.save(1)
	m.restart(m.slots[1])
	check(#m.now.cars == 0 and next(m.now.receipts) == nil and m.slots[1].blobs["SS 2"] ~= nil, "a big playthrough's slot, saved over by a new one: nothing of the old")
	check(fill(m, 90), "(which grows big as well)")
	m.save(1); m.load(m.slots[1])
	check(m.same(m.slots[1].want), "and all of it is its own")
	-- played on with the mod off, over another playthrough's slot: the ledger there says whose it is
	m.new_game(); m.save(2)
	local theirs = m.slots[2].blobs
	m.new_game(); local mine = m.now.story
	m.save(2, true)
	check(m.slots[2].blobs["SS"] == theirs["SS"] and (blobs().rec.load(1, theirs["SS"]) :: any).story ~= mine, "saved with the mod off over another's: known by the story's id")
	-- the same save loaded again, and the very same done again: it's written again, not thought to be there already
	m = machine(8)
	m.restart(nil); m.new_game(); m.save(1)
	for _ = 1, 2 do m.load(m.slots[1]); fill(m, 50); m.save(2) end
	m.load(m.slots[2])
	check(#m.now.cars == 50 and m.same(m.slots[2].want), "loaded again and done again: all there")
	-- the same from a save that has no records yet
	m = machine(9)
	m.restart(nil)
	for _ = 1, 2 do m.load({ blobs = {} }); fill(m, 5); m.save(3) end
	m.load(m.slots[3])
	check(m.now ~= nil and #m.now.cars == 5 and m.same(m.slots[3].want), "from a save without records too")
	-- a read that fails: nothing in the save is written over, and the next load has it all
	m = machine(7)
	m.restart(nil); m.new_game(); fill(m, 5); m.save(1)
	local want = m.slots[1].want
	m.refuse = true; m.restart(m.slots[1])
	check(m.now == nil, "a save whose blob can't be read isn't taken for one without any")
	m.refuse = false; m.load(m.slots[1])
	check(m.same(want), "and is whole at the next load")
end

-- from the old shared file, only this playthrough's receipts
do
	local all = { ["aaaa0001:ss:3:comet"] = { spent = 500, log = { { "Hood: X", 500 } } }, ["bbbb0002:ss:3:comet"] = { spent = 700, cash = 1, log = {} },
		["ss:2:tempesta"] = { spent = 9, log = {} }, ["aaaa0001:game:elegy"] = { spent = 60, cash = 60, log = { "junk" } } }
	local mine = Old.receipts(all, "aaaa0001")
	check(mine["ss:3:comet"].spent == 500 and mine["ss:3:comet"].cash == 0 and mine["game:elegy"].spent == 60 and mine["ss:2:tempesta"] == nil,
		"from the old shared file, only this playthrough's")
	check(next(Old.receipts(all, nil)) == nil and next(Old.receipts(nil, "aaaa0001")) == nil, "and nothing without an id or a file")
end

-- license plates: only when there are any, by the vehicle's number; an older version hands them back though it doesn't know them
do
	local b = blobs()
	local s = garage(b, 5)
	b.rec.save(1, s)
	local without = #b.has[""]
	s.cars[2].plate, s.cars[5].plate = "MARV 01", "8"
	check(b.rec.save(1, s) and #b.has[""] <= without + 14, "two plates take little")
	local t = b.rec.load(1, b.has[""])
	check(t.cars[2].plate == "MARV 01" and t.cars[5].plate == "8" and t.cars[1].plate == nil, "plates come back on their vehicles")
	check(Core.copy(t).cars[2].plate == "MARV 01", "and go along with a change")
	Core.remove_car(t, 1)
	b.rec.save(1, t)
	t = b.rec.load(1, b.has[""])
	check(t.cars[1].plate == "MARV 01" and t.cars[4].plate == "8", "also with a vehicle fewer")
	t.cars[1].plate, t.cars[4].plate = "no\"pe", nil
	b.rec.save(1, t)
	check(b.rec.load(1, b.has[""]).cars[1].plate == nil, "nothing but letters, digits and spaces is written")
end

-- what's in the trunks: only when there's something, by the vehicle's number
do
	local b = blobs()
	local s = garage(b, 5)
	b.rec.save(1, s)
	local without = #b.has[""]
	s.cars[2].trunk = { { { 1, 5 }, { 10, 100 }, { 25, 3 } }, { { 1, 12 } } }
	s.cars[5].trunk = { {}, { { 30, 2500 } } }
	check(b.rec.save(1, s) and #b.has[""] <= without + 20, "four bags take little: " .. #b.has[""] - without)
	local function same(x: any, y: any): boolean
		if type(x) ~= "table" or type(y) ~= "table" then return x == y end
		if #x ~= #y then return false end
		for i, v in x do if not same(v, y[i]) then return false end end
		return true
	end
	local t = b.rec.load(1, b.has[""])
	check(same(t.cars[2].trunk, s.cars[2].trunk) and same(t.cars[5].trunk, s.cars[5].trunk) and t.cars[1].trunk == nil, "bags come back in their vehicles")
	check(same(Core.copy(t).cars[2].trunk, s.cars[2].trunk), "and go along with a change")
	Core.remove_car(t, 1)
	b.rec.save(1, t)
	t = b.rec.load(1, b.has[""])
	check(same(t.cars[1].trunk, s.cars[2].trunk) and same(t.cars[4].trunk, s.cars[5].trunk), "also with a vehicle fewer")
	t.cars[1].trunk, t.cars[4].trunk = nil, {}
	b.rec.save(1, t)
	t = b.rec.load(1, b.has[""])
	check(t.cars[1].trunk == nil and t.cars[4].trunk == nil, "nothing when they're empty")
end

-- linked trailers (part 11): only when there are any, by the vehicle's number; uppercase 64-bit hex round-trip
do
	local b = blobs()
	local s = garage(b, 5)
	b.rec.save(1, s)
	local without = #b.has[""]
	s.cars[2].trailer, s.cars[5].trailer = "0xf3482f1c2bba4f6f", "0x1A"
	check(b.rec.save(1, s) and #b.has[""] <= without + 24, "two linked trailers take little: " .. #b.has[""] - without)
	local t = b.rec.load(1, b.has[""])
	check(t.cars[2].trailer == "0xF3482F1C2BBA4F6F" and t.cars[5].trailer == "0x000000000000001A" and t.cars[1].trailer == nil, "trailers come back on their vehicles")
	check(Core.copy(t).cars[2].trailer == "0xF3482F1C2BBA4F6F", "and go along with a change")
	Core.remove_car(t, 1)
	b.rec.save(1, t)
	t = b.rec.load(1, b.has[""])
	check(t.cars[1].trailer == "0xF3482F1C2BBA4F6F" and t.cars[4].trailer == "0x000000000000001A", "also with a vehicle fewer")
	t.cars[1].trailer, t.cars[4].trailer = "invalid", nil
	b.rec.save(1, t)
	t = b.rec.load(1, b.has[""])
	check(t.cars[1].trailer == nil and t.cars[4].trailer == nil and #b.has[""] < without, "nothing written when invalid or cleared")
end

-- which of Marv's texts are wanted: nothing in the save while it's all of them
do
	local b = blobs()
	local s = garage(b, 5)
	b.rec.save(1, s)
	local without = #b.has[""]
	for _, want in { "some", "none" } do
		s.texts = want
		check(b.rec.save(1, s) and #b.has[""] == without + 4, "Marv's texts take 4 bytes: " .. want)
		check(b.rec.load(1, b.has[""]).texts == want and Core.copy(s).texts == want, "and come back: " .. want)
	end
	s.texts = nil
	b.rec.save(1, s)
	check(#b.has[""] == without and b.rec.load(1, b.has[""]).texts == nil, "all of them again: nothing in the save")
end

-- an order that's paid for and not done yet
do
	local b = blobs()
	local s = garage(b, 5)
	b.rec.save(1, s)
	local without = #b.has[""]
	s.due = { id = 3, delivery = 214, repair = 4370, cash = false, free = false }
	check(b.rec.save(1, s) and #b.has[""] <= without + 12, "an order under way takes little")
	local t = b.rec.load(1, b.has[""])
	check(t.due and t.due.id == 3 and t.due.delivery == 214 and t.due.repair == 4370 and not t.due.cash and not t.due.free, "an order under way is in the save")
	t.due = { id = 3, delivery = 0, repair = 0, cash = false, free = true }
	b.rec.save(1, t)
	t = b.rec.load(1, b.has[""])
	check(t.due and t.due.free and t.due.delivery == 0, "a free run too")
	t.due = nil
	b.rec.save(1, t)
	check(#b.has[""] == without and b.rec.load(1, b.has[""]).due == nil, "and gone once it's done")
end

-- the worst case the mod can reach today: every space of every lot taken by a damaged standout with the biggest build there is, a car
-- out for each, every message Marv can send, the driver, a full Spending list, and something spent on everything
do
	local function worst(rec: any, spaces: number): any
		local s = Core.new()
		s.llc, s.driver, s.day, s.runs, s.book, s.story, s.receipts_in = true, true, 9999, 5, "1a2b3c4d", "1A2B3C4D", true
		local list = {}
		for _, lot in Data.lots do
			s.lots[lot.id] = true
			for i = 1, #lot.slots do table.insert(list, { lot.id, i }) end
		end
		for i = 1, spaces do
			local at = list[(i - 1) % #list + 1]
			-- 207 parts is the most seen on a car, 21 the most of them unknown
			local parts = build(i, 21)
			for k = 1, 207 - #parts do table.insert(parts, codec.part_at((i * 911 + k * 37) % 39450)) end
			table.insert(s.cars, { id = 1000 + i, model = "0xE2DB600C92AC9F01", lot = at[1], slot = at[2], state = "out", look = rec.hold(parts), eng = 37, body = 54, ver = 0x1F500350, plate = "SUNSHINE",
				trunk = { { { 1, 99 }, { 10, 2500 }, { 25, 99 } }, { { 2, 99 }, { 11, 198 }, { 26, 99 } } } })
			s.cost[1000 + i] = 999999
			s.receipts["ss:" .. 1000 + i .. ":" .. string.lower((Models :: any)["0xE2DB600C92AC9F01"][1])] = { spent = 999999, cash = 99999 }
		end
		local out_max = 1 -- one more than may stay, for a moment
		for _, n in Data.keep_out do out_max += n end
		for i = 1, math.min(spaces, out_max) do s.cars[i].used, s.cars[i].pos = i, { -1234.5, -1234.5, 123.4, 3.14 } end
		s.next = 9999
		local LONG_CAR = "Enforcer Coquette Standout X" -- longer than any car name the game has
		for _, id in { "llc", "fleet5", "driver", "driver_hired", "rafi_garage", "house", "pitch" } do Core.add_msg(s, id, "r", nil) end
		Core.add_msg(s, "first_lot", "r", "oceanbeach")
		for _, id in { "first_car", "armed_fighter", "armed_attack", "armed_gunship" } do Core.add_msg(s, id, "r", LONG_CAR) end
		for _, lot in Data.lots do
			if lot.starter then continue end -- never listed, never announced full
			Core.add_msg(s, "full_" .. lot.id, "r", nil)
			Core.add_msg(s, "listed_" .. lot.id, "s", nil)
		end
		for i = 1, Marv.KEEP do Core.add_text(s, "T" .. (90 + i), i, "inflatableflamingo", "oceanbeach", Marv.KEEP) end
		for i = 1, #MarvTexts, 2 do s.said[i] = true end
		for _, k in { "llc", "lot", "reg", "delivery", "repair", "driver" } do s.paid[k] = 99999999 end
		for i = 1, Core.TX_KEEP do Core.charge(s, "delivery", -99999, LONG_CAR .. i, nil) end
		s.due = { id = 9999, delivery = 999999, repair = 9999999, cash = true, free = false }
		return s
	end
	local spaces = 0
	for _, lot in Data.lots do spaces += #lot.slots end
	local b = blobs()
	local none = worst(b.rec, 0)
	check(b.rec.save(1, none) and #b.has[""] < 1100, string.format("without a vehicle, everything else takes %d bytes at most", #b.has[""]))
	print(string.format("  worst case: %d of %d bytes without the vehicles", #b.has[""], Records.BYTES))
	local s = worst(b.rec, spaces)
	-- 6 of the 16 names all mods share (user asked not to take them all, 2026-12-25; 5 until Caladium Farm made it 72 spaces, 2026-12-29)
	check(b.rec.save(1, s) and whole(b, s, true) and count(b.has) <= 6 and #s.tx == Core.TX_KEEP, string.format("all %d spaces at their longest take %d names", spaces, count(b.has)))
	print(string.format("  worst case: all %d spaces: %d name(s)", spaces, count(b.has)))
	local n = 40
	while true do
		b = blobs()
		s = worst(b.rec, n)
		if not b.rec.save(1, s) or not whole(b, s, true) then break end
		n += 10
	end
	check(n - 10 >= 100, string.format("%d vehicles at their longest fit", n - 10))
	print(string.format("  worst case: %d vehicles at their longest fit", n - 10))
end

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then error("tests failed") end
