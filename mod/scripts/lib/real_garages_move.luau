-- Real Garages VI: moving a parked vehicle to another space or lot, from the app and nowhere else (user, 2026-12-29: driving one to
-- another lot never changes where it's kept).

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local G = require("real_garages_game")
local Live = require("real_garages_live")
local Facts = require("real_garages_facts")
local Lots = require("real_garages_lots")
local Books = require("real_garages_books")
local Parked = require("real_garages_parked")
local Trailer = require("real_garages_trailer")
local Out = require("real_garages_out")
local Lang = require("real_garages_lang")
local T = Lang.t

local Move = {}

local NEAR_M = 120.0 -- a space this close has the world round it loaded: what stands on it can be seen
local SHOWN_M = 40.0 -- and this close you'd see the vehicle turn up on it

-- Your vehicles that are out, where they stand: one left on another lot's space is nowhere in the books' spaces, but it's there.
local function standing(s: Core.State): { any }
	local out = {}
	for _, o in s.cars do
		if o.state ~= "out" then continue end
		local h = Live.run(o.id).car
		local x, y, z, a
		if G.exists(h) then
			x, y, z = G.pos(h)
			a = G.heading(h :: string)
		elseif o.pos then
			x, y, z, a = o.pos[1], o.pos[2], o.pos[3], o.pos[4]
		end
		if x then
			local l, w = G.dims(o.model)
			table.insert(out, { x, y, a or 0, l or 5, w or 2, z = z })
		end
	end
	return out
end

local function stood_on(there: { any }, model: string, at: { number }): boolean
	if #there == 0 then return false end
	local l, w = G.dims(model)
	local me = { at[1], at[2], at[4] or 0, l or 5, w or 2 }
	for _, o in there do
		if math.abs(o.z - at[3]) < 6 and (Core.boxes_touch(me, o) or G.dist(o[1], o[2], at[3], at[1], at[2], at[3]) < Facts.clearance(model)) then return true end
	end
	return false
end

-- The lots a vehicle can go to, with their free spaces it fits and the price: the nearest to where it is first, its own lot last.
function Move.places(s: Core.State, c: Core.Car): { any }
	local out = {}
	local from = Lots.slot_of(c)
	local kind, land, size = Facts.kind_of(c.model), Facts.land_size(c.model), Facts.size_of(c.model)
	local there = standing(s)
	for _, lot in Data.lots do
		if not s.lots[lot.id] or not Live.lot_open(lot) then continue end
		local slots = Lots.slots(lot)
		local free = {}
		for _, i in Core.free_spaces(s, lot, #slots, kind, land, size) do
			if not stood_on(there, c.model, slots[i]) then table.insert(free, i) end
		end
		if #free == 0 then continue end
		local here = lot.id == c.lot
		local to = slots[free[1]]
		local miles = if from and not here then G.dist(from[1], from[2], from[3], to[1], to[2], to[3]) / 1609.344 else 0
		local total, run = Core.move_cost(s, Data, if here then nil else miles)
		local spaces = {}
		for _, i in free do table.insert(spaces, { i = i, name = Lots.space_name(lot, i) }) end
		table.insert(out, { lot = lot.id, here = here, miles = math.floor(miles * 10 + 0.5) / 10, total = if Live.options.free then 0 else Live.cost(total),
			free = run and not Live.options.free, spaces = spaces })
	end
	table.sort(out, function(a, b)
		if a.here ~= b.here then return b.here end
		if a.miles ~= b.miles then return a.miles < b.miles end
		return a.lot < b.lot
	end)
	return out
end

-- Why it can't be moved right now, or nil.
local function not_now(c: Core.Car, r: Live.Run): string?
	if c.state ~= "parked" then return T("Bring it back to its space first.") end
	if Facts.gone(c.model) then return T("The mod this vehicle came with isn't in the game. Put it back first.") end -- (its size isn't known)
	if Live.garage_hold then return T("Finish up at Rafi's first.") end
	if G.wanted() > 0 then return T("Not with the cops on you. Lose them first.") end
	if Live.sky or r.verify or r.moving or (Live.delivery and Live.delivery.id == c.id) or (Live.job and Live.job.id == c.id) then return T("One moment. It's being seen to.") end
	if c.eng == 0 and c.body == 0 then return T("Have it fixed first.") end
	-- without the plugin the game keeps the last one you used, and would put it back where it stood
	if Facts.is_last(c) then return T("It's the last one you used. Drive another one first.") end
	local h = r.copy
	if G.exists(h) then
		if G.current_vehicle() == h then return T("Get out of it first.") end
		if G.wrecked(h :: string) then return T("Have it fixed first.") end
		if not G.driver_free(h :: string) then return T("There's someone in it.") end
	end
	return nil
end

-- What's in the way on a space near you, or nil. Further off nothing is loaded, and what turns up there is dealt with as for any parked vehicle.
local function in_the_way(c: Core.Car, r: Live.Run, at: { number }, name: string): string?
	local px, py, pz = G.pos(G.me())
	local d = G.dist(px, py, pz, at[1], at[2], at[3])
	if d > NEAR_M then return nil end
	if d < 5 + (G.dims(c.model) or 5) / 2 then return T("You're standing on {space}.", { space = name }) end
	local v, big = Parked.touching(c, r, at) -- (a big one: anything its outline would touch)
	if not big then v = G.any_car_at(at[1], at[2], at[3], Facts.clearance(c.model)) end
	if v and v ~= r.copy then return T("Something's parked on {space}.", { space = name }) end
	return nil
end

-- The vehicle in the world goes to its new space, the same one, with what's in its trunk. One that won't be moved is taken away, and made anew there.
local function bring(id: number)
	local c = Live.state and Core.car(Live.state :: Core.State, id)
	local r = Live.run(id)
	r.moving = nil
	local h = r.copy
	if not c or c.state ~= "parked" or not G.exists(h) or G.current_vehicle() == h then return end
	local s = Lots.slot_of(c)
	if not s then return end
	local v, boat = h :: string, Facts.is_boat(c.model)
	local move_th = if c.trailer then Trailer.prepare_move(c, r, v) else nil
	if boat then G.anchor(v, false) end
	G.claim(v)
	G.move(v, s[1], s[2], if boat then (G.water_z(s[1], s[2], s[3]) or s[3]) else s[3], s[4])
	r.kept, r.landing, r.land_t, r.land_tries, r.blocked = nil, nil, nil, nil, nil
	local x, y, z = G.pos(v)
	if G.dist(x, y, z, s[1], s[2], s[3]) < 3 then
		r.frozen = true -- let down once the ground there is loaded (Parked)
		-- Defer trailer spawn/hitch until Parked lands the tractor on loaded ground (prevents unloaded drop & queue starvation).
		if move_th then Trailer.clear(r) end
	else
		Live.say(Facts.car_title(c) .. ": it wouldn't be moved; taken away, and made anew on its space")
		Trailer.clear(r)
		G.remove(v)
		r.verify = { h = v, t = 0 }
	end
end

-- Checked first, then paid and written in one go, then moved. total, free: what the player was shown. False and why, or true.
function Move.go(s: Core.State, id: number?, lot_id: any, slot: number?, total: number?, free: any): (boolean, string?)
	local c = id and Core.car(s, id :: number)
	if not c then return false, T("No such vehicle.") end
	local r = Live.run(c.id)
	local why = not_now(c, r)
	if why then return false, why end
	local place: any = nil
	local name: string? = nil
	for _, p in Move.places(s, c) do if p.lot == lot_id then place = p end end
	if place then for _, sp in place.spaces do if sp.i == slot then name = sp.name end end end
	if not place or not name then return false, T("That space isn't free any more.") end
	if total ~= place.total or (free == true) ~= place.free then return false, T("The price has changed. Have another look.") end
	local lot = Live.LOTS[place.lot]
	local to = Lots.slots(lot)[slot :: number]
	why = in_the_way(c, r, to, name :: string)
	if why then return false, why end
	-- in the world, and you'd see it go or turn up: behind the look at the sky, never while you're driving
	local px, py, pz = G.pos(G.me())
	local sky = G.exists(r.copy) and (Out.in_sight(r.copy) or G.dist(px, py, pz, to[1], to[2], to[3]) < SHOWN_M)
	local inside = G.current_vehicle()
	if sky and inside and Out.speed_of(inside) > 1 then return false, T("Stop first.") end

	local t = Core.copy(s)
	local mine = Core.car(t, c.id) :: Core.Car
	mine.lot, mine.slot = place.lot, slot :: number
	if place.free then
		t.runs += 1
		local ok, no = Books.commit(t)
		if not ok then return false, no end
	else
		Core.charge(t, "delivery", place.total, Facts.car_title(c), c.id)
		if place.total > 0 then
			local ok, no = Books.pay_for(s, t, place.total)
			if not ok then return false, no end
		else
			local ok, no = Books.commit(t)
			if not ok then return false, no end
		end
	end
	Live.say(string.format("%s moved from %s, slot %d, to %s, slot %d (%s)", Facts.car_title(c), c.lot, c.slot, mine.lot, mine.slot,
		if place.free then "a free run" else "$" .. place.total))
	if sky then
		local key = c.id
		r.moving = true
		Live.sky = { cam = nil, phase = "wait", t = 0, move = true, go = function(): boolean bring(key) return true end }
	elseif G.exists(r.copy) then
		bring(c.id)
	else
		r.blocked, r.kept, r.stopped = nil, nil, false
	end
	return true, nil
end

return Move
