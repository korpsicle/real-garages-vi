-- Real Garages VI (VISE Luau). Sunshine Storage & Registry: form the LLC, buy a lot, register vehicles there, and
-- they stay parked on its slots for real. Answers the Sunshine phone app (phone-kit) with "ssr.*" calls.
--
-- Where things live (docs/DESIGN.md, "Save safety"):
--   the ledger (LLC, lots, vehicles) -> the story save's VISE blob, so it reverts with the save (real_garages_core)
--   vehicle looks                    -> this script's vise.storage, append-only (real_garages_looks)
--   cars on the lot                  -> spawned while you're near, removed when you leave; never in the game's data
--
-- A registered vehicle is either
--   parked  on its slot at its lot. Near the lot we show it there; getting in takes it out.
--   out     in the world, and the game owns it (its "last car" system): we never delete it. It's back on its slot
--           once you've used another vehicle and it's gone from the world, or when you leave it on a free slot of
--           its lot (research/m0-lot.md).

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local LooksLib = require("real_garages_looks")
local Models = require("real_garages_models")
local Fees = require("real_garages_fees")
local G = require("real_garages_game")
local Messages = require("real_garages_messages")
-- The Field Tools (placing lots' spaces, replaying messages) are on only with lib/real_garages_dev.luau installed:
-- tools/install.ps1 -Dev puts it there; the release leaves it out.
local DEV = (pcall(require, "real_garages_dev"))
local GameUI = require("game_ui") -- VISE's: map styles of our own, so the lots show on the pause map

local BLOB = "Real Garages VI"
local VERSION = Data.version
local SPAWN_M, DESPAWN_M, PARK_M, FIND_M = 120.0, 180.0, 6.0, 2.5
local MODEL_WAIT_S, FIND_WAIT_S, LOOK_EVERY_S, VERIFY_S = 6.0, 3.0, 10.0, 1.0
-- An out car you've left behind (you used another vehicle, it's not your last car) is collected: moved back onto its
-- slot once you're this far from it and it's off screen. The game never clears a car a script created, and refuses
-- to delete one you've driven (2026-12-17), so the real car is moved, never deleted and copied.
local COLLECT_M, COLLECT_RETRY_S = 400.0, 30.0

local looks = LooksLib.new(vise.storage)
local LOTS = {}
for _, l in Data.lots do LOTS[l.id] = l end

-- The ledger of the loaded save, and its load generation (nil: no story save, or not readable).
local gen: number? = nil
local state: Core.State? = nil
local closed = "Load a story save to open Sunshine."

-- What we know about each registered car in this session (handles reset on every load and script reload).
type Run = { copy: string?, theirs: boolean, verify: { h: string, t: number }?, car: string?, other: boolean,
	look_t: number, stopped: boolean, collect_wait: number, seen_logged: boolean?, frozen: boolean?, blocked: string?, wreck: string?, wreck_logged: boolean?, heal: any?, guard_t: number?,
	made: string?, -- the copy this mod created (only that one may get the vehicle delete)
	held: boolean?, blip: number? }
local R: { [number]: Run } = {}
local job: any = nil -- one spawn at a time: { id, phase, t, model, x, y, z, h, deliver? }
-- One phone delivery at a time: { id, t, eta, phase = "wait" | "spawn", ring, rings, tries, paid }
local delivery: any = nil
local painting: { any } = {}
local notes: { string } = {}
local queued = {}

local function say(s: string)
	table.insert(notes, 1, s)
	if #notes > 6 then table.remove(notes) end
	vise.log("[real-garages] " .. s)
end

local function info(model: string): { string }?
	return Models[model]
end

local function title(model: string): string
	local m = info(model)
	return if m then m[2] else "Vehicle " .. string.sub(model, -6)
end

local function run(id: number): Run
	local r = R[id]
	if not r then
		r = { theirs = false, other = false, look_t = 0, stopped = false, collect_wait = 0 }
		R[id] = r
	end
	return r
end

-- Slots: the lot's data, or slots placed in game with the field tools (kept in vise.storage while testing).
local dev_slots = vise.storage.get("dev_slots")
if type(dev_slots) ~= "table" then dev_slots = {} end
-- Once, in 0.6.0: every space placed so far is in the data file now; the leftovers (the 10th Avenue Lot's old spaces,
-- the garage's spaces placed onto Vice Noveltease) showed as extra spaces.
if vise.storage.get("dev_slots_baked") ~= "0.6.0" then
	dev_slots = {}
	vise.storage.set("dev_slots", dev_slots)
	vise.storage.set("dev_slots_baked", "0.6.0")
	vise.log("[real-garages] placed spaces cleared: they're all in the data file now")
end

-- A lot's spaces: the data file's, then any placed with the field tool that aren't one of those already (within
-- 1 m), so placing adds to the lot instead of starting it over, and a placed space later copied into the data file
-- isn't counted twice.
local function slots(lot: any): { { number } }
	local dev = dev_slots[lot.id]
	if type(dev) ~= "table" or #dev == 0 then return lot.slots end
	local out = table.clone(lot.slots)
	local first = lot.slots[1]
	for _, p in dev do
		-- a placed space far from the lot (placed before its own lot existed) isn't this lot's
		local far = first and math.abs(p[1] - first[1]) + math.abs(p[2] - first[2]) > 2 * lot.radius
		local dup = far == true
		for _, q in lot.slots do
			if math.abs(p[1] - q[1]) < 1 and math.abs(p[2] - q[2]) < 1 and math.abs(p[3] - q[3]) < 2 then dup = true end
		end
		if not dup then table.insert(out, p) end
	end
	return out
end

local function slot_of(c: Core.Car): { number }?
	local lot = LOTS[c.lot]
	return if lot then slots(lot)[c.slot] else nil
end

-- What Marv's messages may ask about the game (real_garages_messages).
local function money(n: number): string
	local t = tostring(math.floor(n))
	while true do
		local k
		t, k = string.gsub(t, "^(%d+)(%d%d%d)", "%1,%2")
		if k == 0 then break end
	end
	return "$" .. t
end

local msg_ctx: Messages.Ctx = { lots = Data.lots, slots = function(lot) return #slots(lot) end, title = title,
	driver_price = money(Data.driver.price) }

-- Keeps a car's health in the ledger (in memory; written with the next commit). Near-perfect counts as undamaged.
local function note_health(c: Core.Car, h: string)
	local e, b = G.health(h)
	if not e then return end
	if (e :: number) >= 99 and (b :: number) >= 99 then c.eng, c.body = nil, nil else c.eng, c.body = e, b end
end

local function keep_set(): { [string]: boolean }
	local keep = {}
	if state then for _, c in (state :: Core.State).cars do if c.look then keep[c.look] = true end end end
	return keep
end

-- Every handle we hold, so one car is never claimed twice.
local function claimed(h: string, except: number?): boolean
	for id, r in R do
		if id ~= except and (r.copy == h or r.car == h) then return true end
	end
	return false
end

-- Writes the ledger into the save blob. The change counts only if this works.
local function commit(s: Core.State): (boolean, string?)
	if gen == nil then return false, closed end
	Core.make_room(s)
	local text = Core.encode(s)
	if #text > Core.MAX_BYTES then return false, "Sunshine's records are full." end
	local ok, why = vise.gameui.save_set(BLOB, gen, text)
	if not ok then return false, "Couldn't write Sunshine's records (" .. tostring(why) .. ")." end
	state = s
	return true, nil
end

-- Lets go of everything in the world: our copies are removed, game cars handed back.
local function drop_blip(r: Run)
	if r.blip then G.blip_remove(r.blip); r.blip = nil end
end

local last_hour: number? = nil -- the in-game hour last seen (tick_day)
local lot_blips: { [string]: { id: number, kind: string, ui: boolean? } } = {} -- map markers on the lots
local lot_blip_t = 0.0

local function forget_world()
	for _, r in R do
		drop_blip(r)
		if G.exists(r.copy) then
			if r.theirs then G.release(r.copy :: string) else G.remove(r.copy :: string) end
		end
		if G.exists(r.car) then G.release(r.car :: string) end
	end
	for _, b in lot_blips do
		if b.ui then pcall(GameUI.remove_blip, b.id) else G.blip_remove(b.id) end
	end
	lot_blips, lot_blip_t = {}, 0
	if job then G.model_done(job.model) end
	R, job, painting, delivery, last_hour = {}, nil, {}, nil, nil
end

-- Where each out car was last seen (vise.storage, not the save): after a script reload or a game load the handle is
-- gone, and a car a script created stays in the world, so it's looked for there before anything else.
local out_pos = vise.storage.get("out_pos")
if type(out_pos) ~= "table" then out_pos = {} end
local out_pos_t = 0

local function remember_pos(id: number, h: string?)
	local key = tostring(id)
	if h then
		local x, y, z = G.pos(h)
		out_pos[key] = { math.floor(x * 10) / 10, math.floor(y * 10) / 10, math.floor(z * 10) / 10 }
	else
		if out_pos[key] == nil then return end
		out_pos[key] = nil
	end
	vise.storage.set("out_pos", out_pos)
end

local last_gen: number? = nil -- the generation seen last, kept across a moment save_get can't answer

-- Marv's messages: when each due one arrives (seconds on `clock`), and no two within MSG_GAP_S of each other.
local MSG_GAP_S = 12
local clock, msg_check_t, next_msg_t = 0, 0, 0
local pending: { [string]: number } = {}

local function sync()
	local g, payload = vise.gameui.save_get(BLOB)
	if type(g) ~= "number" then
		gen = nil
		closed = "Load a story save to open Sunshine."
		return
	end
	if g == gen then return end
	-- a story save was loaded (or the script just started)
	forget_world()
	if last_gen ~= nil and g ~= last_gen then
		-- a load rebuilds the world: the cars we left out there are gone with it
		out_pos = {}
		vise.storage.set("out_pos", out_pos)
	end
	gen, last_gen = g, g
	local s, err = Core.decode(payload)
	if not s then
		state = nil
		closed = "Sunshine's records in this save can't be read: " .. tostring(err)
		say(closed)
		return
	end
	state = s
	pending, next_msg_t = {}, clock + MSG_GAP_S
	-- a ledger from before messages (the LLC formed with no msg records): what's already happened is filed as read,
	-- so a long-standing business isn't greeted by a burst of notices
	if s.llc and #s.msgs == 0 then
		local t = Core.copy(s)
		for _, d in Messages.due(t, msg_ctx) do
			if Core.add_msg(t, d.id, "r", d.param) then
				for _, id in Messages.settles(d.id, msg_ctx) do Core.add_msg(t, id, "s", nil) end
			end
		end
		local ok, why = commit(t)
		say(if ok then string.format("filed %d earlier message(s) from Marv as read", #t.msgs) else "couldn't file Marv's earlier messages: " .. tostring(why))
	end
	local owned = 0
	for _ in s.lots do owned += 1 end
	say(string.format("records loaded: %s, %d lot(s), %d vehicle(s)", if s.llc then "LLC formed" else "no LLC yet",
		owned, #s.cars))
end

-- Looks: a new car isn't ready on its first frame, so the look goes on again every 0.25 s until it all took.
local function paint(h: string, items: { number }, what: string)
	table.insert(painting, { h = h, items = items, what = what, t = 0, next = 0, tries = 0 })
end

local function tick_paint(dt: number)
	for i = #painting, 1, -1 do
		local p = painting[i]
		p.t += dt
		if not G.exists(p.h) then
			table.remove(painting, i)
		elseif p.t >= p.next then
			p.next, p.tries = p.t + 0.25, p.tries + 1
			local took, extra = G.apply_look(p.h, p.items)
			if (took == #p.items and extra == 0) or p.t > 5 then
				vise.log(string.format("[real-garages] %s: %d of %d parts took%s (%d tries, %.1f s)", p.what, took,
					#p.items, if extra > 0 then string.format(", %d extra", extra) else "", p.tries, p.t))
				table.remove(painting, i)
			end
		end
	end
end

-- Reads the car's look; stores it if it's new. Returns true if the car's look id changed.
local function update_look(c: Core.Car, h: string): boolean
	local id = looks.put(G.read_look(h), keep_set())
	if id == c.look then return false end
	c.look = id
	return true
end

-- The world ----------------------------------------------------------------------------------------------------

local slot_clear: (c: Core.Car, r: Run, s: { number }, inside: string?, d: number) -> boolean
local finish_delivery: (c: Core.Car, r: Run, v: string) -> ()
local drop_delivery: (why: string) -> ()
local spending: (s: Core.State) -> any

local function tick_spawn(dt: number)
	job.t += dt
	local c = state and Core.car(state :: Core.State, job.id)
	if not c or (c.state ~= "parked" and not job.deliver) then G.model_done(job.model); job = nil; return end
	local r = run(c.id)
	if job.phase == "load" then
		if not G.model_loaded(job.model) then
			if job.t > MODEL_WAIT_S then
				say(title(c.model) .. ": the model didn't load; not shown on the lot this time")
				r.stopped = true; G.model_done(job.model); job = nil
			end
			return
		end
		local how, why = G.create(job.model, job.x, job.y, job.z + 0.5, job.h)
		if how == "wait" then return end
		if how == "refused" then
			say(title(c.model) .. ": the game refused to create it (" .. tostring(why) .. ")")
			r.stopped = true; G.model_done(job.model); job = nil
			return
		end
		job.phase, job.t = "find", 0
	else
		local v = G.car_at(job.x, job.y, job.z, FIND_M, job.model)
		if v and not claimed(v) then
			local deliver = job.deliver
			G.claim(v)
			G.not_stolen(v)
			G.model_done(job.model)
			local items = if c.look then looks.get(c.look) else nil
			if items and #items > 0 then paint(v, items, title(c.model) .. (if deliver then " delivered" else " on its slot")) end
			job = nil
			if deliver then
				finish_delivery(c, r, v)
			else
				r.copy, r.theirs, r.made = v, false, v
				-- Saved health is put back later, step by step (tick_heal): set at once on a freshly made car it wrecked
				-- the car (a Patriot set to 66/58 read 100/100, then burned out, 2026-12-17).
				if c.eng or c.body then r.heal = { t = 0, step = 0 } end
			end
		elseif job.t > FIND_WAIT_S then
			if job.deliver then
				G.model_done(job.model); job = nil
				drop_delivery("the car was made but not found")
				return
			end
			say(title(c.model) .. ": created, but not found on its slot")
			r.stopped = true; G.model_done(job.model); job = nil
		end
	end
end

-- The game parks its own cars in the street's spaces, ours included. A street car (population type 6, or 8: one the
-- game placed, like a gang hangout's) on a slot, empty, not yours and not ours, is removed once it's off screen
-- (and not right beside you) or you're 120 m off, so nothing vanishes in front of you; until then the car waits. Anything else on the slot (a car you've driven, a mission's, a spawner's)
-- is left alone and the car isn't shown there.
local CLEAR_NEAR_M, CLEAR_FAR_M = 10.0, 120.0

slot_clear = function(c: Core.Car, r: Run, s: { number }, inside: string?, d: number): boolean
	-- never a car made on top of you: the game's nearest-car search skips the one you're in, so that's checked here
	local px, py, pz = G.pos(if inside then inside else G.me())
	if G.dist(px, py, pz, s[1], s[2], s[3]) < 5.0 then
		local key = "you"
		if r.blocked ~= key then
			r.blocked = key
			say(string.format("%s: you're on slot %d; it's shown once you've moved off", title(c.model), c.slot))
		end
		return false
	end
	local v = G.any_car_at(s[1], s[2], s[3], FIND_M)
	if not v or claimed(v) then
		r.blocked = nil
		return true
	end
	local what = title(G.model(v))
	local pop = G.pop_type(v)
	-- 6: a street car; 8: one the game parks itself (an Impaler at the 10th Avenue Lot's gang house, 2026-12-17)
	local ambient = (pop == 6 or pop == 8) and G.driver_free(v) and v ~= inside and v ~= G.last_vehicle()
	-- gone where you can't see it go: off screen and not right beside you, or far enough off that it's a dot
	if ambient and ((d > CLEAR_NEAR_M and not G.on_screen(v)) or d > CLEAR_FAR_M) then
		G.remove(v)
		say(string.format("cleared a parked %s off %s, slot %d", what, LOTS[c.lot].name, c.slot))
		r.blocked = nil
		return false -- placed on the next tick, once it's gone
	end
	local why = if ambient then "waits till you look away" else string.format("left alone (type %d)", pop)
	local key = tostring(v) .. why
	if r.blocked ~= key then
		r.blocked = key
		say(string.format("%s: slot %d is taken by a %s; it %s", title(c.model), c.slot, what, why))
	end
	return false
end

-- Puts a parked copy's saved body health back once it has stood a few seconds (it reads back after a moment: 58%
-- set, 100 at once, 54 later), then checks the car is still whole. Engine health is not put back (see step 1). A step that wrecks the car is logged and not tried again
-- this session, for any car. Each copy gets one try.
local HEAL_WAIT_S = 3.0
local heal_broken: { [string]: boolean } = {}

local function tick_heal(c: Core.Car, r: Run, dt: number)
	local hl = r.heal
	local v = r.copy
	if not hl or not G.exists(v) then r.heal = nil; return end
	hl.t += dt
	if hl.t < HEAL_WAIT_S then return end
	hl.t = 0
	local h = v :: string
	if hl.step > 0 and G.wrecked(h) then
		local part = if hl.step == 1 then "engine" else "body"
		heal_broken[part] = true
		r.heal = nil
		say(string.format("%s: putting its %s health back wrecked it; not done again this session", title(c.model), part))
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
		say(string.format("%s: body health %d%% put back (reads %s)", title(c.model), c.body, tostring(b)))
	else
		r.heal = nil
		local e, b = G.health(h)
		say(string.format("%s: health back on, still whole (reads %s/%s)", title(c.model), tostring(e), tostring(b)))
	end
end

local function tick_parked(c: Core.Car, r: Run, inside: string?, px: number, py: number, pz: number, dt: number)
	-- you got into it: it's out, an ordinary game car from now on
	if inside and r.copy == inside then
		G.release(inside)
		r.car, r.copy, r.other, r.look_t = inside, nil, false, 0
		c.state = "out"
		commit(state :: Core.State)
		say(title(c.model) .. " taken out of the lot")
		return
	end
	local s = slot_of(c)
	if not s then return end
	local d = G.dist(px, py, pz, s[1], s[2], s[3])
	if r.verify then
		r.verify.t += dt
		if r.verify.t > VERIFY_S then
			-- a delete doesn't always take the first time (the same cars went and stayed on different days): tried
			-- again, three times in all, before the car is left to the game
			r.verify.tries = (r.verify.tries or 1)
			if G.exists(r.verify.h) and r.verify.tries < 3 and G.last_vehicle() ~= r.verify.h then
				r.verify.tries += 1
				r.verify.t = 0
				-- a copy we made: the vehicle delete (never on a car the game made: that crashes it)
				if r.made == r.verify.h then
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
				local why = if G.last_vehicle() == r.verify.h then "it's your last car" else "the game won't let it be removed"
				say(title(c.model) .. ": you left; it stays on the slot (" .. why .. ") until the game clears it")
			else
				r.copy = nil
				say(title(c.model) .. ": you left; put away until you're back" ..
					(if (r.verify.tries or 1) > 1 then string.format(" (took %d tries%s)", r.verify.tries,
						if r.verify.own then ", the vehicle delete" else "") else ""))
			end
			r.verify = nil
		end
		return
	end
	if r.heal and not r.verify then tick_heal(c, r, dt) end
	if G.exists(r.copy) and G.wrecked(r.copy :: string) then
		if r.heal and r.heal.step > 0 then
			local part = if r.heal.step == 1 then "engine" else "body"
			heal_broken[part] = true
			say(string.format("%s: putting its %s health back wrecked it; not done again this session", title(c.model), part))
			r.heal = nil
		end
		-- burnt out or blown up on its space: a wreck isn't kept. Fully damaged on the books, and a fresh copy takes
		-- its place (a delivery brings it back fixed, at the full repair cost or a free run).
		c.eng, c.body = 0, 0
		commit(state :: Core.State)
		say(title(c.model) .. " was wrecked on its slot; fully damaged on the books, not shown again this session")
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
			local o = G.game_car_at(s[1], s[2], s[3], FIND_M + 1.0)
			if o and o ~= r.copy and o ~= inside and o ~= G.last_vehicle() and not claimed(o) then
				local pop = G.pop_type(o)
				if (pop == 6 or pop == 8) and G.driver_free(o) then
					if (d > CLEAR_NEAR_M and not G.on_screen(o)) or d > CLEAR_FAR_M then
						G.remove(o)
						say(string.format("cleared a %s that turned up on top of the %s at %s", title(G.model(o)),
							title(c.model), LOTS[c.lot].name))
					elseif r.blocked ~= "on" .. tostring(o) then
						r.blocked = "on" .. tostring(o)
						say(string.format("a %s turned up on top of the %s; cleared once you look away", title(G.model(o)), title(c.model)))
					end
				end
			end
		end
	end
	if G.exists(r.copy) and r.frozen and d < SPAWN_M then
		-- collected from far away: frozen on the slot until the ground around it was loaded
		r.frozen = false
		G.settle(r.copy :: string)
	end
	if G.exists(r.copy) then
		if d > DESPAWN_M and not r.theirs then
			G.remove(r.copy :: string)
			r.verify = { h = r.copy :: string, t = 0 }
		end
		return
	end
	r.copy, r.theirs = nil, false
	if d < SPAWN_M and not r.stopped and not job then
		local there = G.car_at(s[1], s[2], s[3], FIND_M, c.model)
		if there and there ~= inside and not claimed(there, c.id) and G.wrecked(there) then
			-- a wreck of it on the slot: removed once; if the game keeps it, the slot waits until the game clears it
			if r.wreck ~= there then
				r.wreck = there
				if c.eng ~= 0 or c.body ~= 0 then c.eng, c.body = 0, 0; commit(state :: Core.State) end
				G.remove(there)
				say(title(c.model) .. ": a wreck of it was on its slot; fully damaged on the books, removing it")
			elseif not r.wreck_logged then
				r.wreck_logged = true
				say(title(c.model) .. ": the game keeps the wreck; the slot waits until it's cleared")
			end
		elseif there and there ~= inside and not claimed(there, c.id) then
			r.copy = there
			G.claim(there)
			G.settle(there) -- it may have been frozen there by a collection before a script reload
			say(title(c.model) .. ": still on its slot")
		elseif slot_clear(c, r, s, inside, d) then
			G.request_model(c.model)
			job = { id = c.id, phase = "load", t = 0, model = c.model, x = s[1], y = s[2], z = s[3], h = s[4] }
		end
	end
end

local function go_home(c: Core.Car, r: Run, why: string)
	drop_blip(r)
	r.held = nil
	remember_pos(c.id, nil)
	c.state = "parked"
	r.car, r.other = nil, false
	commit(state :: Core.State)
	say(title(c.model) .. " is back at " .. (if LOTS[c.lot] then LOTS[c.lot].name else c.lot) .. why)
end

local function tick_out(c: Core.Car, r: Run, inside: string?, dt: number)
	r.collect_wait = math.max(0, r.collect_wait - dt)
	-- which car is it: the one we know, the one where it was last seen, or (after the game recreated it) your last
	-- car, if it's this model
	local was = out_pos[tostring(c.id)]
	if not G.exists(r.car) then
		r.car = nil
		if was then
			local v = G.car_at(was[1], was[2], was[3], 10.0, c.model)
			if v and not claimed(v, c.id) then
				r.car = v
				if inside and inside ~= v then r.other = true end
				say(title(c.model) .. ": found where you left it")
			end
		end
		local last = G.last_vehicle()
		if not r.car and not r.other and last and G.model(last) == c.model and not claimed(last, c.id) then
			r.car = last
		end
	end
	-- a delivered car is held (a mission car, with its map marker) until you get in; then it's an ordinary out car
	if r.held then
		if inside and inside == r.car then
			G.release(inside)
			r.held = nil
			drop_blip(r)
			say(title(c.model) .. " picked up")
		elseif not G.exists(r.car) then
			r.held = nil
			drop_blip(r)
		end
	end
	if inside then
		-- a mod shop's repair swaps in a new car of the same model: that one is ours now
		if inside ~= r.car and G.model(inside) == c.model and not claimed(inside, c.id) and not G.exists(r.car) then
			r.car = inside
			r.look_t = LOOK_EVERY_S
		end
		if inside == r.car then
			r.other = false
			r.look_t += dt
			if r.look_t >= LOOK_EVERY_S then
				r.look_t = 0
				if update_look(c, inside) then commit(state :: Core.State) end
			end
		else
			if not r.other then say(title(c.model) .. ": you're using another vehicle; Sunshine collects it once you're a quarter mile away") end
			r.other = true
		end
	end
	if G.exists(r.car) then
		local h = r.car :: string
		out_pos_t += dt
		if out_pos_t > 2 or not was then
			out_pos_t = 0
			remember_pos(c.id, h)
			note_health(c, h)
			if r.blip then local x, y, z = G.pos(h); G.blip_move(r.blip, x, y, z) end
		end
		if r.other and inside ~= h and r.collect_wait <= 0 and G.last_vehicle() ~= h then
			local px, py, pz = G.pos(G.me())
			local cx, cy, cz = G.pos(h)
			local seen = G.N("ENTITY::IS_ENTITY_ON_SCREEN", "h->b", h) == true
			local far = G.dist(px, py, pz, cx, cy, cz) > COLLECT_M
			if far and seen and not r.seen_logged then
				r.seen_logged = true
				say(title(c.model) .. ": far away but the game says it's on screen; waiting until it isn't")
			end
			local s = slot_of(c)
			if far and not seen and s then
				note_health(c, h)
				G.move(h, s[1], s[2], s[3], s[4])
				local mx, my, mz = G.pos(h)
				if G.dist(mx, my, mz, s[1], s[2], s[3]) < 3 then
					r.copy, r.theirs, r.frozen, r.stopped = h, true, true, false
					go_home(c, r, " (collected where you left it)")
				else
					r.collect_wait = COLLECT_RETRY_S
					say(title(c.model) .. ": couldn't move it back to its slot; trying again in 30 s")
				end
				return
			end
		end
		if inside then return end
		-- left on a free slot of its lot: parked there, as it is
		local lot = LOTS[c.lot]
		if not lot then return end
		local cx, cy, cz = G.pos(r.car :: string)
		local best, best_d = nil, PARK_M
		for i, s in slots(lot) do
			local owner = Core.slot_owner(state :: Core.State, c.lot, i)
			local d = G.dist(cx, cy, cz, s[1], s[2], s[3])
			if d < best_d and (owner == nil or owner.id == c.id) then best, best_d = i, d end
		end
		if best then
			local h = r.car :: string
			c.slot, c.state = best, "parked"
			remember_pos(c.id, nil)
			r.copy, r.car, r.theirs, r.stopped = h, nil, false, false
			G.claim(h)
			update_look(c, h)
			note_health(c, h)
			commit(state :: Core.State)
			say(string.format("%s parked at %s, slot %d (engine %d%%, body %d%%)", title(c.model), lot.name, best,
				c.eng or 100, c.body or 100))
		end
		return
	end
	-- gone from the world after you used another vehicle. Where it was left is only checked from nearby: from far away
	-- the search may not see it, so it stays out until you pass by (or it's collected the next time it's found).
	if r.other then
		if was then
			local px, py, pz = G.pos(G.me())
			if G.dist(px, py, pz, was[1], was[2], was[3]) > 300 then return end
		end
		go_home(c, r, "")
	end
	-- else: still your last car, out of sight; the game brings it back when it's needed
end

-- Pictures for the notices (Marv's monogram, Sunshine's logo), loaded once a session (false: the game couldn't
-- take it; cards go without).
local pics: { [string]: string | boolean } = {}

local function card(who: string, pic: string, line: string)
	if type(vise.gameui) ~= "table" or not vise.gameui.available() then return end
	if pics[pic] == nil then
		local key, why = vise.gameui.picture_load("phone_kit/apps/sunshine/" .. pic .. ".png", "ssr_" .. pic)
		pics[pic] = if type(key) == "string" then key else false
		if not pics[pic] then vise.log("[real-garages] picture " .. pic .. " didn't load: " .. tostring(why)) end
	end
	local key = pics[pic]
	local id, err = vise.gameui.notice("card", who, line, if type(key) == "string" then key else nil, 8)
	if type(id) ~= "number" then
		vise.log("[real-garages] card notice refused (" .. tostring(err) .. "), sending a tip")
		vise.gameui.notice("tip", "", who .. ": " .. line, nil, 8)
	end
end

local function notice(line: string) card(Messages.from.name, "marv", line) end
local function sunshine(line: string) card("Sunshine Storage & Registry", "sunshine", line) end

local function deliver(d: any)
	local s = state :: Core.State
	local t = Core.copy(s)
	if not Core.add_msg(t, d.id, "u", d.param) then return end
	for _, id in Messages.settles(d.id, msg_ctx) do Core.add_msg(t, id, "s", nil) end
	local ok, why = commit(t)
	if not ok then
		say("couldn't file Marv's message: " .. tostring(why))
		return
	end
	local m = Messages.render(Core.msg(t, d.id) :: Core.Msg, msg_ctx)
	say("message from Marv: " .. d.id)
	if m then notice(m.preview) end
end

local function tick_messages()
	if clock < msg_check_t or not state then return end
	msg_check_t = clock + 1
	local due = Messages.due(state :: Core.State, msg_ctx)
	local now_due = {}
	for _, d in due do
		now_due[d.id] = true
		if pending[d.id] == nil then pending[d.id] = clock + d.delay end
	end
	for id in pending do if not now_due[id] then pending[id] = nil end end
	if clock < next_msg_t then return end
	for _, d in due do
		if clock >= pending[d.id] then
			pending[d.id] = nil
			next_msg_t = clock + MSG_GAP_S
			deliver(d)
			return
		end
	end
end

-- Phone delivery ---------------------------------------------------------------------------------------------
-- After the wait, a spot is searched ring by ring (one ring a tick), from min_m out to max_m. The real car is used
-- when there is one (the copy on its slot, or the car where you left it): moved, never copied. Only a car that's
-- nowhere in the world is made new, with its look.

drop_delivery = function(why: string)
	local dv = delivery
	delivery = nil
	if not dv then return end
	local c = state and Core.car(state :: Core.State, dv.id)
	local what = if c then title(c.model) else "the vehicle"
	if dv.paid and dv.paid > 0 then
		G.refund(dv.paid)
		if state then
			local t = Core.copy(state :: Core.State)
			Core.charge(t, "delivery", -(dv.fee_delivery or 0), what, dv.id)
			Core.charge(t, "repair", -(dv.fee_repair or 0), what, dv.id)
			commit(t)
		end
	end
	if dv.free and state and (state :: Core.State).runs > 0 then
		local t = Core.copy(state :: Core.State)
		t.runs -= 1
		commit(t)
	end
	say("delivery of the " .. what .. " called off: " .. why)
	sunshine("We couldn't deliver your " .. what .. ": " .. why .. ".")
end

finish_delivery = function(c: Core.Car, r: Run, v: string)
	local dv = delivery
	delivery = nil
	local fixed = (c.eng or c.body) ~= nil
	G.repair(v)
	c.eng, c.body = nil, nil
	c.state = "out"
	r.car, r.copy, r.other, r.theirs, r.frozen, r.held, r.collect_wait, r.verify = v, nil, false, false, nil, true, 0, nil
	G.claim(v)
	G.not_stolen(v)
	remember_pos(c.id, v)
	commit(state :: Core.State)
	local x, y, z = G.pos(v)
	drop_blip(r)
	r.blip = G.blip_add(Data.delivery.blip_style, x, y, z)
	say(string.format("%s delivered (%s%s)", title(c.model), if r.blip then "marked on the map" else "no map marker",
		if fixed then ", repaired" else ""))
	local who = if dv and dv.free then Data.driver.name .. " brought" else "Your"
	local what = if who == "Your" then "Your " .. title(c.model) .. " is here" else who .. " your " .. title(c.model)
	sunshine(what .. (if fixed then ", fixed up" else "") .. ". It's marked on your map.")
end

local function tick_delivery(dt: number, inside: string?)
	local dv = delivery
	local c = state and Core.car(state :: Core.State, dv.id)
	if not c then delivery = nil; return end
	local r = run(c.id)
	dv.t += dt
	if dv.phase ~= "wait" or dv.t < dv.eta then return end
	if inside and r.car == inside then delivery = nil; return end -- you got to it first
	local me = G.me()
	local px, py, pz = G.pos(me)
	local x, y, z, h = G.delivery_spot(px, py, pz, G.heading(inside or me), dv.rings[dv.ring])
	if not x then
		dv.ring += 1
		if dv.ring > #dv.rings then
			dv.ring, dv.tries = 1, dv.tries + 1
			if dv.tries >= 3 then return drop_delivery("there's no road near you we could use") end
			dv.eta = dv.t + 5 -- try again in a moment: you may be moving
		end
		return
	end
	local v = nil
	if c.state == "parked" and G.exists(r.copy) then v = r.copy
	elseif c.state == "out" and G.exists(r.car) then v = r.car end
	if v then
		G.move(v :: string, x :: number, y :: number, z :: number, h :: number)
		G.settle(v :: string)
		finish_delivery(c, r, v :: string)
	elseif not job then
		G.request_model(c.model)
		job = { id = c.id, phase = "load", t = 0, model = c.model, x = x, y = y, z = z, h = h, deliver = true }
		dv.phase = "spawn"
	end
	-- else the spawn queue is busy with a lot car: tried again next tick
end

-- Where a registered car is now, for the delivery price: its space, or where it was last seen.
local function car_pos(c: Core.Car): (number?, number?, number?)
	local r = R[c.id]
	if c.state == "out" then
		if r and G.exists(r.car) then return G.pos(r.car :: string) end
		local was = out_pos[tostring(c.id)]
		if was then return was[1], was[2], was[3] end
	end
	local sl = slot_of(c)
	if sl then return sl[1], sl[2], sl[3] end
	return nil, nil, nil
end

-- What delivering a car costs now: { total, delivery, repair, free, miles, damage (0-100) }.
local function quote(s: Core.State, c: Core.Car): any
	local px, py, pz = G.pos(G.me())
	local cx, cy, cz = car_pos(c)
	local miles = if cx then G.dist(px, py, pz, cx, cy :: number, cz :: number) / 1609.344 else 1
	local fee = Core.fee(Data, info(c.model), c.model, Fees) or 0
	local total, d, rp, free = Core.delivery_cost(s, c, Data, fee, miles)
	return { total = total, delivery = d, repair = rp, free = free, miles = math.floor(miles * 10 + 0.5) / 10,
		damage = math.floor(Core.damage(c) * 100 + 0.5) }
end

-- In-game days, for the driver's free runs: a new day when the clock runs back past midnight (by 12 hours or more,
-- so a loaded save that's earlier in the day doesn't count; last_hour is cleared on load).
local function tick_day()
	local hr = G.clock_hour()
	if not hr or not state then return end
	if last_hour and (hr :: number) < (last_hour :: number) and (last_hour :: number) - (hr :: number) >= 12 then
		local s = state :: Core.State
		if s.runs > 0 then
			local t = Core.copy(s)
			t.day += 1
			t.runs = 0
			commit(t)
			say(Data.driver.name .. "'s free runs are back for the new day")
		else
			s.day += 1
		end
	end
	last_hour = hr
end

-- The lots' map markers, checked every 2 s: your lots, and lots for sale once you have an LLC, at the middle of the
-- lot's spaces, named. The game's garage and property styles are short-range (on the radar near by, never on the
-- pause map), so the markers use styles of our own, parented to Data.blips.parent (garage, for its filter row; the
-- safehouse parent is known to show on the pause map, VISE docs/ui/map.md): with the Sunshine logo as the icon where VISE can make one, else the safehouse house in
-- Sunshine colours. Without those (an older VISE), the plain styles in Data.blips.
local SAFEHOUSE = 0xFA79D23F
local lot_styles: { [string]: number }? = nil

local function make_lot_styles(): { [string]: number }
	local out = {}
	local sprite, swhy = nil, nil
	local oks, a, b = pcall(GameUI.map.sprite, "ssr_lot", { image = "phone_kit/apps/sunshine/sunshine.png" })
	if oks then sprite, swhy = a, b else swhy = a end
	if not sprite then say("map icon: the Sunshine logo couldn't be made (" .. tostring(swhy) .. "); using the house icon") end
	local looks = {
		owned = { parent = Data.blips.parent or SAFEHOUSE, sprite = sprite, sprite_color = if sprite then nil else 0xF47B20, frame_color = 0x1E1B3A },
		for_sale = { parent = Data.blips.parent or SAFEHOUSE, sprite = sprite, sprite_color = if sprite then nil else 0xFFFFFF, frame_color = 0xE0457B },
	}
	for kind, opts in looks do
		local okk, style, why = pcall(GameUI.map.style, "ssr_lot_" .. kind, opts)
		if okk and type(style) == "number" then
			out[kind] = style
		else
			say("map style " .. kind .. " not made (" .. tostring(if okk then why else style) .. "); the game's own is used")
		end
	end
	return out
end

local function lot_blip_add(kind: string, name: string, x: number, y: number, z: number): (number?, boolean)
	if not lot_styles then lot_styles = make_lot_styles() end
	local style = (lot_styles :: { [string]: number })[kind]
	if style then
		local ok, id = pcall(GameUI.blip, { coords = { x = x, y = y, z = z }, style = style,
			text = if kind == "owned" then name else name .. " (for sale)" })
		if ok and type(id) == "number" then return id, true end
	end
	local plain = (Data.blips :: any)[kind]
	if not plain then return nil, false end
	return G.blip_add(plain, x, y, z), false
end

-- The game's parked-car generators are off over the spaces of your lots (a box around them, 4 m out, 3 m down,
-- 6 m up), set again every 10 s while you're within 400 m, and back on for a lot you no longer own and on unload.
local GEN_PAD_M, GEN_NEAR_M = 4.0, 400.0
local gens_off: { [string]: boolean } = {}
local gens_t = 0.0

local function lot_box(lot: any): ...number
	local sl = slots(lot)
	if #sl == 0 then return end
	local x1, y1, z1, x2, y2, z2 = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	for _, p in sl do
		x1, y1, z1 = math.min(x1, p[1]), math.min(y1, p[2]), math.min(z1, p[3])
		x2, y2, z2 = math.max(x2, p[1]), math.max(y2, p[2]), math.max(z2, p[3])
	end
	return x1 - GEN_PAD_M, y1 - GEN_PAD_M, z1 - 3, x2 + GEN_PAD_M, y2 + GEN_PAD_M, z2 + 6
end

local function tick_generators(dt: number)
	gens_t -= dt
	if gens_t > 0 or not state then return end
	gens_t = 10
	local s = state :: Core.State
	local px, py, pz = G.pos(G.me())
	for _, lot in Data.lots do
		local b = { lot_box(lot) }
		if #b == 6 then
			if s.lots[lot.id] then
				local cx, cy, cz = (b[1] + b[4]) / 2, (b[2] + b[5]) / 2, (b[3] + b[6]) / 2
				if G.dist(px, py, pz, cx, cy, cz) < GEN_NEAR_M then
					local ok = G.generators(b[1], b[2], b[3], b[4], b[5], b[6], false)
					if not gens_off[lot.id] then
						say(if ok then "street parking turned off on " .. lot.name .. "'s spaces" else "couldn't turn off street parking on " .. lot.name)
					end
					gens_off[lot.id] = ok
				end
			elseif gens_off[lot.id] then
				G.generators(b[1], b[2], b[3], b[4], b[5], b[6], true)
				gens_off[lot.id] = nil
			end
		end
	end
end

local function generators_back_on()
	for _, lot in Data.lots do
		if gens_off[lot.id] then
			local b = { lot_box(lot) }
			if #b == 6 then G.generators(b[1], b[2], b[3], b[4], b[5], b[6], true) end
		end
	end
	gens_off, gens_t = {}, 0
end

local function tick_lot_blips(dt: number)
	lot_blip_t -= dt
	if lot_blip_t > 0 or not state then return end
	lot_blip_t = 2
	local s = state :: Core.State
	for _, lot in Data.lots do
		local want = if s.lots[lot.id] then "owned" elseif s.llc then "for_sale" else nil
		local have = lot_blips[lot.id]
		if have and have.kind ~= want then
			if have.ui then pcall(GameUI.remove_blip, have.id) else G.blip_remove(have.id) end
			lot_blips[lot.id], have = nil, nil
		end
		local sl = slots(lot)
		if want and not have and #sl > 0 then
			local x, y, z = 0, 0, 0
			for _, p in sl do x += p[1]; y += p[2]; z += p[3] end
			local id, ui = lot_blip_add(want, lot.name, x / #sl, y / #sl, z / #sl)
			lot_blips[lot.id] = { id = id or 0, kind = want, ui = ui } -- 0: refused, not tried again this session
			say(if id then string.format("map marker on %s (%s, %s)", lot.name, if want == "owned" then "yours" else "for sale",
				if ui then "our style" else "the game's style") else "the game refused a map marker for " .. lot.name)
		end
	end
end

local function feet(m: number): string
	local mi = m / 1609.344
	return if mi < 0.1 then string.format("%d ft", math.floor(m * 3.28084 / 10 + 0.5) * 10) else string.format("%.1f mi", mi)
end

local function tick_world(dt: number)
	if not state then return end
	local s = state :: Core.State
	local px, py, pz = G.pos(G.me())
	local inside = G.current_vehicle()
	if #painting > 0 then tick_paint(dt) end
	for _, c in table.clone(s.cars) do
		local r = run(c.id)
		if c.state == "parked" then tick_parked(c, r, inside, px, py, pz, dt) else tick_out(c, r, inside, dt) end
	end
	tick_day()
	tick_lot_blips(dt)
	tick_generators(dt)
	if delivery then tick_delivery(dt, inside) end
	if job then tick_spawn(dt) end
end

-- The app's calls ------------------------------------------------------------------------------------------------

local function reply(id, ok, v)
	vise.events.emit("phone_kit.reply", { id = id, ok = ok, v = v })
end

local function lot_here(): (any?, number?)
	local px, py, pz = G.pos(G.me())
	local best, best_d = nil, nil
	for _, lot in Data.lots do
		local s = slots(lot)[1]
		if s then
			local d = G.dist(px, py, pz, s[1], s[2], s[3])
			if best_d == nil or d < best_d then best, best_d = lot, d end
		end
	end
	return best, best_d
end

-- The vehicle you're in, and whether and where it can be registered.
local function current_offer(s: Core.State): any
	local v = G.current_vehicle()
	if not v then return nil end
	local model = G.model(v)
	local o: any = { title = title(model), category = if info(model) then (info(model) :: any)[3] else "Unknown" }
	for id, r in R do
		if r.car == v or r.copy == v then
			o.registered = id
			return o
		end
	end
	local fee, exact = Core.fee(Data, info(model), model, Fees)
	o.fee = fee
	if not fee then o.why = exact; return o end
	o.off_books = exact == "off_books"
	o.estimate = exact == false
	o.model = if info(model) then (info(model) :: any)[1] else model
	local lot, d = lot_here()
	if not (lot and s.lots[lot.id] and (d :: number) <= lot.radius) then
		o.why = "Drive it to one of your Sunshine lots to register it."
		return o
	end
	o.lot = lot.name
	if not Core.free_slot(s, lot.id, #slots(lot)) then o.why = lot.name .. " is full."; return o end
	o.ok = true
	return o
end

local function status(): any
	if not state then return { open = false, why = closed, version = VERSION } end
	local s = state :: Core.State
	local px, py, pz = G.pos(G.me())
	local inside = G.current_vehicle()
	local lots = {}
	for _, lot in Data.lots do
		local first = slots(lot)[1]
		table.insert(lots, {
			id = lot.id, name = lot.name, area = lot.area, blurb = lot.blurb, price = lot.price,
			owned = s.lots[lot.id] == true, slots = #slots(lot),
			used = Core.used_slots(s, lot.id),
			distance = if first then math.floor(G.dist(px, py, pz, first[1], first[2], first[3])) else nil,
		})
	end
	local cars = {}
	for _, c in s.cars do
		local r = R[c.id]
		local lot = LOTS[c.lot]
		-- `where` is the detailed line (field tools); `state` and `away` are for the app's own wording:
		-- parked, with_you (you're in it), out (left somewhere, `away` m from you if known), home (on its way back)
		local where, st, away
		if c.state == "parked" then
			st = "parked"
			where = string.format("Parked at %s, slot %d", if lot then lot.name else c.lot, c.slot)
		elseif r and inside and r.car == inside then
			st = "with_you"
			where = "Out with you"
		elseif r and G.exists(r.car) then
			-- what the script sees: it goes home once the game clears it, after you've used another vehicle
			local cx, cy, cz = G.pos(r.car :: string)
			local last = G.last_vehicle()
			st, away = "out", math.floor(G.dist(px, py, pz, cx, cy, cz))
			where = string.format("Out · left %d m from you%s%s", away,
				if last == r.car then " · still your last car" else "",
				if r.other then " · you've used another vehicle" else " · waiting for you to use another vehicle")
		else
			local was = out_pos[tostring(c.id)]
			if was then
				st, away = "out", math.floor(G.dist(px, py, pz, was[1], was[2], was[3]))
				where = string.format("Out · left %d m from you", away)
			elseif r and r.other then
				st, where = "home", "Out · on its way home"
			else
				st, where = "out", "Out · not seen since (your last car?)"
			end
		end
		if r and r.held and st == "out" then st = "delivered" end
		local coming = if delivery and delivery.id == c.id then math.max(0, math.ceil(delivery.eta - delivery.t)) else nil
		local sl = slot_of(c)
		table.insert(cars, {
			id = c.id, title = title(c.model), category = if info(c.model) then (info(c.model) :: any)[3] else "",
			where = where, parked = c.state == "parked", state = st, away = away, coming = coming,
			lot = c.lot, lot_name = if lot then lot.name else c.lot, slot = c.slot,
			distance = if sl then math.floor(G.dist(px, py, pz, sl[1], sl[2], sl[3])) else nil,
			quote = quote(s, c), spent = s.cost[c.id] or 0,
		})
	end
	local msgs, unread = {}, 0
	for _, rec in s.msgs do
		local m = if rec.read ~= "s" then Messages.render(rec, msg_ctx) else nil
		if m then
			table.insert(msgs, m)
			if not m.read then unread += 1 end
		end
	end
	return {
		open = true, version = VERSION, llc = s.llc, llc_fee = Data.llc_fee, bank = G.bank(),
		lots = lots, cars = cars, current = if s.llc then current_offer(s) else nil, notes = notes,
		from = Messages.from, messages = msgs, unread = unread,
		spending = spending(s), dev = DEV,
		driver = { name = Data.driver.name, hired = s.driver, price = Data.driver.price, per_day = Data.driver.free_per_day,
			left = math.max(0, Data.driver.free_per_day - s.runs), offered = Core.msg(s, "driver") ~= nil },
	}
end

-- What the company has spent, for the app's Spending page: totals by kind (all time), and the recent payments,
-- newest first, with how many in-game days ago each was.
local SPEND_KINDS = { { "reg", "Registrations" }, { "delivery", "Deliveries" }, { "repair", "Repairs" },
	{ "lot", "Lots" }, { "driver", "Staff" }, { "llc", "LLC" } }
spending = function(s: Core.State): any
	local kinds, total = {}, 0
	for _, k in SPEND_KINDS do
		local v = s.paid[k[1]] or 0
		total += v
		table.insert(kinds, { id = k[1], name = k[2], amount = v })
	end
	local recent = {}
	for i = #s.tx, 1, -1 do
		local t = s.tx[i]
		table.insert(recent, { kind = t.kind, amount = t.amount, what = t.what, ago = math.max(0, s.day - t.day) })
	end
	return { total = total, kinds = kinds, recent = recent }
end

-- Pays a fee for a change already written to the ledger; puts the ledger back if the payment fails.
local function pay_for(before: Core.State, after: Core.State, amount: number): (boolean, string?)
	local ok, why = commit(after)
	if not ok then return false, why end
	local paid, pwhy = G.pay(amount)
	if not paid then
		commit(before)
		return false, pwhy
	end
	return true, nil
end

-- The app asks for its status every 1.5 s while it's open: that's how we know it's on screen (for the right stick).
local app_seen_t = -100.0

local function handle(c: any): (boolean, any)
	local fn = c.fn
	if fn == "ssr.status" then
		app_seen_t = vise.time.clock()
		return true, status()
	end
	if not state then return false, closed end
	if string.sub(fn, 1, 8) == "ssr.dev_" and not DEV then return false, "The Field Tools aren't installed." end
	local s = state :: Core.State
	if fn == "ssr.form_llc" then
		if s.llc then return false, "Your LLC is already formed." end
		local t = Core.copy(s)
		t.llc = true
		Core.charge(t, "llc", Data.llc_fee, "Sunshine Storage & Registry LLC")
		local ok, why = pay_for(s, t, Data.llc_fee)
		if not ok then return false, why end
		say("Sunshine Storage & Registry LLC formed")
	elseif fn == "ssr.buy_lot" then
		local lot = LOTS[tostring(c.args and c.args[1])]
		if not s.llc then return false, "Form your LLC first." end
		if not lot then return false, "No such lot." end
		if s.lots[lot.id] then return false, "You already own " .. lot.name .. "." end
		local t = Core.copy(s)
		t.lots[lot.id] = true
		Core.charge(t, "lot", lot.price, lot.name)
		local ok, why = pay_for(s, t, lot.price)
		if not ok then return false, why end
		say("bought " .. lot.name)
	elseif fn == "ssr.register" then
		if not s.llc then return false, "Form your LLC first." end
		local o = current_offer(s)
		if not o then return false, "Get in the vehicle you want to register." end
		if o.registered then return false, "This vehicle is already registered." end
		if not o.ok then return false, o.why end
		local v = G.current_vehicle() :: string
		local lot = lot_here()
		local t = Core.copy(s)
		local car: Core.Car = { id = t.next, model = G.model(v), lot = lot.id, slot = Core.free_slot(t, lot.id, #slots(lot)) :: number, state = "out" }
		t.next += 1
		table.insert(t.cars, car)
		update_look(car, v)
		Core.charge(t, "reg", o.fee, title(car.model), car.id)
		local ok, why = pay_for(s, t, o.fee)
		if not ok then return false, why end
		local r = run(car.id)
		r.car, r.other, r.look_t = v, false, 0
		G.not_stolen(v)
		say(string.format("%s registered at %s (slot %d) for $%d%s", title(car.model), lot.name, car.slot, o.fee,
			if o.off_books then " (off the books; model " .. tostring(o.model) .. ")"
				elseif o.estimate then " (estimated; model " .. tostring(o.model) .. ")" else ""))
	elseif fn == "ssr.deliver" then
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, "No such vehicle." end
		if delivery then
			local other = Core.car(s, delivery.id)
			return false, "Your " .. (if other then title(other.model) else "vehicle") .. " is already on its way."
		end
		if G.wanted() > 0 then return false, "Not with the cops on you. Lose them first." end
		local r = run(car.id)
		local px, py, pz = G.pos(G.me())
		if car.state == "out" then
			if G.current_vehicle() and r.car == G.current_vehicle() then return false, "You're in it." end
			if G.exists(r.car) then
				local cx, cy, cz = G.pos(r.car :: string)
				local d = G.dist(px, py, pz, cx, cy, cz)
				if d < 150 then return false, "It's right where you left it, " .. feet(d) .. " away." end
			end
		else
			local sl = slot_of(car)
			local lot = LOTS[car.lot]
			if sl and lot and G.dist(px, py, pz, sl[1], sl[2], sl[3]) < Data.delivery.at_lot_m then
				return false, string.format("It's right here at %s, space %d.", lot.name, car.slot)
			end
		end
		local q = quote(s, car)
		if q.free then
			local t = Core.copy(s)
			t.runs += 1
			local ok, why = commit(t)
			if not ok then return false, why end
		elseif q.total > 0 then
			local t = Core.copy(s)
			local what = title(car.model)
			Core.charge(t, "delivery", q.delivery, what, car.id)
			Core.charge(t, "repair", q.repair, what, car.id)
			local ok, why = pay_for(s, t, q.total)
			if not ok then return false, why end
		end
		local rings = {}
		local m = Data.delivery.min_m
		while m < Data.delivery.max_m do table.insert(rings, m); m += 20 end
		table.insert(rings, Data.delivery.max_m)
		delivery = { id = car.id, t = 0, eta = Data.delivery.eta_s, phase = "wait", ring = 1, rings = rings, tries = 0,
			paid = if q.free then 0 else q.total, free = q.free, fee_delivery = q.delivery, fee_repair = q.repair }
		say(string.format("%s requested for delivery (%s)", title(car.model),
			if q.free then "a free run" else string.format("$%d: $%d delivery, %.1f mi, $%d repairs", q.total, q.delivery, q.miles, q.repair)))
	elseif fn == "ssr.hire_driver" then
		if s.driver then return false, Data.driver.name .. " already works for you." end
		local owns = false
		for _ in s.lots do owns = true end
		if not owns then return false, "Marv only puts staff on a company that owns land." end
		local t = Core.copy(s)
		t.driver, t.runs = true, 0
		Core.charge(t, "driver", Data.driver.price, Data.driver.name .. ", driver & mechanic")
		local ok, why = pay_for(s, t, Data.driver.price)
		if not ok then return false, why end
		say(Data.driver.name .. " hired: driver & mechanic")
	elseif fn == "ssr.dev_fire_driver" then
		local t = Core.copy(s)
		t.driver, t.runs = false, 0
		local kept = {}
		for _, m in t.msgs do if m.id ~= "driver" and m.id ~= "driver_hired" then table.insert(kept, m) end end
		t.msgs = kept
		local ok, why = commit(t)
		if not ok then return false, why end
		say(Data.driver.name .. " let go (field tool); Marv's offer will come again")
	elseif fn == "ssr.unregister" then
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, "No such vehicle." end
		local t = Core.copy(s)
		Core.remove_car(t, car.id)
		local ok, why = commit(t)
		if not ok then return false, why end
		local r = R[car.id]
		if delivery and delivery.id == car.id then delivery = nil end
		if r then
			drop_blip(r)
			-- whatever is in the world stays as an ordinary game car
			if G.exists(r.copy) then G.release(r.copy :: string) end
			if G.exists(r.car) then G.release(r.car :: string) end
			R[car.id] = nil
		end
		remember_pos(car.id, nil)
		say(title(car.model) .. "'s registration cancelled")
	elseif fn == "ssr.read_all" then
		local t = Core.copy(s)
		local any = false
		for _, m in t.msgs do if m.read == "u" then m.read, any = "r", true end end
		if any then
			local ok, why = commit(t)
			if not ok then return false, why end
		end
	elseif fn == "ssr.dev_replay_msgs" then
		-- field tool: forgets every message so they arrive again, with their notices
		local t = Core.copy(s)
		t.msgs = {}
		local ok, why = commit(t)
		if not ok then return false, why end
		pending, next_msg_t = {}, clock + 3
		say("Marv's messages cleared; they arrive again")
	elseif fn == "ssr.dev_mark" then
		-- just records where you stand and face, for a new lot (log and vise.storage "dev_marks")
		local me = G.me()
		local x, y, z = G.pos(me)
		local marks = vise.storage.get("dev_marks")
		if type(marks) ~= "table" then marks = {} end
		local line = string.format("{ %.2f, %.2f, %.2f, %.2f },", x, y, z, G.heading(me))
		table.insert(marks, line)
		vise.storage.set("dev_marks", marks)
		vise.log("[real-garages] spot marked " .. #marks .. ": " .. line)
		say(string.format("spot %d marked", #marks))
	elseif fn == "ssr.dev_add_slot" or fn == "ssr.dev_reset_slots" then
		local lot = lot_here()
		if not lot then return false, "No lot." end
		local dev = dev_slots
		if fn == "ssr.dev_reset_slots" then
			dev[lot.id] = nil
			say(lot.name .. ": slots back to the data file's")
		else
			local me = G.me()
			local x, y, z = G.pos(me)
			local first = slots(lot)[1]
			if first and G.dist(x, y, z, first[1], first[2], first[3]) > lot.radius then
				return false, "No lot here. Use Mark spot for a new lot's spaces."
			end
			for i, q in slots(lot) do
				if G.dist(x, y, z, q[1], q[2], q[3]) < 1.5 then
					return false, string.format("Slot %d is already here.", i)
				end
			end
			local list = dev[lot.id] or {}
			table.insert(list, { math.floor(x * 100 + 0.5) / 100, math.floor(y * 100 + 0.5) / 100,
				math.floor(z * 100 + 0.5) / 100, math.floor(G.heading(me) * 100 + 0.5) / 100 })
			dev[lot.id] = list
			local lines = {}
			for _, p in list do table.insert(lines, string.format("{ %.2f, %.2f, %.2f, %.2f },", p[1], p[2], p[3], p[4])) end
			vise.log("[real-garages] " .. lot.name .. " placed slots for real_garages_data.luau:\n" .. table.concat(lines, "\n"))
			say(string.format("%s: slot %d placed here", lot.name, #slots(lot)))
		end
		vise.storage.set("dev_slots", dev)
		-- cars on the lot are placed again
		forget_world()
	else
		return false, "unknown call " .. tostring(fn)
	end
	return true, status()
end

vise.events.on("phone_kit.call", function(c)
	if c.app ~= "sunshine" or type(c.fn) ~= "string" or string.sub(c.fn, 1, 4) ~= "ssr." then return end
	if c.fn == "ssr.version" then return reply(c.id, true, VERSION) end
	table.insert(queued, c)
end)

-- The right stick scrolls the app, as it does the phone's own apps (phone-kit passes only the d-pad and buttons).
-- Sent at most every 50 ms; the page scrolls by the amount, in CSS pixels.
local STICK_DEAD = 0.2 -- the speed is the page's (STICK_PX_S in index.html)
local scroll_acc, scroll_t = 0.0, 0.0

-- The camera's look controls (JOAAT32 of their names, like phone-kit's list), off while Sunshine is on screen so the
-- right stick scrolls the page instead of turning Jason's head.
local function joaat(name: string): number
	local h = 0
	for i = 1, #name do
		local c = string.byte(string.lower(name), i)
		h = bit32.band(h + c, 0xFFFFFFFF)
		h = bit32.band(h + bit32.lshift(h, 10), 0xFFFFFFFF)
		h = bit32.bxor(h, bit32.rshift(h, 6))
	end
	h = bit32.band(h + bit32.lshift(h, 3), 0xFFFFFFFF)
	h = bit32.bxor(h, bit32.rshift(h, 11))
	return bit32.band(h + bit32.lshift(h, 15), 0xFFFFFFFF)
end
local LOOK_CONTROLS = {}
for _, n in { "INPUT_LOOK_LR", "INPUT_LOOK_UD", "INPUT_LOOK_UP_ONLY", "INPUT_LOOK_DOWN_ONLY", "INPUT_LOOK_LEFT_ONLY",
	"INPUT_LOOK_RIGHT_ONLY", "INPUT_LOOK_UP", "INPUT_LOOK_DOWN", "INPUT_LOOK_LEFT", "INPUT_LOOK_RIGHT" } do
	table.insert(LOOK_CONTROLS, joaat(n))
end
local stick_logged = false
if joaat("INPUT_PHONE") ~= 0x4CF871D0 then vise.log("[real-garages] control name hashing is off; the camera isn't blocked") end

local function tick_stick(dt: number)
	if vise.time.clock() - app_seen_t > 2.5 then scroll_acc = 0; return end
	if type(vise.gameui) == "table" and vise.gameui.phone and vise.gameui.phone.is_open() then
		for _, ctl in LOOK_CONTROLS do pcall(G.N, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, ctl, false) end
	end
	local ok, y = pcall(vise.input.pad_axis, "RY")
	if not stick_logged and ok and type(y) == "number" and math.abs(y) >= STICK_DEAD then
		stick_logged = true
		say(string.format("right stick read %.2f with the app open: scrolling the page", y))
	end
	-- the page scrolls itself, frame by frame, at the speed sent here (-1..1, squared past the dead zone, up is
	-- negative): smooth whatever the tick rate. Sent when it changes, and every 0.15 s while held (the page stops
	-- on its own when the updates stop).
	local speed = 0
	if ok and type(y) == "number" and math.abs(y) >= STICK_DEAD then
		local push = (math.abs(y) - STICK_DEAD) / (1 - STICK_DEAD)
		speed = -math.sign(y) * push * push
	end
	speed = math.floor(speed * 100 + 0.5) / 100
	scroll_t += dt
	if speed ~= scroll_acc or (speed ~= 0 and scroll_t >= 0.15) then
		vise.events.emit("phone_kit.to_page", { name = "ssr.stick", v = speed })
		scroll_acc, scroll_t = speed, 0
	end
end

vise.on_tick(function(dt: number)
	if not vise.native.available() then return end
	pcall(GameUI.update)
	pcall(tick_stick, dt)
	sync()
	local batch = queued
	queued = {}
	for _, c in batch do
		local ok, done, v = pcall(handle, c)
		if not ok then
			say("call failed: " .. tostring(done))
			reply(c.id, false, "Something went wrong: " .. tostring(done))
		else
			reply(c.id, done, v)
		end
	end
	if gen == nil then return end
	clock += dt
	local ok, err = pcall(tick_world, dt)
	if not ok then say("tick failed: " .. tostring(err)) end
	local mok, merr = pcall(tick_messages)
	if not mok then say("messages failed: " .. tostring(merr)) end
end)

local missing = G.missing()
vise.log("[real-garages] v" .. VERSION .. " loaded" .. (if #missing > 0 then "; MISSING: " .. table.concat(missing, ", ") else "; all game calls found"))

-- On reload or unload: delete the cars we made, hand back the game's, so nothing is left as a "mission" car.
vise.on_unload(function()
	pcall(forget_world)
	pcall(generators_back_on)
	lot_styles = nil
	pcall(GameUI.close_all)
	for _, key in pics do if type(key) == "string" then pcall(vise.gameui.picture_release, key) end end
end)
