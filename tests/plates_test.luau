-- The license plate texts (real_garages_plates) on a pretend game. swap_test.py puts the module in front of this, as PLATES.
local PLATES_PASSED, PLATES_FAILED = 0, 0
do
	local function check(ok: boolean, what: string)
		if ok then PLATES_PASSED += 1 else PLATES_FAILED += 1; print("FAILED: " .. what) end
	end
	local sent, said, on, part, removed, there, state_owned = {}, {}, {}, 0, 0, true, false
	local G = {
		exists = function() return there end,
		game_registered = function() return state_owned end,
		part_in = function() return part end,
		N = function() removed += 1 end,
	}
	local vise = { log = function(s) table.insert(said, s) end, events = { emit = function(name, p) table.insert(sent, { name, p }) end, on = function(name, f) on[name] = f end } }
	local Plates = PLATES(vise, function(name) return if name == "real_garages_game" then G else nil end)
	local function run(t: number) for _ = 1, math.floor(t / 0.05 + 0.5) do Plates.tick(0.05) end end

	check(Plates.clean("marv 01") == "MARV 01", "plates: capitals")
	check(Plates.clean("a-b\"c\\9!") == "ABC9", "plates: nothing but letters, digits and spaces")
	check(Plates.clean("SUNSHINE STATE") == "SUNSHINE", "plates: 8 at most")
	check(Plates.clean("AB      Z") == "AB" and Plates.clean("   ") == nil and Plates.clean("") == nil, "plates: no spaces at the end, nothing is no text")

	local CAR = string.char(1, 171)
	check(Plates.put(CAR, "rafi", "Elegy") and not Plates.put(CAR, "!!", "Elegy"), "plates: a text with nothing usable is refused")
	run(0.2)
	check(#sent == 0, "plates: waits a moment")
	run(0.3)
	check(#sent == 1 and sent[1][1] == "rgvi.plate" and sent[1][2].car == "01ab" and sent[1][2].text == "RAFI" and removed == 0, "plates: sent to the plugin")
	run(1)
	check(#sent == 2 and sent[2][1] == "rgvi.plate.ask", "plates: then asked what it says")
	on["rgvi.plate.text"]({ car = "01ab", shown = "RAFI", kept = "RAFI    " })
	check(#said == 1 and string.find(said[1], "asked for \"RAFI\"", 1, true) ~= nil, "plates: and logged")
	run(2)
	check(#sent == 2, "plates: once")

	sent, part = {}, 5
	Plates.put(CAR, "ONE", "Elegy")
	Plates.put(CAR, "TWO", "Elegy")
	run(1)
	check(#sent == 0 and removed == 1, "plates: one of the game's own texts comes off first, asked once")
	part = 0
	run(0.1)
	check(#sent == 1 and sent[1][2].text == "TWO", "plates: the last text asked for counts")
	sent, there = {}, false
	Plates.put(CAR, "GONE", "Elegy")
	run(3)
	check(#sent == 0, "plates: a car that's gone is dropped")
	there = true
	Plates.put(CAR, "BACK", "Elegy")
	run(0.5)
	on["rgvi.plate.done"]({ car = "01ab", result = 0 })
	check(string.find(said[#said], "no plate", 1, true) ~= nil, "plates: says when there's no plate")
	run(2)

	-- kept on the vehicles that have one
	sent = {}
	local cars, runs, late = { { id = 1, plate = "MINE" }, { id = 2 } }, { [1] = { car = CAR }, [2] = { car = "x" } }, true
	local function keep(t: number, hold: string?)
		for _ = 1, math.floor(t / 0.05 + 0.5) do
			Plates.tick_keep(0.05, cars, runs, hold, function() return late end)
			Plates.tick(0.05)
		end
	end
	local function puts(): number
		local n = 0
		for _, e in sent do if e[1] == "rgvi.plate" then n += 1 end end
		return n
	end
	keep(3)
	check(puts() == 0, "plates: not while its parts are going on")
	late = false
	keep(5)
	check(puts() == 1 and sent[1][2].text == "MINE", "plates: once a car, and only the one that has one")
	keep(5, CAR)
	check(puts() == 1, "plates: Rafi's car is left to him")
	keep(5)
	check(puts() == 2, "plates: and has it again after")
	runs[1].car = "new"
	keep(5)
	check(puts() == 3, "plates: a car made anew gets it")
	state_owned = true
	runs[1].car = "other"
	keep(5)
	check(puts() == 3, "plates: never one the game registered")

	-- Rafi's page: letters, buying, taking off
	local put, noted, kept, spent, back, settled, answer, saves, pays = {}, "", nil :: string?, 0, 0, 0, nil :: any, true, true
	local TEXT, OTHER = 77, 5
	local mods = {
		real_garages_game = { slot_of_part = function(x) return if x == TEXT then Plates.SLOT else 1 end, refund = function(n) back += n end },
		real_garages_plates = { LETTERS = Plates.LETTERS, SLOT = Plates.SLOT, MOST = Plates.MOST, clean = Plates.clean, random = function() return "ABC1234" end,
			stop = function() end, put = function(_, text) table.insert(put, text) end, read = function(_, _, got) answer = got end },
		real_garages_shop_now = { note = function(s) noted = s end, say = function() end },
		real_garages_shop_parts = { settling = function() return false end, landed = function() return true end, settle = function() settled += 1 end },
		real_garages_shop_prices = { plate_price = function() return 500 end, tag = function(n) return "$" .. n end, money = function(n) return "$" .. n end, book_add = function() end,
			pay_for_work = function(_, n) if not pays then return false, "No money.", 0 end; spent += n; return true, nil, 0 end },
		real_garages_shop_sunshine = { set_plate = function(_, text) if saves then kept = text end; return saves end },
	}
	local Page = PLATE_PAGE(function(name) return mods[name] end)
	local slot = { hash = Plates.SLOT, original = TEXT, on = TEXT }
	local s: any = { car = CAR, group = "Plates", keeps = true, level = 2, sel = {}, top = {}, base = { [TEXT] = true, [OTHER] = true }, by_group = { Plates = { slot } }, bought = 0 }
	local function press(b: string, n: number?) for _ = 1, n or 1 do Page.press(s, { [b] = true }) end end
	check(Page.on(s) and Page.row(s).right == "None", "plate page: on one of Sunshine's")
	s.game = true
	check(not Page.on(s), "plate page: not on one the game registered")
	s.game = nil

	Page.open(s)
	press("up")
	Page.tick(s, 0.1)
	check(#put == 0 and s.level == 7, "plate page: nothing before it knows what's on it")
	answer("7ABC123")
	press("up")
	Page.tick(s, 0.2)
	check(put[1] == "8ABC123", "plate page: up is the next one, and it shows on the car")
	press("down", 9); press("right"); press("down"); press("left", 2)
	check(s.plate.at == 8 and s.plate.chars[1] == "Z" and s.plate.chars[2] == " ", "plate page: round the ends, and blanks")
	Page.undo(s)
	check(settled == 1 and #put == 1 and s.plate == nil, "plate page: backing out puts the game's own text back")

	s.level = 7
	Page.open(s)
	answer("7ABC123")
	press("up")
	pays = false
	Page.buy(s)
	check(noted == "No money." and s.custom == nil and kept == nil, "plate page: not paid, not kept")
	pays, saves = true, false
	Page.buy(s)
	check(back == 500 and spent == 500 and s.custom == nil and s.base[TEXT], "plate page: not saved, money back")
	saves = true
	Page.buy(s)
	check(kept == "8ABC123" and s.custom == kept and spent == 1000 and s.bought == 1, "plate page: bought")
	check(slot.original == 0 and s.base[TEXT] == nil and s.base[OTHER] == true, "plate page: the game's own text is off for good")
	Page.buy(s)
	check(spent == 1000 and noted == "Already on.", "plate page: not twice")
	press("up")
	Page.tick(s, 0.2)
	put = {}
	Page.undo(s)
	check(put[1] == "8ABC123" and settled == 1, "plate page: backing out puts the bought one back")

	put = {}
	Page.again(s)
	Page.tick(s, 0.6)
	check(put[1] == "8ABC123", "plate page: on again after a build")
	Page.open(s)
	answer("8ABC123")
	for _ = 1, 8 do while s.plate.chars[s.plate.at] ~= " " do press("down") end; press("right") end
	put = {}
	Page.buy(s)
	Page.tick(s, 0.6)
	check(kept == nil and s.custom == nil and spent == 1000 and put[1] == "ABC1234", "plate page: all blank takes it off, free, for one of the state's")
	Page.undo(s)
	check(Page.slot_at(s, 1) == nil and Page.slot_at(s, 2) == slot, "plate page: first on the Plates page")
	Page.enter(s)
	answer("OWN 123")
	put = {}
	Page.again(s)
	Page.tick(s, 0.6)
	check(put[1] == "OWN 123", "plate page: a game text only looked at leaves the car's own text")
	s.game, put = true, {}
	Page.again(s)
	Page.tick(s, 0.6)
	check(#put == 0 and Page.slot_at(s, 1) == slot, "plate page: but nothing is written on one the game registered")
	s.game = nil
	s.base[TEXT] = true
	Page.again(s)
	Page.tick(s, 0.6)
	check(#put == 0, "plate page: nor over a game text of its own")
	s.base[TEXT] = nil
	s.level = 7
	Page.open(s)
	answer("")
	Page.tick(s, 0.1)
	check(s.level == 2 and s.plate == nil, "plate page: closed again without a plate")
	Page.open(s)
	Page.tick(s, 3)
	check(s.level == 2 and s.plate == nil, "plate page: and without an answer")
end
