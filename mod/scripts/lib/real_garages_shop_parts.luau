-- Real Garages VI: putting parts on a car and taking them off, for Rafi's.

local G = require("real_garages_game")
local Now = require("real_garages_shop_now")
local Paint = require("real_garages_shop_paint")

local Parts = {}

-- State -----------------------------------------------------------------------------------------------------------
export type Slot = { hash: number, name: string, group: string, parts: { number }, original: number, on: number, no_stock: boolean, tried: { [number]: boolean }, sweeps: { number }, extra: boolean?, one_price: boolean?, paint: any, kit: { string }?, with: { item: number, part: number, clears: { [number]: boolean } }?, stock: string? }
-- The game queues what it's asked and does it some time later (reading the slot straight after says it's still empty,
-- 2026-12-19). ONE CHANGE AT A TIME, read from the game (docs/research/mod-parts.md, "Locked slots"): slots have locks it
-- counts, a paint's finish unlocks its colour slots, and two parts queued for one slot leave a lock behind for good. A Cheetah
-- lost its paint that way and turned red (user, 2026-12-25). So nothing goes on while the last thing is still under way.
-- slot.on is what the slot should hold; what else was tried in it is taken off again a moment later, in case it landed late.
local SWEEP_AT = { 0.25, 0.6 }
local LAND_S = 0.8 -- a part that isn't on by then won't go on

local landing: { car: string, item: number, t: number }? = nil

local function sweep(car: string, slot: Slot)
	-- taking a finish off locks its color out, and the color goes with it: the new one takes the old one's place by itself
	if slot.paint and slot.paint.kind == "finish" then return end
	local now = Parts.snapshot(car)
	for x in slot.tried do
		if x ~= slot.on and now[x] then pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", car, x) end
	end
end

function Parts.set_part(car: string, slot: Slot, item: number)
	if slot.original ~= 0 then slot.tried[slot.original] = true end
	local was = slot.on
	slot.on = item
	sweep(car, slot)
	if item ~= 0 and item ~= was then
		G.add_part(car, item)
		slot.tried[item] = true
		landing = { car = car, item = Paint.main(item), t = 0 } -- (a paint's bundle is never on the car itself)
	end
	local with = slot.with
	if with and item ~= was then
		-- one that goes with another slot's part (No Plate Holder: what hides the bracket, no plate): on with it, off without it
		for x in Parts.snapshot(car) do
			if x == with.part and item ~= with.item or x ~= with.part and item == with.item and with.clears[G.slot_of_part(x)] then
				pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", car, x)
			end
		end
		if item == with.item then G.add_part(car, with.part) end
	end
	slot.sweeps = table.clone(SWEEP_AT)
end

-- the later sweeps (SWEEP_AT: seconds after the change)
function Parts.run_sweeps(car: string, slots: { [number]: Slot }, dt: number)
	if Parts.settling() then return end
	for _, slot in slots do
		local due = slot.sweeps
		if #due > 0 then
			for i = 1, #due do due[i] -= dt end
			if due[1] <= 0 then
				table.remove(due, 1)
				sweep(car, slot)
			end
		end
	end
end

-- A car standing still is asleep: new tires, a ride height or a whole preset only show how it sits once something moves it
-- (user, 2026-12-25). So whenever the parts on it change it gets a small lift, and settles on its own springs; a second one for
-- what the game fits late. rest: a page where nothing changes how it sits.
local LOOK_EVERY, NUDGE_AT, LIFT = 0.2, { 0.1, 0.6 }, 0.1 -- metres a second up (0.35 bounced: user)
function Parts.tick_nudge(s: any, dt: number, rest: boolean)
	s.nudge_look = (s.nudge_look or 0) - dt
	if s.nudge_look <= 0 then
		s.nudge_look = LOOK_EVERY
		local sum = 0
		for _, x in G.parts_on(s.car) or {} do sum += x end
		if s.nudge_sum and sum ~= s.nudge_sum and not rest then s.nudges = table.clone(NUDGE_AT) end
		s.nudge_sum = sum
	end
	local due = s.nudges
	if not due or #due == 0 then return end
	for i = 1, #due do due[i] -= dt end
	if due[1] > 0 or s.pinned then return end
	table.remove(due, 1)
	pcall(G.N, "PHYSICS::ACTIVATE_PHYSICS", "h->", s.car)
	pcall(G.N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", s.car, 0.0, 0.0, LIFT)
end

-- What a part brings along: Race Prep fits tyres, rim size, camber and suspension, a tyre its own grip, tread and sidewall
-- (2026-12-25), and taking the part off leaves all that. So the shop remembers every part on the car (s.base, renewed after a
-- purchase), and undoing a preview, on any page, takes off whatever came since and fits what it knocked off. The game applies
-- parts late, so after backing out it's looked at again until the car has exactly its own parts (Parts.settle).
-- 9BBFB64C: a model's preset looks (27 unnamed parts on the Vitello): each one repaints the car and swaps parts and
-- suspension kits. Hidden at first because they piled on each other while browsing; back (2026-12-19, user) as a kit,
-- so the snapshot undo takes the last one off before the next shows.
Parts.PRESET_SLOT = 0x9BBFB64C

function Parts.is_kit(slot: Slot): boolean
	return slot.hash == Parts.PRESET_SLOT or string.lower(slot.name) == "race prep"
end

function Parts.snapshot(car: string): { [number]: boolean }
	local set = {}
	for _, x in G.parts_on(car) or {} do set[x] = true end
	return set
end

-- What wouldn't come off or go back on however often it was asked (a slot already locked): left alone for the rest of the
-- visit, or no other part would ever get its turn.
local given_up: { [number]: boolean } = {}
function Parts.new_visit() given_up = {} end

-- What's on the car that isn't its own, and what's its own and gone. slot: leave this one's own parts out of it.
function Parts.strays(car: string, base: { [number]: boolean }, slot: Slot?): ({ number }, { number })
	local extra, gone = {}, {}
	local now = Parts.snapshot(car)
	for x in now do
		if not base[x] and not given_up[x] and not (slot and slot.tried[x]) then table.insert(extra, x) end
	end
	for x in base do
		if not now[x] and not given_up[x] and not (slot and x == slot.original) then table.insert(gone, x) end
	end
	return extra, gone
end

-- Whether a part tried on went on: it's on the car, or what it brings along is. After a tread of its own was bought, a car took each
-- tyre's tread, grip and sidewall and never listed the tyre: "won't fit", with the new tyres there to see (user, 2026-12-25).
function Parts.went_on(car: string, base: { [number]: boolean }, slot: Slot, look: number): (boolean, { number })
	if Parts.snapshot(car)[look] then return true, {} end
	local came = Parts.strays(car, base, slot)
	return #came > 0, came
end

-- Putting the car right: what's too many off, wait until it is, what's missing on, wait, and look again until it's right.
-- Only what changed: refitting every part the car came in with (156 on a Patriot) on each Race Prep preview crashed the
-- game after a minute of browsing (twice, 2026-12-19/20: no fault logged, the game just went).
-- It outlives the visit: leaving right after a preview is when it matters most.
local QUIET_S, MOST_TURNS = 0.35, 4
type Settling = { car: string, base: { [number]: boolean }, phase: string, t: number, turns: number, put: number, sent: { number }, redraw: number?, after: (() -> ())? }
local settling: Settling? = nil

function Parts.settling(): boolean return settling ~= nil end
-- something bought is waiting to go on: it must get its turn
function Parts.buying(): boolean return settling ~= nil and settling.after ~= nil end

-- Whether the last part asked for is on (or won't come).
function Parts.landed(): boolean return landing == nil end

-- redraw: a part of the car's own to fit again at the end, when nothing else was. Taking a part off doesn't redraw the car,
-- fitting one does. after: what to do once the car is right (fit what was bought).
function Parts.settle(s: any, redraw: number?, after: (() -> ())?)
	if not s.base then
		if after then after() end
		return
	end
	for _, slot in s.touched do
		if not after or slot ~= s.slot then slot.on = slot.original end
		slot.sweeps = {}
	end
	s.kit_dirty = false
	s.seen = s.seen or {} -- parts that came along with others: not the car's look (Visit.close)
	for _, x in (Parts.strays(s.car, s.base)) do s.seen[x] = true end
	if settling and settling.car == s.car and settling.base == s.base then
		settling.after = after or settling.after
		return
	end
	settling = { car = s.car, base = s.base, phase = "look", t = 0, turns = 0, put = 0, sent = {}, redraw = redraw, after = after }
end

local function finish(w: Settling)
	settling = nil
	if w.after then w.after() end
end

function Parts.tick_settling(dt: number)
	if landing then
		landing.t += dt
		if landing.t >= LAND_S or not G.exists(landing.car) or Parts.snapshot(landing.car)[landing.item] then landing = nil end
	end
	local w = settling
	if not w then return end
	if not G.exists(w.car) then settling = nil; return end
	if landing or G.refit.busy(w.car) then return end
	w.t += dt
	local extra, gone = Parts.strays(w.car, w.base)
	for _, x in G.trackers_on(w.car) do -- a kit's own tracker never stays on
		if not w.base[x] and not given_up[x] and not table.find(extra, x) then table.insert(extra, x) end
	end
	if w.phase == "off" then
		if #extra > 0 and w.t < LAND_S then return end
		w.phase, w.t = "on", 0
		if #gone == 0 then w.phase = "look"; return end
		for _, x in gone do G.add_part(w.car, x) end
		w.put += #gone
		Now.say(string.format("undone: %d put back", #gone))
	elseif w.phase == "on" then
		if #gone > 0 and w.t < LAND_S then return end
		w.phase, w.t = "look", 0
	elseif #extra + #gone == 0 then
		-- right, and still right a moment later
		if w.t < QUIET_S then return end
		if w.redraw and w.put == 0 then
			G.add_part(w.car, w.redraw)
			Now.say(string.format("redrawn with its own %08X", w.redraw))
		end
		finish(w)
	elseif w.turns >= MOST_TURNS then
		local left = {}
		for i = 1, math.min(6, #extra) do table.insert(left, string.format("+%08X", extra[i])) end
		for i = 1, math.min(6, #gone) do
			local ok, locked = pcall(G.N, "VEHICLE::_GET_VEHICLE_MOD_FLAG", "h,u32->b", w.car, G.slot_of_part(gone[i]))
			table.insert(left, string.format("-%08X%s", gone[i], if ok and locked == true then " (slot locked)" else ""))
		end
		Now.say(string.format("not all undone: %d parts too many, %d missing: %s", #extra, #gone, table.concat(left, " ")))
		for _, x in extra do given_up[x] = true end
		for _, x in gone do given_up[x] = true end
		finish(w)
	else
		w.turns += 1
		w.phase, w.t = "off", 0
		for _, x in extra do pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", w.car, x) end
		if #extra > 0 then Now.say(string.format("undone: %d parts off", #extra)) end
	end
end

-- Purchases, one at a time. What was bought is the car's own a moment later (s.base_t, rebase); a second one before that would
-- undo the first, paid for and gone (user, 2026-12-25: panels picked quickly, one after the other). So it waits its turn.
function Parts.order(s: any, slot: Slot, run: () -> ())
	s.orders = s.orders or {}
	for _, o in s.orders do if o.slot == slot then return end end
	table.insert(s.orders, { slot = slot, run = run })
	Parts.next_order(s)
end

function Parts.ordered(s: any, slot: Slot?): boolean
	for _, o in s.orders or {} do if not slot or o.slot == slot then return true end end
	return false
end

function Parts.next_order(s: any)
	if not Parts.ordered(s) or s.base_t or Parts.buying() then return end
	table.remove(s.orders, 1).run()
end

-- After a purchase: what's on the car is its own now, and what the part changed in other slots is what those came in with.
-- Those pages would put the old part back otherwise.
function Parts.rebase(s: any)
	s.base = Parts.snapshot(s.car)
	local own: { [number]: number } = {}
	for x in s.base do own[G.slot_of_part(x)] = x end
	for _, list in s.by_group do
		for _, slot in list do
			if Paint.is_bundle(slot.hash) then
				slot.original = Paint.on(slot.hash, s.base)
				slot.on = slot.original
			elseif slot ~= s.bought_slot and not s.base[slot.original] then
				slot.original = own[slot.hash] or 0
				slot.on = slot.original
			end
		end
	end
end

return Parts
