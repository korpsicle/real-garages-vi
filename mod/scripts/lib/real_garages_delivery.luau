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

local Delivery = {}

local wreck_t = 0 -- since wrecks were last looked at

-- Phone delivery ---------------------------------------------------------------------------------------------
-- After the wait, a spot is searched ring by ring (one ring a tick), from min_m out to max_m. The real car is used
-- when there is one (the copy on its slot, or the car where you left it): moved, never copied. Only a car that's
-- nowhere in the world is made new, with its look.

function Live.drop_delivery(why: string, line: string?)
	local dv = Live.delivery
	Live.delivery = nil
	if not dv then return end
	local c = Live.state and Core.car(Live.state :: Core.State, dv.id)
	local what = if c then Facts.car_title(c) else "the vehicle"
	if dv.paid and dv.paid > 0 then
		G.refund(dv.paid, dv.cash)
		if Live.state then
			local t = Core.copy(Live.state :: Core.State)
			Core.charge(t, "delivery", -(dv.fee_delivery or 0), what, dv.id)
			Core.charge(t, "repair", -(dv.fee_repair or 0), what, dv.id)
			Books.commit(t)
		end
	end
	if dv.free and Live.state and (Live.state :: Core.State).runs > 0 then
		local t = Core.copy(Live.state :: Core.State)
		t.runs -= 1
		Books.commit(t)
	end
	Live.say("delivery of the " .. what .. " called off: " .. why)
	Notices.sunshine(line or "Delivery called off.")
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
	Core.touch(Live.state :: Core.State, c)
	if r.dead and r.dead ~= v and G.exists(r.dead) then Live.wrecks[r.dead :: string] = r.dead_own == true end
	r.car, r.copy, r.other, r.theirs, r.frozen, r.held, r.collect_wait, r.verify = v, nil, false, false, nil, true, 0, nil
	G.claim(v)
	G.not_stolen(v)
	r.fresh, r.gone_t, r.far, r.anchored = true, nil, nil, Facts.is_boat(c.model)
	Books.remember_pos(c.id, v)
	Out.stand_at(c, v)
	Books.commit(Live.state :: Core.State)
	Marks.drop_blip(r)
	Live.say(string.format("%s delivered (%s%s)", Facts.car_title(c), if same then "the same car, moved" else "made anew",
		if fixed then ", repaired" else ""))
	Out.sky_for_oldest()
	-- short: the game cuts a notice's line at about 40 characters (the map marker says where it is)
	local name = Core.short_title(Facts.car_title(c))
	if dv and dv.phase == "here" then return Notices.sunshine("Your " .. name .. " is as good as new.") end
	Notices.sunshine(if dv and dv.free then Data.driver.name .. " brought your " .. name .. "." else "Your " .. name .. " is here.")
end

-- A replaced wreck goes once it's off screen (and not right beside you) or far off. The game may refuse to delete a
-- car you've driven: then it's let go, and the game clears it as it does any wreck.
function Delivery.tick_wrecks(dt: number, inside: string?)
	wreck_t += dt
	if wreck_t < 1 then return end
	wreck_t = 0
	for h, own in Live.wrecks do
		if not G.exists(h) then
			Live.wrecks[h] = nil
		elseif h ~= inside then
			local px, py, pz = G.pos(G.me())
			local x, y, z = G.pos(h)
			local d = G.dist(px, py, pz, x, y, z)
			if (d > Parked.CLEAR_NEAR_M and not G.on_screen(h)) or d > Parked.CLEAR_FAR_M then
				Live.wrecks[h] = nil
				if own then G.remove_own(h) else G.remove(h) end
				G.release(h)
				Live.say("cleared the wreck a delivery replaced")
			end
		end
	end
end

function Delivery.tick_delivery(dt: number, inside: string?)
	local dv = Live.delivery
	local c = Live.state and Core.car(Live.state :: Core.State, dv.id)
	if not c then Live.delivery = nil; return end
	local r = Live.run(c.id)
	dv.t += dt
	if dv.phase ~= "wait" or dv.t < dv.eta then return end
	if inside and r.car == inside and not G.wrecked(inside) then return Live.drop_delivery("you got to it first", "You got to it first. Money back.") end
	local me = G.me()
	local px, py, pz = G.pos(me)
	local boat = Facts.is_boat(c.model)
	local x, y, z, h
	if boat then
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
					if boat then "No open water near you." else "No road near you to bring it to.")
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
		r.dead, r.dead_own = v, r.made == v
		v = nil
	end
	if v then
		if boat then G.anchor(v :: string, false) end
		G.move(v :: string, x :: number, y :: number, z :: number, h :: number)
		G.settle(v :: string, boat)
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
		return if there and Core.damage(c) > 0 then "repair" else nil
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
	local total, d, rp, free = Core.delivery_cost(s, c, Data, fee, if action ~= "deliver" then nil else miles)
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
	Notices.sunshine("Your " .. Core.short_title(Facts.car_title(c)) .. " is rebuilt, on its space.")
	Mail.tell_marv("wreck", c)
end

-- Repairs or replaces a vehicle near you, behind the look at the sky. Paid by now (cash: how much of it in cash); drop_delivery pays back.
function Delivery.fix_here(id: number, q: any, cash: number)
	local replace = q.action == "replace"
	Live.delivery = { id = id, t = 0, eta = 0, phase = "here", paid = if q.free then 0 else q.total, cash = cash, free = q.free,
		fee_delivery = q.delivery, fee_repair = q.repair }
	local repaired: string? = nil
	local function go(): boolean
		local c = Live.state and Core.car(Live.state :: Core.State, id)
		if not c or not Live.delivery then Live.delivery = nil; return true end
		local r = Live.run(id)
		local h = if c.state == "out" then r.car else r.copy
		if not replace then
			if not G.exists(h) or G.wrecked(h :: string) then
				Live.drop_delivery("it's gone or wrecked now", "Repair called off. Money back.")
				return true
			end
			if repaired ~= h then
				repaired = h
				G.repair(h :: string)
				G.refit.start(h :: string)
			end
			if G.refit.busy(h) then return false end -- behind the sky until every part is back
			c.eng, c.body, r.heal, r.keep_health = nil, nil, nil, nil
			Live.delivery = nil
			Books.commit(Live.state :: Core.State)
			Live.say(Facts.car_title(c) .. " repaired where it stands")
			Notices.sunshine("Your " .. Core.short_title(Facts.car_title(c)) .. " is as good as new.")
			return true
		end
		if c.state == "parked" then
			-- on its space: off the books as damaged, and shown afresh there
			c.eng, c.body, r.heal, r.stopped = nil, nil, nil, false
			Live.delivery = nil
			Books.commit(Live.state :: Core.State)
			Mail.tell_marv("wreck", c)
			Live.say(Facts.car_title(c) .. " replaced on its space")
			Notices.sunshine("Your " .. Core.short_title(Facts.car_title(c)) .. " is as good as new.")
			return true
		end
		if Live.job then return false end -- the spawn queue is busy with a lot car
		local x, y, z = Delivery.car_pos(c)
		if not x then
			Live.drop_delivery("nobody knows where the wreck is", "Called off. Money back.")
			return true
		end
		local heading = G.heading(if G.exists(h) then h :: string else G.me())
		if G.exists(h) then
			-- out of the way at once, under the ground: the game may refuse to delete a car you've driven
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
