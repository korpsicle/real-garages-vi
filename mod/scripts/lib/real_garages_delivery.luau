-- Real Garages VI: phone delivery, repairs and replacements.

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local G = require("real_garages_game")
local Live = require("real_garages_live")
local Facts = require("real_garages_facts")
local Notices = require("real_garages_notices")
local Lots = require("real_garages_lots")
local Books = require("real_garages_books")
local Marks = require("real_garages_marks")
local Mail = require("real_garages_mail")
local Parked = require("real_garages_parked")
local Out = require("real_garages_out")
local Spots = require("real_garages_spots")
local Trailer = require("real_garages_trailer")
local Lang = require("real_garages_lang")
local T = Lang.t

local Delivery = {}

local wreck_t = 0 -- since wrecks were last looked at
local wreck_tries: { [string]: number } = {}

-- Phone delivery ---------------------------------------------------------------------------------------------
-- After the wait, the game's own search picks the place, as its delivery app does (real_garages_spots). Only if that finds
-- nothing, and for boats, a spot is searched ring by ring (one ring a tick), from min_m out to max_m. The real car is used
-- when there is one (the copy on its slot, or the car where you left it): moved, never copied. Only a car that's
-- nowhere in the world is made new, with its look.

-- What was paid for one is in the records (`due`) from the payment until it's done, so a save made in between knows of it.
-- Pays that back. Returns the vehicle's name.
local function pay_back(id: number): string
	local s = Live.state :: Core.State
	local c = Core.car(s, id)
	local what = if c then Facts.car_title(c) else "the vehicle"
	if s.due then
		local t = Core.copy(s)
		local amount, cash = Core.take_back(t, what)
		-- never twice, also when the save doesn't take it now: it goes in with the next change
		if not Books.commit(t) then Live.state = t end
		if amount > 0 then G.refund(amount, cash) end
	end
	return what
end

function Live.drop_delivery(why: string, line: string?)
	local dv = Live.delivery
	Live.delivery = nil
	if dv and dv.spots then dv.spots.stop() end
	if not dv or not Live.state then return end
	Live.say("delivery of the " .. pay_back(dv.id) .. " called off: " .. why)
	Notices.sunshine(line or T("Delivery called off."))
end

-- Paid for in this save, and nothing is on its way: a save made while it was, loaded again, or the scripts reloaded. A save from
-- before the payment has neither the payment nor this, so nobody gets back what they never paid.
function Delivery.tick_lost()
	local s, dv = Live.state :: Core.State, Live.delivery
	if dv then
		-- the look at the sky gives up after a while: a repair it left undone would keep every later order waiting
		if dv.phase == "here" and not Live.sky and not Live.job then Live.drop_delivery("it didn't get done", T("Called off. Try again.")) end
		return
	end
	local due = s.due
	if not due then return end
	-- a new game was started over this one: its money isn't what paid (Session.check_story is about to put these records away)
	if s.story and Live.story and s.story ~= Live.story then return end
	local free = (due :: Core.Due).free
	Live.say("the " .. pay_back((due :: Core.Due).id) .. " was paid for and never came: " .. (if free then "the free run is back" else "money back"))
	Notices.sunshine(T(if free then "Order lost. Your free run is back." else "Order lost. Money back."))
end

function Live.finish_delivery(c: Core.Car, r: Live.Run, v: string)
	local dv = Live.delivery
	Live.delivery = nil
	local fixed = (c.eng or c.body) ~= nil
	-- the real car, moved, keeps what's in its trunk; one made anew comes empty
	local same = v == r.car or v == r.copy
	G.repair(v)
	if same then G.refit.start(v) end -- also when it isn't hurt: a fitted part may have come off and the game repaired the rest
	c.eng, c.body, r.keep_health, r.heal = nil, nil, nil, nil
	c.state, c.pos = "out", nil
	;(Live.state :: Core.State).due = nil -- done: written with the commit below
	Core.touch(Live.state :: Core.State, c)
	if r.dead and r.dead ~= v and G.exists(r.dead) then Live.wrecks[r.dead :: string] = r.dead_own == true end
	r.car, r.copy, r.other, r.theirs, r.frozen, r.held, r.collect_wait, r.verify = v, nil, false, false, nil, true, 0, nil
	G.claim(v)
	G.not_stolen(v)
	r.fresh, r.gone_t, r.far, r.anchored = true, nil, nil, Facts.is_boat(c.model)
	if c.trailer then Trailer.request(c, r, v, "deliver") elseif r.trailer or r.trailer_job then Trailer.clear(r) end
	Books.remember_pos(c.id, v)
	Out.stand_at(c, v)
	Books.commit(Live.state :: Core.State)
	Marks.drop_blip(r)
	Live.say(string.format("%s delivered (%s%s)", Facts.car_title(c), if same then "the same car, moved" else "made anew",
		if fixed then ", repaired" else ""))
	Out.sky_for_oldest()
	-- short: the game cuts a notice's line at about 40 characters (the map marker says where it is)
	local name = Core.short_title(Facts.car_title(c))
	if dv and dv.phase == "here" then return Notices.sunshine(T("Your {car} is as good as new.", { car = name })) end
	Notices.sunshine(if dv and dv.free then T("{name} brought your {car}.", { name = Data.driver.name, car = name }) else T("Your {car} is here.", { car = name }))
end

-- A replaced wreck goes once it's off screen (and not right beside you) or far off. The game may refuse to delete a
-- car you've driven, loot in it or not (a Gauntlet Hellfire and a Comet, 2026-12-28): so it's looked at again, and the plugin's delete, which took that one, comes next.
function Delivery.tick_wrecks(dt: number, inside: string?)
	wreck_t += dt
	if wreck_t < 1 then return end
	wreck_t = 0
	for h, own in Live.wrecks do
		local tries = wreck_tries[h] or 0
		if not G.exists(h) then
			if tries > 0 then Live.say("cleared the wreck a delivery replaced" .. (if tries > 1 then string.format(" (took %d tries)", tries) else "")) end
			Live.wrecks[h], wreck_tries[h] = nil, nil
		elseif h ~= inside then
			local px, py, pz = G.pos(G.me())
			local x, y, z = G.pos(h)
			local d = G.dist(px, py, pz, x, y, z)
			if (d > Parked.CLEAR_NEAR_M and not G.on_screen(h)) or d > Parked.CLEAR_FAR_M then
				wreck_tries[h] = tries + 1
				if tries == 0 then
					if own then G.remove_own(h) else G.remove(h) end
					G.release(h)
				elseif tries < 3 then
					G.remove_built(h)
				else
					Live.wrecks[h], wreck_tries[h] = nil, nil
					G.release(h)
					Live.say("the wreck a delivery replaced won't go; it's left to the game")
				end
			end
		end
	end
end

-- The game's search for a place for this vehicle, with everything it asks of the world.
local function spots_for(c: Core.Car): any
	local model = c.model
	local len, width = G.dims(model)
	local l, w = len or Facts.length_of(model) or 5, width or 2
	local mine: { [string]: boolean } = {} -- the vehicle itself may stand where it's put
	local r = Live.run(c.id)
	-- (a wreck stays where it is, and a new one is made)
	for _, h in { r.car, r.copy } do if h and G.exists(h) and not G.wrecked(h) then mine[h] = true end end
	return Spots.new({
		me = function(): any
			local me = G.me()
			local x, y, z = G.pos(me)
			local v = G.current_vehicle()
			local vx, vy, vz = 0, 0, 0
			if v then vx, vy, vz = G.velocity(v) end
			return { x = x, y = y, z = z, vx = vx, vy = vy, vz = vz, driving = v ~= nil and G.ped_in_seat(v, -1) == me }
		end,
		start = function(ask: any): number? return G.road_search(ask, model, l, w) end,
		done = G.road_done,
		found = G.road_found,
		stop = G.road_stop,
		side = G.road_side,
		ground = G.dry_ground,
		free = function(s: any): (boolean, string?)
			if Lots.on_space(s.x, s.y, s.z) then return false, "lot space" end
			local side, along, ahead = Spots.room(s.kind)
			local x, y = s.x - math.sin(s.h) * ahead, s.y + math.cos(s.h) * ahead
			if not G.box_free(x, y, s.z, s.h, w / 2 + side, l / 2 + along, mine) then return false, "vehicle" end
			if G.box_person(x, y, s.z, s.h, w / 2 + math.max(side, 0.5), l / 2 + math.max(along, 0.5)) then return false, "person" end
			-- one of the same model right beside it could be taken for the one we make
			local twin = G.car_at(s.x, s.y, s.z, 3, model)
			if twin and not mine[twin] then return false, "same model" end
			if s.kind == 2 and G.box_object(s.x, s.y, s.z, s.h, w / 2, l / 2) then return false, "object" end
			return true
		end,
		hidden = function(s: any): boolean return G.unseen_at(model, s.x, s.y, s.z) end,
		walk = function(s: any): number? return G.walk_ask(s.x, s.y, s.z) end,
		walked = G.walk_found,
		walk_end = G.walk_end,
	}, w)
end

-- One frame of that search: the place, or nil while it's busy. When there's none, dv.spots is false and the rings are next.
local function find_spot(dv: any, c: Core.Car, dt: number): (number?, number?, number?, number?)
	if dv.spots == nil then dv.spots = spots_for(c) end
	local says, s = dv.spots.tick(dt)
	if says == "busy" then return nil, nil, nil, nil end
	local n = dv.spots.counts
	local seen = string.format("try %d; spots of kinds 0-3: %d, %d, %d, %d", dv.spots.try, n[0] or 0, n[1] or 0, n[2] or 0, n[3] or 0)
	local passed = {}
	for why, k in dv.spots.no do table.insert(passed, why .. " x" .. k) end
	table.sort(passed)
	-- a line of its own: a long one is cut off
	if #passed > 0 then vise.log("[real-garages] spots passed over: " .. table.concat(passed, ", ")) end
	dv.spots.stop()
	dv.spots = false
	if says ~= "here" then
		vise.log("[real-garages] the game's search found no place to leave the vehicle (" .. seen .. "); looking for a curb")
		return nil, nil, nil, nil
	end
	local px, py, pz = G.pos(G.me())
	vise.log(string.format("[real-garages] left on a spot of kind %d, %.0f m away, at %.1f, %.1f, %.1f (%s)", s.kind,
		G.dist(px, py, pz, s.x, s.y, s.z), s.x, s.y, s.z, seen))
	return s.x, s.y, s.z, s.h
end

function Delivery.tick_delivery(dt: number, inside: string?)
	local dv = Live.delivery
	local c = Live.state and Core.car(Live.state :: Core.State, dv.id)
	if not c then
		if dv.spots then dv.spots.stop() end
		Live.delivery = nil
		return
	end
	local r = Live.run(c.id)
	dv.t += dt
	if dv.phase ~= "wait" or dv.t < dv.eta then return end
	if inside and r.car == inside and not G.wrecked(inside) then return Live.drop_delivery("you got to it first", T("You got to it first. Money back.")) end
	local me = G.me()
	local px, py, pz = G.pos(me)
	local boat = Facts.is_boat(c.model)
	local x, y, z, h
	if not boat and dv.spots ~= false and not dv.place then
		if Live.job then return end -- a place found now would be old by the time the spawn queue is free
		x, y, z, h = find_spot(dv, c, dt)
		if not x then return end
		dv.place = { x, y, z, h }
	end
	if dv.place then
		x, y, z, h = dv.place[1], dv.place[2], dv.place[3], dv.place[4]
	elseif boat then
		x, y, z, h = G.water_spot(px, py, pz, G.heading(inside or me), dv.rings[dv.ring], Facts.length_of(c.model) or 12,
			Data.water_delivery.depth_m)
	elseif dv.track then
		x, y, z, h = G.track_spot(px, py, pz, G.heading(inside or me), dv.rings[dv.ring])
	else
		x, y, z, h = G.delivery_spot(px, py, pz, G.heading(inside or me), dv.rings[dv.ring])
	end
	if not x then
		dv.ring += 1
		if dv.ring > #dv.rings and not boat and not dv.track then
			-- no proper road at any distance: look again, beside tracks the game doesn't call road (gravel, dirt)
			dv.ring, dv.track = 1, true
		elseif dv.ring > #dv.rings then
			dv.ring, dv.track, dv.tries = 1, false, dv.tries + 1
			if dv.tries >= 3 then
				return Live.drop_delivery(if boat then "there's no open water near you we could bring it to" else "there's no road near you we could use",
					T(if boat then "No open water near you." else "No road near you to bring it to."))
			end
			dv.eta = dv.t + 3 -- try again in a moment: you may be moving
		end
		return
	end
	if dv.track and not dv.said then
		dv.said = true
		vise.log(string.format("[real-garages] %s: no proper road near you; brought beside a track, %.0f m away",
			Facts.car_title(c), G.dist(px, py, pz, x :: number, y :: number, z :: number)))
	end
	local v = nil
	if c.state == "parked" and G.exists(r.copy) then v = r.copy
	elseif c.state == "out" and G.exists(r.car) then v = r.car end
	-- a wreck is a burnt-out shell no repair brings back: a new one is made, with its look
	if v and G.wrecked(v :: string) then
		Trailer.clear(r)
		r.dead, r.dead_own = v, r.made == v
		v = nil
	end
	if v then
		if c.trailer and Trailer.creating() then return end
		local move_th = if c.trailer then Trailer.prepare_move(c, r, v :: string) else nil
		if boat then G.anchor(v :: string, false) end
		G.move(v :: string, x :: number, y :: number, z :: number, h :: number)
		G.settle(v :: string, boat)
		if move_th then Trailer.relocate(c, r, v :: string, move_th) end
		Live.finish_delivery(c, r, v :: string)
	elseif not Live.job then
		G.request_model(c.model)
		Live.job = { id = c.id, phase = "load", t = 0, model = c.model, x = x, y = y, z = z, h = h, deliver = true }
		dv.phase = "spawn"
	end
	-- else the spawn queue is busy with a lot car: tried again next tick
end

-- Where a registered car is now, for the delivery price: its space, or where it was last seen.
function Delivery.car_pos(c: Core.Car): (number?, number?, number?)
	local r = Live.R[c.id]
	if c.state == "out" then
		if r and G.exists(r.car) then return G.pos(r.car :: string) end
		local was = c.pos or Live.out_pos[tostring(c.id)]
		if was then return was[1], was[2], was[3] end
	end
	local sl = Lots.slot_of(c)
	if sl then return sl[1], sl[2], sl[3] end
	return nil, nil, nil
end

-- What Sunshine can do for a vehicle from where you are: "repair" (near you and damaged), "replace" (near you and
-- wrecked), "deliver" (further off, repaired on the way), "rebuild" (a wrecked aircraft further off: back on its space,
-- since aircraft aren't delivered), or nil.
local function action_of(c: Core.Car, d: number?): string?
	local r = Live.R[c.id]
	local h = if r then (if c.state == "out" then r.car else r.copy) else nil
	local there = G.exists(h)
	local wreck = if there then G.wrecked(h :: string) else c.eng == 0 and c.body == 0
	local near = d ~= nil and d < (if c.state == "out" then Data.delivery.near_m else Data.delivery.at_lot_m)
	if near and wreck then
		local x, y, z = Delivery.car_pos(c)
		-- a car sunk in water is brought to a road instead: a new one there would sink too
		if c.state == "parked" or Facts.is_boat(c.model) or (G.water_z(x :: number, y :: number, z :: number) or -1000) < (z :: number) + 0.5 then
			return "replace"
		end
	elseif near then
		local trailer_hurt = there and r ~= nil and c.trailer ~= nil and Trailer.needs_repair(c, r, h :: string)
		return if there and (Core.damage(c) > 0 or trailer_hurt) then "repair" else nil
	end
	if Facts.is_air(c.model) then return if wreck then "rebuild" else nil end
	return "deliver"
end

-- What that costs now: { action, total, delivery, repair, free, miles, damage (0-100) }.
function Delivery.quote(s: Core.State, c: Core.Car): any
	local px, py, pz = G.pos(G.me())
	local cx, cy, cz = Delivery.car_pos(c)
	local far = if cx then G.dist(px, py, pz, cx, cy :: number, cz :: number) else nil
	local action = action_of(c, far)
	local miles = if far then far / 1609.344 else 1
	if Live.options.free then
		return { action = action, total = 0, delivery = 0, repair = 0, free = false, miles = math.floor(miles * 10 + 0.5) / 10,
			damage = math.floor(Core.damage(c) * 100 + 0.5) }
	end
	local fee = Facts.fee_of(c.model) or 0
	local _, d, rp, free = Core.delivery_cost(s, c, Data, fee, if action ~= "deliver" then nil else miles)
	d, rp = Live.cost(d), Live.cost(rp)
	local total = d + rp
	return { action = action, total = total, delivery = d, repair = rp, free = free, miles = math.floor(miles * 10 + 0.5) / 10,
		damage = math.floor(Core.damage(c) * 100 + 0.5) }
end
-- A wrecked aircraft, from anywhere: off the books as damaged and back on its space, where a new one is shown with its
-- look. The wreck is cleared once you can't see it go. Paid by now.
function Delivery.rebuild(id: number)
	local c = Live.state and Core.car(Live.state :: Core.State, id)
	if not c then return end
	local r = Live.run(id)
	for _, h in { r.car, r.copy } do
		if h and G.exists(h) and G.wrecked(h) then Live.wrecks[h] = r.made == h end
	end
	r.car, r.copy, r.verify, r.heal, r.keep_health, r.stopped = nil, nil, nil, nil, nil, false
	c.eng, c.body = nil, nil
	Parked.go_home(c, r, " (rebuilt)")
	Notices.sunshine(T("Your {car} is rebuilt, on its space.", { car = Core.short_title(Facts.car_title(c)) }))
	Mail.tell_marv("wreck", c)
end

-- Repairs or replaces a vehicle near you, behind the look at the sky. Paid by now; drop_delivery pays back.
function Delivery.fix_here(id: number, q: any)
	local replace = q.action == "replace"
	Live.delivery = { id = id, t = 0, eta = 0, phase = "here", free = q.free }
	local repaired: string? = nil
	local function go(): boolean
		local c = Live.state and Core.car(Live.state :: Core.State, id)
		if not c or not Live.delivery then Live.delivery = nil; return true end
		local r = Live.run(id)
		local h = if c.state == "out" then r.car else r.copy
		if not replace then
			if not G.exists(h) or G.wrecked(h :: string) then
				Live.drop_delivery("it's gone or wrecked now", T("Repair called off. Money back."))
				return true
			end
			if repaired ~= h then
				repaired = h
				G.repair(h :: string)
				G.refit.start(h :: string)
				if c.trailer then Trailer.repair_or_request(c, r, h :: string) end
			end
			if G.refit.busy(h) then return false end -- behind the sky until every part is back
			c.eng, c.body, r.heal, r.keep_health = nil, nil, nil, nil
			Live.delivery, (Live.state :: Core.State).due = nil, nil
			Books.commit(Live.state :: Core.State)
			Live.say(Facts.car_title(c) .. " repaired where it stands")
			Notices.sunshine(T("Your {car} is as good as new.", { car = Core.short_title(Facts.car_title(c)) }))
			return true
		end
		if c.state == "parked" then
			-- on its space: off the books as damaged, and shown afresh there
			Trailer.clear(r)
			c.eng, c.body, r.heal, r.stopped = nil, nil, nil, false
			Live.delivery, (Live.state :: Core.State).due = nil, nil
			Books.commit(Live.state :: Core.State)
			Mail.tell_marv("wreck", c)
			Live.say(Facts.car_title(c) .. " replaced on its space")
			Notices.sunshine(T("Your {car} is as good as new.", { car = Core.short_title(Facts.car_title(c)) }))
			return true
		end
		if Live.job then return false end -- the spawn queue is busy with a lot car
		local x, y, z = Delivery.car_pos(c)
		if not x then
			Live.drop_delivery("nobody knows where the wreck is", T("Called off. Money back."))
			return true
		end
		local heading = G.heading(if G.exists(h) then h :: string else G.me())
		if G.exists(h) then
			-- out of the way at once, under the ground: the game may refuse to delete a car you've driven
			Trailer.clear(r)
			r.dead, r.dead_own = h, r.made == h
			G.move(h :: string, x, y :: number, (z :: number) - 40, heading)
			if r.dead_own then G.remove_own(h :: string) else G.remove(h :: string) end
			r.car = nil
		end
		local top = if Facts.is_boat(c.model) then G.water_z(x, y :: number, z :: number) else nil
		G.request_model(c.model)
		Live.job = { id = id, phase = "load", t = 0, model = c.model, x = x, y = y, z = top or z, h = heading, deliver = true }
		return true
	end
	Live.sky = { cam = nil, phase = "wait", t = 0, go = go }
	Live.say(string.format("%s: %s near you (%s)", Facts.car_title(Core.car(Live.state :: Core.State, id) :: Core.Car), q.action,
		if q.free then "a free run" else string.format("$%d", q.total)))
end

return Delivery
