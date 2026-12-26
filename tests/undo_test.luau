-- What was only looked at at Rafi's comes off again, with all it brought along, on a pretend car that takes every change
-- LATE, locks slots as the game's do and has parts that fit others (a tyre its grip and tread). swap_test.py puts the module in front of this, as PARTS.
local UNDO_PASSED, UNDO_FAILED = 0, 0
do
	local function check(ok: boolean, what: string)
		if ok then UNDO_PASSED += 1 else UNDO_FAILED += 1; print("FAILED: " .. what) end
	end
	-- part = slot * 100 + number; what a part fits with it. 9 is a bundle (Paint Type): never on itself, only what it brings
	local BRINGS = { [101] = { 201, 301 }, [102] = { 202 }, [801] = { 101, 501, 601 }, [802] = { 502 }, [901] = { 1001, 1101 }, [902] = { 1002, 1102 }, [903] = { 1003, 1103 } }
	-- a finish (slots 10 and 11) unlocks two colour slots each
	local UNLOCKS = { [10] = { 12, 13 }, [11] = { 14, 15 } }
	local OWN = { 200, 300, 500, 700, 1000, 1100, 1200, 1300, 1400, 1500 }
	local LATE = 0.15

	local function car(): any
		-- as the game does it: asked for, queued, done LATE. A finish off adds a lock, a finish on takes one off, never below none;
		-- a part in a locked slot goes, and nothing goes on there; two for one slot in one go both count (it looks at what was on before)
		local w = { on = {}, adds_q = {}, takes_q = {}, clock = 0, log = {}, adds = 0, locks = { [12] = 0, [13] = 0, [14] = 0, [15] = 0 } }
		for _, x in OWN do w.on[x] = true end
		w.in_slot = function(slot: number): number? for x in w.on do if x // 100 == slot then return x end end; return nil end
		local function lock(x: number, n: number)
			for _, slot in UNLOCKS[x // 100] or {} do w.locks[slot] = math.max(0, w.locks[slot] + n) end
		end
		local function process()
			for x in w.takes_q do if w.on[x] then w.on[x] = nil; lock(x, 1) end end
			local filled, todo = {}, w.adds_q
			for x in w.on do filled[x // 100] = true end
			w.adds_q, w.takes_q = {}, {}
			local more = true
			while more do
				more = false
				for i, x in todo do
					if x and not filled[x // 100] and (w.locks[x // 100] or 0) == 0 then
						w.on[x] = true
						lock(x, -1)
						todo[i] = false
						more = true
					end
				end
			end
			for slot, n in w.locks do
				local x = w.in_slot(slot)
				if n > 0 and x then w.on[x] = nil end
			end
		end
		local function ask(x: number)
			if x // 100 ~= 9 then
				if w.on[x] then w.takes_q[x] = nil; return end
				local cur = w.in_slot(x // 100)
				if cur then w.takes_q[cur] = true end
				table.insert(w.adds_q, x)
			end
			for _, y in BRINGS[x] or {} do ask(y) end
		end
		local G: any = {
			N = function(name, _, _, x)
				if string.find(name, "MOD_FLAG", 1, true) then return (w.locks[x] or 0) > 0 end
				if w.on[x] then w.takes_q[x] = true end
				return nil
			end,
			add_part = function(_, x) w.adds += 1; ask(x) end,
			parts_on = function() local out = {}; for x in w.on do table.insert(out, x) end; return out end,
			slot_of_part = function(x) return x // 100 end,
			trackers_on = function() return {} end, exists = function() return true end,
			refit = { busy = function() return false end },
		}
		local Now = { say = function(s) table.insert(w.log, s) end }
		-- 9 is a bundle: what shows it's on is its first part
		local Paint = { main = function(x) return if x // 100 == 9 then BRINGS[x][1] else x end, is_bundle = function(h) return h == 9 end,
			on = function(_, set) for x, b in BRINGS do if x // 100 == 9 and set[b[1]] then return x end end; return 0 end }
		w.Parts = PARTS(function(name) return if name == "real_garages_game" then G elseif name == "real_garages_shop_paint" then Paint else Now end)
		local function slot(hash: number): any
			return { hash = hash, name = "slot " .. hash, group = "Wheels & Tires", parts = {}, original = w.in_slot(hash) or 0, on = w.in_slot(hash) or 0, no_stock = false, tried = {}, sweeps = {} }
		end
		w.slots = { [1] = slot(1), [2] = slot(2), [8] = slot(8), [9] = slot(9) }
		w.s = { car = "CAR", by_group = { g = { w.slots[1], w.slots[2], w.slots[8], w.slots[9] } }, touched = w.slots }
		w.s.base = w.Parts.snapshot("CAR")
		w.wait = function(t: number)
			for _ = 1, math.floor(t / 0.05 + 0.5) do
				w.clock += 0.05
				if w.clock >= LATE then w.clock = 0; process() end
				w.Parts.run_sweeps("CAR", w.slots, 0.05)
				w.Parts.tick_settling(0.05)
			end
		end
		w.is = function(want: { number }): boolean
			local have = w.Parts.snapshot("CAR")
			for _, x in want do if not have[x] then return false end; have[x] = nil end
			return next(have) == nil
		end
		return w
	end

	-- browsing as the menu does it: what the last one brought comes off first, and nothing goes on before the last is on
	local function look_at(w: any, slot: number, x: number, rest: number)
		for _ = 1, 80 do
			if not w.Parts.settling() and w.Parts.landed() then
				local extra, gone = w.Parts.strays("CAR", w.s.base, w.slots[slot])
				if #extra + #gone == 0 then break end
				w.Parts.settle(w.s)
			end
			w.wait(0.05)
		end
		w.Parts.set_part("CAR", w.slots[slot], x)
		w.wait(rest)
	end
	for what, rest in { ["slowly"] = 2.0, ["fast"] = 0.05, ["in a hurry"] = 0.2 } do
		for name, list in { ["tyres"] = { 101, 102, 101 }, ["kits"] = { 801, 802, 801 }, ["paint types"] = { 901, 902, 903, 901, 902 } } do
			local w = car()
			for _, x in list do look_at(w, x // 100, x, rest) end
			w.Parts.settle(w.s)
			w.wait(6)
			check(w.is(OWN) and not w.Parts.settling(), name .. ", browsed " .. what .. ": everything back")
			local n = 0
			for _, k in w.locks do n += k end
			check(n == 0, name .. ", browsed " .. what .. ": no slot left locked")
		end
	end

	-- the pretend car does lock up as the user's did, when two things for one slot are asked for in one go
	do
		local w = car()
		look_at(w, 9, 901, 1)
		w.adds_q, w.takes_q = { 1000, 1100, 1002, 1102 }, { [1001] = true, [1101] = true }
		w.wait(1)
		w.Parts.settle(w.s)
		w.wait(8)
		check(not w.is(OWN) and string.find(w.log[#w.log], "slot locked", 1, true) ~= nil, "two at once lock the colours out, and the log says so")
		look_at(w, 1, 101, 1)
		check(w.on[101] == true, "a car with a locked slot: the other pages still work")
	end

	-- Restore Paint: what counts as the car's own is changed, finishes and the colours they unlock at once, and it's put right to that
	do
		local w = car()
		local base = table.clone(w.s.base)
		for _, x in { 1000, 1100, 1200, 1300, 1400, 1500 } do base[x] = nil; base[x + 1] = true end
		w.s.base = base
		w.Parts.settle(w.s); w.wait(8)
		local right = not w.Parts.settling()
		for x in base do if not w.on[x] then right = false end end
		for x in w.on do if not base[x] then right = false end end
		check(right, "restore paint: every finish and colour of the real paint is on, and nothing of the respray")
	end

	-- "won't fit" only when nothing came: a tyre the car never lists, whose grip and tread are on, can be bought
	do
		local w = car()
		look_at(w, 1, 101, 1)
		local on, came = w.Parts.went_on("CAR", w.s.base, w.slots[1], 101)
		check(on and #came == 0, "went on: the part itself is there")
		w.on[101] = nil
		on, came = w.Parts.went_on("CAR", w.s.base, w.slots[1], 101)
		check(on and #came == 2, "went on: only what it brings is there")
		w.on[201], w.on[301], w.on[200], w.on[300] = nil, nil, true, true
		check(not w.Parts.went_on("CAR", w.s.base, w.slots[1], 101), "went on: nothing came, so it won't fit")
	end

	-- two panels bought in quick succession: both stay on (the first was undone, paid for and all)
	for what, gap in { ["at once"] = 0, ["0.2 s apart"] = 0.2, ["0.5 s apart"] = 0.5 } do
		local w = car()
		local function buy(slot: any, x: number)
			w.Parts.order(w.s, slot, function()
				w.Parts.settle(w.s, nil, function() slot.on = 0; w.Parts.set_part("CAR", slot, x) end)
				slot.original, slot.on, w.s.bought_slot, w.s.base_t = x, x, slot, 0.4
			end)
		end
		local function run(t: number) -- as the menu does it, every frame
			for _ = 1, math.floor(t / 0.05 + 0.5) do
				w.wait(0.05)
				local free = not w.Parts.settling() and w.Parts.landed()
				if w.s.base_t and free then
					w.s.base_t -= 0.05
					if w.s.base_t <= 0 then w.s.base_t = nil; w.Parts.rebase(w.s) end
				end
				if free and not w.s.base_t then w.Parts.next_order(w.s) end
			end
		end
		buy(w.slots[2], 203); run(gap); buy(w.slots[1], 103)
		run(8)
		w.Parts.settle(w.s); w.wait(4)
		check(w.on[203] == true and w.on[103] == true and not w.on[200] and not w.Parts.ordered(w.s), "two bought " .. what .. ": both are on for good")
	end

	-- bought before it was shown: the last one's off first, then it goes on
	do
		local w = car()
		look_at(w, 9, 901, 0.1)
		w.Parts.settle(w.s, nil, function() w.Parts.set_part("CAR", w.slots[9], 902) end)
		check(w.Parts.buying(), "bought unseen: it waits its turn")
		w.wait(5)
		check(w.is({ 200, 300, 500, 700, 1002, 1102, 1200, 1300, 1400, 1500 }), "bought unseen: only what it brings is on")
	end

	-- bought: what it brought is the car's own, and the other pages know
	local w = car()
	w.Parts.set_part("CAR", w.slots[1], 101)
	w.slots[1].original, w.s.bought_slot = 101, w.slots[1]
	w.wait(1)
	w.Parts.rebase(w.s)
	check(w.slots[2].original == 201 and w.slots[2].on == 201, "bought: the grip page knows the tyre's grip")
	w.s.touched = {}
	w.Parts.settle(w.s)
	w.wait(3)
	check(w.is({ 101, 201, 301, 500, 700, 1000, 1100, 1200, 1300, 1400, 1500 }), "bought: it stays")

	-- a page where nothing was on and nothing got knocked off: one of the car's own is fitted again, so the car is redrawn
	w = car()
	w.Parts.set_part("CAR", w.slots[1], 105)
	w.wait(1)
	w.Parts.set_part("CAR", w.slots[1], 0)
	w.adds = 0
	w.Parts.settle(w.s, 700)
	w.wait(3)
	check(w.is(OWN) and w.adds == 1, "nothing was on: redrawn once")

	-- a part that can't go on: it gives up and says so
	w = car()
	w.wait(0.1)
	w.s.base[1299] = true
	w.Parts.settle(w.s)
	local n = 0
	while w.Parts.settling() and n < 40 do w.wait(0.5); n += 1 end
	check(n <= 20 and string.find(w.log[#w.log], "not all undone", 1, true) ~= nil, "gives up after a few looks")
end
