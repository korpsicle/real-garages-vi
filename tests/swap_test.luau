-- Rafi's fresh-car swap in a pretend game: nobody may be in a car that's deleted, or be left up in the air.
-- swap_test.py puts the module in front of this, as SWAP.

local passed, failed = INSIDE_TALLY[1], INSIDE_TALLY[2]
local function check(ok: boolean, what: string)
	if ok then passed += 1 else failed += 1; print("FAILED: " .. what) end
end

-- o: riders (ped -> seat), my seat, stuck (a ped no new car seats), late (a ped seated only on the second try), result (the
-- plugin's answer), refuse (Sunshine keeps the old car on its books)
local function run(o: any): any
	local w = { pos = { OLD = { 10, 20, 5 } }, seats = { OLD = {} }, fell = {}, refunded = 0, opened = nil, log = {}, tries = {} }
	local function add(ped: string, seat: number) w.seats.OLD[seat] = ped; w.pos[ped] = { 10, 20, 5 } end
	add("ME", o.seat or -1)
	for ped, seat in o.riders or {} do add(ped, seat) end
	local function car_of(ped: string): string?
		for car, list in w.seats do for _, p in list do if p == ped then return car end end end
		return nil
	end
	local function out_of(ped: string)
		for _, list in w.seats do for seat, p in list do if p == ped then list[seat] = nil end end end
	end
	local function delete(car: string)
		if not w.pos[car] then return end
		for _, ped in w.seats[car] do table.insert(w.fell, ped) end
		w.seats[car], w.pos[car] = nil, nil
	end
	local N: any = {
		["PED::SET_PED_INTO_VEHICLE"] = function(ped, car, seat)
			w.tries[ped] = (w.tries[ped] or 0) + 1
			if car == "NEW" and (ped == o.stuck or (ped == o.late and w.tries[ped] < 2)) then return end
			out_of(ped)
			w.seats[car][seat] = ped
			w.pos[ped] = table.clone(w.pos[car])
		end,
		["ENTITY::SET_ENTITY_COORDS_NO_OFFSET"] = function(h, x, y, z)
			w.pos[h] = { x, y, z }
			for _, ped in w.seats[h] or {} do w.pos[ped] = { x, y, z } end
		end,
		["TASK::CLEAR_PED_TASKS_IMMEDIATELY"] = function(ped) out_of(ped) end,
	}
	local G: any = {
		N = function(name, _, ...) if N[name] then return N[name](...) end return nil end,
		me = function() return "ME" end,
		exists = function(h) return h ~= nil and w.pos[h] ~= nil end,
		pos = function(h) return unpack(w.pos[h]) end,
		heading = function() return 0 end,
		model = function() return "M" end,
		ped_in_seat = function(car, seat) return w.seats[car] and w.seats[car][seat] end,
		current_vehicle = function() return car_of("ME") end,
		car_at = function() return if w.pos.NEW then "NEW" else nil end,
		trackers_on = function() return {} end, parts_on = function() return {} end,
		remove = delete, model_loaded = function() return true end,
		refund = function(n) w.refunded += n end,
	}
	local quiet = { __index = function() return function() end end }
	setmetatable(G, quiet)
	local Now: any = { say = function(s) table.insert(w.log, s) end, note = function() end }
	local Trip: any = { fade = {}, fade_then = function(go) go() end,
		put_car = function(car, at) G.N("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "", car, at[1], at[2], at[3]) end }
	local mods: any = { real_garages_game = G, real_garages_shop_now = Now, real_garages_shop_trip = Trip,
		real_garages_shop_visit = setmetatable({ open = function(car) w.opened = car end }, quiet),
		real_garages_shop_sunshine = setmetatable({}, quiet), real_garages_shop_light = setmetatable({}, quiet),
		real_garages_shop_prices = setmetatable({ money = tostring }, quiet) }
	local heard: any = {}
	local vise: any = {
		events = { on = function(name, f) heard[name] = f end, emit = function(name, p)
			if name == "rgvi.create.preset" then
				if (o.result or 1) == 1 then w.pos.NEW, w.seats.NEW = { p.x, p.y, p.z }, {} end
				heard["rgvi.create.done"]({ result = o.result or 1 })
			elseif name == "rgvi.delete" then
				delete((string.gsub(p.car, "%x%x", function(x) return string.char(tonumber(x, 16) :: number) end)))
			end
		end },
		exports = { has = function() return true end, call = function() return not o.refuse end },
	}
	local Swap = SWAP(vise, function(name) return mods[name] end)
	Swap.start_swap({ car = "OLD" }, { hash = 7, name = "P" }, 8000, 0)
	for _ = 1, 600 do if Now.swap then Swap.tick_swap(1 / 60) end end
	w.done = Now.swap == nil
	w.car_of = car_of
	return w
end

local function safe(w: any, what: string)
	check(w.done, what .. ": it ends")
	check(#w.fell == 0, what .. ": nobody in a deleted car (" .. table.concat(w.fell, ", ") .. ")")
	for _, ped in { "ME", "JASON", "THIRD" } do
		if w.pos[ped] then check(w.pos[ped][3] < 7, what .. ": " .. ped .. " is on the ground") end
	end
end

local w = run({})
safe(w, "alone")
check(w.opened == "NEW" and w.seats.NEW[-1] == "ME", "alone: you drive the new car")

w = run({ riders = { JASON = 0 } })
safe(w, "with a partner")
check(w.pos.OLD == nil and w.opened == "NEW", "with a partner: the old car's gone, the shop's on the new one")
check(w.seats.NEW[-1] == "ME" and w.seats.NEW[0] == "JASON", "with a partner: both in their own seats")

w = run({ riders = { JASON = 0, THIRD = 2 } })
safe(w, "three")
check(w.seats.NEW[0] == "JASON" and w.seats.NEW[2] == "THIRD", "three: everyone in their own seat")

w = run({ riders = { JASON = -1 }, seat = 0 })
safe(w, "partner driving")
check(w.seats.NEW[-1] == "JASON" and w.seats.NEW[0] == "ME", "partner driving: they still are")

w = run({ riders = { JASON = 0 }, late = "JASON" })
safe(w, "seated on the second try")
check(w.seats.NEW[0] == "JASON", "seated on the second try: in the seat")

w = run({ riders = { JASON = 0 }, stuck = "JASON" })
safe(w, "never seated")
check(w.car_of("JASON") == nil and w.opened == "NEW", "never seated: beside the car, the shop still opens")

for what, o in { ["plugin says no"] = { riders = { JASON = 0 }, result = -1 }, ["books say no"] = { riders = { JASON = 0 }, refuse = true } } do
	w = run(o)
	safe(w, what)
	check(w.opened == "OLD" and w.refunded == 8000 and w.pos.NEW == nil, what .. ": old car back, refunded")
	check(w.seats.OLD[-1] == "ME" and w.seats.OLD[0] == "JASON", what .. ": both in the old car")
end

print(string.format("%d passed, %d failed", passed + UNDO_PASSED + PLATES_PASSED + PAINT_PASSED, failed + UNDO_FAILED + PLATES_FAILED + PAINT_FAILED))
