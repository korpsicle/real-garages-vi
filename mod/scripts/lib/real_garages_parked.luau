-- Real Garages VI: vehicles on their spaces: made when you're near, checked, repaired, taken away when you leave.

local Core = require("real_garages_core")
local G = require("real_garages_game")
local Live = require("real_garages_live")
local Facts = require("real_garages_facts")
local Lots = require("real_garages_lots")
local Books = require("real_garages_books")
local Marks = require("real_garages_marks")
local Trailer = require("real_garages_trailer")
local Lang = require("real_garages_lang")
local T = Lang.t

local Parked = {}

local SPAWN_M, DESPAWN_M, FIND_M = 120.0, 180.0, 2.5
local LAND_S, LAND_TRIES = 1.0, 5 -- a car let down on its space: looked at after this long, and tried again this often
local MODEL_WAIT_S, FIND_WAIT_S, VERIFY_S = 6.0, 3.0, 1.0
local BUILD_ANSWER_S, BUILT_WAIT_S = 2.0, 8.0 -- a car built from its preset: for the plugin's answer, and for the car to be there
Parked.GONE_S = 20.0 -- a car gone this long is made again (STAND_NEAR_M in real_garages_out says why)
-- With the search for vehicles out of order (G.search_works), a helicopter is made only this close: from further off the game's nearby
-- list can't say whether one is there already (and only after this long there: it's behind for a moment when you arrive in a hurry).
local HELI_NEAR_M, HELI_WAIT_S = 45.0, 4.0

-- Looks: a new car isn't ready on its first frame, so the look goes on again every 0.25 s until it all took.
local function paint(h: string, items: { number }, what: string)
	table.insert(Live.painting, { h = h, items = items, what = what, t = 0, next = 0, tries = 0 })
end

-- Its look isn't in the store any more: the version it was made into goes on again (it was paid for), and never a tracker,
-- which a car the game makes can come with (2026-12-23: a delivered Tempesta had one).
local BARE_S = 1.5
local function paint_bare(h: string, ver: number?, what: string)
	table.insert(Live.painting, { h = h, ver = ver, bare = true, what = what, t = 0, next = 0, tries = 0 })
end

local function tick_bare(p: any): boolean
	p.next = p.t + 0.25
	if p.ver and p.t > 0.25 then
		pcall(G.N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", p.h, p.ver)
		p.ver, p.preset = nil, true
	end
	if #G.trackers_on(p.h) > 0 then G.remove_trackers(p.h); p.tracker = true end
	if p.t < BARE_S then return false end
	vise.log(string.format("[real-garages] %s: its saved look is gone from the store%s%s", p.what,
		if p.preset then "; its preset put back on" else "", if p.tracker then "; a tracker taken off" else ""))
	G.not_stolen(p.h)
	return true
end

-- Which parts of a look didn't take, for the log: the part, its slot, and what the car has there instead (0: nothing)
local function not_taken(h: string, items: { number }): string
	local on, out, n = {}, {}, 0
	for _, x in G.parts_on(h) or {} do on[x] = true end
	for _, x in items do
		if not on[x] then
			n += 1
			if n <= 8 then
				local slot = G.slot_of_part(x)
				table.insert(out, string.format("%08X in %08X (there: %08X)", x, slot, if slot ~= 0 then G.part_in(h, slot) or 0 else 0))
			end
		end
	end
	return table.concat(out, ", ")
end

function Parked.tick_paint(dt: number)
	for i = #Live.painting, 1, -1 do
		local p = Live.painting[i]
		p.t += dt
		if not G.exists(p.h) then
			table.remove(Live.painting, i)
		elseif p.bare then
			if p.t >= p.next and tick_bare(p) then table.remove(Live.painting, i) end
		elseif p.t >= p.next then
			p.next, p.tries = p.t + 0.25, p.tries + 1
			local took, extra, all = G.apply_look(p.h, p.items)
			if (took == all and extra == 0) or p.t > 5 then
				vise.log(string.format("[real-garages] %s: %d of %d parts took%s (%d tries, %.1f s)", p.what, took,
					all, if extra > 0 then string.format(", %d extra", extra) else "", p.tries, p.t))
				G.log_doubles(p.h, p.items, p.what)
				if took < all then vise.log(string.format("[real-garages] %s: didn't take: %s", p.what, not_taken(p.h, p.items))) end
				-- whether the game counts it as a law car (taking one is a crime): to tell an unmarked standout from a
				-- Sunshine fault (Peppermint Stanier, 2026-12-21)
				local lok, law = pcall(G.N, "VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", p.h)
				if lok and law == true then vise.log(string.format("[real-garages] %s: the game counts it as a law car (getting in is a car theft)", p.what)) end
				-- yours, once more: said to a car on its first frame it doesn't always take, and a build from a police preset
				-- read as stolen and wanted a key cloner (Valiant Tempesta, 2026-12-23)
				G.not_stolen(p.h)
				table.remove(Live.painting, i)
				local look = {}
				for _, x in p.items do if not G.is_tracker(x) then table.insert(look, x) end end
				G.refit.again(p.h, look)
			end
		end
	end
end

-- The world ----------------------------------------------------------------------------------------------------

local slot_clear: (c: Core.Car, r: Live.Run, s: { number }, inside: string?, d: number) -> boolean

-- A version on another mod kit than the model's own (Valiant Tempesta: the police kit) is built by the game from its preset
-- (rgvi-loadout), as at Rafi's. Put on a car already made, it takes the body off (after a load, 2026-12-23).
local function kit_version(c: Core.Car): number?
	local vs = if c.ver then Facts.versions_of(c.model) else nil
	return if vs and c.ver and vs.k[c.ver] then c.ver else nil
end

pcall(vise.events.on, "rgvi.create.done", function(p: any)
	local job = Live.job
	if job and job.build == "asked" and type(p) == "table" and p.preset == job.preset then job.answer = tonumber(p.result) or -1 end
end)

-- Asks for it. "wait", "built" (it's on its way), or "no": made the plain way then, its preset put on after.
local function build(job: any, ver: number, dt: number): string
	if job.build == "no" then return "no" end
	if job.build ~= "asked" then
		job.build, job.answer, job.build_t, job.preset = "asked", nil, 0, string.format("%08X", ver)
		if not pcall(vise.events.emit, "rgvi.create.preset", { preset = job.preset, x = job.x, y = job.y, z = job.z + 0.5, h = job.h }) then job.build = "no" end
		return if job.build == "no" then "no" else "wait"
	end
	job.build_t += dt
	if job.answer == 1 then job.build = "built"; return "built" end
	if job.answer == 0 then job.build = nil; return "wait" end -- busy: again
	if job.answer or job.build_t > BUILD_ANSWER_S then job.build = "no"; return "no" end
	return "wait"
end

function Parked.tick_spawn(dt: number)
	Live.job.t += dt
	local c = Live.state and Core.car(Live.state :: Core.State, Live.job.id)
	if not c or (if Live.job.stand then c.state ~= "out" else c.state ~= "parked" and not Live.job.deliver) then G.model_done(Live.job.model); Live.job = nil; return end
	local r = Live.run(c.id)
	if Live.job.phase == "load" then
		if not G.model_loaded(Live.job.model) then
			if Live.job.t > MODEL_WAIT_S then
				Live.say(Facts.car_title(c) .. ": the model didn't load; not shown on the lot this time")
				local d = Live.job.deliver
				r.stopped = true; G.model_done(Live.job.model); Live.job = nil
				if d then Live.drop_delivery("the model didn't load", T("Called off. Try again.")) end
			end
			return
		end
		if Live.job.deliver and not Live.job.clear and not Facts.is_boat(Live.job.model) then
			-- the model took a moment: whoever walked onto the place since isn't put under a car, another one is looked for
			local job, dv = Live.job, Live.delivery
			local len, width = G.dims(job.model)
			if dv and G.box_person(job.x, job.y, job.z, job.h, (width or 2) / 2 + 0.5, (len or 5) / 2 + 0.5) then
				vise.log("[real-garages] someone stands where the vehicle would go; looking for another place")
				G.model_done(job.model)
				Live.job, dv.phase, dv.place, dv.spots = nil, "wait", nil, nil
				return
			end
			job.clear = true
		end
		if Trailer.creating() then Live.job.t -= dt; return end
		local ver = kit_version(c)
		local asked = if ver then build(Live.job, ver, dt) else "no"
		if asked == "wait" and Live.job.t < MODEL_WAIT_S * 2 then return end
		if asked == "built" then
			Live.job.phase, Live.job.t = "find", 0
			return
		end
		if ver and not Live.job.said then
			Live.job.said = true
			Live.say(Facts.car_title(c) .. ": rgvi-loadout couldn't build it from its preset; made the plain way")
		end
		local how, why = G.create(Live.job.model, Live.job.x, Live.job.y, Live.job.z + 0.5, Live.job.h)
		if how == "wait" then return end
		if how == "refused" then
			Live.say(Facts.car_title(c) .. ": the game refused to create it (" .. tostring(why) .. ")")
			local d = Live.job.deliver
			r.stopped = true; G.model_done(Live.job.model); Live.job = nil
			if d then Live.drop_delivery("the game refused to create it", T("Called off. Try again.")) end
			return
		end
		Live.job.phase, Live.job.t = "find", 0
	elseif Facts.is_craft(Live.job.model) and Live.job.t < G.CREATE_REST_S + 0.1 then
		return -- a boat or an aircraft half made must not be searched for (it hung the game, 2026-12-22)
	else
		local boat = Facts.is_boat(Live.job.model)
		-- a boat bobs and drifts as it lands on the water: looked for a little wider
		local v = G.car_at(Live.job.x, Live.job.y, Live.job.z, if Facts.is_craft(Live.job.model) then FIND_M * 2 else FIND_M, Live.job.model)
		if v and not Books.claimed(v) and not G.game_registered(v) then
			local deliver = Live.job.deliver
			G.claim(v)
			G.not_stolen(v)
			if boat then G.anchor(v, true) end
			G.model_done(Live.job.model)
			local ver = kit_version(c)
			r.built = if Live.job.build == "built" then v else nil
			if r.built then
				Live.say(Facts.car_title(c) .. ": built from its preset")
			elseif ver then
				-- the plugin couldn't: only a freshly made car takes the kit change, so the preset goes on first, then the look
				local pok, perr = pcall(G.N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", v, ver)
				Live.say(string.format("%s: its version's kit put on first (%s)", Facts.car_title(c), if pok then "ok" else tostring(perr)))
			end
			local items = Books.look(c.look)
			local what = Facts.car_title(c) .. (if deliver then " delivered" elseif Live.job.stand then " where you left it" else " on its slot")
			-- a version on another kit has its preset on already
			if items and #items > 0 then paint(v, items, what) else paint_bare(v, if ver then nil else c.ver, what) end
			local stand = Live.job.stand
			Live.job = nil
			if stand then
				r.car, r.made, r.held, r.anchored, r.gone_t, r.far = v, v, true, boat, nil, nil
				if c.eng or c.body then r.heal, r.keep_health = { t = 0, step = 0 }, true end
				if c.trailer then Trailer.request(c, r, v, "stand") end
				Live.say(Facts.car_title(c) .. ": put back where you left it")
			elseif deliver then
				r.made = v -- ours: when it's put away later, it gets the vehicle delete (the gentle one doesn't take)
				Live.finish_delivery(c, r, v)
			else
				r.copy, r.theirs, r.made, r.born = v, false, v, Live.clock
				if c.trailer then Trailer.request(c, r, v, "parked") end
				-- Saved health is put back later, step by step (tick_heal): set at once on a freshly made car it wrecked
				-- the car (a Patriot set to 66/58 read 100/100, then burned out, 2026-12-17).
				if c.eng or c.body then r.heal = { t = 0, step = 0 } end
			end
		elseif Live.job.t > (if Live.job.build == "built" then BUILT_WAIT_S else FIND_WAIT_S) then
			if Live.job.deliver then
				G.model_done(Live.job.model); Live.job = nil
				Live.drop_delivery("the car was made but not found", T("Delivery called off. Try again."))
				return
			end
			Live.say(Facts.car_title(c) .. ": created, but not found on its spot")
			r.stopped = true; G.model_done(Live.job.model); Live.job = nil
		end
	end
end

-- The game parks its own cars in the street's spaces, ours included. A street car (population type 6, or 8: one the
-- game placed, like a gang hangout's) on a slot, empty, not yours and not ours, is removed once it's off screen
-- (and not right beside you) or you're 120 m off, so nothing vanishes in front of you; until then the car waits. Anything else on the slot (a car you've driven, a mission's, a spawner's)
-- is left alone and the car isn't shown there.
Parked.CLEAR_NEAR_M = 10.0
Parked.CLEAR_FAR_M = 120.0

-- What an oversize vehicle on its space would touch, by both their outlines from above (a Dump is 7.3 m wide: looking round the middle of the
-- space misses the truck beside it). Not ours; one of the game's own first, which can be cleared. The last answer: false for a smaller vehicle, looked for the usual way.
local TOUCH_M = 0.4
function Parked.touching(c: Core.Car, r: Live.Run, s: { number }): (string?, boolean)
	if (Facts.land_size(c.model) or 1) < 3 then return nil, false end
	local l, w = G.dims(c.model)
	if not l or not w then return nil, false end
	local me, other = { s[1], s[2], s[4], l + TOUCH_M * 2, w + TOUCH_M * 2 }, nil
	for _, h in G.vehicles_at(s[1], s[2], s[3], l / 2 + 10) do
		if h == r.copy or Books.claimed(h) then continue end
		local x, y, z = G.pos(h)
		local hl, hw = G.dims(G.model(h))
		if math.abs(z - s[3]) > 6 or not Core.boxes_touch(me, { x, y, G.heading(h), hl or 5, hw or 2 }) then continue end
		local pop = G.pop_type(h)
		if pop == 6 or pop == 8 then return h, true end
		other = h
	end
	return other, true
end

slot_clear = function(c: Core.Car, r: Live.Run, s: { number }, inside: string?, d: number): boolean
	-- never a car made on top of you: the game's nearest-car search skips the one you're in, so that's checked here
	local px, py, pz = G.pos(if inside then inside else G.me())
	local reach = if (Facts.land_size(c.model) or 1) >= 3 then (G.dims(c.model) or 0) / 2 + 1 else 0
	if G.dist(px, py, pz, s[1], s[2], s[3]) < math.max(5.0, reach) then
		local key = "you"
		if r.blocked ~= key then
			r.blocked = key
			Live.say(string.format("%s: you're on slot %d; it's shown once you've moved off", Facts.car_title(c), c.slot))
		end
		return false
	end
	local v, big = Parked.touching(c, r, s)
	if not big then v = G.any_car_at(s[1], s[2], s[3], Facts.clearance(c.model)) end
	if not v or Books.claimed(v) then
		r.blocked = nil
		return true
	end
	local what = Facts.title(G.model(v))
	local pop = G.pop_type(v)
	-- 6: a street car; 8: one the game parks itself (an Impaler at the 10th Avenue Lot's gang house, 2026-12-17)
	local ambient = (pop == 6 or pop == 8) and G.driver_free(v) and v ~= inside and v ~= G.last_vehicle() and not G.game_registered(v)
	-- gone where you can't see it go: off screen and not right beside you, or far enough off that it's a dot
	if ambient and ((d > Parked.CLEAR_NEAR_M and not G.on_screen(v)) or d > Parked.CLEAR_FAR_M) then
		G.remove(v)
		Live.say(string.format("cleared a parked %s off %s, slot %d", what, Live.LOTS[c.lot].name, c.slot))
		r.blocked = nil
		return false -- placed on the next tick, once it's gone
	end
	local why = if ambient then "waits till you look away" else string.format("left alone (type %d)", pop)
	local key = tostring(v) .. why
	if r.blocked ~= key then
		r.blocked = key
		Live.say(string.format("%s: slot %d is taken by a %s; it %s", Facts.car_title(c), c.slot, what, why))
	end
	return false
end

-- Puts a parked copy's saved body health back once it has stood a few seconds (it reads back after a moment: 58%
-- set, 100 at once, 54 later), then checks the car is still whole. Engine health is not put back (see step 1). A step that wrecks the car is logged and not tried again
-- this session, for any car. Each copy gets one try.
local HEAL_WAIT_S = 3.0
local heal_broken: { [string]: boolean } = {}

function Parked.tick_heal(c: Core.Car, r: Live.Run, dt: number)
	local hl = r.heal
	local v = r.copy or r.car
	if not hl or not G.exists(v) then r.heal = nil; return end
	hl.t += dt
	if hl.t < HEAL_WAIT_S then return end
	hl.t = 0
	local h = v :: string
	if hl.step > 0 and G.wrecked(h) then
		local part = if hl.step == 1 then "engine" else "body"
		heal_broken[part] = true
		r.heal = nil
		Live.say(string.format("%s: putting its %s health back wrecked it; not done again this session", Facts.car_title(c), part))
		return
	end
	hl.step += 1
	if hl.step == 1 then
		-- the engine isn't put back: below 1.0 the setter wrecks a car we made, and on the 0-1000 scale it's capped
		-- at full (660 read back 1, 2026-12-17). The saved engine health only counts toward the repair bill.
		return
	elseif hl.step == 2 then
		if heal_broken.body or not c.body or c.body >= 99 then return end
		pcall(G.N, "VEHICLE::SET_VEHICLE_BODY_HEALTH", "h,f32->", h, math.max(30, c.body) / 100)
		local _, b = G.health(h)
		Live.say(string.format("%s: body health %d%% put back (reads %s)", Facts.car_title(c), c.body, tostring(b)))
	else
		r.heal = nil
		local e, b = G.health(h)
		Live.say(string.format("%s: health back on, still whole (reads %s/%s)", Facts.car_title(c), tostring(e), tostring(b)))
	end
end

-- Whether a vehicle may be made at a spot d metres off: anything within `reach` (a helicopter without the search: once you've
-- been close a moment), the game's last vehicle of its kind only when the game has had time to put it back itself.
function Parked.may_make(c: Core.Car, r: Live.Run, d: number, reach: number, dt: number): boolean
	local heli = not G.search_works() and Facts.kind_of(c.model) == "heli"
	r.near_t = if d < (if heli then HELI_NEAR_M else reach) then (r.near_t or 0) + dt else 0
	return (r.near_t :: number) >= (if (if c.state == "out" then Facts.is_last(c) else Facts.used_last(c)) then Parked.GONE_S elseif heli then HELI_WAIT_S else 0) and d < reach
end

function Parked.tick_parked(c: Core.Car, r: Live.Run, inside: string?, px: number, py: number, pz: number, dt: number)
	-- you got into it: it's out, an ordinary game car from now on
	if inside and r.copy == inside then
		if Facts.is_boat(c.model) then G.anchor(inside, false) end
		G.release(inside)
		r.car, r.copy, r.other, r.look_t, r.held, r.fresh, r.gone_t = inside, nil, false, 0, nil, nil, nil
		c.state, c.used, c.pos = "out", nil, nil
		Core.touch(Live.state :: Core.State, c)
		Books.commit(Live.state :: Core.State)
		Live.say(Facts.car_title(c) .. " taken out of the lot")
		return
	end
	if r.moving and not Live.sky then r.moving = nil end -- (the look at the sky ended without it)
	if r.moving then return end
	local s = Lots.slot_of(c)
	if not s then return end
	local d = G.dist(px, py, pz, s[1], s[2], s[3])
	if r.verify then
		r.verify.t += dt
		if r.verify.t > VERIFY_S then
			-- a delete doesn't always take the first time (the same cars went and stayed on different days): tried
			-- again, three times in all, before the car is left to the game
			r.verify.tries = (r.verify.tries or 1)
			-- never a car registered the game's way: its trunk opens the player's stash, and the game keeps it
			-- One we made that's still there after that: let go, and the plugin's delete a moment later, which only takes one no
			-- script holds (in game 2026-12-27: a boat the three tries had left went at once).
			if G.exists(r.verify.h) and r.verify.tries < (if r.made == r.verify.h then 5 else 3) and G.last_vehicle() ~= r.verify.h
				and not G.game_registered(r.verify.h) then
				r.verify.tries += 1
				r.verify.t = 0
				if Facts.is_boat(c.model) then G.anchor(r.verify.h, false) end -- an anchored boat may not let go
				-- a copy we made: the vehicle delete (never on a car the game made: that crashes it)
				if r.verify.tries == 4 then
					G.release(r.verify.h)
				elseif r.verify.tries == 5 or (r.built == r.verify.h and r.verify.tries == 3) then
					G.remove_built(r.verify.h)
				elseif r.made == r.verify.h then
					r.verify.own = true
					G.remove_own(r.verify.h)
				else
					G.remove(r.verify.h)
				end
				return
			end
			if G.exists(r.verify.h) then
				-- one the game won't let go of (your last car, or a street car you drove there): it stays on the slot
				-- until the game clears it; then a copy, with the saved health and look, takes its place
				r.theirs = true
				G.release(r.verify.h)
				-- "the delete didn't take": under VISE 0.8.0 a script's delete clears the handle and the vehicle stays
				-- (2026-12-18, even on a car the script just made). Harmless: it's kept and picked up again here.
				local why = if G.game_registered(r.verify.h) then "it's registered with the state too; the game keeps it"
					elseif G.last_vehicle() == r.verify.h then "it's your last car" else "the delete didn't take; it's kept here"
				Live.say(Facts.car_title(c) .. ": you left; it stays on the slot (" .. why .. ") until the game clears it"
					.. string.format(" [%d tries, %s]", r.verify.tries or 1, if r.made == r.verify.h then "ours: the vehicle delete" else "not made by us"))
			else
				Trailer.clear(r)
				r.copy = nil
				Live.say(Facts.car_title(c) .. ": you left; put away until you're back" ..
					(if (r.verify.tries or 1) > 1 then string.format(" (took %d tries%s)", r.verify.tries,
						if r.verify.tries == 5 then ", let go and the plugin's delete" elseif r.verify.own then ", the vehicle delete" else "") else ""))
			end
			r.verify = nil
		end
		return
	end
	if r.heal and not r.verify then Parked.tick_heal(c, r, dt) end
	if G.exists(r.copy) and G.wrecked(r.copy :: string) then
		if r.heal and r.heal.step > 0 then
			local part = if r.heal.step == 1 then "engine" else "body"
			heal_broken[part] = true
			Live.say(string.format("%s: putting its %s health back wrecked it; not done again this session", Facts.car_title(c), part))
			r.heal = nil
		end
		if r.made == r.copy and r.born and Live.clock - r.born < 20 then
			-- wrecked moments after we made it: it came out wrong (under something, in the ground), so it's not on
			-- the books as damaged; removed, and not tried again this session
			Live.say(Facts.car_title(c) .. " came out wrong on its slot (wrecked straight away); removed, not counted as damage")
			Trailer.clear(r)
			G.remove_own(r.copy :: string)
			r.copy, r.stopped, r.heal = nil, true, nil
			return
		end
		-- burnt out or blown up on its space: a wreck isn't kept. Fully damaged on the books, and a fresh copy takes
		-- its place (a delivery brings it back fixed, at the full repair cost or a free run).
		c.eng, c.body = 0, 0
		Books.commit(Live.state :: Core.State)
		Live.say(Facts.car_title(c) .. " was wrecked on its slot; fully damaged on the books, not shown again this session")
		Trailer.clear(r)
		G.remove(r.copy :: string)
		G.release(r.copy :: string)
		r.copy, r.stopped = nil, true -- never a chain of new copies: a delivery brings it back, fixed
		return
	end
	-- a game car that turned up on top of ours (a gang hangout's, at the 10th Avenue Lot): cleared like one on a free
	-- slot, once you can't see it go
	if G.exists(r.copy) and not r.frozen then
		r.guard_t = (r.guard_t or 0) - dt
		if r.guard_t <= 0 then
			r.guard_t = 2
			local o, big = Parked.touching(c, r, s)
			if not big then
				o = G.game_car_at(s[1], s[2], s[3], Facts.clearance(c.model) + 1.0, function(h: string): boolean
					return h == r.copy or Books.claimed(h)
				end)
			end
			if o and o ~= inside and o ~= G.last_vehicle() then
				local pop = G.pop_type(o)
				if (pop == 6 or pop == 8) and G.driver_free(o) and not G.game_registered(o) then
					if (d > Parked.CLEAR_NEAR_M and not G.on_screen(o)) or d > Parked.CLEAR_FAR_M then
						G.remove(o)
						Live.say(string.format("cleared a %s that turned up on top of the %s at %s", Facts.title(G.model(o)),
							Facts.car_title(c), Live.LOTS[c.lot].name))
					elseif r.blocked ~= "on" .. tostring(o) then
						r.blocked = "on" .. tostring(o)
						Live.say(string.format("a %s turned up on top of the %s; cleared once you look away", Facts.title(G.model(o)), Facts.car_title(c)))
					end
				end
			end
		end
	end
	if G.exists(r.copy) and r.frozen and d < SPAWN_M then
		-- collected from far away: frozen on the slot until the ground around it was loaded
		if Facts.is_boat(c.model) then
			r.frozen = false
			G.settle(r.copy :: string, true)
		else
			r.land_t = (r.land_t or 0) - dt
			if (r.land_t :: number) <= 0 then
				r.land_t = LAND_S
				if G.land(r.copy :: string, s[1], s[2], s[3]) then r.frozen, r.landing = false, LAND_S end
			end
		end
	elseif G.exists(r.copy) and r.landing then
		-- let go a moment ago: is it down? One still up there is tried again, one that fell through the ground put back
		r.landing -= dt
		if r.landing <= 0 then
			r.landing = nil
			local _, _, z = G.pos(r.copy :: string)
			local under = z < s[3] - 4
			if (under or (z > s[3] + 0.5 and not Facts.is_craft(c.model))) and r.copy ~= inside then
				r.land_tries = (r.land_tries or 0) + 1
				if (r.land_tries :: number) <= LAND_TRIES then
					if under then G.move(r.copy :: string, s[1], s[2], s[3], s[4]) end
					r.frozen, r.land_t = true, LAND_S
				else
					Live.say(string.format("%s: it won't come down on its space (%.1f m off)", Facts.car_title(c), z - s[3]))
				end
			else
				r.land_tries = nil
				if c.trailer and not r.trailer and not r.trailer_job then Trailer.request(c, r, r.copy :: string, "parked") end
			end
		end
	end
	if G.exists(r.copy) then
		if r.kept and d < SPAWN_M then
			r.kept = nil
			G.claim(r.copy :: string)
			G.settle(r.copy :: string, Facts.is_boat(c.model))
		end
		if d > DESPAWN_M and not r.theirs and Facts.used_last(c) then
			-- never deleted: the game would put it back beside the one we make. It goes once you've used another of its kind.
			if not r.kept then
				r.kept = true
				if not Live.keeps then
					-- without the plugin the game takes it away and brings it back itself: not held, or there are two
					if Facts.is_boat(c.model) then G.anchor(r.copy :: string, false) end
					G.release(r.copy :: string)
				end
				Live.say(Facts.car_title(c) .. ": you left; it's the last one you used, so it's left where it is")
			end
			return
		end
		if d > DESPAWN_M and not r.theirs then
			r.kept = nil
			Trailer.clear(r)
			if Facts.is_boat(c.model) then G.anchor(r.copy :: string, false) end -- an anchored boat may not let go
			G.remove(r.copy :: string)
			r.verify = { h = r.copy :: string, t = 0 }
		end
		return
	end
	if r.copy or r.trailer or r.trailer_job then Trailer.clear(r) end
	r.copy, r.theirs, r.kept = nil, false, nil
	-- the last one you used, gone all the same: the game puts it back where you left it, not always right on the space
	if Facts.used_last(c) and d < SPAWN_M and not Live.job and not Facts.is_craft(c.model) then
		r.search_t = (r.search_t or 0) - dt
		if (r.search_t :: number) <= 0 then
			r.search_t = 0.5
			local back = G.car_at(s[1], s[2], s[3], 10.0, c.model)
			if back and back ~= inside and G.pop_type(back) == 8 and not Books.claimed(back, c.id) and not G.game_registered(back) and not G.wrecked(back) then
				r.copy = back
				G.claim(back)
				G.not_stolen(back)
				if c.trailer then Trailer.request(c, r, back, "parked") end
				Live.say(Facts.car_title(c) .. ": the game put it back; that's the one we keep")
				return
			end
		end
	end
	-- a paid delivery that's due goes first: a long lot filling up would hold it for all its cars (2026-12-25)
	local dv = Live.delivery
	local due = dv ~= nil and dv.phase == "wait" and dv.t >= dv.eta
	if Parked.may_make(c, r, d, SPAWN_M, dt) and not r.stopped and not Live.job and not due then
		local boat = Facts.is_boat(c.model)
		local there = G.car_at(s[1], s[2], s[3], if Facts.is_craft(c.model) then FIND_M * 2 else FIND_M, c.model)
		if G.game_registered(there) then there = nil end -- the game's own registered car of that model: not ours
		if there and there ~= inside and not Books.claimed(there, c.id) and G.wrecked(there) then
			-- a wreck of it on the slot: removed once; if the game keeps it, the slot waits until the game clears it
			if r.wreck ~= there then
				r.wreck = there
				if c.eng ~= 0 or c.body ~= 0 then c.eng, c.body = 0, 0; Books.commit(Live.state :: Core.State) end
				G.remove(there)
				Live.say(Facts.car_title(c) .. ": a wreck of it was on its slot; fully damaged on the books, removing it")
			elseif not r.wreck_logged then
				r.wreck_logged = true
				Live.say(Facts.car_title(c) .. ": the game keeps the wreck; the slot waits until it's cleared")
			end
		elseif there and there ~= inside and not Books.claimed(there, c.id) then
			r.copy = there
			G.claim(there)
			if boat then G.settle(there, true) else r.frozen = true end -- it may have been left hanging there before a script reload
			if c.trailer then Trailer.request(c, r, there, "parked") end
			Live.say(Facts.car_title(c) .. ": still on its slot")
		elseif slot_clear(c, r, s, inside, d) then
			G.request_model(c.model)
			-- a boat goes on the water's surface as the game has it now
			local z = if boat then (G.water_z(s[1], s[2], s[3]) or s[3]) else s[3]
			Live.job = { id = c.id, phase = "load", t = 0, model = c.model, x = s[1], y = s[2], z = z, h = s[4] }
		end
	end
end

function Parked.go_home(c: Core.Car, r: Live.Run, why: string)
	Marks.drop_blip(r)
	Trailer.clear(r)
	r.held, r.fresh, r.gone_t, r.far = nil, nil, nil, nil
	Books.remember_pos(c.id, nil)
	c.state, c.used, c.pos = "parked", nil, nil
	r.car, r.other = nil, false
	Books.commit(Live.state :: Core.State)
	Live.say(Facts.car_title(c) .. " is back at " .. (if Live.LOTS[c.lot] then Live.LOTS[c.lot].name else c.lot) .. why)
end

return Parked
