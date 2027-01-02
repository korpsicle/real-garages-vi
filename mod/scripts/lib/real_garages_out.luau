-- Real Garages VI: vehicles that are out in the world: found, held where you left them, put back if they're gone, sent home,
-- and kept apart from the game's copies.

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local LooksLib = require("real_garages_looks")
local G = require("real_garages_game")
local Live = require("real_garages_live")
local Facts = require("real_garages_facts")
local Notices = require("real_garages_notices")
local Lots = require("real_garages_lots")
local Books = require("real_garages_books")
local Marks = require("real_garages_marks")
local Parked = require("real_garages_parked")
local Trailer = require("real_garages_trailer")
local Lang = require("real_garages_lang")
local T = Lang.t

local Out = {}

local PARK_M = 6.0
Out.LOOK_EVERY_S = 10.0 -- between two readings of a car's look
local GLANCE_EVERY_S = 0.5 -- between two glances at its parts, which are cheaper: a change that stays is read right away
-- Too many out: the oldest is moved back onto its slot behind the look at the sky after a delivery, else once you can't
-- see it go: off screen and this far from you, or this far whatever the camera sees. The game refuses to delete a car
-- you've driven (2026-12-17), so the real car is moved, never deleted and copied.
local COLLECT_HIDDEN_M, COLLECT_M, COLLECT_RETRY_S = 50.0, 400.0, 30.0
-- A car left standing: its spot is written down within this far of you only (far off, the ground under it may not be
-- loaded and it can fall), and one that's gone is made again there after this long (the game may bring it back itself,
-- 10-15 s later, research/m0-lot.md).
-- Not seen at all since the load, with the plugin (keeps): the game never stored it, so it has none to bring back, and a
-- moment to look for it is enough (user: about 30 s of standing around after a load, 2026-12-23).
local STAND_NEAR_M, UNSEEN_S = 100.0, 1.5

-- A car that's out: its health on the books. One made again from the books reads as whole, so only new damage counts.
function Out.note_out(c: Core.Car, r: Live.Run, h: string)
	if not r.keep_health then return Books.note_health(c, h) end
	local e, b = G.health(h)
	if not e then return end
	c.eng, c.body = math.min(c.eng or 100, e :: number), math.min(c.body or 100, b :: number)
end

-- Writes down where a car stands. True if that's new.
function Out.stand_at(c: Core.Car, h: string): boolean
	local x, y, z = G.pos(h)
	local p = c.pos
	if p and G.dist(x, y, z, p[1], p[2], p[3]) < 3 then return false end
	c.pos = { x, y, z, G.heading(h) }
	return true
end

local function speed_of(h: string): number
	local ok, v = pcall(G.N, "ENTITY::GET_ENTITY_SPEED", "h->f32", h)
	return if ok and type(v) == "number" then v else 0
end

-- After a script reload nobody has told us which vehicle was the game's last of this kind. Of ours it's the one used most
-- recently, unless the very last vehicle is another of the kind. (A LAZER held again after a reload got a copy on top of
-- it, 2026-12-22.) After a save load none is found standing, so this never runs.
Out.speed_of = speed_of

local function guess_last(c: Core.Car, h: string)
	local kind = Facts.last_kind(c.model)
	if Live.last_id[kind] ~= nil then return end
	local v = G.last_vehicle()
	if v and v ~= h and Out.id_in(v) == nil and Facts.last_kind(G.model(v)) == kind then
		Live.last_id[kind] = 0
		return
	end
	local newest: Core.Car? = nil
	for _, o in Core.out_cars(Live.state :: Core.State) do if Facts.last_kind(o.model) == kind then newest = o end end
	if newest then Live.last_id[kind] = (newest :: Core.Car).id end
end

-- Whether the car you're in has other parts than before, for two glances in a row. Who changed them doesn't matter: a shop of the
-- game's, another mod's, a trainer. What's only looked at and put back is a change too, so the look follows it back.
local function refitted(r: Live.Run, h: string, dt: number): boolean
	r.parts_t = (r.parts_t or 0) - dt
	if (r.parts_t :: number) > 0 then return false end
	r.parts_t = GLANCE_EVERY_S
	for _, p in Live.painting do if p.h == h then r.parts, r.parts_new = nil, nil; return false end end -- its own are still going on
	local on = G.parts_on(h)
	if not on then return false end
	table.sort(on)
	local now = h .. table.concat(on, " ")
	if now ~= r.parts then
		r.parts_new = r.parts ~= nil
		r.parts = now
		return false
	end
	local new = r.parts_new == true
	r.parts_new = nil
	return new
end

function Out.tick_out(c: Core.Car, r: Live.Run, inside: string?, dt: number)
	r.collect_wait = math.max(0, r.collect_wait - dt)
	if inside and inside == r.dead then inside = nil end -- sitting in the wreck a delivery replaced
	local boat = Facts.is_boat(c.model)
	local px, py, pz = G.pos(G.me())
	-- which car is it: the one we know, the one standing where it was left, or (after the game recreated it) your last
	-- car, if it's this model and near where ours was left (else it's just another car like it)
	local was = c.pos or Live.out_pos[tostring(c.id)]
	local function ours(h: string): boolean
		if G.model(h) ~= c.model or h == r.dead or Books.claimed(h, c.id) or G.game_registered(h) then return false end
		if not c.pos then return true end
		local x, y, z = G.pos(h)
		return G.dist(x, y, z, c.pos[1], c.pos[2], c.pos[3]) < 60
	end
	if not G.exists(r.car) then
		if r.car then
			Live.say(string.format("%s: gone from the world%s, %s", Facts.car_title(c), if r.held then " though it was held" else "",
				if was then string.format("%.0f m from you", G.dist(px, py, pz, was[1], was[2], was[3])) else "place unknown"))
		end
		r.car, r.held, r.anchored = nil, nil, nil
		r.gone_t = (r.gone_t or 0) + dt
		-- twice a second, and a boat or an aircraft only from nearby: their search has faulted in the game
		r.search_t = (r.search_t or 0) - dt
		if was and (r.search_t :: number) <= 0 and (not Facts.is_craft(c.model) or G.dist(px, py, pz, was[1], was[2], was[3]) < STAND_NEAR_M * 1.5) then
			r.search_t = 0.5
			local v = G.car_at(was[1], was[2], was[3], if boat then 25.0 else 10.0, c.model)
			if v and ours(v) then
				r.car, r.found = v, true
				G.guard(v, false) -- the run before may have left it on
				Live.say(Facts.car_title(c) .. ": found where you left it")
				guess_last(c, v)
			end
		end
		local last = G.last_vehicle()
		if not r.car and not r.other and last and ours(last) then r.car = last end
	end
	if inside then
		-- a mod shop's repair swaps in a new car of the same model: that one is ours now
		if inside ~= r.car and not G.exists(r.car) and ours(inside) then
			r.car = inside
			r.look_t = Out.LOOK_EVERY_S
		end
		if inside == r.car then
			r.other, r.driven = false, inside
			if r.held or c.pos then
				-- picked up: an ordinary game car while you drive it
				if boat then G.anchor(inside, false) end
				G.release(inside)
				c.pos, r.held, r.fresh, r.anchored, r.far, r.last_said = nil, nil, nil, nil, nil, nil
				Core.touch(Live.state :: Core.State, c)
				Books.commit(Live.state :: Core.State)
				Live.say(Facts.car_title(c) .. " picked up")
			end
			r.look_t += dt
			if Live.garage_hold ~= inside and refitted(r, inside, dt) then r.look_t = Out.LOOK_EVERY_S end
			-- in Rafi's bay parts on show aren't bought yet; a wreck has lost some of its own
			if r.look_t >= Out.LOOK_EVERY_S and not Live.at_rafis(inside) and not G.wrecked(inside) then
				local changed = Books.update_look(c, inside)
				r.look_t = 0
				if changed then
					Books.commit(Live.state :: Core.State)
					if c.trailer then Trailer.sync_paint(c, r, inside) end
				end
			end
		else
			r.other = true
		end
	end
	if G.exists(r.car) then
		local h = r.car :: string
		r.gone_t, r.seen = nil, true
		if r.driven and inside ~= h and (Live.garage_hold == h or not Live.at_rafis(h)) then
			-- you got out: a part bought since the last reading would be gone after a load
			if r.driven == h and Live.garage_hold ~= h and not G.wrecked(h) and Books.update_look(c, h) then
				Books.commit(Live.state :: Core.State)
				if c.trailer then Trailer.sync_paint(c, r, h) end
			end
			r.driven = nil
		end
		if r.heal then Parked.tick_heal(c, r, dt) end
		local cx, cy, cz = G.pos(h)
		local near = G.dist(px, py, pz, cx, cy, cz) < STAND_NEAR_M
			or (c.pos ~= nil and G.dist(px, py, pz, c.pos[1], c.pos[2], c.pos[3]) < STAND_NEAR_M)
		if inside ~= h and Live.garage_hold ~= h and not G.wrecked(h) then
			if Facts.is_last(c) then
				if not r.last_said then
					r.last_said = true
					Live.say(Facts.car_title(c) .. ": left standing; the game keeps it, as your last of its kind")
				end
				if r.found then G.claim(h) end -- ours first, or letting go does nothing
				if r.held or r.found then
					if boat then G.anchor(h, false) end
					G.release(h)
				end
				r.held, r.found, r.anchored = nil, nil, nil
			elseif not r.held then
				r.held, r.last_said = true, nil
				G.claim(h)
				Live.say(string.format("%s: left standing; it stays there (held from %.0f m away)", Facts.car_title(c), G.dist(px, py, pz, cx, cy, cz)))
			end
			if not near then
				r.far = true
			elseif r.far then
				r.far, r.back_t, r.copies = nil, 0, 0
				if c.pos and cz < c.pos[3] - 15 and G.driver_free(h) then
					Live.say(string.format("%s: it had dropped %.0f m while you were away; put back where you left it", Facts.car_title(c), c.pos[3] - cz))
					G.move(h, c.pos[1], c.pos[2], if boat then (G.water_z(c.pos[1], c.pos[2], c.pos[3]) or c.pos[3]) else c.pos[3], c.pos[4] or 0)
					G.settle(h, boat)
				end
			end
		end
		r.pos_t = (r.pos_t or 0) + dt
		if r.pos_t > 2 or not was then
			r.pos_t = 0
			if near then Books.remember_pos(c.id, h) end
			Out.note_out(c, r, h)
			if inside ~= h and Live.garage_hold ~= h and near and speed_of(h) < 1 then
				-- never the game's last boat: anchored, it seems to stay when the game wants it gone, and the game's copy
				-- landed on it (a Torlan, 2026-12-22)
				if boat and r.held and not r.anchored then
					r.anchored = true
					G.anchor(h, true)
				end
				if Out.stand_at(c, h) then Books.commit(Live.state :: Core.State) end
			end
			if r.out_wreck ~= h and G.wrecked(h) then
				r.out_wreck = h
				Books.commit(Live.state :: Core.State) -- fully damaged on the books, so it still is after a load
				-- a jet left on the runway was a wreck when the player came back (2026-12-22): was a second one there with it?
				local others = 0
				for _, o in G.near_vehicles() do
					local ox, oy, oz = G.pos(o)
					if o ~= h and G.model(o) == c.model and G.dist(ox, oy, oz, cx, cy, cz) < 40 then others += 1 end
				end
				Live.say(string.format("%s is wrecked, %.0f m from you%s%s; Sunshine can bring a rebuilt one", Facts.car_title(c), G.dist(px, py, pz, cx, cy, cz),
					if r.held then ", left standing" else "", if others > 0 then string.format(", with %d more like it there", others) else ""))
			end
		end
		if inside then return end
		-- left on a free slot of its lot: parked there, as it is
		local lot = Live.LOTS[c.lot]
		if not lot then return end
		local cx, cy, cz = G.pos(r.car :: string)
		-- a boat's middle sits further from where it's tied up, and the water moves it about; a long one more so
		-- (a 61 m Flatdeck tied up well sat 10.8 m along its slip, 2026-12-18): a quarter of its length, 9 m at least
		-- an aircraft is landed or taxied in by hand, never quite on the mark: a third of its length, 9 m at least
		local best_d0 = if boat then math.max(PARK_M * 1.5, (Facts.length_of(c.model) or 0) / 4)
			elseif Facts.is_air(c.model) then math.max(PARK_M * 1.5, (Facts.length_of(c.model) or 0) / 3) else PARK_M
		local best, best_d = nil, best_d0
		local kind, size, land = Facts.kind_of(c.model), Facts.size_of(c.model), Facts.land_size(c.model)
		for i, s in Lots.slots(lot) do
			local owner = Core.slot_owner(Live.state :: Core.State, c.lot, i)
			local d = G.dist(cx, cy, cz, s[1], s[2], s[3])
			-- only a space that takes it (a plane never goes on the helipad) and is big enough, or the one it has: it's had it since before sizes
			local fits = Core.slot_takes(lot, i, kind) and (c.slot == i or not land or Core.slot_size(lot, i) >= land) and not (size and Core.slot_max(lot, i) and size > (Core.slot_max(lot, i) :: number))
			if d < best_d and fits and (owner == nil or owner.id == c.id) then best, best_d = i, d end
		end
		if best then
			local h = r.car :: string
			c.slot, c.state, c.used, c.pos = best, "parked", nil, nil
			Marks.drop_blip(r)
			r.held, r.fresh, r.gone_t, r.far = nil, nil, nil, nil
			Books.remember_pos(c.id, nil)
			r.copy, r.car, r.theirs, r.stopped = h, nil, false, false
			G.claim(h)
			if boat then G.anchor(h, true) end
			Trailer.on_parked_return(c, r, h)
			Books.update_look(c, h)
			Out.note_out(c, r, h)
			Books.commit(Live.state :: Core.State)
			Live.say(string.format("%s %s at %s, %s (engine %d%%, body %d%%)", Facts.car_title(c),
				if boat then "tied up" elseif Facts.is_air(c.model) then "put away" else "parked",
				lot.name, Lots.space_name(lot, best), c.eng or 100, c.body or 100))
		end
		return
	end
	-- gone from the world. Nobody knows where it was left (a load while you drove it) and you're using another vehicle:
	-- it's back at its lot. Left standing: made again on its spot when you come near, unless it was wrecked there.
	if not was and r.other then return Parked.go_home(c, r, "") end
	local p = c.pos
	if not p then
		-- Only a note of where it was last seen, which isn't in the save: you saved in it and quit (a Buzzard nobody could get at any
		-- more, 2026-12-28), or it went while it was moving. No spot to make it again on, so once it's had time to turn up it's back
		-- at its lot. A wreck stays out: Sunshine rebuilds or delivers it. Not in Rafi's shop, where one is made anew.
		-- (without the plugin the game may still bring back the last one you used: Facts.is_last)
		local lost = (r.other and not Facts.is_last(c)) or (Live.keeps and not r.seen)
		local busy = Live.delivery ~= nil and (Live.delivery :: any).id == c.id
		if lost and not busy and not Live.garage_hold and (r.gone_t or 0) >= Parked.GONE_S and not (c.eng == 0 and c.body == 0) then
			Parked.go_home(c, r, " (it was nowhere in the world, and nobody knows where it stood)")
			Notices.sunshine(T("Your {car} is back on its space.", { car = Core.short_title(Facts.car_title(c)) }))
		end
		return
	end
	local d = G.dist(px, py, pz, p[1], p[2], p[3])
	local may = Parked.may_make(c, r, d, STAND_NEAR_M, dt)
	local wait = if Live.keeps and not r.seen then UNSEEN_S else Parked.GONE_S
	if not may or (r.gone_t or 0) < wait or r.stopped or Live.job or Live.delivery or (c.eng == 0 and c.body == 0) then return end
	if d < 5 or G.any_car_at(p[1], p[2], p[3], Facts.clearance(c.model)) then return end
	G.request_model(c.model)
	Live.job = { id = c.id, phase = "load", t = 0, model = c.model, x = p[1], y = p[2],
		z = if boat then (G.water_z(p[1], p[2], p[3]) or p[3]) else p[3], h = p[4] or 0, stand = true }
end

-- Sends a vehicle that's out back to its space, as it is, with what's in its trunk. False if it couldn't be moved.
local function send_home(c: Core.Car, r: Live.Run): boolean
	local h = r.car
	local how = " (one more went out; it wasn't in the world)"
	if G.exists(h) then
		how = " (one more went out; the same car, moved)"
		local v = h :: string
		if G.wrecked(v) then
			-- a wreck isn't kept: on the books as one, a delivery brings it rebuilt
			Trailer.clear(r)
			c.eng, c.body, r.stopped = 0, 0, true
			Live.wrecks[v] = r.made == v
			Parked.go_home(c, r, " (it was wrecked)")
			return true
		end
		local s = Lots.slot_of(c)
		if not s then return false end
		Out.note_out(c, r, v)
		local boat = Facts.is_boat(c.model)
		if boat then G.anchor(v, false) end
		if c.trailer and G.trailer_of(v) then G.detach_trailer(v) end
		G.claim(v)
		G.move(v, s[1], s[2], if boat then (G.water_z(s[1], s[2], s[3]) or s[3]) else s[3], s[4])
		local mx, my, mz = G.pos(v)
		if G.dist(mx, my, mz, s[1], s[2], s[3]) >= 3 then
			r.collect_wait = COLLECT_RETRY_S
			Live.say(Facts.car_title(c) .. ": couldn't move it back to its space; trying again in 30 s")
			return false
		end
		Trailer.clear(r)
		r.copy, r.theirs, r.frozen, r.stopped = v, true, true, false
	end
	Parked.go_home(c, r, how)
	Notices.sunshine(T("Your {car} is back on its space.", { car = Core.short_title(Facts.car_title(c)) }))
	return true
end

-- The registered vehicle this handle is.
function Out.id_in(h: string?): number?
	if h then for id, r in Live.R do if r.car == h or r.copy == h then return id end end end
	return nil
end

-- The one of a kind that has to go home when `extra` more go out, or nil if there's room.
function Out.next_home(kind: string, extra: number, inside: string?): Core.Car?
	return Core.next_home(Live.state :: Core.State, (Data.keep_out :: any)[kind] or 1, extra, Out.id_in(inside),
		function(c: Core.Car) return Facts.out_kind(c.model) == kind end)
end

-- That one, if it can go now: not with someone at the wheel, not in Rafi's shop, and not while it's the game's last of its
-- kind: moved home, the game put a second LAZER back where it had stood (2026-12-22). It goes once you've used another.
local function to_go(kind: string, inside: string?): (Core.Car?, Live.Run?)
	local c = Out.next_home(kind, 0, inside)
	if not c then return nil, nil end
	if Facts.is_last(c) then return nil, nil end
	local r = Live.run(c.id)
	if r.collect_wait > 0 then return nil, nil end
	if G.exists(r.car) then
		if Live.garage_hold == r.car or not G.driver_free(r.car :: string) then return nil, nil end
	elseif (r.gone_t or 0) < Parked.GONE_S then
		return nil, nil -- it may still turn up
	end
	return c, r
end

local function oldest_to_go(inside: string?): (Core.Car?, Live.Run?)
	for _, kind in { "car", "bike", "water", "heli", "plane" } do
		local c, r = to_go(kind, inside)
		if c then return c, r end
	end
	return nil, nil
end

-- Whether you'd see this one go: it's in the world, and close by or on your screen.
function Out.in_sight(h: string?): boolean
	if not G.exists(h) then return false end
	local px, py, pz = G.pos(G.me())
	local x, y, z = G.pos(h :: string)
	local d = G.dist(px, py, pz, x, y, z)
	return d < COLLECT_HIDDEN_M or (d < COLLECT_M and G.on_screen(h :: string))
end

-- A delivery made it one too many: the oldest goes behind the look at the sky, as repairs do. Only if you'd see it go:
-- otherwise tick_keep just sends it (0.20). Not while you're driving
-- or running from the police: then tick_keep sends it home once you can't see it.
function Out.sky_for_oldest()
	local inside = G.current_vehicle()
	if Live.sky or G.wanted() > 0 or (inside and speed_of(inside) > 1) then return end
	local _, first = oldest_to_go(inside)
	if not first or not Out.in_sight(first.car) then return end
	Live.sky = { cam = nil, phase = "wait", t = 0, go = function(): boolean
		local c, r = oldest_to_go(G.current_vehicle())
		if c and r then send_home(c, r) end
		return true
	end }
end

-- The game puts a copy of your last vehicle back beside the real one when you return (two Torlans 9 m apart; a LAZER, a
-- Comet and a Torlan blown up by one landing on top, 2026-12-22). Ours is the real one, with what's in its trunk: it can't
-- be damaged while you're away and for the first moments back, and a copy that turns up is cleared.
-- Twice a second in those moments; after them, what stands beside it is only noted now and then (BESIDE_EVERY_S).
local COPY_NEAR_M, COPY_REACH_M, COPY_LOOK_S, COPY_MAX, BESIDE_EVERY_S = 50.0, 30.0, 45.0, 3, 5.0
local copy_t = 0

local function is_copy(c: Core.Car, r: Live.Run, o: string, inside: string?): boolean
	local h = r.car :: string
	if o == h or o == inside or o == r.dead or Live.copies[o] or Live.wrecks[o] ~= nil or (r.beside and (r.beside :: any)[o]) then return false end
	if G.model(o) ~= c.model or Books.claimed(o) or G.game_registered(o) or G.pop_type(o) ~= 8 or not G.driver_free(o) then return false end
	local x, y, z = G.pos(h)
	local ox, oy, oz = G.pos(o)
	local d = G.dist(x, y, z, ox, oy, oz)
	if G.wrecked(o) or G.wrecked(h) then return d < COPY_REACH_M / 2 end -- a wreck has lost parts: nothing to compare
	return d < COPY_REACH_M and LooksLib.pack(G.read_look(o)) == LooksLib.pack(G.read_look(h))
end

function Out.tick_copies(dt: number, inside: string?)
	copy_t += dt
	if copy_t < 0.5 then return end
	local step = copy_t
	copy_t = 0
	for h, t in Live.copies do
		if not G.exists(h) then
			Live.copies[h] = nil
			Live.say("the game's copy is gone")
		elseif h == inside then
			Live.copies[h] = nil
		elseif Live.clock - t > 1.5 then
			-- the delete didn't take: let go, and tried again when it's seen next. (Never parked underground: VISE's notes
			-- on entity lifecycles have that crashing the game in minutes, 3 times out of 3.)
			Live.copies[h] = nil
			G.forget(h)
			Live.say("the game's copy wouldn't delete")
		end
	end
	local px, py, pz = G.pos(G.me())
	local list: { string }? = nil
	for _, c in (Live.state :: Core.State).cars do
		local r = Live.R[c.id]
		if c.state == "out" and r and G.exists(r.car) and r.car ~= inside and Live.garage_hold ~= r.car then
			local h = r.car :: string
			if (r.far or r.back_t) and not Live.guarded[h] and not G.wrecked(h) then
				Live.guarded[h] = c.id
				G.guard(h, true)
			end
			local x, y, z = G.pos(h)
			if not r.far and G.dist(px, py, pz, x, y, z) < COPY_NEAR_M then
				if r.back_t then
					list = list or G.near_vehicles()
					r.back_t += step
					for _, o in list :: { string } do
						if (r.copies or 0) < COPY_MAX and is_copy(c, r, o, inside) then
							r.copies = (r.copies or 0) + 1
							local ox, oy, oz = G.pos(o)
							Live.say(string.format("%s: the game put a copy %.0f m from yours; clearing it", Facts.car_title(c), G.dist(x, y, z, ox, oy, oz)))
							Live.copies[o] = Live.clock
							G.remove(o)
						end
					end
					if (r.back_t :: number) > COPY_LOOK_S then r.back_t = nil end
				elseif (r.beside_t or 0) > 0 then
					r.beside_t = (r.beside_t :: number) - step
				else
					r.beside_t = BESIDE_EVERY_S
					list = list or G.near_vehicles()
					local beside = {}
					for _, o in list :: { string } do if o ~= h and G.model(o) == c.model then beside[o] = true end end
					r.beside = beside
				end
			end
		elseif r then
			r.back_t, r.beside_t = nil, nil
		end
	end
	for h, id in Live.guarded do
		local r = Live.R[id]
		if not G.exists(h) then
			Live.guarded[h] = nil
		elseif not r or r.car ~= h or h == inside or not (r.far or r.back_t) then
			Live.guarded[h] = nil
			G.guard(h, false)
		end
	end
end

function Out.tick_keep(inside: string?)
	if Live.sky or Live.delivery then return end
	local c, r = oldest_to_go(inside)
	if not c or not r then return end
	if Out.in_sight(r.car) then return end
	send_home(c, r)
end

return Out
