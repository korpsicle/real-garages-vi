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
local BoatLengths = require("real_garages_boats")
local AirLengths = require("real_garages_aircraft")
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
	born: number?, -- when that copy was made (clock): one wrecked right away came out wrong, it wasn't damaged
	held: boolean?, blip: number? }
local R: { [number]: Run } = {}
local world_dt = 0 -- frame time the world hasn't been given yet (see on_tick)
-- Rafi's Garage (real_garages_garage.luau, its own script): the car in the bay, whose look isn't read meanwhile
local garage_hold: string? = nil
-- Field Tools' preset test (ssr.dev_preset): the car, which preset was last tried, and the parts before it
local preset_try: any = { i = 0 }

local function preset_report(dt: number)
	if not preset_try.t then return end
	preset_try.t -= dt
	if preset_try.t > 0 then return end
	preset_try.t = nil
	local v = preset_try.car
	if not (v and G.exists(v)) then return end
	local now, added, gone = {}, {}, {}
	for _, x in G.parts_on(v) or {} do
		now[x] = true
		if not preset_try.before[x] then table.insert(added, string.format("%08X", x)) end
	end
	for x in preset_try.before do if not now[x] then table.insert(gone, string.format("%08X", x)) end end
	vise.log(string.format("[real-garages] preset %d: %d parts now; added %s; gone %s", preset_try.i,
		#G.parts_on(v) :: any, if #added > 0 then table.concat(added, " ") else "none",
		if #gone > 0 then table.concat(gone, " ") else "none"))
end
local lab_setup_tries = 0
local lab_owner: buffer? = nil
-- Lab: decorators the game's own scripts use on a registered car (summon and stash traces, 2026-12-18)
local LAB_DECORS: { { hash: number, kind: string } } = {
	{ hash = 0x05C88851, kind = "bool" }, -- set true by the summon
	{ hash = 0x45EEBD7D, kind = "int" }, -- read by the stash script before it builds the screen (0x99ACBA41)
	{ hash = 0x8966D371, kind = "int" }, -- set by the summon (0xC88C943D)
	{ hash = 0xE1F42F54, kind = "int" }, -- read by the summon
	{ hash = 0x46AC052A, kind = "int" }, -- removed by the summon (type unknown: exists only)
	{ hash = 0xD1A4510E, kind = "string" }, -- read by the summon (exists only; not copied)
}
local lab_decors: { [number]: any }? = nil
local lab_stash_prompt: number? = nil -- lab: id of the game's stash interaction registered on one of our cars
-- lab (2026-12-21): the objects attached in a game car's trunk ({ model, off = {x,y,z}, yaw }), and copies of them
-- waiting to be found and attached to one of our cars
local lab_trunk_kit: { any } = {}
local lab_trunk_wait: any = nil -- { car, items = { { model, off, yaw, at = {x,y,z}, h? } }, t }
local function s32(x: number): number return if x >= 0x80000000 then x - 0x100000000 else x end
local function hex32(ok: boolean, x: any): string
	if not ok then return "err" end
	if type(x) ~= "number" then return tostring(x) end
	return string.format("0x%08X", x % 0x100000000)
end
local job: any = nil -- one spawn at a time: { id, phase, t, model, x, y, z, h, deliver? }
-- One phone delivery at a time: { id, t, eta, phase = "wait" | "spawn", ring, rings, tries, paid, track? }
-- (track: the proper-road search came up empty, so the rings are searched again beside dirt and gravel tracks)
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

-- Versions (0.13.0): every model preset in the game (real_garages_versions, from the game files), the named ones being
-- the standouts (Valiant Tempesta, Drifter Elegy...). A car is called by the version it was last made into, at Rafi's
-- or as it was found (a stolen standout is known by its fingerprint: parts no other preset of its model has). Parts
-- bought on top keep the name; Rafi's Back to Factory Look clears it.
local Versions = require("real_garages_versionlist")
local function versions_of(model: string): Versions.Model?
	local m = info(model)
	return if m then Versions.get(string.lower(m[1])) else nil
end

local function version_name(model: string, ver: number?): string?
	if not ver then return nil end
	local v = versions_of(model)
	return if v then v.n[ver] else nil
end

local function car_title(c: Core.Car): string
	return version_name(c.model, c.ver) or title(c.model)
end

-- The standout a car's parts say it is (items: its look), or nil. Every fingerprint part must be on (a standout keeps
-- its own livery, trim and parts until someone changes them).
local function standout_of(model: string, items: { number }): number?
	return Versions.standout_of(versions_of(model), items)
end

-- What a model is (land, water, heli, plane): the game's answer first (a Cargobob is filed under Emergency &
-- Military but it's a helicopter), else its category. Asked once a session per model.
local kinds: { [string]: string } = {}
local function kind_of(model: string): string
	if not kinds[model] then kinds[model] = Core.kind(info(model), G.model_type(model)) end
	return kinds[model]
end

-- Boats: kept at marinas, found with the boat search, anchored in their slips.
local function is_boat(model: string): boolean
	return kind_of(model) == "water"
end

-- Aircraft: kept at helipads and hangars, never delivered.
local function is_air(model: string): boolean
	return Core.is_air(kind_of(model))
end

-- The flags the game's nearest-vehicle search needs for this model (boats and aircraft have their own).
G.on_search_fault = function(flags: number, err: string)
	say(string.format("the game's vehicle search faulted (flags %d: %s); not used again this session", flags, err))
end

local function search(model: string): number?
	if is_boat(model) then return G.BOAT_FLAGS end
	if is_air(model) then return G.AIR_FLAGS end
	return nil
end

-- A model's length in metres: the measured tables, else asked of the game once a session.
local measured: { [string]: number | boolean } = {}
local function length_of(model: string): number?
	local m = info(model)
	if m and BoatLengths[m[1]] then return BoatLengths[m[1]] end
	if m and AirLengths[m[1]] then return AirLengths[m[1]] end
	if measured[model] == nil then measured[model] = G.length(model) or false end
	local l = measured[model]
	return if type(l) == "number" then l else nil
end

-- An aircraft's widest reach (wingspan, rotors) or its length if that's more, asked of the game once a session.
local spans: { [string]: number } = {}
local function air_span(model: string): number
	if not spans[model] then
		local l, w = G.dims(model)
		spans[model] = math.max(length_of(model) or l or 12, w or 0)
	end
	return spans[model]
end

-- How big a vehicle is for a space's limit (metres): a boat by its length, an aircraft by its widest reach; nil
-- for anything else (no limit applies).
local function size_of(model: string): number?
	if is_air(model) then return air_span(model) end
	if is_boat(model) then return length_of(model) end
	return nil
end

-- Aircraft the game said carry weapons, this session (by model): asked of the aircraft you're in when it's offered
-- for registration, since the game answers for a vehicle, not a model.
local armed_seen: { [string]: boolean } = {}
local function note_armed(v: string)
	local model = G.model(v)
	if is_air(model) and armed_seen[model] == nil then
		armed_seen[model] = G.has_weapons(v)
		if armed_seen[model] then
			local class = Core.armed_class(Data, info(model), true)
			say(string.format("%s carries weapons (%s)", title(model),
				if Data.armed.models[(info(model) or {})[1] or ""] then "class " .. tostring(class) else "not in the armed list: charged as " .. tostring(class)))
		end
	end
end

local function armed_class(model: string): string?
	return Core.armed_class(Data, info(model), armed_seen[model])
end

local function fee_of(model: string): (number?, boolean | string)
	return Core.fee(Data, info(model), model, Fees, if is_boat(model) or is_air(model) then length_of(model) else nil,
		kind_of(model), armed_seen[model])
end

-- How far round a space nothing else may be before a vehicle is put there: a boat's hull reaches well past the
-- middle of its slip (a 700 GT came out under a moored boat, 2026-12-18), so half its length and a bit; an
-- aircraft, half its wingspan or rotors and a bit.
local function clearance(model: string): number
	if is_air(model) then return math.max(2.5, air_span(model) / 2 + 1) end
	if not is_boat(model) then return 2.5 end
	return math.max(2.5, (length_of(model) or 10) / 2 + 3)
end

-- What a lot calls its spaces: its own names, else Space 1, 2, ...
local function space_name(lot: any, i: number): string
	if lot and lot.space_names and lot.space_names[i] then return lot.space_names[i] end
	if lot and Core.lot_takes(lot, "water") then return "Slip " .. i end
	if lot and Core.lot_takes(lot, "plane") then return "Stand " .. i end
	if lot and Core.lot_takes(lot, "heli") then return "Pad " .. i end
	return "Space " .. i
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

-- Where a lot is, for distances and registering: its marker, else its first space.
local function lot_point(lot: any): { number }?
	return lot.marker or slots(lot)[1]
end

-- Where Set GPS sends you for a lot: GPS routes by road, so a lot with an entrance mark (a long pier) is reached from
-- there, a marina without one from its marker on the pier (a slip out on the water gets no route), a lot from its
-- marker or first space.
local function lot_gps(lot: any): { number }?
	if lot.entrance then return lot.entrance end
	if Core.lot_takes(lot, "water") and lot.marker then return lot.marker end
	return lot_point(lot)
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
	armed = function(model) return armed_class(model) end,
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

-- Tells the look store which looks this save's cars use, under the save's book, so playing another save never drops them.
local function pin_looks(s: Core.State)
	if not s.book then return end
	local ids = {}
	for _, c in s.cars do if c.look then table.insert(ids, c.look) end end
	pcall(looks.pin, s.book, ids)
end

-- Writes the ledger into the save blob. The change counts only if this works.
local function commit(s: Core.State): (boolean, string?)
	if gen == nil then return false, closed end
	if not s.book and #s.cars > 0 then
		s.book = string.format("%04x%04x", math.random(0, 0xFFFF), math.random(0, 0xFFFF))
	end
	Core.make_room(s)
	local text = Core.encode(s)
	if #text > Core.MAX_BYTES then return false, "Sunshine's records are full." end
	local ok, why = vise.gameui.save_set(BLOB, gen, text)
	if not ok then return false, "Couldn't write Sunshine's records (" .. tostring(why) .. ")." end
	state = s
	pin_looks(s)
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

-- the standout the car you're in is, asked at most every few seconds per car (it reads every slot)
local found_ver: { [string]: { t: number, ver: number? } } = {}
local function standout_seen(h: string): number?
	local hit = found_ver[h]
	local now = clock
	if hit and now - hit.t < 5 then return hit.ver end
	local ver = standout_of(G.model(h), G.read_look(h))
	found_ver[h] = { t = now, ver = ver }
	return ver
end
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
	-- a ledger from before 0.10.3 has no book: one made from the ledger itself, so loading the same save again (before
	-- it's saved with the book in it) names the same book
	if not s.book and #s.cars > 0 then s.book = LooksLib.id(payload or "") end
	pin_looks(s)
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
				-- whether the game counts it as a law car (taking one is a crime): to tell an unmarked standout from a
				-- Sunshine fault (Peppermint Stanier, 2026-12-21)
				local lok, law = pcall(G.N, "VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", p.h)
				if lok and law == true then vise.log(string.format("[real-garages] %s: the game counts it as a law car (getting in is a car theft)", p.what)) end
				table.remove(painting, i)
			end
		end
	end
end

-- Reads the car's look; stores it if it's new. Returns true if the car's look id changed.
-- Parts previewed in Rafi's Garage and not bought, by car handle: left out of every look read from that car. Some
-- parts don't come off when the shop takes them off (a Rim Colorway on a car that had none: the game still lists it,
-- 2026-12-19), and the car's look must not keep what the player only looked at. For this session: the next copy of the
-- car is made from the look, so it doesn't have them.
local unwanted: { [string]: { [number]: boolean } } = {}

local function update_look(c: Core.Car, h: string): boolean
	local items = G.read_look(h)
	local skip = unwanted[h]
	if skip then
		local kept = {}
		for _, x in items do if not skip[x] then table.insert(kept, x) end end
		items = kept
	end
	local id = looks.put(items, keep_set())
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
				say(car_title(c) .. ": the model didn't load; not shown on the lot this time")
				r.stopped = true; G.model_done(job.model); job = nil
			end
			return
		end
		local how, why = G.create(job.model, job.x, job.y, job.z + 0.5, job.h)
		if how == "wait" then return end
		if how == "refused" then
			say(car_title(c) .. ": the game refused to create it (" .. tostring(why) .. ")")
			r.stopped = true; G.model_done(job.model); job = nil
			return
		end
		job.phase, job.t = "find", 0
	else
		local boat = is_boat(job.model)
		-- a boat bobs and drifts as it lands on the water: looked for a little wider
		local v = G.car_at(job.x, job.y, job.z, if search(job.model) then FIND_M * 2 else FIND_M, job.model, search(job.model))
		if v and not claimed(v) and not G.game_registered(v) then
			local deliver = job.deliver
			G.claim(v)
			G.not_stolen(v)
			if boat then G.anchor(v, true) end
			G.model_done(job.model)
			-- a version on another mod kit than the model's own (Valiant Tempesta: the police kit): only a freshly
			-- made car takes the kit change, so the preset goes on first, then the look
			local vs = if c.ver then versions_of(c.model) else nil
			if vs and c.ver and vs.k[c.ver] then
				local pok, perr = pcall(G.N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", v, c.ver)
				say(string.format("%s: its version's kit put on first (%s)", car_title(c), if pok then "ok" else tostring(perr)))
			end
			local items = if c.look then looks.get(c.look) else nil
			if items and #items > 0 then paint(v, items, car_title(c) .. (if deliver then " delivered" else " on its slot")) end
			job = nil
			if deliver then
				r.made = v -- ours: when it's put away later, it gets the vehicle delete (the gentle one doesn't take)
				finish_delivery(c, r, v)
			else
				r.copy, r.theirs, r.made, r.born = v, false, v, clock
				-- Saved health is put back later, step by step (tick_heal): set at once on a freshly made car it wrecked
				-- the car (a Patriot set to 66/58 read 100/100, then burned out, 2026-12-17).
				if c.eng or c.body then r.heal = { t = 0, step = 0 } end
			end
		elseif job.t > FIND_WAIT_S then
			if job.deliver then
				G.model_done(job.model); job = nil
				drop_delivery("the car was made but not found", "Delivery called off. Try again.")
				return
			end
			say(car_title(c) .. ": created, but not found on its slot")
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
			say(string.format("%s: you're on slot %d; it's shown once you've moved off", car_title(c), c.slot))
		end
		return false
	end
	local v = G.any_car_at(s[1], s[2], s[3], clearance(c.model), search(c.model))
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
		say(string.format("%s: slot %d is taken by a %s; it %s", car_title(c), c.slot, what, why))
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
		say(string.format("%s: putting its %s health back wrecked it; not done again this session", car_title(c), part))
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
		say(string.format("%s: body health %d%% put back (reads %s)", car_title(c), c.body, tostring(b)))
	else
		r.heal = nil
		local e, b = G.health(h)
		say(string.format("%s: health back on, still whole (reads %s/%s)", car_title(c), tostring(e), tostring(b)))
	end
end

local function tick_parked(c: Core.Car, r: Run, inside: string?, px: number, py: number, pz: number, dt: number)
	-- you got into it: it's out, an ordinary game car from now on
	if inside and r.copy == inside then
		if is_boat(c.model) then G.anchor(inside, false) end
		G.release(inside)
		r.car, r.copy, r.other, r.look_t = inside, nil, false, 0
		c.state = "out"
		commit(state :: Core.State)
		say(car_title(c) .. " taken out of the lot")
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
			-- never a car registered the game's way: its trunk opens the player's stash, and the game keeps it
			if G.exists(r.verify.h) and r.verify.tries < 3 and G.last_vehicle() ~= r.verify.h
				and not G.game_registered(r.verify.h) then
				r.verify.tries += 1
				r.verify.t = 0
				if is_boat(c.model) then G.anchor(r.verify.h, false) end -- an anchored boat may not let go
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
				-- "the delete didn't take": under VISE 0.8.0 a script's delete clears the handle and the vehicle stays
				-- (2026-12-18, even on a car the script just made). Harmless: it's kept and picked up again here.
				local why = if G.game_registered(r.verify.h) then "it's registered with the state too; the game keeps it"
					elseif G.last_vehicle() == r.verify.h then "it's your last car" else "the delete didn't take; it's kept here"
				say(car_title(c) .. ": you left; it stays on the slot (" .. why .. ") until the game clears it"
					.. string.format(" [%d tries, %s]", r.verify.tries or 1, if r.made == r.verify.h then "ours: the vehicle delete" else "not made by us"))
			else
				r.copy = nil
				say(car_title(c) .. ": you left; put away until you're back" ..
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
			say(string.format("%s: putting its %s health back wrecked it; not done again this session", car_title(c), part))
			r.heal = nil
		end
		if r.made == r.copy and r.born and clock - r.born < 20 then
			-- wrecked moments after we made it: it came out wrong (under something, in the ground), so it's not on
			-- the books as damaged; removed, and not tried again this session
			say(car_title(c) .. " came out wrong on its slot (wrecked straight away); removed, not counted as damage")
			G.remove_own(r.copy :: string)
			r.copy, r.stopped, r.heal = nil, true, nil
			return
		end
		-- burnt out or blown up on its space: a wreck isn't kept. Fully damaged on the books, and a fresh copy takes
		-- its place (a delivery brings it back fixed, at the full repair cost or a free run).
		c.eng, c.body = 0, 0
		commit(state :: Core.State)
		say(car_title(c) .. " was wrecked on its slot; fully damaged on the books, not shown again this session")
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
			local o = G.game_car_at(s[1], s[2], s[3], clearance(c.model) + 1.0, search(c.model))
			if o and o ~= r.copy and o ~= inside and o ~= G.last_vehicle() and not claimed(o) then
				local pop = G.pop_type(o)
				if (pop == 6 or pop == 8) and G.driver_free(o) then
					if (d > CLEAR_NEAR_M and not G.on_screen(o)) or d > CLEAR_FAR_M then
						G.remove(o)
						say(string.format("cleared a %s that turned up on top of the %s at %s", title(G.model(o)),
							car_title(c), LOTS[c.lot].name))
					elseif r.blocked ~= "on" .. tostring(o) then
						r.blocked = "on" .. tostring(o)
						say(string.format("a %s turned up on top of the %s; cleared once you look away", title(G.model(o)), car_title(c)))
					end
				end
			end
		end
	end
	if G.exists(r.copy) and r.frozen and d < SPAWN_M then
		-- collected from far away: frozen on the slot until the ground around it was loaded
		r.frozen = false
		G.settle(r.copy :: string, is_boat(c.model))
	end
	if G.exists(r.copy) then
		if d > DESPAWN_M and not r.theirs then
			if is_boat(c.model) then G.anchor(r.copy :: string, false) end -- an anchored boat may not let go
			G.remove(r.copy :: string)
			r.verify = { h = r.copy :: string, t = 0 }
		end
		return
	end
	r.copy, r.theirs = nil, false
	if d < SPAWN_M and not r.stopped and not job then
		local boat = is_boat(c.model)
		local there = G.car_at(s[1], s[2], s[3], if search(c.model) then FIND_M * 2 else FIND_M, c.model, search(c.model))
		if G.game_registered(there) then there = nil end -- the game's own registered car of that model: not ours
		if there and there ~= inside and not claimed(there, c.id) and G.wrecked(there) then
			-- a wreck of it on the slot: removed once; if the game keeps it, the slot waits until the game clears it
			if r.wreck ~= there then
				r.wreck = there
				if c.eng ~= 0 or c.body ~= 0 then c.eng, c.body = 0, 0; commit(state :: Core.State) end
				G.remove(there)
				say(car_title(c) .. ": a wreck of it was on its slot; fully damaged on the books, removing it")
			elseif not r.wreck_logged then
				r.wreck_logged = true
				say(car_title(c) .. ": the game keeps the wreck; the slot waits until it's cleared")
			end
		elseif there and there ~= inside and not claimed(there, c.id) then
			r.copy = there
			G.claim(there)
			G.settle(there, boat) -- it may have been frozen there by a collection before a script reload
			say(car_title(c) .. ": still on its slot")
		elseif slot_clear(c, r, s, inside, d) then
			G.request_model(c.model)
			-- a boat goes on the water's surface as the game has it now
			local z = if boat then (G.water_z(s[1], s[2], s[3]) or s[3]) else s[3]
			job = { id = c.id, phase = "load", t = 0, model = c.model, x = s[1], y = s[2], z = z, h = s[4] }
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
	say(car_title(c) .. " is back at " .. (if LOTS[c.lot] then LOTS[c.lot].name else c.lot) .. why)
end

local function tick_out(c: Core.Car, r: Run, inside: string?, dt: number)
	r.collect_wait = math.max(0, r.collect_wait - dt)
	-- which car is it: the one we know, the one where it was last seen, or (after the game recreated it) your last
	-- car, if it's this model
	local was = out_pos[tostring(c.id)]
	local boat = is_boat(c.model)
	if not G.exists(r.car) then
		r.car = nil
		if was then
			local v = G.car_at(was[1], was[2], was[3], if boat then 25.0 else 10.0, c.model, search(c.model))
			if v and not claimed(v, c.id) and not G.game_registered(v) then
				r.car = v
				if inside and inside ~= v then r.other = true end
				say(car_title(c) .. ": found where you left it")
			end
		end
		local last = G.last_vehicle()
		if not r.car and not r.other and last and G.model(last) == c.model and not claimed(last, c.id)
			and not G.game_registered(last) then
			r.car = last
		end
	end
	-- a delivered car is held (a mission car, with its map marker) until you get in; then it's an ordinary out car
	if r.held then
		if inside and inside == r.car then
			if boat then G.anchor(inside, false) end
			G.release(inside)
			r.held = nil
			drop_blip(r)
			say(car_title(c) .. " picked up")
		elseif not G.exists(r.car) then
			r.held = nil
			drop_blip(r)
		end
	end
	if inside then
		-- a mod shop's repair swaps in a new car of the same model: that one is ours now
		if inside ~= r.car and G.model(inside) == c.model and not claimed(inside, c.id) and not G.exists(r.car)
			and not G.game_registered(inside) then
			r.car = inside
			r.look_t = LOOK_EVERY_S
		end
		if inside == r.car then
			r.other = false
			r.look_t += dt
			if r.look_t >= LOOK_EVERY_S and garage_hold ~= inside then -- in Rafi's bay: parts on show aren't bought yet
				r.look_t = 0
				if update_look(c, inside) then commit(state :: Core.State) end
			end
		else
			if not r.other then say(car_title(c) .. ": you're using another vehicle; Sunshine collects it once you're a quarter mile away") end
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
				say(car_title(c) .. ": far away but the game says it's on screen; waiting until it isn't")
			end
			local s = slot_of(c)
			if far and not seen and s then
				note_health(c, h)
				G.move(h, s[1], s[2], if boat then (G.water_z(s[1], s[2], s[3]) or s[3]) else s[3], s[4])
				local mx, my, mz = G.pos(h)
				if G.dist(mx, my, mz, s[1], s[2], s[3]) < 3 then
					r.copy, r.theirs, r.frozen, r.stopped = h, true, true, false
					go_home(c, r, " (collected where you left it)")
				else
					r.collect_wait = COLLECT_RETRY_S
					say(car_title(c) .. ": couldn't move it back to its slot; trying again in 30 s")
				end
				return
			end
		end
		if inside then return end
		-- left on a free slot of its lot: parked there, as it is
		local lot = LOTS[c.lot]
		if not lot then return end
		local cx, cy, cz = G.pos(r.car :: string)
		-- a boat's middle sits further from where it's tied up, and the water moves it about; a long one more so
		-- (a 61 m Flatdeck tied up well sat 10.8 m along its slip, 2026-12-18): a quarter of its length, 9 m at least
		-- an aircraft is landed or taxied in by hand, never quite on the mark: a third of its length, 9 m at least
		local best_d0 = if boat then math.max(PARK_M * 1.5, (length_of(c.model) or 0) / 4)
			elseif is_air(c.model) then math.max(PARK_M * 1.5, (length_of(c.model) or 0) / 3) else PARK_M
		local best, best_d = nil, best_d0
		local kind, size = kind_of(c.model), size_of(c.model)
		for i, s in slots(lot) do
			local owner = Core.slot_owner(state :: Core.State, c.lot, i)
			local d = G.dist(cx, cy, cz, s[1], s[2], s[3])
			-- only a space that takes it (a plane never goes on the helipad) and is big enough
			local fits = Core.slot_takes(lot, i, kind) and not (size and Core.slot_max(lot, i) and size > (Core.slot_max(lot, i) :: number))
			if d < best_d and fits and (owner == nil or owner.id == c.id) then best, best_d = i, d end
		end
		if best then
			local h = r.car :: string
			c.slot, c.state = best, "parked"
			remember_pos(c.id, nil)
			r.copy, r.car, r.theirs, r.stopped = h, nil, false, false
			G.claim(h)
			if boat then G.anchor(h, true) end
			update_look(c, h)
			note_health(c, h)
			commit(state :: Core.State)
			say(string.format("%s %s at %s, %s (engine %d%%, body %d%%)", car_title(c),
				if boat then "tied up" elseif is_air(c.model) then "put away" else "parked",
				lot.name, space_name(lot, best), c.eng or 100, c.body or 100))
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
-- The game's notices show about 40 characters of their line and cut the rest (2026-12-18): keep each one short.
local function sunshine(line: string) card("Sunshine", "sunshine", line) end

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

drop_delivery = function(why: string, line: string?)
	local dv = delivery
	delivery = nil
	if not dv then return end
	local c = state and Core.car(state :: Core.State, dv.id)
	local what = if c then car_title(c) else "the vehicle"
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
	sunshine(line or "Delivery called off.")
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
	say(string.format("%s delivered (%s%s)", car_title(c), if r.blip then "marked on the map" else "no map marker",
		if fixed then ", repaired" else ""))
	-- short: the game cuts a notice's line at about 40 characters (the map marker says where it is)
	local name = Core.short_title(car_title(c))
	sunshine(if dv and dv.free then Data.driver.name .. " brought your " .. name .. "." else "Your " .. name .. " is here.")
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
	local boat = is_boat(c.model)
	local x, y, z, h
	if boat then
		x, y, z, h = G.water_spot(px, py, pz, G.heading(inside or me), dv.rings[dv.ring], length_of(c.model) or 12,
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
				return drop_delivery(if boat then "there's no open water near you we could bring it to" else "there's no road near you we could use",
					if boat then "No open water near you." else "No road near you to bring it to.")
			end
			dv.eta = dv.t + 3 -- try again in a moment: you may be moving
		end
		return
	end
	if dv.track and not dv.said then
		dv.said = true
		vise.log(string.format("[real-garages] %s: no proper road near you; brought beside a track, %.0f m away",
			car_title(c), G.dist(px, py, pz, x :: number, y :: number, z :: number)))
	end
	local v = nil
	if c.state == "parked" and G.exists(r.copy) then v = r.copy
	elseif c.state == "out" and G.exists(r.car) then v = r.car end
	if v then
		if boat then G.anchor(v :: string, false) end
		G.move(v :: string, x :: number, y :: number, z :: number, h :: number)
		G.settle(v :: string, boat)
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
	local fee = fee_of(c.model) or 0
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
		garage = { parent = Data.blips.parent or SAFEHOUSE, sprite = sprite, sprite_color = if sprite then nil else 0x2EC4B6, frame_color = 0x0F5C57 },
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
			text = if kind == "for_sale" then name .. " (for sale)" else name })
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

-- Where Rafi's back door is: the data file's, unless Field Tools moved it (kept in the mod's storage).
local function garage_bay(): { number }
	local b = vise.storage.get("garage_bay")
	if type(b) == "table" and #b >= 4 then return b end
	return Data.garage.bay
end

-- Rafi's Garage on the map, at the back door, from the start (no lot needed: anyone can use the shop).
local function tick_garage_blip()
	if lot_blips["__garage"] then return end
	local b = garage_bay()
	local id, ui = lot_blip_add("garage", Data.garage.name, b[1], b[2], b[3])
	lot_blips["__garage"] = { id = id or 0, kind = "garage", ui = ui } -- 0: refused, not tried again this session
	say(if id then "map marker on " .. Data.garage.name else "the game refused a map marker for " .. Data.garage.name)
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
			x, y, z = x / #sl, y / #sl, z / #sl
			if lot.marker then x, y, z = lot.marker[1], lot.marker[2], lot.marker[3] end
			local id, ui = lot_blip_add(want, lot.name, x, y, z)
			lot_blips[lot.id] = { id = id or 0, kind = want, ui = ui } -- 0: refused, not tried again this session
			say(if id then string.format("map marker on %s (%s, %s)", lot.name, if want == "owned" then "yours" else "for sale",
				if ui then "our style" else "the game's style") else "the game refused a map marker for " .. lot.name)
		end
	end
	tick_garage_blip()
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

-- A reply VISE won't take (too big) must not stop the script: the app gets the reason instead.
local function reply(id, ok, v)
	local sent, err = pcall(vise.events.emit, "phone_kit.reply", { id = id, ok = ok, v = v })
	if not sent then
		say("couldn't answer the app: " .. tostring(err))
		pcall(vise.events.emit, "phone_kit.reply", { id = id, ok = false, v = "Sunshine couldn't answer: " .. tostring(err) })
	end
end

-- The nearest lot that takes this kind of vehicle (land, water; nil: any lot), and how far it is (lot_point).
local function lot_here(kind: string?): (any?, number?)
	local px, py, pz = G.pos(G.me())
	local best, best_d = nil, nil
	for _, lot in Data.lots do
		local s = lot_point(lot)
		if s and (kind == nil or Core.lot_takes(lot, kind :: string)) then
			local d = G.dist(px, py, pz, s[1], s[2], s[3])
			if best_d == nil or d < best_d then best, best_d = lot, d end
		end
	end
	return best, best_d
end

-- The vehicle you're in, and whether and where it can be registered. rafi: the car in Rafi's bay instead (0.11.0):
-- registered from there to one of your lots (o.lots, nearest first), and a tracker doesn't stop it (Rafi takes it out
-- as part of the job).
local function current_offer(s: Core.State, rafi: string?): any
	local v = rafi or G.current_vehicle()
	if not v then return nil end
	local model = G.model(v)
	local o: any = { title = version_name(model, standout_seen(v)) or title(model),
		category = if info(model) then (info(model) :: any)[3] else "Unknown" }
	for id, r in R do
		if r.car == v or r.copy == v then
			o.registered = id
			return o
		end
	end
	note_armed(v)
	local fee, exact = fee_of(model)
	o.fee = fee
	if not fee then o.why = exact; return o end
	-- a car still carrying a tracker (a stolen one) isn't put on the books: Rafi takes trackers out (0.11.0)
	local trk = G.trackers_on(v)
	if #trk > 0 then
		-- "advanced" (the red icon, item 0xBCD8A25F, the one the tracker HUD names) or "standard" (yellow); the app
		-- shows which, either way Rafi takes it out first
		o.tracker = if table.find(trk, 0xBCD8A25F) then "advanced" else "standard"
		o.why = "Marv: it's still carrying a tracker. Take it to Rafi's Garage first."
		if not rafi then return o end
		o.why = nil
	end
	o.off_books = exact == "off_books"
	o.estimate = exact == false
	o.model = if info(model) then (info(model) :: any)[1] else model
	if exact == "armed" then
		local class = armed_class(model) :: string
		o.armed = { label = Data.armed.classes[class].label, listed = Data.armed.models[o.model] ~= nil }
	end
	local kind = kind_of(model)
	local len = if kind == "water" or Core.is_air(kind) then length_of(model) else nil
	-- in an off-the-books category (a Cargobob, a Police Maverick), the size price times off_books_x
	local x = if Data.off_books[o.category] then Data.off_books_x else 1
	if x > 1 and (exact == "boat" or exact == "air") then o.off_books = true end
	if exact == "boat" then o.boat = { feet = Core.feet(len :: number), per_foot = Data.boats.per_foot * x } end
	if exact == "armed" then
		-- priced by its weapons, not its size: the size line still shows what it is
		o.air = { feet = Core.feet(len or 0), what = if kind == "heli" then "Helicopter" else "Plane" }
		o.off_books = false
	end
	if exact == "air" then
		o.air = { feet = Core.feet(len :: number),
			per_foot = Data.aircraft[if kind == "heli" then "Helicopters" else "Planes"].per_foot * x,
			what = if kind == "heli" then "Helicopter" else "Plane" }
	end
	if rafi then
		-- every lot you own that takes it, nearest first, with its free space (or why there's none)
		local px, py, pz = G.pos(v)
		local list = {}
		for _, lot in Data.lots do
			if s.lots[lot.id] and Core.lot_takes(lot, kind) then
				local slot, why, biggest = Core.pick_slot(s, lot, #slots(lot), kind, size_of(model))
				local p = lot_point(lot)
				table.insert(list, { id = lot.id, name = lot.name, slot = slot,
					space = if slot then space_name(lot, slot) else nil,
					d = if p then G.dist(px, py, pz, p[1], p[2], p[3]) else 1e9,
					why = if slot then nil elseif why == "big" and biggest then
						string.format("takes up to %d ft", Core.feet(biggest)) else "full" })
			end
		end
		table.sort(list, function(a, b) return a.d < b.d end)
		o.lots = list
		for _, l in list do if l.slot then o.ok = true end end
		if #list == 0 then o.why = "Marv: you need a Sunshine lot to keep it at first."
		elseif not o.ok then o.why = "Marv: every lot you own is full for this one." end
		return o
	end
	local lot, d = lot_here(kind)
	if not (lot and s.lots[lot.id] and (d :: number) <= lot.radius) then
		o.why = if kind == "water" then "Bring it to one of your Sunshine slips to register it."
			elseif kind == "heli" then "Land it at one of your Sunshine helipads or hangars to register it."
			elseif kind == "plane" then "Bring it to one of your Sunshine hangars to register it."
			else "Drive it to one of your Sunshine lots, or Rafi's Garage, to register it."
		return o
	end
	o.lot = lot.name
	-- the first free space that takes it and is big enough (an aircraft by its widest reach: length or wingspan)
	local slot, why, biggest = Core.pick_slot(s, lot, #slots(lot), kind, size_of(model))
	if not slot then
		o.why = if why == "big" and biggest then string.format("At %d ft it's too big for %s. It takes up to %d ft.",
			Core.feet(size_of(model) :: number), lot.name, Core.feet(biggest)) else lot.name .. " is full."
		return o
	end
	o.ok, o.slot = true, slot
	return o
end

-- One list as JSON text for the app, cut into pieces VISE takes: an event's text values are 4 KiB at most
-- (max_event_string_bytes), its values 512 and the whole message 32 KiB. A piece never ends inside a UTF-8
-- character. The page joins the pieces and parses them. A status near the 32 KiB cap is logged once a session.
local PIECE = 3800
local pack_total, pack_warned = 0, false
local function pack(v: any): { string }
	local j = Core.json(v)
	local out, at = {}, 1
	while at <= #j do
		local stop = math.min(#j, at + PIECE - 1)
		-- back off a continuation byte (10xxxxxx) so a character isn't split
		while stop < #j and stop > at and bit32.band(string.byte(j, stop + 1), 0xC0) == 0x80 do stop -= 1 end
		table.insert(out, string.sub(j, at, stop))
		at = stop + 1
	end
	pack_total += #j
	return out
end


-- What a Spending entry is for, as shown: since 2026-12-21 the save keeps a lot's id, and "-" for the LLC and the
-- driver, instead of their names (the worst-case save was over our size target); older saves keep the full names.
local function spend_what(t: any): string
	if t.kind == "lot" then
		for _, lot in Data.lots do if lot.id == t.what then return lot.name end end
	elseif t.what == "-" and t.kind == "llc" then
		return "Sunshine Storage & Registry LLC"
	elseif t.what == "-" and t.kind == "driver" then
		return Data.driver.name .. ", driver & mechanic"
	end
	return t.what
end

local function status(): any
	if not state then return { open = false, why = closed, version = VERSION } end
	local s = state :: Core.State
	local px, py, pz = G.pos(G.me())
	local inside = G.current_vehicle()
	local lots = {}
	for _, lot in Data.lots do
		local first = lot_point(lot)
		table.insert(lots, {
			id = lot.id, name = lot.name, area = lot.area, blurb = lot.blurb, price = lot.price,
			owned = s.lots[lot.id] == true, slots = #slots(lot),
			water = Core.lot_takes(lot, "water"), max_ft = if lot.max_len_m then Core.feet(lot.max_len_m) else nil,
			spaces_text = lot.spaces_text, -- the listing's own line for a lot with mixed spaces (an airfield's stand and pad)
			-- "hangar" (takes planes) or "helipad" (helicopters only), nil for a lot or a marina
			air = if Core.lot_takes(lot, "plane") then "hangar" elseif Core.lot_takes(lot, "heli") then "helipad" else nil,
			names = lot.space_names,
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
			id = c.id, title = car_title(c), category = if info(c.model) then (info(c.model) :: any)[3] else "",
			standout = version_name(c.model, c.ver) ~= nil,
			where = where, parked = c.state == "parked", state = st, away = away, coming = coming,
			lot = c.lot, lot_name = if lot then lot.name else c.lot, slot = c.slot, space = space_name(lot, c.slot),
			boat = is_boat(c.model), air = is_air(c.model), kind = kind_of(c.model),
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
	-- the lists go as JSON text in pieces (see pack); the app joins and unpacks them
	pack_total = 0
	local out = {
		open = true, version = VERSION, llc = s.llc, llc_fee = Data.llc_fee, bank = G.bank(), packed = true,
		lots = pack(lots), cars = pack(cars), current = if s.llc then current_offer(s) else nil, notes = notes,
		from = Messages.from, messages = pack(msgs), unread = unread,
		spending = pack(spending(s)), dev = DEV,
		driver = { name = Data.driver.name, hired = s.driver, price = Data.driver.price, per_day = Data.driver.free_per_day,
			left = math.max(0, Data.driver.free_per_day - s.runs), offered = Core.msg(s, "driver") ~= nil },
	}
	-- quotes in the pieces are escaped again in the event: about a fifth more
	if pack_total > 24000 and not pack_warned then
		pack_warned = true
		say(string.format("the app's status is %d bytes, near VISE's 32 KiB cap for one message", pack_total))
	end
	return out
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
		table.insert(recent, { kind = t.kind, amount = t.amount, what = spend_what(t), ago = math.max(0, s.day - t.day) })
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

-- Puts v on the books at lot's space slot, for o.fee (o from current_offer). Shared by the app and Rafi's Garage.
local function register_car(s: Core.State, v: string, lot: any, slot: number, o: any): (boolean, string?)
	local t = Core.copy(s)
	local car: Core.Car = { id = t.next, model = G.model(v), lot = lot.id, slot = slot, state = "out" }
	t.next += 1
	table.insert(t.cars, car)
	update_look(car, v)
	car.ver = standout_of(car.model, G.read_look(v)) -- a standout keeps its name on the books
	Core.charge(t, "reg", o.fee, car_title(car), car.id)
	local ok, why = pay_for(s, t, o.fee)
	if not ok then return false, why end
	local r = run(car.id)
	r.car, r.other, r.look_t = v, false, 0
	G.not_stolen(v)
	say(string.format("%s registered at %s (slot %d) for $%d%s", car_title(car), lot.name, car.slot, o.fee,
		if o.off_books then " (off the books; model " .. tostring(o.model) .. ")"
			elseif o.estimate then " (estimated; model " .. tostring(o.model) .. ")" else ""))
	return true, nil
end

-- The app asks for its status every 1.5 s while it's open: that's how we know it's on screen (for the right stick).
local app_seen_t = -100.0

-- Lab: while on, logs every game script thread that starts or ends (thread id and script hash), to find the
-- script that opens the trunk stash. Off by default; Field Tools toggles it.
local lab_watch: { [number]: number }? = nil
local lab_watch_t = 0
local function script_threads(): { [number]: number }
	local out = {}
	pcall(G.N, "SCRIPT::SCRIPT_THREAD_ITERATOR_RESET", "->")
	for _ = 1, 256 do
		local ok, id = pcall(G.N, "SCRIPT::SCRIPT_THREAD_ITERATOR_GET_NEXT_THREAD_ID", "->i32")
		if not ok or type(id) ~= "number" or id == 0 then break end
		local ok2, h = pcall(G.N, "SCRIPT::GET_NAME_OF_SCRIPT_WITH_THIS_ID", "i32->u32", id)
		out[id] = if ok2 and type(h) == "number" then h else -1
	end
	return out
end
local function tick_watch(dt: number)
	if not lab_watch then return end
	lab_watch_t += dt
	if lab_watch_t < 0.1 then return end
	lab_watch_t = 0
	local now = script_threads()
	for id, h in now do
		if lab_watch[id] ~= h then vise.log(string.format("[real-garages] lab script started: thread %d, script 0x%08X", id, h % 0x100000000)) end
	end
	for id, h in lab_watch do
		if now[id] == nil then vise.log(string.format("[real-garages] lab script ended: thread %d, script 0x%08X", id, h % 0x100000000)) end
	end
	lab_watch = now
end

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
		Core.charge(t, "llc", Data.llc_fee, "-") -- the name comes from the kind (spend_what): fewer bytes in the save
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
		Core.charge(t, "lot", lot.price, lot.id) -- the lot's id; its name is looked up when shown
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
		local ok, why = register_car(s, v, lot_here(kind_of(G.model(v))), o.slot :: number, o)
		if not ok then return false, why end
	elseif fn == "ssr.deliver" then
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, "No such vehicle." end
		if is_air(car.model) then return false, "Marv's guys don't fly. Aircraft stay where you put them." end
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
				return false, string.format("It's right here at %s, %s.", lot.name, space_name(lot, car.slot))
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
			local what = car_title(car)
			Core.charge(t, "delivery", q.delivery, what, car.id)
			Core.charge(t, "repair", q.repair, what, car.id)
			local ok, why = pay_for(s, t, q.total)
			if not ok then return false, why end
		end
		-- a boat comes by water, and open water may be further off than a road
		local reach = if is_boat(car.model) then Data.water_delivery else Data.delivery
		local rings = {}
		local m = reach.min_m
		while m < reach.max_m do table.insert(rings, m); m += 20 end
		table.insert(rings, reach.max_m)
		delivery = { id = car.id, t = 0, eta = Data.delivery.eta_s, phase = "wait", ring = 1, rings = rings, tries = 0,
			paid = if q.free then 0 else q.total, free = q.free, fee_delivery = q.delivery, fee_repair = q.repair }
		say(string.format("%s requested for delivery (%s)", car_title(car),
			if q.free then "a free run" else string.format("$%d: $%d delivery, %.1f mi, $%d repairs", q.total, q.delivery, q.miles, q.repair)))
	elseif fn == "ssr.hire_driver" then
		if s.driver then return false, Data.driver.name .. " already works for you." end
		local owns = false
		for _ in s.lots do owns = true end
		if not owns then return false, "Marv only puts staff on a company that owns land." end
		local t = Core.copy(s)
		t.driver, t.runs = true, 0
		Core.charge(t, "driver", Data.driver.price, "-")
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
	elseif fn == "ssr.gps" then
		-- a map destination on the vehicle: its space, where it is now, or where it was last seen
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, "No such vehicle." end
		local r = R[car.id]
		if car.state == "out" and not (r and G.exists(r.car)) and not out_pos[tostring(car.id)] then
			return false, "Nobody's seen it since you took it out, so there's no telling where it is."
		end
		local x, y, z = car_pos(car)
		if car.state == "parked" then
			local lot = LOTS[car.lot]
			if lot and (lot.entrance or Core.lot_takes(lot, "water")) then
				local to = lot_gps(lot)
				if to then x, y, z = to[1], to[2], to[3] end
			end
		end
		if not x then return false, "There's no telling where it is." end
		local ok = pcall(G.N, "HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", x, y, z, 0)
		if not ok then return false, "The map wouldn't take the destination." end
		say(car_title(car) .. ": map destination set")
	elseif fn == "ssr.gps_lot" then
		local lot = LOTS[tostring(c.args and c.args[1])]
		if not lot then return false, "No such property." end
		local to = lot_gps(lot)
		if not to then return false, "There's no telling where it is." end
		local ok = pcall(G.N, "HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", to[1], to[2], to[3], 0)
		if not ok then return false, "The map wouldn't take the destination." end
		say(lot.name .. ": map destination set")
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
		say(car_title(car) .. "'s registration cancelled")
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
	elseif fn == "ssr.dev_air" then
		-- Lab (read-only), for aircraft: 1) every aircraft's size as the game gives it (for real_garages_aircraft.luau);
		-- 2) which GET_CLOSEST_VEHICLE flags find the aircraft you're in or last used (stand beside it: the search
		-- may skip the one you're sitting in), for G.AIR_FLAGS.
		local names = {}
		for key, m in Models do
			if Core.is_air(kind_of(key)) then table.insert(names, { key, m }) end -- by the game's answer: Cargobob too
		end
		table.sort(names, function(a, b) return a[2][1] < b[2][1] end)
		-- five to a line: VISE keeps 16 log lines a tick and drops the rest
		local row = {}
		for i, e in names do
			local l, w = G.dims(e[1])
			table.insert(row, string.format("%s = %s, -- %s, width %s", e[2][1], if l then string.format("%.1f", l) else "nil",
				e[2][2], if w then string.format("%.1f", w) else "nil"))
			if #row == 5 or i == #names then
				vise.log("[real-garages] aircraft sizes: " .. table.concat(row, " | "))
				row = {}
			end
		end
		local v = G.current_vehicle() or G.last_vehicle()
		if not v or not is_air(G.model(v)) then
			say(string.format("%d aircraft sizes logged; no aircraft to try the search on (get in one, then step out)", #names))
			return true, status()
		end
		-- the aircraft itself, listed or not: what the game says it is, its size, and what Sunshine would charge
		do
			local model = G.model(v)
			local l, w = G.dims(model)
			local fee, how = fee_of(model)
			vise.log(string.format("[real-garages] this aircraft: %s (%s), %s, game says %s, armed %s, length %s, wingspan %s, fee %s (%s)",
				title(model), model, if info(model) then (info(model) :: any)[3] else "not in the model list",
				tostring(G.model_type(model)), if G.has_weapons(v) then "yes" else "no", if l then string.format("%.1f", l) else "nil", if w then string.format("%.1f", w) else "nil",
				tostring(fee), tostring(how)))
		end
		local x, y, z = G.pos(v)
		local tries = { 0, G.NEAREST_FLAGS, G.BOAT_FLAGS }
		for b = 0, 22 do
			local bit = bit32.lshift(1, b)
			table.insert(tries, bit)
			table.insert(tries, bit32.bor(G.NEAREST_FLAGS, bit))
			table.insert(tries, bit32.bor(G.BOAT_FLAGS, bit))
		end
		local hits, seen = {}, {}
		for _, flags in tries do
			if not seen[flags] then
				seen[flags] = true
				for _, model in { 0, G.model(v) } do
					local ok, h = pcall(G.N, "VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, 15.0, model, flags)
					if ok and h == v then table.insert(hits, string.format("%d%s", flags, if model == 0 then "" else "(m)")) end
				end
			end
		end
		local line = string.format("aircraft search on the %s (%s, %s): found with flags %s", title(G.model(v)),
			G.model(v), if G.current_vehicle() == v then "you're in it" else "you're out of it",
			if #hits > 0 then table.concat(hits, " ") else "none")
		vise.log("[real-garages] " .. line)
		say(string.format("%d aircraft sizes logged; search: %d flag sets found it", #names, #hits))
	elseif fn == "ssr.dev_inspect" then
		-- Lab (read-only): what the game says about a car, to find why the game's registered cars open the trunk
		-- stash and others don't. The car you're in, else the nearest within 8 m.
		local me = G.me()
		local v = G.current_vehicle()
		if not v then
			local x, y, z = G.pos(me)
			for _, flags in { G.NEAREST_FLAGS, 0 } do
				local ok, h = pcall(G.N, "VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, 8.0, 0, flags)
				if ok and G.exists(h) then v = h; break end
			end
		end
		if not v then return false, "No car within 8 m." end
		local car = v :: string
		local function read(name: string, sig: string, ...: any): string
			local ok, r = pcall(G.N, name, sig, ...)
			if not ok then return "err" end
			if type(r) == "boolean" then return if r then "1" else "0" end
			if type(r) == "number" then return if r > 255 or r < -255 then string.format("0x%08X", r % 0x100000000) else tostring(r) end
			return tostring(r)
		end
		local ours = "no"
		for id, r in R do if r.car == car or r.copy == car then ours = "yes (car " .. id .. ")" end end
		local last = read("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
		local slots_en, slots_act = {}, {}
		for i = 0, 15 do
			table.insert(slots_en, read("ENTITY::_GET_ENTITY_INTERACTION_ENABLED", "h,i32->b", car, i))
			table.insert(slots_act, read("ENTITY::_GET_ENTITY_INTERACTION_ACTIVE", "h,i32->b", car, i))
		end
		local label = (c.args and type(c.args[1]) == "string") and c.args[1] or ""
		local lines = {
			string.format("inspect %s: %s (%s), sunshine %s", label, title(G.model(car)), G.model(car), ours),
			string.format("  pop %s, mission %s, stolen %s, lock %s, ours-thread %s, last-vehicle %s, in-it %s",
				read("ENTITY::GET_ENTITY_POPULATION_TYPE", "h->i32", car), read("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", car),
				read("VEHICLE::IS_VEHICLE_STOLEN", "h->b", car), read("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", car),
				read("ENTITY::_DOES_THREAD_OWN_THIS_ENTITY", "h->b", car), if last == car then "1" else "0",
				if G.current_vehicle() == car then "1" else "0"),
			string.format("  inventory hash %s, linked interaction %s",
				read("ENTITY::_GET_INVENTORY_HASH_FROM_ENTITY", "h->i32", car), read("ENTITY::_GET_LINKED_INTERACTION_HASH_OF_ENTITY", "h->u32", car)),
			string.format("  decor 0x05C88851 exists %s value %s, decor-string 0xD1A4510E %s",
				read("DECORATOR::DECOR_EXIST_ON", "h,i32->b", car, 0x05C88851), read("DECORATOR::DECOR_GET_BOOL", "h,i32->b", car, 0x05C88851),
				read("DECORATOR::_DECOR_GET_STRING", "h,i32->i32", car, 0xD1A4510E - 0x100000000)),
			"  interaction enabled 0-15: " .. table.concat(slots_en, ""),
			"  interaction active  0-15: " .. table.concat(slots_act, ""),
		}
		-- The decorators the game's summon and stash scripts touch (traces of 2026-12-18), and the car's own
		-- trunk inventory: its id, whether it may have one, and which entity the game says owns that id.
		local decs = {}
		for _, d in LAB_DECORS do
			local has = read("DECORATOR::DECOR_EXIST_ON", "h,i32->b", car, s32(d.hash))
			local val = ""
			if has == "1" and d.kind == "int" then val = "=" .. hex32(pcall(G.N, "DECORATOR::DECOR_GET_INT", "h,i32->i32", car, s32(d.hash))) end
			if has == "1" and d.kind == "bool" then val = "=" .. read("DECORATOR::DECOR_GET_BOOL", "h,i32->b", car, s32(d.hash)) end
			table.insert(decs, string.format("%08X %s%s", d.hash, has, val))
		end
		table.insert(lines, "  decorators (hash exists=value): " .. table.concat(decs, ", "))
		local okid, inv = pcall(G.N, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE", "h->i32", car)
		local owner = "?"
		if okid and type(inv) == "number" then
			local oko, ent = pcall(G.N, "INVENTORY::_WORLD_GET_ENTITY_FROM_INVENTORY_ID", "i32->h", inv)
			owner = if not oko then "err" elseif ent == car then "this car" elseif ent == me then "you" elseif G.exists(ent) then "other " .. tostring(ent) else "none"
		end
		table.insert(lines, string.format("  trunk inventory id %s (can have one %s, owned by %s); your inventory %s",
			if okid then hex32(true, inv) else "err " .. tostring(inv),
			read("INVENTORY::_INVENTORY_CAN_VEHICLE_HAVE_INVENTORY", "h->b", car), owner,
			hex32(pcall(G.N, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", me))))
		-- the build (2026-12-21, for the Valiant Tempesta's missing body): every part the game lists, and what each slot
		-- holds (the body slot D418625E first), to copy a working car of a build Rafi can't make whole yet
		local parts = {}
		for _, x in G.parts_on(car) or {} do table.insert(parts, string.format("%08X", x)) end
		table.insert(lines, string.format("  %d parts: %s", #parts, table.concat(parts, " ")))
		local slots = { string.format("D418625E=%08X", G.part_in(car, 0xD418625E)) }
		for _, sl in G.slots_of(car) do
			local p = G.part_in(car, sl)
			if p ~= 0 and sl ~= 0xD418625E then table.insert(slots, string.format("%08X=%08X", sl, p)) end
		end
		table.insert(lines, "  slots: " .. table.concat(slots, " "))
		local vs = versions_of(G.model(car))
		table.insert(lines, "  standout: " .. tostring(version_name(G.model(car), standout_of(G.model(car), G.read_look(car)) or 0) or "none")
			.. (if vs then "" else " (no presets known)"))
		for _, l in lines do vise.log("[real-garages] lab " .. l) end
		say("inspected the " .. title(G.model(car)) .. " (see the log)")
	elseif fn == "ssr.dev_owned" then
		-- Lab (changes the car, not the save): marks the car you're sitting in as owned by the player, to see
		-- whether its trunk then opens your stash like a car registered the game's way.
		local v = G.current_vehicle()
		if not v then return false, "Get in the car first." end
		local ok, err = pcall(G.N, "VEHICLE::SET_VEHICLE_HAS_BEEN_OWNED_BY_PLAYER", "h,b->", v, true)
		vise.log(string.format("[real-garages] lab owned: SET_VEHICLE_HAS_BEEN_OWNED_BY_PLAYER(%s, true) -> %s",
			title(G.model(v :: string)), if ok then "ok" else tostring(err)))
		if not ok then return false, "The game refused: " .. tostring(err) end
		say("marked the " .. title(G.model(v :: string)) .. " as owned (lab)")
	elseif fn == "ssr.dev_setup" or fn == "ssr.dev_decor" then
		-- Lab (changes the car, not the save): what the game did to a registered car it summoned (trace,
		-- 2026-12-18): baked vehicle setup 0xFAAB6459 and equipped it, and set decorator 0x05C88851 true. Tried
		-- one at a time on the car you're sitting in, to see whether its trunk then opens your stash.
		local v = G.current_vehicle()
		if not v then return false, "Get in the car first." end
		local car = v :: string
		if fn == "ssr.dev_decor" then
			local ok, r = pcall(G.N, "DECORATOR::DECOR_SET_BOOL", "h,i32,b->b", car, 0x05C88851, true)
			vise.log(string.format("[real-garages] lab decor: DECOR_SET_BOOL(%s, 0x05C88851, true) -> %s %s",
				title(G.model(car)), tostring(ok), tostring(r)))
			say("decorator set on the " .. title(G.model(car)) .. " (lab)")
		else
			lab_setup_tries += 1
			local forced = lab_setup_tries % 2 == 0 -- the 4th argument isn't known: off first, on the next press
			local SETUP = 0xFAAB6459 - 0x100000000
			local ok, baked = pcall(G.N, "VEHICLE::_BAKE_VEHICLE_SETUP_FROM_DATA", "i32,u32,u64->u32", SETUP, 0, 0)
			local ok2, r = false, nil
			if ok and type(baked) == "number" then
				local b32 = if baked >= 0x80000000 then baked - 0x100000000 else baked
				ok2, r = pcall(G.N, "VEHICLE::_EQUIP_VEHICLE_SETUP_FORCED", "h,i32,i32,b->b", car, SETUP, b32, forced)
			end
			vise.log(string.format("[real-garages] lab setup: bake -> %s %s; equip(%s, p4 %d) -> %s %s",
				tostring(ok), if type(baked) == "number" then string.format("0x%08X", baked % 0x100000000) else tostring(baked),
				title(G.model(car)), if forced then 1 else 0, tostring(ok2), tostring(r)))
			say(string.format("trunk setup equipped on the %s (p4 %d, lab)", title(G.model(car)), if forced then 1 else 0))
		end
	elseif fn == "ssr.dev_owner_read" or fn == "ssr.dev_owner_copy" then
		-- Lab (changes the car, not the save): the game gave a summoned registered car an owner record
		-- (_SET_ENTITY_OWNER with a pointer). Read it off the game's car, then write it onto one of ours, to see
		-- whether the trunk checks it. The record's size isn't known: a 1 KB zeroed buffer, and the log shows how
		-- much the game filled.
		local v = G.current_vehicle()
		if not v then return false, "Get in the car first." end
		local car = v :: string
		if fn == "ssr.dev_owner_read" then
			local b = buffer.create(1024)
			local ok, got = pcall(G.N, "ENTITY::_GET_ENTITY_MOST_RECENT_OWNER_DATA", "h,buf->b", car, b)
			local last = -1
			for i = 0, 1023 do if buffer.readu8(b, i) ~= 0 then last = i end end
			local hex = {}
			for i = 0, math.min(last, 255) do table.insert(hex, string.format("%02X", buffer.readu8(b, i))) end
			vise.log(string.format("[real-garages] lab owner read %s: %s %s, %d bytes filled: %s", title(G.model(car)),
				tostring(ok), tostring(got), last + 1, table.concat(hex, " ")))
			if ok and got == true and last >= 0 then lab_owner = b end
			say(string.format("owner record read: %s, %d bytes (lab)", tostring(got), last + 1))
		else
			if not lab_owner then return false, "Read an owner record off a car first." end
			local ok, err = pcall(G.N, "ENTITY::_SET_ENTITY_OWNER", "h,buf->", car, lab_owner)
			vise.log(string.format("[real-garages] lab owner copy onto %s: %s %s", title(G.model(car)), tostring(ok), tostring(err)))
			say("owner record copied onto the " .. title(G.model(car)) .. " (lab)")
		end
	elseif fn == "ssr.dev_decor_read" or fn == "ssr.dev_decor_copy" then
		-- Lab (changes the car, not the save): the stash script reads int decorator 0x45EEBD7D on the game's car
		-- before it builds the stash screen; the summon sets 0x8966D371 and removes 0x46AC052A. Read every one of
		-- them off the game's car, then copy what it has (and remove what it lacks) on the car you're sitting in.
		local v = G.current_vehicle()
		if not v then return false, "Get in the car first." end
		local car = v :: string
		if fn == "ssr.dev_decor_read" then
			local got, parts = {}, {}
			for _, d in LAB_DECORS do
				if d.kind == "string" then continue end
				local ok, has = pcall(G.N, "DECORATOR::DECOR_EXIST_ON", "h,i32->b", car, s32(d.hash))
				local rec: any = { has = ok and has == true }
				if rec.has and d.kind == "int" then
					local okv, val = pcall(G.N, "DECORATOR::DECOR_GET_INT", "h,i32->i32", car, s32(d.hash))
					rec.val = if okv then val else nil
				elseif rec.has then
					local okv, val = pcall(G.N, "DECORATOR::DECOR_GET_BOOL", "h,i32->b", car, s32(d.hash))
					rec.val = if okv then val else nil
				end
				got[d.hash] = rec
				table.insert(parts, string.format("%08X %s", d.hash, if rec.has then tostring(rec.val) else "absent"))
			end
			lab_decors = got
			vise.log(string.format("[real-garages] lab decorators read off %s: %s", title(G.model(car)), table.concat(parts, ", ")))
			say("decorators read off the " .. title(G.model(car)) .. " (lab)")
		else
			local got = lab_decors
			if not got then return false, "Read the decorators off the game's car first." end
			local parts = {}
			for _, d in LAB_DECORS do
				local rec = got[d.hash]
				if not rec then continue end
				local ok, r
				if not rec.has then
					ok, r = pcall(G.N, "DECORATOR::DECOR_REMOVE", "h,i32->b", car, s32(d.hash))
					table.insert(parts, string.format("%08X remove -> %s %s", d.hash, tostring(ok), tostring(r)))
				elseif d.kind == "int" and type(rec.val) == "number" then
					ok, r = pcall(G.N, "DECORATOR::DECOR_SET_INT", "h,i32,i32->b", car, s32(d.hash), s32(rec.val))
					table.insert(parts, string.format("%08X set %s -> %s %s", d.hash, hex32(true, rec.val), tostring(ok), tostring(r)))
				elseif d.kind == "bool" and type(rec.val) == "boolean" then
					ok, r = pcall(G.N, "DECORATOR::DECOR_SET_BOOL", "h,i32,b->b", car, s32(d.hash), rec.val)
					table.insert(parts, string.format("%08X set %s -> %s %s", d.hash, tostring(rec.val), tostring(ok), tostring(r)))
				end
			end
			vise.log(string.format("[real-garages] lab decorators copied onto %s: %s", title(G.model(car)), table.concat(parts, ", ")))
			say("decorators copied onto the " .. title(G.model(car)) .. " (lab)")
		end
	elseif fn == "ssr.dev_cargo" then
		-- Lab (changes the car, not the save): the game's registered car has no trunk inventory of its own (id
		-- 0xFFFFFFFF) and its trunk opens the stash; ours has a loot inventory. The summon calls
		-- _CLEAR_CARGO_FROM_VEHICLE(car, 1): call it the same way on the car you're in, and log the trunk id around it.
		local v = G.current_vehicle()
		if not v then return false, "Get in the car first." end
		local car = v :: string
		local before = hex32(pcall(G.N, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE", "h->i32", car))
		local ok, err = pcall(G.N, "VEHICLE::_CLEAR_CARGO_FROM_VEHICLE", "h,b->", car, true)
		local after = hex32(pcall(G.N, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE", "h->i32", car))
		vise.log(string.format("[real-garages] lab cargo: _CLEAR_CARGO_FROM_VEHICLE(%s, true) -> %s %s; trunk inventory %s -> %s",
			title(G.model(car)), tostring(ok), tostring(err), before, after))
		say(string.format("cargo cleared on the %s: trunk %s -> %s (lab)", title(G.model(car)), before, after))
	elseif fn == "ssr.dev_trunk_objects" then
		-- Lab (read only, 2026-12-21): the user saw a crate and a small tarp in a game-registered car's trunk: the crate
		-- gives "(LB) Loadout", the tarp covers the stored loot; Sunshine cars have neither. List the objects within
		-- 5 m of the car you're in (or your last car): attached to it or not, model, linked interaction, the object's
		-- own inventory id and who owns that id.
		local car = G.current_vehicle() or G.last_vehicle()
		if not car then return false, "Get in the car first (or stand by your last car)." end
		local cx, cy, cz = G.N("ENTITY::GET_ENTITY_COORDS", "h,b->v3", car, true)
		local okc, set = pcall(G.N, "ITEMSETS::CREATE_ITEMSET", "b->u64", true)
		if not okc or type(set) ~= "string" then return false, "Couldn't make an item set." end
		pcall(G.N, "ITEMSETS::_CLEAR_ITEMSET", "u64->", set)
		pcall(G.N, "ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,u64,i32->i32", cx, cy, cz, 5.0, set, 3)
		local oks, n = pcall(G.N, "ITEMSETS::GET_ITEMSET_SIZE", "u64->i32", set)
		n = if oks and type(n) == "number" then math.min(n, 96) else 0
		local attached, others = {}, {}
		local kit = {}
		for i = 0, n - 1 do
			local oki, item = pcall(G.N, "ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,u64->u64", i, set)
			local oke, h = false, nil
			if oki and type(item) == "string" and not string.match(item, "^0[xX]0*$") then
				oke, h = pcall(G.N, "MISC::_GET_ENTITY_FROM_ITEM", "u64->h", item)
			end
			if oke and G.exists(h) then
				local okm, model = pcall(G.N, "ENTITY::GET_ENTITY_MODEL", "h->u64", h)
				local ox, oy, oz = G.N("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
				local oka, to = pcall(G.N, "ENTITY::GET_ENTITY_ATTACHED_TO", "h->h", h)
				local on_car = oka and to == car
				local okl, link = pcall(G.N, "ENTITY::_GET_LINKED_INTERACTION_HASH_OF_ENTITY", "h->u32", h)
				local okv, inv = pcall(G.N, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_OBJECT", "h->i32", h)
				local owner = "?"
				if okv and type(inv) == "number" and inv ~= -1 and inv ~= 0xFFFFFFFF then
					local ok2, ent = pcall(G.N, "INVENTORY::_WORLD_GET_ENTITY_FROM_INVENTORY_ID", "i32->h", inv)
					owner = if not ok2 then "err" elseif ent == h then "itself" elseif ent == car then "the car" elseif G.exists(ent) then "other" else "none"
				end
				local line = string.format("%s model %s at %.2f m (dz %.2f)%s, link %s, inventory %s (%s)",
					tostring(h), if okm then tostring(model) else "err",
					G.dist(cx, cy, cz, ox, oy, oz), oz - cz,
					if on_car then ", ATTACHED to the car" elseif oka and G.exists(to) then ", attached to " .. tostring(to) else "",
					hex32(okl, link), hex32(okv, inv), owner)
				table.insert(if on_car then attached else others, line)
				if on_car and okm then
					local fx, fy, fz = G.N("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", car, ox, oy, oz)
					table.insert(kit, { model = model, off = { fx, fy, fz }, yaw = G.heading(h) - G.heading(car), h = h, from = car })
				end
			end
		end
		pcall(G.N, "ITEMSETS::DESTROY_ITEMSET", "u64->", set)
		local okt, tinv = pcall(G.N, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE", "h->i32", car)
		vise.log(string.format("[real-garages] lab trunk objects: %s %s, trunk inventory %s; %d objects within 5 m, %d attached to it",
			title(G.model(car)), tostring(car), hex32(okt, tinv), n, #attached))
		local shown = 0
		for _, l in attached do if shown < 12 then vise.log("[real-garages]   " .. l); shown += 1 end end
		for _, l in others do if shown < 14 then vise.log("[real-garages]   (loose) " .. l); shown += 1 end end
		if #kit > 0 then
			lab_trunk_kit = kit
			for _, k in kit do
				vise.log(string.format("[real-garages]   kept for Copy trunk objects: %s offset %.3f %.3f %.3f yaw %.1f", tostring(k.model), k.off[1], k.off[2], k.off[3], k.yaw))
			end
		end
		say(string.format("%s: %d attached object(s), %d nearby (lab, in vise.log)", title(G.model(car)), #attached, #others))
	elseif fn == "ssr.dev_propsets" then
		-- Lab (changes the car, not the save), 2026-12-21: a memory diff of two Comets (game-registered vs ours) found
		-- the game's car has no vehicle prop-set component (ECS vehicle component 0x28, read by the PROPSET natives),
		-- ours has one. List the car's prop sets (slots 0-7), delete them, and log the trunk inventory before/after.
		local v = G.current_vehicle()
		if not v then return false, "Get in the car first." end
		local car = v :: string
		local before = hex32(pcall(G.N, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE", "h->i32", car))
		local okn, num = pcall(G.N, "PROPSET::_GET_NUM_VEHICLE_PROP_SETS", "h->i32", car)
		local found, deleted = {}, 0
		if okn and type(num) == "number" and num > 0 then
			for i = 0, math.min(num, 8) - 1 do
				local okp, ps = pcall(G.N, "PROPSET::_GET_VEHICLE_PROP_SET", "h,i32->h", car, i)
				if okp and type(ps) == "string" and string.match(ps, "[^%z]") then
					table.insert(found, tostring(i))
					local okd, err = pcall(G.N, "PROPSET::_DELETE_PROP_SET", "h,b->", ps, true)
					if okd then deleted += 1 else table.insert(found, "(delete failed: " .. tostring(err) .. ")") end
				end
			end
		end
		local after = hex32(pcall(G.N, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE", "h->i32", car))
		vise.log(string.format("[real-garages] lab prop sets on %s: count %s, sets in slots [%s], deleted %d; trunk inventory %s -> %s",
			title(G.model(car)), tostring(num), table.concat(found, " "), deleted, before, after))
		say(string.format("%s: %s prop-set slots, %d set(s) deleted (lab): try the trunk", title(G.model(car)), tostring(num), deleted))
	elseif fn == "ssr.dev_trunk_move" then
		-- Lab (changes both cars, not the save): attach the game car's own trunk objects (kept by "Trunk objects") to
		-- the car you're in, at the same offsets. Does "(LB) Loadout" go with the crate?
		if #lab_trunk_kit == 0 then return false, "Read a game car's trunk objects first." end
		local v = G.current_vehicle()
		if not v then return false, "Get in the car first." end
		local car = v :: string
		local moved = 0
		for _, k in lab_trunk_kit do
			if G.exists(k.h) then
				local oka, err = pcall(G.N, "ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", k.h, car, -1,
					k.off[1], k.off[2], k.off[3], 0, 0, k.yaw, false, false, false, false, 2)
				local okc, on = pcall(G.N, "ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", k.h, car)
				vise.log(string.format("[real-garages] lab trunk move: %s attach %s %s, now on this car %s", tostring(k.model), tostring(oka), tostring(err), tostring(okc and on)))
				if okc and on then moved += 1 end
			end
		end
		say(string.format("moved %d trunk object(s) onto the %s (lab): try both trunks", moved, title(G.model(car))))
	elseif fn == "ssr.dev_trunk_copy" then
		-- Lab (changes the car, not the save): spawn the objects kept by "Trunk objects" and attach them to the car
		-- you're in, at the same offsets. Found and attached a moment later (VISE::_CREATE_OBJECT gives no handle).
		if #lab_trunk_kit == 0 then return false, "Read a game car's trunk objects first." end
		local v = G.current_vehicle()
		if not v then return false, "Get in the car first." end
		local car = v :: string
		local items = {}
		for _, k in lab_trunk_kit do
			local wx, wy, wz = G.N("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", car, k.off[1], k.off[2], k.off[3])
			table.insert(items, { model = k.model, off = k.off, yaw = k.yaw, at = { wx, wy, wz }, asked = false, next_ask = 0, tries = 0 })
		end
		lab_trunk_wait = { car = car, items = items, t = 0 }
		say("trunk objects asked for (lab): wait a moment, then try the trunk")
	elseif fn == "ssr.dev_item_link" then
		-- Lab (changes the car, not the save): registering a car at a mod shop links it to a vehicle item in the
		-- player's inventory (INVENTORY::_SET_ITEM_FOR_ENTITY(0xC0000003, car, item)) and its trunk opens the stash.
		-- The link is kept on the car; the item must exist. Links the car you're in to an item captured by the dev
		-- tracer (traces\\links.log), whose bytes sit in lib/real_garages_lab_item.luau (written by hand).
		local v = G.current_vehicle()
		if not v then return false, "Get in the car first." end
		local car = v :: string
		local okm, item = pcall(require, "real_garages_lab_item")
		if not okm or type(item) ~= "table" or type(item.hex) ~= "string" then return false, "No captured item yet." end
		local b = buffer.create(64)
		local i = 0
		for byte in string.gmatch(item.hex, "%x%x") do
			if i < 64 then buffer.writeu8(b, i, tonumber(byte, 16) :: number) end
			i += 1
		end
		local ok, err = pcall(G.N, "INVENTORY::_SET_ITEM_FOR_ENTITY", "i32,h,buf->", s32(item.inv or 0xC0000003), car, b)
		vise.log(string.format("[real-garages] lab item link: _SET_ITEM_FOR_ENTITY(0x%08X, %s, %d bytes of %s) -> %s %s",
			item.inv or 0xC0000003, title(G.model(car)), i, tostring(item.name), tostring(ok), tostring(err)))
		say(string.format("the %s is linked to %s (lab): try the trunk", title(G.model(car)), tostring(item.name)))
	elseif fn == "ssr.dev_item_unlink" then
		-- Lab (changes the car, not the save): before a summon deletes the old car the game unlinks it from its
		-- vehicle item (_SET_ITEM_FOR_ENTITY with an empty item), then links the new one. Same call on the car you're in.
		local v = G.current_vehicle()
		if not v then return false, "Get in the car first." end
		local car = v :: string
		local ok, err = pcall(G.N, "INVENTORY::_SET_ITEM_FOR_ENTITY", "i32,h,buf->", s32(0xC0000003), car, buffer.create(64))
		vise.log(string.format("[real-garages] lab item unlink: _SET_ITEM_FOR_ENTITY(0xC0000003, %s, empty) -> %s %s",
			title(G.model(car)), tostring(ok), tostring(err)))
		say("the " .. title(G.model(car)) .. " is unlinked from its item (lab)")
	elseif fn == "ssr.dev_stash_prompt" then
		-- Lab (B1): every summon registers interaction definition 0x05FA5BA2 on the new car
		-- (PLAYER::_REGISTER_STANDALONE_INTERACTION, then granted). Maybe the trunk's stash prompt: register the same
		-- definition on the car you're in, no words of ours, and see what the trunk offers. Press again to remove it.
		if lab_stash_prompt then
			local ok, err = pcall(G.N, "PLAYER::_UNREGISTER_STANDALONE_INTERACTION", "i32->", lab_stash_prompt)
			vise.log(string.format("[real-garages] lab stash prompt %d removed: %s %s", lab_stash_prompt, tostring(ok), tostring(err)))
			lab_stash_prompt = nil
			say("stash prompt removed (lab)")
			return true, status()
		end
		local v = G.current_vehicle()
		if not v then return false, "Get in the car first." end
		local car = v :: string
		local ok, id = pcall(G.N, "PLAYER::_REGISTER_STANDALONE_INTERACTION", "i32,v3,h,v3,b,b,i32,b->i32",
			0x05FA5BA2, 0, 0, 0, car, 0, 0, 0, false, false, 0, false)
		local granted, gerr = false, nil
		if ok and type(id) == "number" and id ~= 0 then
			lab_stash_prompt = id
			granted, gerr = pcall(G.N, "PLAYER::_GRANT_INTERACTION", "i32->", id)
		end
		vise.log(string.format("[real-garages] lab stash prompt on %s: register(0x05FA5BA2) -> %s %s, grant -> %s %s",
			title(G.model(car)), tostring(ok), tostring(id), tostring(granted), tostring(gerr)))
		if not lab_stash_prompt then return false, "The game made no interaction." end
		say("the game's stash interaction is on the " .. title(G.model(car)) .. " (lab): get out and try the trunk")
	elseif fn == "ssr.dev_watch" then
		if lab_watch then
			lab_watch = nil
			vise.log("[real-garages] lab script watch off")
			say("script watch off (lab)")
		else
			lab_watch = script_threads()
			local n = 0
			for id, h in lab_watch do n += 1; vise.log(string.format("[real-garages] lab script running: thread %d, script 0x%08X", id, h % 0x100000000)) end
			vise.log("[real-garages] lab script watch on, " .. n .. " running")
			say("script watch on: " .. n .. " running (lab)")
		end
	elseif fn == "ssr.dev_bay" then
		-- Rafi's bay where you are (in a car: where the car is), facing your way; 4 m counts as in it
		local me = G.me()
		local v = G.current_vehicle()
		local at = v or me
		local x, y, z = G.pos(at)
		vise.storage.set("garage_bay", { x, y, z, G.heading(at), 4 })
		vise.log(string.format("[real-garages] Rafi's bay put at { %.2f, %.2f, %.2f, %.2f }", x, y, z, G.heading(at)))
		say("Rafi's bay moved here")
	elseif fn == "ssr.dev_preset" then
		-- which preset is a model's factory look? Each press applies the next preset of the car's own kit; the parts
		-- that came and went are logged a moment later (the game fits parts a little after it's asked)
		local v = G.current_vehicle()
		if not v then say("Get in a car first"); return end
		local okp, P = pcall(require, "real_garages_presets")
		local mi = info(G.model(v))
		local list = okp and mi and P[string.lower(mi[1])]
		if not list then say("No presets known for this model"); return end
		preset_try.i = (if preset_try.car == v then preset_try.i else 0) % (#list - 1) + 1
		preset_try.car = v
		local preset = list[preset_try.i + 1]
		local before = {}
		for _, x in G.parts_on(v) or {} do before[x] = true end
		local ok, err = pcall(G.N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", v, preset)
		vise.log(string.format("[real-garages] preset %d/%d (%08X) on %s: %s", preset_try.i, #list - 1, preset,
			title(G.model(v)), if ok then "applied" else tostring(err)))
		preset_try.before, preset_try.t = before, 1.5
		say(string.format("Preset %d of %d applied (see the log)", preset_try.i, #list - 1))
	elseif fn == "ssr.dev_bay_reset" then
		vise.storage.set("garage_bay", nil)
		say("Rafi's bay back to the data file's")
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
			local first = lot_point(lot)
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

-- phone-kit check: Sunshine lives on phone-kit, whose plugin runs a web host that lists the apps and puts their
-- tiles on the phone. With the plugin missing (scripts copied without it: issue 2026-12-18) the scripts load, Marv's
-- notices show, and no app appears. Once a save is loaded we ask the host for its app list (phone-kit takes a second
-- list without adding tiles twice); no answer in PK_WAIT_S means no host: one notice a session, and the log says
-- what to install. The number of apps on the phone doesn't matter.
local PK_WAIT_S = 45
local pk = { asked = false, t = 0, answered = false, listed = false, warned = false }
vise.events.on("phone_kit.host", function(msg)
	if type(msg) ~= "table" or msg.t ~= "apps" then return end
	local was = pk.answered
	pk.answered = true
	pk.listed = false
	if type(msg.list) == "table" then
		for _, a in msg.list do if type(a) == "table" and a.id == "sunshine" then pk.listed = true end end
	end
	if not was then
		vise.log("[real-garages] phone-kit's host answered" .. (if pk.listed then "; Sunshine is on its list"
			else "; Sunshine is NOT on its list (is scripts\\phone_kit\\apps\\sunshine there?)"))
	end
end)

-- At a lot's entrance (a long pier's gate) a short notice says where its spaces are (lot.entrance_note), once a
-- session: picking the map icon gives no route out to the slips, and a blurb is easy to miss.
local GATE_M = 15
local gate_said: { [string]: boolean } = {}
local gate_t = 0
local function tick_gates(dt: number)
	gate_t += dt
	if gate_t < 1 then return end
	gate_t = 0
	if not (state and (state :: Core.State).llc) then return end -- before the LLC, the lots mean nothing to you
	local px, py, pz = G.pos(G.me())
	for _, lot in Data.lots do
		local e = lot.entrance
		if e and lot.entrance_note and not gate_said[lot.id] and G.dist(px, py, pz, e[1], e[2], e[3]) < GATE_M then
			gate_said[lot.id] = true
			sunshine(lot.entrance_note)
		end
	end
end

local function tick_phone_kit(dt: number)
	if pk.answered or pk.warned then return end
	if not pk.asked then
		pk.asked = true
		pcall(vise.events.emit, "phone_kit.to_host", { t = "hello" })
		return
	end
	pk.t += dt
	if pk.t < PK_WAIT_S then return end
	pk.warned = true
	say("phone-kit's app host never answered: install phone-kit with its plugin (plugins\\phone-kit.asi and its "
		.. "PhoneKit folder), not just its scripts; see the README")
	sunshine("No app: phone-kit's plugin is missing.")
end

-- Rafi's Garage ---------------------------------------------------------------------------------------------
-- The shop is its own script (real_garages_garage.luau), so its camera and menu never share this script's step budget.
-- It asks here where the bay is and whose car it's looking at, and tells us when to leave a car's look alone.

local function garage_radius(): number
	local b = vise.storage.get("garage_bay")
	return if type(b) == "table" and #b >= 5 then b[5] else Data.garage.radius
end

pcall(vise.exports.provide, "real_garages.garage", function(h: string?)
	local b = garage_bay()
	local out: any = { name = Data.garage.name, x = b[1], y = b[2], z = b[3], heading = b[4], radius = garage_radius(),
		dev = DEV, open = gen ~= nil, inside = Data.garage.inside, inside_max = Data.garage.inside_max,
		long_exit = Data.garage.long_exit, long_min = Data.garage.long_min,
		door = Data.garage.door, gen = gen }
	if h and G.exists(h) then
		out.title = title(G.model(h))
		out.base_title = out.title
		local mi = info(G.model(h))
		out.model_name = if mi then string.lower(mi[1]) else nil
		out.class = if mi then mi[3] else nil
		for id, r in R do
			if r.car == h or r.copy == h then out.sunshine = id end
		end
		local c = if out.sunshine and state then Core.car(state :: Core.State, out.sunshine) else nil
		if c then
			out.ver = c.ver
			out.title = car_title(c)
		else
			local ver = standout_seen(h)
			if ver then out.found_ver, out.title = ver, version_name(G.model(h), ver) or out.title end
		end
		out.game = G.game_registered(h)
	end
	return out
end)

-- Rafi's Presets (0.13.0): h was made into version ver (0 or nil: Back to Factory Look, no version). Its name goes on
-- the books with it. Returns the car's name now, or nil when h isn't one of ours.
pcall(vise.exports.provide, "real_garages.set_version", function(h: string, ver: number?)
	if not state or not h then return nil end
	local s = state :: Core.State
	for _, c in s.cars do
		local r = R[c.id]
		if r and (r.car == h or r.copy == h) then
			local new = if ver and ver ~= 0 then ver else nil
			if c.ver ~= new then
				c.ver = new
				commit(s)
				say(string.format("%s: version %s", car_title(c), if new then string.format("%08X", new) else "cleared"))
			end
			return car_title(c)
		end
	end
	return nil
end)

-- Rafi's fresh-car swap (0.13.0): a build on another mod kit (Valiant Tempesta) only takes on a newly made car, so
-- Rafi makes one, seats you in it and asks here to move the books over: old's record is new's now (same lot, same
-- space). True when old was one of ours.
pcall(vise.exports.provide, "real_garages.swap_car", function(old: string, new: string)
	if not state or not old or not new then return false end
	for id, r in R do
		if r.car == old or r.copy == old then
			if r.car == old then r.car = new end
			if r.copy == old then r.copy = new end
			if r.made == old then r.made = nil end
			r.other, r.look_t = false, 0
			local c = Core.car(state :: Core.State, id)
			say((if c then car_title(c) else tostring(id)) .. ": swapped for a fresh car at Rafi's")
			return true
		end
	end
	return false
end)

-- Rafi's swap, the fallback: an old car Rafi's delete and the plugin's (which removes only cars no script holds)
-- both left is deleted by Sunshine, which may hold it. Off its books first (swap_car did that), never the car you're in.
pcall(vise.exports.provide, "real_garages.drop_car", function(h: string)
	if not h or not G.exists(h) then return true end
	if h == G.current_vehicle() then say("drop_car: not the car you're in"); return false end
	for id, r in R do
		if r.car == h or r.copy == h then say("drop_car: still on the books (" .. tostring(id) .. ")"); return false end
	end
	pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
	pcall(G.N, "ENTITY::DETACH_ENTITY", "h,b,b->", h, false, false)
	G.remove(h)
	if G.exists(h) then G.remove_own(h) end
	return not G.exists(h)
end)

-- Registering at Rafi's (0.11.0). offer: what Marv would charge for h and the lots it could go to. register: puts h
-- on the books at that lot (its first free space). The shop takes the tracker out before it asks.
local function rafi_offer(h: string): any
	if not state then return { why = "Sunshine isn't open: " .. tostring(closed) } end
	local s = state :: Core.State
	if not s.llc then return { why = "Marv: form your LLC in the Sunshine app first." } end
	if not G.exists(h) then return { why = "No car here." } end
	local o = current_offer(s, h)
	if o and o.registered then return { registered = o.registered } end
	return o or { why = "No car here." }
end

pcall(vise.exports.provide, "real_garages.reg_offer", function(h: string)
	local o = rafi_offer(h)
	return { ok = o.ok == true, fee = o.fee, why = o.why, lots = o.lots, registered = o.registered,
		off_books = o.off_books, estimate = o.estimate }
end)

pcall(vise.exports.provide, "real_garages.reg_register", function(h: string, lot_id: string, cut: boolean?)
	local o = rafi_offer(h)
	if o.registered then return { ok = false, why = "Already registered." } end
	-- cut: Rafi took it out just now (the game may still list it for a moment)
	if not cut and #G.trackers_on(h) > 0 then return { ok = false, why = "Marv: take the tracker out first." } end
	if not o.ok then return { ok = false, why = o.why or "Marv can't take this one." } end
	local pick = nil
	for _, l in o.lots or {} do if l.id == lot_id and l.slot then pick = l end end
	if not pick then return { ok = false, why = "No free space there." } end
	local ok, why = register_car(state :: Core.State, h, LOTS[pick.id], pick.slot, o)
	if not ok then return { ok = false, why = why } end
	return { ok = true, lot = pick.name, space = pick.space, fee = o.fee }
end)

-- h: the car going into the bay (its look is left alone until it leaves); nil: it left, so read what it kept now.
-- skipped: when the car leaves, the parts it was shown but didn't buy (to leave out of its look); kept: the ones bought.
pcall(vise.exports.provide, "real_garages.garage_hold", function(h: string?, skipped: { number }?, kept: { number }?)
	local was = garage_hold
	garage_hold = h
	if h == nil and was then
		local set = unwanted[was] or {}
		for _, x in skipped or {} do set[x] = true end
		for _, x in kept or {} do set[x] = nil end
		unwanted[was] = if next(set) then set else nil
	end
	if h == nil and was and state then
		for _, c in (state :: Core.State).cars do
			local r = R[c.id]
			if r and r.car == was and G.exists(was) then
				if update_look(c, was) then
					commit(state :: Core.State)
					say(car_title(c) .. ": Rafi's work kept")
				end
				r.look_t = LOOK_EVERY_S - 1.5 -- and again shortly: the game fits parts a little after it's asked
			end
		end
	end
	return true
end)

local function tick_trunk_copy(dt: number)
	local w = lab_trunk_wait
	if not w then return end
	w.t += dt
	local left = 0
	for _, it in w.items do
		if not it.h and not it.asked and w.t >= it.next_ask then
			-- VISE refuses (0) while it has no object task token for this script: ask again a second later
			local ok, q = pcall(G.N, "VISE::_CREATE_OBJECT", "u64,v3,b->i32", it.model, it.at[1], it.at[2], it.at[3], false)
			it.tries += 1
			it.asked = ok and q == 1
			it.next_ask = w.t + 1
			if it.asked or it.tries == 1 then
				vise.log(string.format("[real-garages] lab trunk copy: ask %d for %s -> %s %s", it.tries, tostring(it.model), tostring(ok), tostring(q)))
			end
		end
		if not it.h and it.asked then
			local ok, h = pcall(G.N, "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", it.at[1], it.at[2], it.at[3], 0.3, it.model, 0, false)
			if ok and G.exists(h) then
				it.h = h
				local oka, err = pcall(G.N, "ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", h, w.car, -1,
					it.off[1], it.off[2], it.off[3], 0, 0, it.yaw, false, false, false, false, 2)
				local okc, on = pcall(G.N, "ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, w.car)
				vise.log(string.format("[real-garages] lab trunk copy: found %s, attach %s %s, attached %s", tostring(it.model), tostring(oka), tostring(err), tostring(okc and on)))
			end
		end
		if not it.h then left += 1 end
	end
	if left == 0 then
		say("trunk objects in place (lab): try the trunk")
		lab_trunk_wait = nil
	elseif w.t > 15 then
		local asks = {}
		for _, it in w.items do table.insert(asks, tostring(it.tries) .. (if it.asked then " asked" else " refused")) end
		say(string.format("trunk copy: %d object(s) never came (lab; %s)", left, table.concat(asks, ", ")))
		lab_trunk_wait = nil
	end
end

-- The game's trunk Loadout on our cars: rgvi-loadout.asi sets the bits the game sets on a car you registered its way
-- (docs/research/trunk-stash.md, labs 20-25). Every 2 s it's sent the handles of the cars that are ours right now
-- (parked copies and cars out), split into cars and bikes (bikes: no gear crate). Boats and aircraft have no trunk;
-- a car the game registered has its own.
local LOADOUT_EVERY_S = 2.0
local loadout_t = 0
local loadout_ready = false
local bikes: { [string]: boolean } = {}
local function is_bike(model: string): boolean
	if bikes[model] == nil then
		local function is(name: string): boolean
			local ok, r = pcall(G.N, name, "u64->b", model)
			return ok and r == true
		end
		bikes[model] = is("VEHICLE::IS_THIS_MODEL_A_BIKE") or is("VEHICLE::IS_THIS_MODEL_A_BICYCLE")
			or is("VEHICLE::IS_THIS_MODEL_A_QUADBIKE")
	end
	return bikes[model] :: boolean
end
local function hex(h: string): string
	return (string.gsub(h, ".", function(ch) return string.format("%02x", string.byte(ch)) end))
end
vise.events.on("rgvi.loadout.ready", function(p: any)
	if not loadout_ready then
		vise.log("[real-garages] loadout: rgvi-loadout " .. tostring(type(p) == "table" and p.version or "?") .. " is in"
			.. (if type(p) == "table" and p.on == false then ", but off (another game version?)" else ""))
	end
	loadout_ready = true
end)
pcall(vise.events.emit, "rgvi.loadout.hello", nil)

local function tick_loadout(dt: number)
	loadout_t += dt
	if loadout_t < LOADOUT_EVERY_S then return end
	loadout_t = 0
	if not loadout_ready then pcall(vise.events.emit, "rgvi.loadout.hello", nil); return end
	local cars, bikes_out, seen = {}, {}, {}
	for _, r in R do
		for _, v in { r.copy, r.car } do
			if v and not seen[v] and G.exists(v) and not G.game_registered(v) then
				seen[v] = true
				local model = G.model(v)
				local kind = kind_of(model)
				if kind ~= "water" and not Core.is_air(kind) then
					table.insert(if is_bike(model) then bikes_out else cars, hex(v))
				end
			end
		end
	end
	if #cars + #bikes_out > 0 then vise.events.emit("rgvi.loadout", { cars = cars, bikes = bikes_out }) end
end

-- Police and military builds tag the car law enforcement (79FBB0C5, from the preset): police who see you in one
-- go after you, on your books or not. Left as the game has it (the user's call, 2026-12-21: a police car the game
-- never lets you own is a workaround already). rgvi-loadout 1.6.0 can take the tag off (rgvi.untag) if that changes.

vise.on_tick(function(dt: number)
	if not vise.native.available() then return end
	pcall(tick_trunk_copy, dt)
	pcall(GameUI.update)
	pcall(preset_report, dt)
	pcall(tick_stick, dt)
	pcall(tick_watch, dt)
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
	pcall(tick_phone_kit, dt)
	pcall(tick_gates, dt)
	clock += dt
	world_dt += dt
	-- VISE stops the whole handler past 120,000 steps in one frame (the app's status plus the world did, with 12
	-- cars, 2026-12-18): a frame that answered the app leaves the world to the next frame, time and all
	if #batch > 0 then return end
	local wdt = world_dt
	world_dt = 0
	local ok, err = pcall(tick_world, wdt)
	if not ok then say("tick failed: " .. tostring(err)) end
	local lok, lerr = pcall(tick_loadout, wdt)
	if not lok then say("loadout failed: " .. tostring(lerr)) end
	local mok, merr = pcall(tick_messages)
	if not mok then say("messages failed: " .. tostring(merr)) end
end)

local missing = G.missing()
vise.log("[real-garages] v" .. VERSION .. " loaded" .. (if #missing > 0 then "; MISSING: " .. table.concat(missing, ", ") else "; all game calls found"))

-- On reload or unload: delete the cars we made, hand back the game's, so nothing is left as a "mission" car.
vise.on_unload(function()
	pcall(vise.exports.revoke, "real_garages.garage")
	pcall(vise.exports.revoke, "real_garages.set_version")
	pcall(vise.exports.revoke, "real_garages.swap_car")
	pcall(vise.exports.revoke, "real_garages.drop_car")
	pcall(vise.exports.revoke, "real_garages.garage_hold")
	pcall(forget_world)
	pcall(generators_back_on)
	lot_styles = nil
	pcall(GameUI.close_all)
	for _, key in pics do if type(key) == "string" then pcall(vise.gameui.picture_release, key) end end
end)
