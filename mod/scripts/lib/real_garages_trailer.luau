-- Real Garages VI: linked muckspreader trailer lifecycle (Plan B: spawn/reuse + hitch on delivery, standing restore and parked lot slots).
-- Keeps at most one trailer job active at a time, serialized against Live.job so it never contends for VISE::_CREATE_VEHICLE.
-- Also syncs tractor paint & wear to the linked muckspreader and repairs both on delivery / in-place repair.

local Core = require("real_garages_core")
local G = require("real_garages_game")
local Live = require("real_garages_live")
local Facts = require("real_garages_facts")
local Books = require("real_garages_books")

local Trailer = {}

Trailer.MUCKSPREADER = "0xF3482F1C2BBA4F6F"
local MUCKSPREADER_LOWER = string.lower(Trailer.MUCKSPREADER)

local MODEL_WAIT_S = 6.0
local FIND_WAIT_S = 3.0
local FIND_M = 5.5
local FIND_MAX_TRIES = 2
local ATTACH_RADIUS = 12.0
local MAX_TRIES = 5
local RETRY_WAIT_S = 0.8
local PARKED_CLEAR_R = 3.0
local PLAYER_CLEAR_R = 3.5
local PARK_KEEP_DIST_M = 15.0
local SETTLE_WAIT_S = 0.25
local ATTACH_TRIES = 8
local SWEEP_EVERY_S = 2.0
local PAINT_STEP_S = 0.25
local PAINT_MAX_S = 3.0

-- Paint channels (color, finish, shift, cheap-respray finish to skip) — mirrors real_garages_respray.luau.
local PAINT_CHANNELS = {
	{ 0xFDB508CB, 0xC22B0BD3, 0xACE68306, 0xC925E032 }, -- Primary
	{ 0x96853611, 0x1FD596CB, 0x7F520968, 0xC2F7B9F7 }, -- Secondary
	{ 0x5A3D8325, 0xDD9E4400, 0x05271C29, 0xEF776D46 }, -- Third
}
local FOURTH_PAINT_SLOT = 0xE2A9482F
-- Wear slots supported by muckspreader (PBWT in real_garages_wear.luau).
local WEAR_SYNC_SLOTS: { [number]: boolean } = {
	[0xFDE34AD2] = true, -- Paintwork Wear
	[0x75939B79] = true, -- Body Panels Wear
	[0x369585AA] = true, -- Wheels Wear
	[0x2C29EA96] = true, -- Tires Wear
}
-- Ordered application sequence: finishes first, then colors, then shifts, then fourth paint, then wear
-- (prevents color without finish briefly turning black and eliminates unordered map iteration).
local SYNC_ORDER: { number } = {
	0xC22B0BD3, 0x1FD596CB, 0xDD9E4400, -- Finishes (1, 2, 3)
	0xFDB508CB, 0x96853611, 0x5A3D8325, -- Colors (1, 2, 3)
	0xACE68306, 0x7F520968, 0x05271C29, -- Shifts (1, 2, 3)
	FOURTH_PAINT_SLOT,
	0xFDE34AD2, 0x75939B79, 0x369585AA, 0x2C29EA96, -- Wear (P, B, W, T)
}
local SYNC_SLOTS: { [number]: boolean } = {}
for _, sl in SYNC_ORDER do SYNC_SLOTS[sl] = true end

local active: any = nil
local queue: { any } = {}
local paint_jobs: { any } = {}
local sweep_t = 0

local function same_model(a: string?, b: string?): boolean
	return type(a) == "string" and type(b) == "string" and string.lower(a) == string.lower(b)
end

function Trailer.is_muckspreader(model: string?): boolean
	return type(model) == "string" and string.lower(model) == MUCKSPREADER_LOWER
end

-- True while a trailer VISE::_CREATE_VEHICLE request is in flight (bidirectional mutex with Live.job).
function Trailer.creating(): boolean
	return active ~= nil and active.phase == "find"
end

-- Returns (trailer_handle, normalized_model_hash) if an unowned, healthy muckspreader is currently hitched to tractor `h`.
function Trailer.attached_muckspreader(h: string?): (string?, string?)
	if not h or not G.exists(h) then return nil, nil end
	local th = G.trailer_of(h)
	if th and Trailer.is_muckspreader(G.model(th)) and not G.wrecked(th) and not G.game_registered(th) and not Books.claimed(th) then
		return th, Trailer.MUCKSPREADER
	end
	return nil, nil
end

local function reusable_trailer(th: string?, model: string, r: Live.Run): boolean
	return th ~= nil
		and G.exists(th)
		and same_model(G.model(th), model)
		and not G.wrecked(th)
		and not G.game_registered(th)
		and (th == r.trailer or not Books.claimed(th))
end

local function detach_both(tractor: string?, th: string?)
	if tractor and G.exists(tractor) then
		G.detach_trailer(tractor)
	end
	if th and G.exists(th) then
		pcall(G.N, "ENTITY::DETACH_ENTITY", "h,b,b->", th, false, false)
	end
end

local function drop_paint_job(th: string?)
	if not th then return end
	for i = #paint_jobs, 1, -1 do
		if paint_jobs[i].th == th then table.remove(paint_jobs, i) end
	end
end

local function remove_from_queue(job: any)
	for i = #queue, 1, -1 do
		if queue[i] == job then table.remove(queue, i) end
	end
end

local function delete_made_trailer(th: string)
	drop_paint_job(th)
	if not G.exists(th) or G.game_registered(th) then return end
	if th == G.current_vehicle() then
		G.release(th)
		return
	end
	pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", th, false)
	pcall(G.N, "ENTITY::DETACH_ENTITY", "h,b,b->", th, false, false)
	G.remove_own(th)
end

local function rear_spot(tractor: string, trailer_model: string): (number, number, number, number)
	local tx, ty, tz = G.pos(tractor)
	local th = G.heading(tractor)
	local tmn, _ = G.box(G.model(tractor))
	local _, mmx = G.box(trailer_model)
	local t_min_y = if tmn then tmn[2] else -2.2
	local m_max_y = if mmx then mmx[2] else 2.2
	local gap = math.clamp((-t_min_y) + m_max_y + 0.6, 3.5, 12.0)
	local wx, wy, wz = G.offset_world(tractor, 0.0, -gap, 0.0)
	if not wx then
		wx, wy, wz = tx + math.sin(th) * gap, ty - math.cos(th) * gap, tz
	end
	local gz = G.ground_z(wx :: number, wy :: number, wz or tz)
	return wx :: number, wy :: number, gz or wz or tz, th
end

local function rear_blocked(x: number, y: number, z: number, tractor: string, except_trailer: string?): string?
	local inside = G.current_vehicle()
	local me_ent = if inside and inside ~= tractor and inside ~= except_trailer then inside else G.me()
	if me_ent and me_ent ~= tractor and me_ent ~= except_trailer and G.exists(me_ent) then
		local px, py, pz = G.pos(me_ent)
		if G.dist(px, py, pz, x, y, z) < PLAYER_CLEAR_R then
			return "you"
		end
	end
	local blocker = G.any_car_at_except(x, y, z, PARKED_CLEAR_R, tractor, except_trailer)
	if blocker then
		return Facts.title(G.model(blocker))
	end
	return nil
end

local function finish_job(job: any, r: Live.Run?)
	job.canceled = true
	if job.model_asked then
		G.model_done(job.model)
		job.model_asked = false
	end
	if active == job then active = nil end
	remove_from_queue(job)
	if r and r.trailer_job == job then r.trailer_job = nil end
end

local function adopt_trailer(r: Live.Run, th: string)
	if r.trailer and r.trailer ~= th then
		local old, old_made = r.trailer, r.trailer_made == true
		r.trailer, r.trailer_made = nil, nil
		drop_paint_job(old)
		if G.exists(old) then
			if old_made then delete_made_trailer(old) else G.release(old) end
		end
	end
	if r.trailer ~= th then
		r.trailer = th
		r.trailer_made = false
	end
	G.claim(th)
	G.not_stolen(th)
end

-- Collects paint & wear parts from tractor's saved look (or live look as fallback) in SYNC_SLOTS only.
local function collect_sync_parts(c: Core.Car, tractor: string?): { [number]: number }
	local items = Books.look(c.look)
	if (not items or #items == 0) and tractor and G.exists(tractor) then
		items = G.read_look(tractor)
	end
	local raw: { [number]: number } = {}
	for _, x in items or {} do
		local sl = G.slot_of_part(x)
		if sl ~= 0 and SYNC_SLOTS[sl] then
			raw[sl] = x
		end
	end
	local out: { [number]: number } = {}
	-- Validate paint channels: skip cheap respray and never apply a color without its finish (would turn black).
	for _, ch in PAINT_CHANNELS do
		local col, fin, shf, cheap = ch[1], ch[2], ch[3], ch[4]
		if raw[fin] and raw[fin] ~= cheap then
			out[fin] = raw[fin]
			if raw[col] then out[col] = raw[col] end
			if raw[shf] then out[shf] = raw[shf] end
		end
	end
	if raw[FOURTH_PAINT_SLOT] then out[FOURTH_PAINT_SLOT] = raw[FOURTH_PAINT_SLOT] end
	for sl in WEAR_SYNC_SLOTS do
		if raw[sl] then out[sl] = raw[sl] end
	end
	return out
end

-- Applies only slots in `by_slot` to trailer `th` in deterministic order (finishes -> colors -> shifts -> wear),
-- leaving its wheels, badges, props and spray kit untouched.
local function apply_sync_parts(th: string, by_slot: { [number]: number }): (number, number)
	local on_list = G.parts_on(th) or {}
	local on_set: { [number]: boolean } = {}
	local on_by_slot: { [number]: { number } } = {}
	for _, x in on_list do
		on_set[x] = true
		local sl = G.slot_of_part(x)
		if sl ~= 0 and by_slot[sl] then
			local l = on_by_slot[sl]
			if not l then l = {}; on_by_slot[sl] = l end
			table.insert(l, x)
		end
	end
	local want_n = 0
	for _, slot in SYNC_ORDER do
		local item = by_slot[slot]
		if not item then continue end
		want_n += 1
		local cur = G.part_in(th, slot)
		if cur ~= 0 and cur ~= item then
			pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", th, cur)
		end
		for _, old_x in on_by_slot[slot] or {} do
			if old_x ~= item and old_x ~= cur then
				pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", th, old_x)
			end
		end
		if not on_set[item] or (cur ~= 0 and cur ~= item) then
			G.add_part(th, item)
		end
	end
	local after: { [number]: boolean } = {}
	for _, x in G.parts_on(th) or {} do after[x] = true end
	local took = 0
	for _, slot in SYNC_ORDER do
		local item = by_slot[slot]
		if item and (after[item] or G.part_in(th, slot) == item) then took += 1 end
	end
	return took, want_n
end

-- Schedules asynchronous paint & wear sync from tractor `c` onto its linked muckspreader.
function Trailer.sync_paint(c: Core.Car, r: Live.Run, tractor: string?, explicit_th: string?)
	if not c.trailer or c.trailer == "" then return end
	local th = explicit_th or r.trailer or (if tractor then G.trailer_of(tractor) else nil)
	if not reusable_trailer(th, c.trailer, r) then return end
	local target = th :: string
	local by_slot = collect_sync_parts(c, tractor)
	if next(by_slot) == nil then return end
	-- Skip queuing when the trailer already has every target part and no refit is running.
	if not G.refit.busy(target) then
		local on_set: { [number]: boolean } = {}
		for _, x in G.parts_on(target) or {} do on_set[x] = true end
		local same = true
		for _, slot in SYNC_ORDER do
			local item = by_slot[slot]
			if item and not on_set[item] and G.part_in(target, slot) ~= item then
				same = false
				break
			end
		end
		if same then return end
	end
	drop_paint_job(target)
	table.insert(paint_jobs, {
		th = target,
		by_slot = by_slot,
		what = Facts.car_title(c),
		t = 0,
		next = 0,
		tries = 0,
	})
end

local function tick_paint_jobs(dt: number)
	for i = #paint_jobs, 1, -1 do
		local p = paint_jobs[i]
		if not G.exists(p.th) or G.wrecked(p.th) then
			table.remove(paint_jobs, i)
		elseif G.refit.busy(p.th) then
			-- Wait for G.refit to finish restoring body parts so it doesn't revert our new paint.
			continue
		else
			p.t += dt
			if p.t >= p.next then
				p.next = p.t + PAINT_STEP_S
				p.tries += 1
				local took, want = apply_sync_parts(p.th, p.by_slot)
				if took >= want or p.t >= PAINT_MAX_S then
					vise.log(string.format("[real-garages] %s: muckspreader paint synced (%d/%d parts)", p.what, took, want))
					table.remove(paint_jobs, i)
				end
			end
		end
	end
end

local function repair_trailer(th: string)
	if not G.exists(th) or G.wrecked(th) then return end
	G.repair(th)
	G.refit.start(th)
end

local function place_trailer(th: string, x: number, y: number, z: number, h: number)
	G.move(th, x, y, z, h)
	G.settle(th, false)
	pcall(G.N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", th, 0.0, 0.0, 0.0)
	pcall(G.N, "PHYSICS::ACTIVATE_PHYSICS", "h->", th)
end

local function enqueue_reattach(c: Core.Car, r: Live.Run, tractor: string, th: string, mode: string, phase: string)
	if r.trailer_job then
		finish_job(r.trailer_job, r)
	end
	local job = {
		id = c.id,
		tractor = tractor,
		model = c.trailer :: string,
		mode = mode,
		phase = phase,
		reattach = true,
		existing = th,
		t = 0,
		tries = 0,
		find_tries = 0,
		attach_tries = 0,
		retry_t = 0,
		x = 0,
		y = 0,
		z = 0,
		h = 0,
		spawned = nil :: string?,
		canceled = false,
		model_asked = false,
	}
	r.trailer_job = job
	if mode == "deliver" then
		table.insert(queue, 1, job)
	else
		table.insert(queue, job)
	end
end

-- Cancels any pending trailer job on `r`, releases any requested model, and removes or releases `r.trailer`
-- according to `r.trailer_made` semantics.
function Trailer.clear(r: Live.Run?)
	if not r then return end
	local job = r.trailer_job
	local spawned = if job then job.spawned else nil
	if job then
		job.spawned = nil
		finish_job(job, r)
	end
	local th = r.trailer
	local made = r.trailer_made == true
	r.trailer, r.trailer_made, r.trailer_job = nil, nil, nil
	drop_paint_job(th)
	if spawned and spawned ~= th then
		delete_made_trailer(spawned)
	end
	if th and G.exists(th) then
		if made then
			delete_made_trailer(th)
		else
			G.release(th)
		end
	end
end

-- Drops all active and queued trailer jobs (called from Session.forget_world).
function Trailer.clear_all()
	if active then
		local job = active
		active = nil
		if job.model_asked then
			G.model_done(job.model)
			job.model_asked = false
		end
		if job.spawned then
			delete_made_trailer(job.spawned)
			job.spawned = nil
		end
		job.canceled = true
	end
	for _, job in queue do
		if job.model_asked then
			G.model_done(job.model)
			job.model_asked = false
		end
		if job.spawned then
			delete_made_trailer(job.spawned)
			job.spawned = nil
		end
		job.canceled = true
	end
	table.clear(queue)
	table.clear(paint_jobs)
end

-- Called right BEFORE teleporting an existing tractor `tractor` (e.g. phone delivery).
-- Detaches any attached trailer cleanly before G.move so physics never drags/overlaps it,
-- and returns the healthy muckspreader handle to relocate behind `tractor` (or nil if a fresh one must be spawned).
function Trailer.prepare_move(c: Core.Car, r: Live.Run, tractor: string): string?
	if not c.trailer or c.trailer == "" then return nil end
	local cur = G.trailer_of(tractor)
	local keep: string? = nil
	if reusable_trailer(cur, c.trailer, r) then
		keep = cur
	elseif reusable_trailer(r.trailer, c.trailer, r) then
		keep = r.trailer
	end
	if cur then
		detach_both(tractor, cur)
	end
	if keep then
		if r.trailer_job then finish_job(r.trailer_job, r) end
		adopt_trailer(r, keep :: string)
		return keep
	end
	Trailer.clear(r)
	return nil
end

-- Called right AFTER G.move + G.settle on `tractor` when `prepare_move` returned a reusable muckspreader `th`.
-- Relocates, optionally repairs (deliver mode), syncs paint and schedules reattach without spawning any duplicate vehicle.
function Trailer.relocate(c: Core.Car, r: Live.Run, tractor: string, th: string, mode: string?)
	if not c.trailer or c.trailer == "" then return end
	if not G.exists(tractor) or G.wrecked(tractor) then return end
	if not reusable_trailer(th, c.trailer, r) then
		Trailer.clear(r)
		return
	end
	local m = mode or "deliver"
	adopt_trailer(r, th)
	detach_both(tractor, th)
	if m == "deliver" then repair_trailer(th) end
	Trailer.sync_paint(c, r, tractor, th)
	local x, y, z, h = rear_spot(tractor, c.trailer)
	if not rear_blocked(x, y, z, tractor, th) then
		place_trailer(th, x, y, z, h)
		enqueue_reattach(c, r, tractor, th, m, "attach")
	else
		enqueue_reattach(c, r, tractor, th, m, "relocate")
	end
end

-- True when the linked trailer is missing, detached >15m, wrecked, or damaged (< 99% health), for in-place repair quotes.
function Trailer.needs_repair(c: Core.Car, r: Live.Run, tractor: string): boolean
	if not c.trailer or c.trailer == "" then return false end
	local cur = G.trailer_of(tractor)
	local th: string? = nil
	if reusable_trailer(cur, c.trailer, r) then
		th = cur
	elseif reusable_trailer(r.trailer, c.trailer, r) then
		local tx, ty, tz = G.pos(tractor)
		local rx, ry, rz = G.pos(r.trailer :: string)
		if G.dist(tx, ty, tz, rx, ry, rz) <= PARK_KEEP_DIST_M then
			th = r.trailer
		end
	end
	if not th then return true end
	local e, b = G.health(th :: string)
	if e and (e < 99 or (b and b < 99)) then return true end
	return false
end

-- Called by Delivery.fix_here ("repair" near you): repairs existing healthy/damaged muckspreader + syncs paint,
-- or spawns a fresh one if missing/wrecked (keeping any already-in-flight spawn job for this tractor).
function Trailer.repair_or_request(c: Core.Car, r: Live.Run, tractor: string)
	if not c.trailer or c.trailer == "" then return end
	if not G.exists(tractor) or G.wrecked(tractor) then return end
	local cur = G.trailer_of(tractor)
	local th: string? = nil
	if reusable_trailer(cur, c.trailer, r) then
		th = cur
	elseif reusable_trailer(r.trailer, c.trailer, r) then
		local tx, ty, tz = G.pos(tractor)
		local rx, ry, rz = G.pos(r.trailer :: string)
		if G.dist(tx, ty, tz, rx, ry, rz) <= PARK_KEEP_DIST_M then
			th = r.trailer
		end
	end
	if th then
		adopt_trailer(r, th :: string)
		if r.trailer_job then finish_job(r.trailer_job, r) end
		if G.trailer_of(tractor) ~= th then
			local tx, ty, tz = G.pos(tractor)
			local rx, ry, rz = G.pos(th :: string)
			if G.dist(tx, ty, tz, rx, ry, rz) <= ATTACH_RADIUS then
				repair_trailer(th :: string)
				Trailer.sync_paint(c, r, tractor, th :: string)
				enqueue_reattach(c, r, tractor, th :: string, "deliver", "attach")
			else
				Trailer.relocate(c, r, tractor, th :: string, "deliver")
			end
		else
			repair_trailer(th :: string)
			Trailer.sync_paint(c, r, tractor, th :: string)
		end
		Live.say(Facts.car_title(c) .. ": repaired linked muckspreader")
		return
	end
	-- Do not cancel an already-in-flight spawn job for this tractor & model.
	if r.trailer_job and not r.trailer_job.canceled and r.trailer_job.tractor == tractor and r.trailer_job.model == c.trailer then
		return
	end
	if cur then detach_both(tractor, cur) end
	Trailer.clear(r)
	Trailer.request(c, r, tractor, "deliver")
end

-- Called when a tractor returns to a parked lot slot manually (Out.tick_out).
-- Plan B: keep `r.trailer` if healthy and still hitched or within 15 m; otherwise clean up the orphan while keeping `c.trailer`.
function Trailer.on_parked_return(c: Core.Car, r: Live.Run, tractor: string)
	if r.trailer_job then
		finish_job(r.trailer_job, r)
	end
	local th = r.trailer
	if not th then return end
	if not c.trailer then
		Trailer.clear(r)
		return
	end
	if G.exists(th) and not G.wrecked(th) then
		local attached = G.trailer_of(tractor) == th
		local near = false
		if not attached and G.exists(tractor) then
			local tx, ty, tz = G.pos(tractor)
			local rx, ry, rz = G.pos(th)
			near = G.dist(tx, ty, tz, rx, ry, rz) <= PARK_KEEP_DIST_M
		end
		if attached or near then
			G.claim(th)
			G.not_stolen(th)
			Live.say(Facts.car_title(c) .. ": kept linked muckspreader at lot slot")
			return
		end
	end
	Trailer.clear(r)
	Live.say(Facts.car_title(c) .. ": cleared detached or wrecked muckspreader on parking (link kept)")
end

-- Queues an asynchronous trailer spawn + hitch behind `tractor`, or reuses/relocates an already-attached/healthy one.
-- mode: "deliver" | "parked" | "stand"
function Trailer.request(c: Core.Car, r: Live.Run, tractor: string, mode: string)
	if not c.trailer or c.trailer == "" then return end
	if not G.exists(tractor) or G.wrecked(tractor) then return end

	-- If Trailer.relocate already queued a reattach/relocate job for this tractor & existing trailer, keep it!
	if r.trailer_job and not r.trailer_job.canceled and r.trailer_job.reattach and r.trailer_job.tractor == tractor
		and r.trailer_job.existing and r.trailer_job.existing == r.trailer and G.exists(r.trailer_job.existing) then
		return
	end

	local cur = G.trailer_of(tractor)
	if cur then
		if reusable_trailer(cur, c.trailer, r) then
			adopt_trailer(r, cur)
			local tx, ty, tz = G.pos(tractor)
			local rx, ry, rz = G.pos(cur)
			if G.dist(tx, ty, tz, rx, ry, rz) <= PARK_KEEP_DIST_M then
				if mode == "deliver" then repair_trailer(cur) end
				Trailer.sync_paint(c, r, tractor, cur)
				if r.trailer_job then finish_job(r.trailer_job, r) end
				return
			end
			-- Tractor moved while trailer coordinates still lag behind: relocate the SAME trailer instead of spawning a duplicate.
			Trailer.relocate(c, r, tractor, cur, mode)
			return
		else
			-- Non-muckspreader, wrecked, or foreign trailer currently hitched: detach it before spawning ours.
			detach_both(tractor, cur)
			if cur == r.trailer then Trailer.clear(r) end
		end
	end

	if r.trailer then
		if reusable_trailer(r.trailer, c.trailer, r) then
			local th = r.trailer :: string
			local tx, ty, tz = G.pos(tractor)
			local rx, ry, rz = G.pos(th)
			local d = G.dist(tx, ty, tz, rx, ry, rz)
			if d <= ATTACH_RADIUS then
				if mode == "deliver" then repair_trailer(th) end
				Trailer.sync_paint(c, r, tractor, th)
				G.claim(th)
				G.not_stolen(th)
				enqueue_reattach(c, r, tractor, th, mode, "attach")
				return
			elseif mode == "deliver" then
				Trailer.relocate(c, r, tractor, th, mode)
				return
			end
		end
		Trailer.clear(r)
	end

	if r.trailer_job then
		local prev = r.trailer_job
		if not prev.canceled and prev.tractor == tractor and prev.mode == mode and prev.model == c.trailer then
			return
		end
		finish_job(prev, r)
	end

	local job = {
		id = c.id,
		tractor = tractor,
		model = c.trailer,
		mode = mode,
		phase = "load",
		reattach = false,
		existing = nil :: string?,
		t = 0,
		tries = 0,
		find_tries = 0,
		attach_tries = 0,
		retry_t = 0,
		x = 0,
		y = 0,
		z = 0,
		h = 0,
		spawned = nil :: string?,
		canceled = false,
		model_asked = false,
	}
	r.trailer_job = job
	if mode == "deliver" then
		table.insert(queue, 1, job)
	else
		table.insert(queue, job)
	end
end

local function job_valid(job: any): (Core.Car?, Live.Run?)
	if job.canceled or not Live.state then return nil, nil end
	local c = Core.car(Live.state :: Core.State, job.id)
	local r = Live.R[job.id]
	if not c or not c.trailer or not r or r.trailer_job ~= job then return nil, nil end
	if not G.exists(job.tractor) or G.wrecked(job.tractor) then return nil, nil end
	if r.car ~= job.tractor and r.copy ~= job.tractor then return nil, nil end
	return c, r
end

local function step_job(job: any, dt: number)
	local c, r = job_valid(job)
	if not c or not r then
		if job.spawned then
			delete_made_trailer(job.spawned)
			job.spawned = nil
		end
		finish_job(job, Live.R[job.id])
		return
	end
	if job.phase ~= "find" and Live.at_rafis and Live.at_rafis(job.tractor) then
		return
	end
	if job.retry_t > 0 then
		job.retry_t -= dt
		return
	end
	job.t += dt

	if job.phase == "relocate" then
		local th = job.existing
		if not th or not reusable_trailer(th, job.model, r) then
			finish_job(job, r)
			if c.trailer then Trailer.request(c, r, job.tractor, job.mode) end
			return
		end
		local x, y, z, h = rear_spot(job.tractor, job.model)
		local why_blk = rear_blocked(x, y, z, job.tractor, th)
		if why_blk then
			job.tries += 1
			if job.tries >= MAX_TRIES then
				Live.say(string.format("%s: relocate muckspreader skipped (rear blocked by %s)",
					Facts.car_title(c), why_blk))
				finish_job(job, r)
			else
				job.retry_t, job.t = RETRY_WAIT_S, 0
			end
			return
		end
		detach_both(job.tractor, th)
		if job.mode == "deliver" then repair_trailer(th) end
		place_trailer(th, x, y, z, h)
		Trailer.sync_paint(c, r, job.tractor, th)
		job.phase, job.t, job.attach_tries = "attach", 0, 0
		return
	elseif job.phase == "load" then
		-- Hard guard: never spawn a new muckspreader if tractor ALREADY has a healthy muckspreader hitched!
		local cur_now = G.trailer_of(job.tractor)
		if cur_now then
			if reusable_trailer(cur_now, job.model, r) then
				adopt_trailer(r, cur_now)
				if job.mode == "deliver" then repair_trailer(cur_now) end
				Trailer.sync_paint(c, r, job.tractor, cur_now)
				finish_job(job, r)
				Live.say(Facts.car_title(c) .. ": already hitched to muckspreader; skipped duplicate spawn")
				return
			else
				detach_both(job.tractor, cur_now)
			end
		end

		if not job.model_asked then
			local x, y, z, h = rear_spot(job.tractor, job.model)
			local why_blk = rear_blocked(x, y, z, job.tractor, nil)
			if why_blk then
				if job.mode == "parked" then
					Live.say(string.format("%s: parked muckspreader skipped (rear blocked by %s)",
						Facts.car_title(c), why_blk))
					finish_job(job, r)
					return
				end
				job.tries += 1
				if job.tries >= MAX_TRIES then
					Live.say(string.format("%s: %s muckspreader skipped (rear blocked by %s)",
						Facts.car_title(c), job.mode, why_blk))
					finish_job(job, r)
				else
					job.retry_t, job.t = RETRY_WAIT_S, 0
				end
				return
			end
			job.x, job.y, job.z, job.h = x, y, z, h
			G.request_model(job.model)
			job.model_asked = true
			job.t = 0
		end
		if not G.model_loaded(job.model) then
			if job.t > MODEL_WAIT_S then
				job.tries += 1
				G.model_done(job.model)
				job.model_asked = false
				if job.tries >= MAX_TRIES then
					Live.say(Facts.car_title(c) .. ": muckspreader model didn't load; giving up")
					finish_job(job, r)
				else
					job.retry_t, job.t = RETRY_WAIT_S, 0
				end
			end
			return
		end
		-- Serialize strictly against Live.job before calling VISE::_CREATE_VEHICLE
		if Live.job ~= nil then
			job.t = 0
			return
		end
		local x, y, z, h = rear_spot(job.tractor, job.model)
		local why_blk = rear_blocked(x, y, z, job.tractor, nil)
		if why_blk then
			if job.mode == "parked" then
				Live.say(string.format("%s: parked muckspreader skipped (rear blocked by %s)",
					Facts.car_title(c), why_blk))
				finish_job(job, r)
				return
			end
			job.tries += 1
			G.model_done(job.model)
			job.model_asked = false
			if job.tries >= MAX_TRIES then
				Live.say(string.format("%s: %s muckspreader skipped (rear blocked by %s)",
					Facts.car_title(c), job.mode, why_blk))
				finish_job(job, r)
			else
				job.retry_t, job.t = RETRY_WAIT_S, 0
			end
			return
		end
		job.x, job.y, job.z, job.h = x, y, z, h
		local how, why = G.create(job.model, job.x, job.y, job.z + 0.5, job.h)
		if how == "wait" then
			if job.t > MODEL_WAIT_S * 2 then
				job.tries += 1
				G.model_done(job.model)
				job.model_asked = false
				if job.tries >= MAX_TRIES then
					Live.say(Facts.car_title(c) .. ": muckspreader create queue timed out; giving up")
					finish_job(job, r)
				else
					job.retry_t, job.t = RETRY_WAIT_S, 0
				end
			end
			return
		end
		if how == "refused" then
			job.tries += 1
			G.model_done(job.model)
			job.model_asked = false
			if job.tries >= MAX_TRIES then
				Live.say(Facts.car_title(c) .. ": the game refused to create its muckspreader (" .. tostring(why) .. ")")
				finish_job(job, r)
			else
				job.retry_t, job.t = RETRY_WAIT_S, 0
			end
			return
		end
		job.phase, job.t = "find", 0
	elseif job.phase == "find" then
		local th = G.car_at(job.x, job.y, job.z, FIND_M, job.model)
		if not th then
			local lx, ly, lz = rear_spot(job.tractor, job.model)
			th = G.car_at(lx, ly, lz, FIND_M, job.model)
		end
		if th and th ~= job.tractor and not G.wrecked(th) and not Books.claimed(th) and not G.game_registered(th) then
			G.claim(th)
			G.not_stolen(th)
			G.model_done(job.model)
			job.model_asked = false
			G.settle(th, false)
			job.spawned = th
			r.trailer, r.trailer_made = th, true
			Trailer.sync_paint(c, r, job.tractor, th)
			job.phase, job.t, job.attach_tries = "attach", 0, 0
			return
		end
		if job.t > FIND_WAIT_S then
			G.model_done(job.model)
			job.model_asked = false
			Live.say(Facts.car_title(c) .. ": muckspreader created, but not found behind it; giving up")
			finish_job(job, r)
		end
	elseif job.phase == "attach" then
		if r.frozen then
			-- Defer attaching until the tractor is unfrozen/landed so other tractors' jobs are never starved.
			job.t = 0
			active = nil
			table.insert(queue, job)
			return
		end
		local th = job.spawned or job.existing
		if not th or not G.exists(th) or G.wrecked(th) then
			if job.spawned then
				if r.trailer == job.spawned then
					r.trailer, r.trailer_made = nil, nil
				end
				delete_made_trailer(job.spawned)
				job.spawned = nil
				job.tries += 1
				if job.tries >= MAX_TRIES then
					Live.say(Facts.car_title(c) .. ": muckspreader vanished before attaching; giving up")
					finish_job(job, r)
				else
					job.phase, job.t, job.retry_t = "load", 0, RETRY_WAIT_S
				end
			else
				-- Existing trailer vanished/wrecked while relocating: fall back cleanly to spawning a fresh one.
				Trailer.clear(r)
				if c.trailer then Trailer.request(c, r, job.tractor, job.mode) end
			end
			return
		end
		if job.t < SETTLE_WAIT_S then return end
		job.t = 0
		if G.trailer_of(job.tractor) == th then
			job.spawned = nil
			finish_job(job, r)
			Live.say(string.format("%s: linked muckspreader %s (%s)", Facts.car_title(c),
				if job.reattach then "reattached" else "attached", job.mode))
			return
		end
		if job.attach_tries >= ATTACH_TRIES then
			if job.reattach then
				Live.say(string.format("%s: existing muckspreader failed to reattach after %d tries; kept nearby",
					Facts.car_title(c), ATTACH_TRIES))
				finish_job(job, r)
			else
				Live.say(string.format("%s: muckspreader failed to attach after %d tries; cleaned up",
					Facts.car_title(c), ATTACH_TRIES))
				Trailer.clear(r)
			end
			return
		end
		job.attach_tries += 1
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", th, false)
		G.attach_trailer(job.tractor, th, ATTACH_RADIUS)
	end
end

function Trailer.tick(dt: number)
	tick_paint_jobs(dt)

	sweep_t += dt
	if sweep_t >= SWEEP_EVERY_S then
		sweep_t = 0
		for _, r in Live.R do
			if r.trailer and not G.exists(r.trailer) then
				drop_paint_job(r.trailer)
				r.trailer, r.trailer_made = nil, nil
			end
		end
	end

	if active == nil then
		local i = 1
		while i <= #queue do
			local cand = queue[i]
			if cand.mode == "parked" and Live.delivery ~= nil then
				i += 1
				continue
			end
			local c, r = job_valid(cand)
			if not c or not r then
				table.remove(queue, i)
				finish_job(cand, Live.R[cand.id])
			elseif r.frozen then
				-- Skip frozen tractors so other tractors' trailer jobs are never starved.
				i += 1
			else
				if not cand.reattach and Live.job ~= nil then
					return
				end
				table.remove(queue, i)
				active = cand
				break
			end
		end
	end

	if active ~= nil then
		step_job(active, dt)
	end
end

return Trailer
