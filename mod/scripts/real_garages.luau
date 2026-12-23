-- Real Garages VI (VISE Luau). Sunshine Storage & Registry: form the LLC, buy a lot, register vehicles there, and
-- they stay parked on its slots for real. Answers the Sunshine phone app (real_garages_phone.luau) with "ssr.*" calls.
--
-- Where things live (docs/DESIGN.md, "Save safety"):
--   the ledger (LLC, lots, vehicles) -> the story save's VISE blob, so it reverts with the save (real_garages_core)
--   vehicle looks                    -> this script's vise.storage, append-only (real_garages_looks)
--   cars on the lot                  -> spawned while you're near, removed when you leave; never in the game's data
--
-- A registered vehicle is either
--   parked  on its slot at its lot. Near the lot we show it there; getting in takes it out.
--   out     in the world, where you left it, with our marker on the map (Data.keep_out at most of its kind). While you drive it it's
--           an ordinary game car; left standing it's held, so the game doesn't clear it, and put back if it's gone
--           anyway. It's back on its slot when you leave it on a free slot of its lot, or when one more goes out and
--           it's the one you've gone longest without using. A car you've driven is moved, never deleted
--           (research/m0-lot.md).

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local LooksLib = require("real_garages_looks")
local Models = require("real_garages_models")
local Fees = require("real_garages_fees")
local BoatLengths = require("real_garages_boats")
local AirLengths = require("real_garages_aircraft")
local G = require("real_garages_game")
local Messages = require("real_garages_messages")
local Chat = require("real_garages_chat")
local Marv = require("real_garages_marv")
Marv.load(require("real_garages_marvtexts") :: any)
-- The dev tools app (dev/scripts: marking spots, placing lots' spaces) is answered only with lib/real_garages_dev.luau
-- installed, which says which tools are on: tools/install.ps1 -Dev puts both there; they're never in a release.
local dev_ok, dev_conf = pcall(require, "real_garages_dev")
local DEV = dev_ok == true
local DEV_ON: { [string]: boolean } = if DEV and type(dev_conf) == "table" and type(dev_conf.tools) == "table" then dev_conf.tools else {}
local DEV_APP = "ssr-dev"
local DEV_TOOL = { ["ssr.dev_mark"] = "mark", ["ssr.dev_near"] = "near", ["ssr.dev_add_slot"] = "slots", ["ssr.dev_reset_slots"] = "slots",
	["ssr.dev_bay"] = "bay", ["ssr.dev_bay_reset"] = "bay", ["ssr.dev_replay_msgs"] = "messages",
	["ssr.dev_fire_driver"] = "driver" }
local GameUI = require("game_ui") -- VISE's: map styles of our own, so the lots show on the pause map

local BLOB = "Real Garages VI"
local VERSION = Data.version
local SPAWN_M, DESPAWN_M, PARK_M, FIND_M = 120.0, 180.0, 6.0, 2.5
local MODEL_WAIT_S, FIND_WAIT_S, LOOK_EVERY_S, VERIFY_S = 6.0, 3.0, 10.0, 1.0
-- Too many out: the oldest is moved back onto its slot behind the look at the sky after a delivery, else once you can't
-- see it go: off screen and this far from you, or this far whatever the camera sees. The game refuses to delete a car
-- you've driven (2026-12-17), so the real car is moved, never deleted and copied.
local COLLECT_HIDDEN_M, COLLECT_M, COLLECT_RETRY_S = 50.0, 400.0, 30.0
-- A car left standing: its spot is written down within this far of you only (far off, the ground under it may not be
-- loaded and it can fall), and one that's gone is made again there after this long (the game may bring it back itself,
-- 10-15 s later, research/m0-lot.md).
local STAND_NEAR_M, GONE_S = 100.0, 20.0
-- A helicopter is made only this close: from further off the game's nearby list can't say whether one is there already
-- (and only after this long there: the list is behind for a moment when you arrive in a hurry).
local HELI_NEAR_M, HELI_WAIT_S = 45.0, 4.0

local looks = LooksLib.new(vise.storage)
local LOTS = {}
for _, l in Data.lots do LOTS[l.id] = l end

-- The ledger of the loaded save, and its load generation (nil: no story save, or not readable).
local gen: number? = nil
local state: Core.State? = nil
local closed = "Load a story save to open Sunshine."

-- What we know about each registered car in this session (handles reset on every load and script reload).
type Run = { copy: string?, theirs: boolean, verify: { h: string, t: number }?, car: string?, other: boolean,
	look_t: number, stopped: boolean, collect_wait: number, frozen: boolean?, blocked: string?, wreck: string?, wreck_logged: boolean?, heal: any?, guard_t: number?,
	made: string?, -- the copy this mod created (only that one may get the vehicle delete)
	born: number?, -- when that copy was made (clock): one wrecked right away came out wrong, it wasn't damaged
	held: boolean?, -- out and left standing: a mission car, so the game keeps it
	fresh: boolean?, -- delivered and not picked up yet
	blip: { id: number, ui: boolean, x: number, y: number }?,
	gone_t: number?, -- how long an out car hasn't been found in the world
	far: boolean?, -- it's been out of STAND_NEAR_M since its spot was written down
	anchored: boolean?, pos_t: number?,
	back_t: number?, -- how long you've been back beside it (tick_copies looks for the game's copy); nil: not looking
	beside: { [string]: boolean }?, -- others of its model that stood there before you left: not copies
	search_t: number?, -- until the next look for a car that's out and not in the world
	beside_t: number?, -- since that was last looked at
	copies: number?, -- how many copies were cleared on this visit
	found: boolean?, -- found standing after a script reload: the run before may still hold it
	last_said: boolean?, -- logged that the game keeps it (once per time you leave it)
	near_t: number?, -- how long you've been near a helicopter's spot (may_make)
	keep_health: boolean?, -- made again from the books: it reads as whole, the books know better
	out_wreck: string?, -- the car as a wreck while out (logged and booked once)
	dead: string?, dead_own: boolean? } -- a wreck a delivery replaces: never taken for the car again
-- Wrecks replaced by a delivery, cleared once you can't see them go: handle -> true if this mod made it
local wrecks: { [string]: boolean } = {}
local wreck_t = 0
local R: { [number]: Run } = {}
local world_dt = 0 -- frame time the world hasn't been given yet (see on_tick)
-- Rafi's Garage (real_garages_garage.luau, its own script): the car in the bay, whose look isn't read meanwhile
local garage_hold: string? = nil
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

-- The player's settings, from plugins\real-garages-vi.ini: rgvi-loadout.asi reads it (scripts can't read files) and sends
-- them when either of us starts. Both are off without the plugin or the file. free (everything_free): nothing Sunshine,
-- Marv or Rafi does costs anything. armor (armored_vehicles): Rafi sells armour, which no game shop does.
local options = { free = false, armor = false }

-- What something costs with the settings as they are.
local function cost(n: number): number
	return if options.free then 0 else n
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

-- The kinds the game keeps a last vehicle of, each with its own icon: car, bike, water, heli, plane. Data.keep_out counts
-- by these, and our markers draw them.
local function out_kind(model: string): string
	local kind = kind_of(model)
	if kind ~= "land" then return kind end
	local m = info(model)
	return if m and string.find(m[3], "Motorcycle", 1, true) then "bike" else "car"
end

-- The game's "last vehicle" of each kind: the id of ours, 0 for one that isn't. The game keeps that one itself: it takes it
-- away when you go far and puts it back when you return. If we hold it as a mission car it can't be taken away, and is put
-- back all the same: two in one place, which blow up (a LAZER, a Comet, 2026-12-22). So that one is the game's to keep,
-- never held or moved home by us; we take over once you've used another of the kind.
-- With the plugin (rgvi-loadout 2.3.0 on: keeps) the game never stores ours, so none is its to keep and we hold them all.
local last_id: { [string]: number } = {}
local keeps = false
local function is_last(c: Core.Car): boolean
	return not keeps and last_id[out_kind(c.model)] == c.id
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

-- Slots: the lot's data, or slots placed in game with the dev tools (kept in vise.storage while testing).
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

-- A lot's spaces: the data file's, then any placed with the dev tool that aren't one of those already (within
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

local function new_book(): string
	return string.format("%04x%04x", math.random(0, 0xFFFF), math.random(0, 0xFFFF))
end

-- Writes the ledger into the save blob. The change counts only if this works.
local function commit(s: Core.State): (boolean, string?)
	if gen == nil then return false, closed end
	if not s.book and #s.cars > 0 then s.book = new_book() end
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
	local b = r.blip
	r.blip = nil
	if not b then return end
	if b.ui then pcall(GameUI.remove_blip, b.id) else G.blip_remove(b.id) end
end

local last_hour: number? = nil -- the in-game hour last seen (tick_day)
local lot_blips: { [string]: { id: number, kind: string, ui: boolean? } } = {} -- map markers on the lots
local lot_blip_t = 0.0

-- The look at the sky while a vehicle near you is repaired or replaced, so the change isn't seen: our camera starts as
-- the game's own view, tilts up, go() does the work (true once done), and it tilts back down.
local SKY_WAIT_S, SKY_TILT_S, SKY_HOLD_S, SKY_MAX_S = 0.6, 0.9, 0.7, 12.0
local sky: { cam: number?, phase: string, t: number, go: (() -> boolean)? }? = nil

local function sky_end()
	local s = sky
	sky = nil
	if not s or not s.cam then return end
	pcall(G.N, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
	pcall(G.N, "CAMERA::SET_CAM_ACTIVE", "i32,b->", s.cam, false)
	pcall(G.N, "CAMERA::DESTROY_CAM", "i32,b->", s.cam, false)
end

local function tick_sky(dt: number)
	local s = sky
	if not s then return end
	s.t += dt
	local up = 0
	if s.phase == "wait" then
		if s.t < SKY_WAIT_S then return end -- the phone goes away first
		local ok, fov = pcall(G.N, "CAMERA::GET_GAMEPLAY_CAM_FOV", "->f32")
		local made, cam = pcall(G.N, "CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			vise.joaat("DEFAULT_SCRIPTED_CAMERA"), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
			if ok and type(fov) == "number" and fov > 1 then fov else 50.0, true, 2)
		if made and type(cam) == "number" and cam ~= 0 then s.cam = cam else say("no camera for the look at the sky; done without") end
		s.phase, s.t = "up", 0
	elseif s.phase == "up" then
		up = math.min(1, s.t / SKY_TILT_S)
		if up >= 1 or not s.cam then s.phase, s.t = "hold", 0 end
	elseif s.phase == "hold" then
		up = 1
		if s.go and s.go() then s.go = nil end
		local busy = s.go ~= nil or (delivery ~= nil and delivery.phase ~= "wait")
		if (s.t >= SKY_HOLD_S and not busy) or s.t >= SKY_MAX_S then s.phase, s.t = "down", 0 end
	else
		up = 1 - s.t / SKY_TILT_S
		if up <= 0 or not s.cam then return sky_end() end
	end
	if not s.cam then return end
	local pok, x, y, z = pcall(G.N, "CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
	local rok, rx, _, rz = pcall(G.N, "CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2) -- radians
	if not pok or not rok or type(x) ~= "number" or type(rx) ~= "number" then return sky_end() end
	local k = up * up * (3 - 2 * up)
	pcall(G.N, "CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, x, y, z, false)
	pcall(G.N, "CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, rx + (math.rad(80) - rx) * k, 0.0, rz, 2, false)
	if s.phase == "up" and s.t == 0 then
		pcall(G.N, "CAMERA::SET_CAM_ACTIVE", "i32,b->", s.cam, true)
		pcall(G.N, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
	end
end

-- tick_copies: vehicles that can't be damaged for now, and the game's copies on their way out
local guarded: { [string]: number } = {} -- handle -> registered vehicle
local copies: { [string]: number } = {} -- being cleared: handle -> when it was asked to go

local function forget_world()
	sky_end()
	for h in guarded do if G.exists(h) then G.guard(h, false) end end
	guarded, copies = {}, {}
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
	for h in wrecks do if G.exists(h) then G.release(h) end end
	wrecks = {}
	R, job, painting, delivery, last_hour, last_id = {}, nil, {}, nil, nil, {}
end

-- Where each out car was last seen (vise.storage, not the save): after a script reload or a game load the handle is
-- gone, and a car a script created stays in the world, so it's looked for there before anything else.
local out_pos = vise.storage.get("out_pos")
if type(out_pos) ~= "table" then out_pos = {} end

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

-- What you did lately that Marv may write about (tick_messages picks the words when it's time). In memory: a load drops it.
local MARV_WAIT_S, MARV_GAP_S, MARV_QUEUE = 40, 40, 4
local marv_next = 0 -- no text about what you did before this (on `clock`)
local marv_queue: { any } = {}

-- what: see Marv.pick. c: the vehicle's record, or a look-alike of one ({ model, lot, ver }) when it isn't on the books.
local function tell_marv(what: string, c: any)
	if not state then return end
	local m = info(c.model)
	if not m then return end -- a vehicle nobody knows the name of
	local s = state :: Core.State
	local standout = version_name(c.model, c.ver)
	local armed = armed_class(c.model)
	-- the first of an armed class, and a company's first vehicle, have a message of their own
	if what == "reg" and armed and not Core.msg(s, "armed_" .. armed) then return end
	if what == "reg" and not standout and #s.cars <= 1 then return end
	local again = false
	for _, x in s.cars do
		if x.id ~= c.id and Marv.is_driveshaft(version_name(x.model, x.ver)) then again = true end
	end
	local build = what == "preset" or what == "factory"
	for i = #marv_queue, 1, -1 do -- only the last build of a visit counts
		if build and marv_queue[i].build and marv_queue[i].car == c.id then table.remove(marv_queue, i) end
	end
	table.insert(marv_queue, { what = what, at = clock + MARV_WAIT_S, car = c.id, build = build, ver = c.ver, lot = c.lot,
		ref = if standout then string.format("%08X", c.ver) else m[1],
		v = { name = m[1], cat = m[3], kind = kind_of(c.model), year = tonumber(string.match(m[2], "%((%d%d%d%d)%)$") or ""),
			standout = standout, damaged = Core.damage(c) >= 0.3, armed = armed ~= nil, again = again } })
	if #marv_queue > MARV_QUEUE then
		local drop = 1
		for i, q in marv_queue do if not q.v.standout then drop = i; break end end
		table.remove(marv_queue, drop)
	end
end

-- What a text is about, from what the save holds: a model's name, or a standout's preset hash.
local subjects: { [string]: any } = {}
local function subject_of(ref: string): any
	if subjects[ref] == nil then
		local about, model = Marv.subject(ref, Models :: any, Versions.find)
		if about and model then
			local ok, fee = pcall(fee_of, model) -- the price list's, whatever the settings say
			about.fee = if ok and type(fee) == "number" then money(fee) else nil
		end
		subjects[ref] = about or false
	end
	return subjects[ref] or nil
end

-- A message as shown, whichever kind it is.
local function render_msg(rec: Core.Msg): any?
	if not Marv.is(rec.id) then return Messages.render(rec, msg_ctx) end
	local lot = if rec.lot then LOTS[rec.lot] else nil
	local text = Marv.text(rec.id, if rec.param then subject_of(rec.param) else nil, if lot then lot.name else nil)
	if not text then return nil end
	return { id = rec.id, read = rec.read == "r", text = text, preview = Marv.preview(text) }
end

-- After a load, nothing in the world is touched until it has stood there for SETTLE_S.
local SETTLE_S, SETTLE_MAX_S = 4.0, 180.0
local settle_t: number? = nil -- how long the world has been ready since the load; nil: settled
local settle_wait = 0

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
	G.drop_owed()
	if last_gen ~= nil and g ~= last_gen then
		-- a load rebuilds the world: the cars we left out there are gone with it
		out_pos = {}
		vise.storage.set("out_pos", out_pos)
	end
	gen, last_gen = g, g
	settle_t, settle_wait = 0, 0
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
	table.clear(marv_queue)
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
local drop_delivery: (why: string, line: string?) -> ()
local spending: (s: Core.State) -> any
local id_in: (h: string?) -> number?
local next_home: (kind: string, extra: number, inside: string?) -> Core.Car?
local sky_for_oldest: () -> ()

local function tick_spawn(dt: number)
	job.t += dt
	local c = state and Core.car(state :: Core.State, job.id)
	if not c or (if job.stand then c.state ~= "out" else c.state ~= "parked" and not job.deliver) then G.model_done(job.model); job = nil; return end
	local r = run(c.id)
	if job.phase == "load" then
		if not G.model_loaded(job.model) then
			if job.t > MODEL_WAIT_S then
				say(car_title(c) .. ": the model didn't load; not shown on the lot this time")
				local d = job.deliver
				r.stopped = true; G.model_done(job.model); job = nil
				if d then drop_delivery("the model didn't load", "Called off. Try again.") end
			end
			return
		end
		local how, why = G.create(job.model, job.x, job.y, job.z + 0.5, job.h)
		if how == "wait" then return end
		if how == "refused" then
			say(car_title(c) .. ": the game refused to create it (" .. tostring(why) .. ")")
			local d = job.deliver
			r.stopped = true; G.model_done(job.model); job = nil
			if d then drop_delivery("the game refused to create it", "Called off. Try again.") end
			return
		end
		job.phase, job.t = "find", 0
	elseif search(job.model) and job.t < G.CREATE_REST_S + 0.1 then
		return -- a boat or an aircraft half made must not be searched for (lib/real_garages_game, closest)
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
			if items and #items > 0 then paint(v, items, car_title(c) .. (if deliver then " delivered" elseif job.stand then " where you left it" else " on its slot")) end
			local stand = job.stand
			job = nil
			if stand then
				r.car, r.made, r.held, r.anchored, r.gone_t, r.far = v, v, true, boat, nil, nil
				if c.eng or c.body then r.heal, r.keep_health = { t = 0, step = 0 }, true end
				say(car_title(c) .. ": put back where you left it")
			elseif deliver then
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
			say(car_title(c) .. ": created, but not found on its spot")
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

-- Whether a vehicle may be made at a spot d metres off: anything within `reach`, a helicopter once you've been close a
-- moment, the game's last vehicle of its kind only when the game has had time to put it back itself.
local function may_make(c: Core.Car, r: Run, d: number, reach: number, dt: number): boolean
	local heli = kind_of(c.model) == "heli"
	r.near_t = if d < (if heli then HELI_NEAR_M else reach) then (r.near_t or 0) + dt else 0
	return (r.near_t :: number) >= (if c.state == "out" and is_last(c) then GONE_S elseif heli then HELI_WAIT_S else 0) and d < reach
end

local function tick_parked(c: Core.Car, r: Run, inside: string?, px: number, py: number, pz: number, dt: number)
	-- you got into it: it's out, an ordinary game car from now on
	if inside and r.copy == inside then
		if is_boat(c.model) then G.anchor(inside, false) end
		G.release(inside)
		r.car, r.copy, r.other, r.look_t, r.held, r.fresh, r.gone_t = inside, nil, false, 0, nil, nil, nil
		c.state, c.used, c.pos = "out", nil, nil
		Core.touch(state :: Core.State, c)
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
	if may_make(c, r, d, SPAWN_M, dt) and not r.stopped and not job then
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
	r.held, r.fresh, r.gone_t, r.far = nil, nil, nil, nil
	remember_pos(c.id, nil)
	c.state, c.used, c.pos = "parked", nil, nil
	r.car, r.other = nil, false
	commit(state :: Core.State)
	say(car_title(c) .. " is back at " .. (if LOTS[c.lot] then LOTS[c.lot].name else c.lot) .. why)
end

-- A car that's out: its health on the books. One made again from the books reads as whole, so only new damage counts.
local function note_out(c: Core.Car, r: Run, h: string)
	if not r.keep_health then return note_health(c, h) end
	local e, b = G.health(h)
	if not e then return end
	c.eng, c.body = math.min(c.eng or 100, e :: number), math.min(c.body or 100, b :: number)
end

-- Writes down where a car stands. True if that's new.
local function stand_at(c: Core.Car, h: string): boolean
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
local function guess_last(c: Core.Car, h: string)
	local kind = out_kind(c.model)
	if last_id[kind] ~= nil then return end
	local v = G.last_vehicle()
	if v and v ~= h and id_in(v) == nil and out_kind(G.model(v)) == kind then
		last_id[kind] = 0
		return
	end
	local newest: Core.Car? = nil
	for _, o in Core.out_cars(state :: Core.State) do if out_kind(o.model) == kind then newest = o end end
	if newest then last_id[kind] = (newest :: Core.Car).id end
end

local function tick_out(c: Core.Car, r: Run, inside: string?, dt: number)
	r.collect_wait = math.max(0, r.collect_wait - dt)
	if inside and inside == r.dead then inside = nil end -- sitting in the wreck a delivery replaced
	local boat = is_boat(c.model)
	local px, py, pz = G.pos(G.me())
	-- which car is it: the one we know, the one standing where it was left, or (after the game recreated it) your last
	-- car, if it's this model and near where ours was left (else it's just another car like it)
	local was = c.pos or out_pos[tostring(c.id)]
	local function ours(h: string): boolean
		if G.model(h) ~= c.model or h == r.dead or claimed(h, c.id) or G.game_registered(h) then return false end
		if not c.pos then return true end
		local x, y, z = G.pos(h)
		return G.dist(x, y, z, c.pos[1], c.pos[2], c.pos[3]) < 60
	end
	if not G.exists(r.car) then
		if r.car then
			say(string.format("%s: gone from the world%s, %s", car_title(c), if r.held then " though it was held" else "",
				if was then string.format("%.0f m from you", G.dist(px, py, pz, was[1], was[2], was[3])) else "place unknown"))
		end
		r.car, r.held, r.anchored = nil, nil, nil
		r.gone_t = (r.gone_t or 0) + dt
		-- twice a second, and a boat or an aircraft only from nearby: their search has faulted in the game
		r.search_t = (r.search_t or 0) - dt
		if was and (r.search_t :: number) <= 0 and (not search(c.model) or G.dist(px, py, pz, was[1], was[2], was[3]) < STAND_NEAR_M * 1.5) then
			r.search_t = 0.5
			local v = G.car_at(was[1], was[2], was[3], if boat then 25.0 else 10.0, c.model, search(c.model))
			if v and ours(v) then
				r.car, r.found = v, true
				G.guard(v, false) -- the run before may have left it on
				say(car_title(c) .. ": found where you left it")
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
			r.look_t = LOOK_EVERY_S
		end
		if inside == r.car then
			r.other = false
			if r.held or c.pos then
				-- picked up: an ordinary game car while you drive it
				if boat then G.anchor(inside, false) end
				G.release(inside)
				c.pos, r.held, r.fresh, r.anchored, r.far, r.last_said = nil, nil, nil, nil, nil, nil
				Core.touch(state :: Core.State, c)
				commit(state :: Core.State)
				say(car_title(c) .. " picked up")
			end
			r.look_t += dt
			-- in Rafi's bay parts on show aren't bought yet; a wreck has lost some of its own
			if r.look_t >= LOOK_EVERY_S and garage_hold ~= inside and not G.wrecked(inside) then
				r.look_t = 0
				if update_look(c, inside) then commit(state :: Core.State) end
			end
		else
			r.other = true
		end
	end
	if G.exists(r.car) then
		local h = r.car :: string
		r.gone_t = nil
		if r.heal then tick_heal(c, r, dt) end
		local cx, cy, cz = G.pos(h)
		local near = G.dist(px, py, pz, cx, cy, cz) < STAND_NEAR_M
			or (c.pos ~= nil and G.dist(px, py, pz, c.pos[1], c.pos[2], c.pos[3]) < STAND_NEAR_M)
		if inside ~= h and garage_hold ~= h and not G.wrecked(h) then
			if is_last(c) then
				if not r.last_said then
					r.last_said = true
					say(car_title(c) .. ": left standing; the game keeps it, as your last of its kind")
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
				say(string.format("%s: left standing; it stays there (held from %.0f m away)", car_title(c), G.dist(px, py, pz, cx, cy, cz)))
			end
			if not near then
				r.far = true
			elseif r.far then
				r.far, r.back_t, r.copies = nil, 0, 0
				if c.pos and cz < c.pos[3] - 15 and G.driver_free(h) then
					say(string.format("%s: it had dropped %.0f m while you were away; put back where you left it", car_title(c), c.pos[3] - cz))
					G.move(h, c.pos[1], c.pos[2], if boat then (G.water_z(c.pos[1], c.pos[2], c.pos[3]) or c.pos[3]) else c.pos[3], c.pos[4] or 0)
					G.settle(h, boat)
				end
			end
		end
		r.pos_t = (r.pos_t or 0) + dt
		if r.pos_t > 2 or not was then
			r.pos_t = 0
			if near then remember_pos(c.id, h) end
			note_out(c, r, h)
			if inside ~= h and garage_hold ~= h and near and speed_of(h) < 1 then
				-- never the game's last boat: anchored, it seems to stay when the game wants it gone, and the game's copy
				-- landed on it (a Torlan, 2026-12-22)
				if boat and r.held and not r.anchored then
					r.anchored = true
					G.anchor(h, true)
				end
				if stand_at(c, h) then commit(state :: Core.State) end
			end
			if r.out_wreck ~= h and G.wrecked(h) then
				r.out_wreck = h
				commit(state :: Core.State) -- fully damaged on the books, so it still is after a load
				-- a jet left on the runway was a wreck when the player came back (2026-12-22): was a second one there with it?
				local others = 0
				for _, o in G.near_vehicles() do
					local ox, oy, oz = G.pos(o)
					if o ~= h and G.model(o) == c.model and G.dist(ox, oy, oz, cx, cy, cz) < 40 then others += 1 end
				end
				say(string.format("%s is wrecked, %.0f m from you%s%s; Sunshine can bring a rebuilt one", car_title(c), G.dist(px, py, pz, cx, cy, cz),
					if r.held then ", left standing" else "", if others > 0 then string.format(", with %d more like it there", others) else ""))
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
			c.slot, c.state, c.used, c.pos = best, "parked", nil, nil
			drop_blip(r)
			r.held, r.fresh, r.gone_t, r.far = nil, nil, nil, nil
			remember_pos(c.id, nil)
			r.copy, r.car, r.theirs, r.stopped = h, nil, false, false
			G.claim(h)
			if boat then G.anchor(h, true) end
			update_look(c, h)
			note_out(c, r, h)
			commit(state :: Core.State)
			say(string.format("%s %s at %s, %s (engine %d%%, body %d%%)", car_title(c),
				if boat then "tied up" elseif is_air(c.model) then "put away" else "parked",
				lot.name, space_name(lot, best), c.eng or 100, c.body or 100))
		end
		return
	end
	-- gone from the world. Nobody knows where it was left (a load while you drove it) and you're using another vehicle:
	-- it's back at its lot. Left standing: made again on its spot when you come near, unless it was wrecked there.
	if not was then
		if r.other then go_home(c, r, "") end
		return
	end
	local p = c.pos
	if not p then return end
	local d = G.dist(px, py, pz, p[1], p[2], p[3])
	local may = may_make(c, r, d, STAND_NEAR_M, dt)
	if not may or (r.gone_t or 0) < GONE_S or r.stopped or job or delivery or (c.eng == 0 and c.body == 0) then return end
	if d < 5 or G.any_car_at(p[1], p[2], p[3], clearance(c.model), search(c.model)) then return end
	G.request_model(c.model)
	job = { id = c.id, phase = "load", t = 0, model = c.model, x = p[1], y = p[2],
		z = if boat then (G.water_z(p[1], p[2], p[3]) or p[3]) else p[3], h = p[4] or 0, stand = true }
end

-- Our marker on a vehicle that's out and that you're not in: our own styles, the app's drawing of its kind (car, bike,
-- boat, heli, plane) white on Sunshine orange, named after the vehicle. Without them (an older VISE), the game's own
-- personal vehicle marker.
local mark_styles: { [string]: number | boolean } = {}

local function mark_style(model: string): number?
	local kind = out_kind(model)
	if kind == "water" then kind = "boat" end
	if mark_styles[kind] == nil then
		mark_styles[kind] = false
		local ok, sprite, why = pcall(GameUI.map.sprite, "ssr_out_" .. kind, { image = "real_garages_phone/apps/sunshine/map_" .. kind .. ".png",
			shape = "circle", fit = "cover", rim_color = 0xFFFFFF })
		if ok and type(sprite) == "number" then
			local sok, style, swhy = pcall(GameUI.map.style, "ssr_out_" .. kind, { parent = Data.blips.parent, sprite = sprite })
			if sok and type(style) == "number" then mark_styles[kind] = style else why = if sok then swhy else style end
		elseif not ok then why = sprite end
		if not mark_styles[kind] then say("marker for a " .. kind .. " not made (" .. tostring(why) .. "); the game's own is used") end
	end
	local style = mark_styles[kind]
	return if type(style) == "number" then style else nil
end

local function tick_mark(c: Core.Car, r: Run, inside: string?)
	local there = G.exists(r.car)
	local x, y, z
	if there then x, y, z = G.pos(r.car :: string) elseif c.pos then x, y, z = c.pos[1], c.pos[2], c.pos[3] end
	local wreck = if there then G.wrecked(r.car :: string) else c.eng == 0 and c.body == 0
	if not x or wreck or (there and (inside == r.car or garage_hold == r.car)) then return drop_blip(r) end
	local b = r.blip
	if b then
		if b.id ~= 0 and math.abs(b.x - x) + math.abs(b.y - y) > 2 then
			b.x, b.y = x, y
			G.blip_move(b.id, x, y, z)
		end
		return
	end
	local style = mark_style(c.model)
	if style then
		local ok, id = pcall(GameUI.blip, { coords = { x = x, y = y, z = z }, style = style, text = car_title(c) })
		if ok and type(id) == "number" then r.blip = { id = id, ui = true, x = x, y = y }; return end
	end
	r.blip = { id = G.blip_add(Data.delivery.blip_style, x, y, z) or 0, ui = false, x = x, y = y } -- 0: refused, not tried again
end

-- Pictures for the notices (Marv's monogram, Sunshine's logo), loaded once a session (false: the game couldn't
-- take it; cards go without).
local pics: { [string]: string | boolean } = {}

local function picture(pic: string): string?
	if type(vise.gameui) ~= "table" or not vise.gameui.available() then return nil end
	if pics[pic] == nil then
		local key, why = vise.gameui.picture_load("real_garages_phone/apps/sunshine/" .. pic .. ".png", "ssr_" .. pic)
		pics[pic] = if type(key) == "string" then key else false
		if not pics[pic] then vise.log("[real-garages] picture " .. pic .. " didn't load: " .. tostring(why)) end
	end
	local key = pics[pic]
	return if type(key) == "string" then key else nil
end

local function card(who: string, pic: string, line: string)
	if type(vise.gameui) ~= "table" or not vise.gameui.available() then return end
	local id, err = vise.gameui.notice("card", who, line, picture(pic), 8)
	if type(id) ~= "number" then
		vise.log("[real-garages] card notice refused (" .. tostring(err) .. "), sending a tip")
		vise.gameui.notice("tip", "", who .. ": " .. line, nil, 8)
	end
end

local function notice(line: string) card(Messages.from.name, "marv", line) end
-- The game's notices show about 40 characters of their line and cut the rest (2026-12-18): keep each one short.
local function sunshine(line: string) card("Sunshine", "sunshine", line) end

-- Sends a vehicle that's out back to its space, as it is. False if it couldn't be moved. (Wanted later: what's in its
-- trunk, read here before it goes.)
local function send_home(c: Core.Car, r: Run): boolean
	local h = r.car
	local how = " (one more went out; it wasn't in the world)"
	if G.exists(h) then
		how = " (one more went out; the same car, moved)"
		local v = h :: string
		if G.wrecked(v) then
			-- a wreck isn't kept: on the books as one, a delivery brings it rebuilt
			c.eng, c.body, r.stopped = 0, 0, true
			wrecks[v] = r.made == v
			go_home(c, r, " (it was wrecked)")
			return true
		end
		local s = slot_of(c)
		if not s then return false end
		note_out(c, r, v)
		local boat = is_boat(c.model)
		if boat then G.anchor(v, false) end
		G.claim(v)
		G.move(v, s[1], s[2], if boat then (G.water_z(s[1], s[2], s[3]) or s[3]) else s[3], s[4])
		local mx, my, mz = G.pos(v)
		if G.dist(mx, my, mz, s[1], s[2], s[3]) >= 3 then
			r.collect_wait = COLLECT_RETRY_S
			say(car_title(c) .. ": couldn't move it back to its space; trying again in 30 s")
			return false
		end
		r.copy, r.theirs, r.frozen, r.stopped = v, true, true, false
	end
	go_home(c, r, how)
	sunshine("Your " .. Core.short_title(car_title(c)) .. " is back on its space.")
	return true
end

-- The registered vehicle this handle is.
id_in = function(h: string?): number?
	if h then for id, r in R do if r.car == h or r.copy == h then return id end end end
	return nil
end

-- The one of a kind that has to go home when `extra` more go out, or nil if there's room.
next_home = function(kind: string, extra: number, inside: string?): Core.Car?
	return Core.next_home(state :: Core.State, (Data.keep_out :: any)[kind] or 1, extra, id_in(inside),
		function(c: Core.Car) return out_kind(c.model) == kind end)
end

-- That one, if it can go now: not with someone at the wheel, not in Rafi's shop, and not while it's the game's last of its
-- kind: moved home, the game put a second LAZER back where it had stood (2026-12-22). It goes once you've used another.
local function to_go(kind: string, inside: string?): (Core.Car?, Run?)
	local c = next_home(kind, 0, inside)
	if not c then return nil, nil end
	if is_last(c) then return nil, nil end
	local r = run(c.id)
	if r.collect_wait > 0 then return nil, nil end
	if G.exists(r.car) then
		if garage_hold == r.car or not G.driver_free(r.car :: string) then return nil, nil end
	elseif (r.gone_t or 0) < GONE_S then
		return nil, nil -- it may still turn up
	end
	return c, r
end

local function oldest_to_go(inside: string?): (Core.Car?, Run?)
	for _, kind in { "car", "bike", "water", "heli", "plane" } do
		local c, r = to_go(kind, inside)
		if c then return c, r end
	end
	return nil, nil
end

-- A delivery made it one too many: the oldest goes behind the look at the sky, as repairs do. Not while you're driving
-- or running from the police: then tick_keep sends it home once you can't see it.
sky_for_oldest = function()
	local inside = G.current_vehicle()
	if sky or G.wanted() > 0 or (inside and speed_of(inside) > 1) or not oldest_to_go(inside) then return end
	sky = { cam = nil, phase = "wait", t = 0, go = function(): boolean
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

local function is_copy(c: Core.Car, r: Run, o: string, inside: string?): boolean
	local h = r.car :: string
	if o == h or o == inside or o == r.dead or copies[o] or wrecks[o] ~= nil or (r.beside and (r.beside :: any)[o]) then return false end
	if G.model(o) ~= c.model or claimed(o) or G.game_registered(o) or G.pop_type(o) ~= 8 or not G.driver_free(o) then return false end
	local x, y, z = G.pos(h)
	local ox, oy, oz = G.pos(o)
	local d = G.dist(x, y, z, ox, oy, oz)
	if G.wrecked(o) or G.wrecked(h) then return d < COPY_REACH_M / 2 end -- a wreck has lost parts: nothing to compare
	return d < COPY_REACH_M and LooksLib.pack(G.read_look(o)) == LooksLib.pack(G.read_look(h))
end

local function tick_copies(dt: number, inside: string?)
	copy_t += dt
	if copy_t < 0.5 then return end
	local step = copy_t
	copy_t = 0
	for h, t in copies do
		if not G.exists(h) then
			copies[h] = nil
			say("the game's copy is gone")
		elseif h == inside then
			copies[h] = nil
		elseif clock - t > 1.5 then
			-- the delete didn't take: let go, and tried again when it's seen next. (Never parked underground: VISE's notes
			-- on entity lifecycles have that crashing the game in minutes, 3 times out of 3.)
			copies[h] = nil
			G.forget(h)
			say("the game's copy wouldn't delete")
		end
	end
	local px, py, pz = G.pos(G.me())
	local list: { string }? = nil
	for _, c in (state :: Core.State).cars do
		local r = R[c.id]
		if c.state == "out" and r and G.exists(r.car) and r.car ~= inside and garage_hold ~= r.car then
			local h = r.car :: string
			if (r.far or r.back_t) and not guarded[h] and not G.wrecked(h) then
				guarded[h] = c.id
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
							say(string.format("%s: the game put a copy %.0f m from yours; clearing it", car_title(c), G.dist(x, y, z, ox, oy, oz)))
							copies[o] = clock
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
	for h, id in guarded do
		local r = R[id]
		if not G.exists(h) then
			guarded[h] = nil
		elseif not r or r.car ~= h or h == inside or not (r.far or r.back_t) then
			guarded[h] = nil
			G.guard(h, false)
		end
	end
end

local function tick_keep(inside: string?)
	if sky or delivery then return end
	local c, r = oldest_to_go(inside)
	if not c or not r then return end
	if G.exists(r.car) then
		local h = r.car :: string
		local px, py, pz = G.pos(G.me())
		local x, y, z = G.pos(h)
		local d = G.dist(px, py, pz, x, y, z)
		if d < COLLECT_HIDDEN_M or (d < COLLECT_M and G.on_screen(h)) then return end
	end
	send_home(c, r)
end

-- Marv's conversation in the phone's own Messages, kept as the ledger has it.
local function sync_chat()
	local texts = {}
	for _, rec in (state :: Core.State).msgs do
		local m = if rec.read ~= "s" then render_msg(rec) else nil
		if m then table.insert(texts, m.text) end
	end
	Chat.sync(clock, gen, texts, if #texts > 0 then picture("marv") else nil)
end

-- Every message read, in the app or in the phone's Messages.
local function read_all(): (boolean, string?)
	local t = Core.copy(state :: Core.State)
	local any = false
	for _, m in t.msgs do if m.read == "u" then m.read, any = "r", true end end
	if any then return commit(t) end
	return true, nil
end

local function deliver(d: any)
	local s = state :: Core.State
	local t = Core.copy(s)
	if Marv.is(d.id) then
		local car, lot = Marv.uses(d.id)
		if not Core.add_text(t, d.id, Marv.number(d.id), if car then d.param else nil, if lot then d.lot else nil, Marv.KEEP) then return end
		if not render_msg(Core.msg(t, d.id) :: Core.Msg) then return end -- something it names is missing
	elseif not Core.add_msg(t, d.id, "u", d.param) then return end
	for _, id in Messages.settles(d.id, msg_ctx) do Core.add_msg(t, id, "s", nil) end
	local ok, why = commit(t)
	if not ok then
		say("couldn't file Marv's message: " .. tostring(why))
		return
	end
	local m = render_msg(Core.msg(t, d.id) :: Core.Msg)
	say("message from Marv: " .. d.id)
	if not m then return end
	sync_chat() -- before the bubble: Up opens the conversation it's in
	if not Chat.bubble(m.preview, picture("marv")) then notice(m.preview) end
end

-- The next text about something you did, if one is due and he has something to say.
local function marv_says(): any
	if clock < marv_next or garage_hold then return nil end -- not while you're in Rafi's bay
	local s = state :: Core.State
	while marv_queue[1] and clock >= marv_queue[1].at do
		local q = table.remove(marv_queue, 1) :: any
		local c = if q.car then Core.car(s, q.car) else nil
		-- still so? (the registration cancelled meanwhile, another build since, wrecked again)
		local so = q.what == "tracker" or q.what == "cancel" or (c ~= nil and (q.what ~= "preset" or c.ver == q.ver)
			and (q.what ~= "wreck" or Core.damage(c) < 0.3))
		if so then
			local shown = {}
			for _, m in s.msgs do shown[m.id] = true end
			local id = Marv.pick(q.what, q.v, s.said, shown, math.random)
			if id then return { id = id, param = q.ref, lot = q.lot } end
		end
	end
	return nil
end

local function tick_messages()
	if clock < msg_check_t or not state then return end
	msg_check_t = clock + 1
	sync_chat()
	local did = Chat.poll()
	if did == "read" then read_all() elseif did == "call" then notice("I don't do calls. Check your messages.") end
	local due: { any } = Messages.due(state :: Core.State, msg_ctx)
	for _, d in Marv.due(state, Data.lots, kind_of, function(model)
		local m = info(model)
		return m ~= nil and m[3] == "Emergency & Military"
	end) do table.insert(due, d) end
	local now_due = {}
	for _, d in due do
		now_due[d.id] = true
		if pending[d.id] == nil then pending[d.id] = clock + d.delay end
	end
	for id in pending do if not now_due[id] then pending[id] = nil end end
	if clock < next_msg_t then return end
	for _, d in due do
		if clock >= pending[d.id] then
			-- the game shows no bubbles while the phone is out: it comes in once it's away
			if Chat.available() and Chat.phone_open() then return end
			pending[d.id] = nil
			next_msg_t = clock + MSG_GAP_S
			deliver(d)
			return
		end
	end
	if Chat.available() and Chat.phone_open() then return end
	local d = marv_says()
	if d then
		next_msg_t, marv_next = clock + MSG_GAP_S, clock + MARV_GAP_S
		deliver(d)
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
	-- the real car, moved, keeps what's in its trunk; one made anew comes empty
	local same = v == r.car or v == r.copy
	G.repair(v)
	c.eng, c.body, r.keep_health, r.heal = nil, nil, nil, nil
	c.state, c.pos = "out", nil
	Core.touch(state :: Core.State, c)
	if r.dead and r.dead ~= v and G.exists(r.dead) then wrecks[r.dead :: string] = r.dead_own == true end
	r.car, r.copy, r.other, r.theirs, r.frozen, r.held, r.collect_wait, r.verify = v, nil, false, false, nil, true, 0, nil
	G.claim(v)
	G.not_stolen(v)
	r.fresh, r.gone_t, r.far, r.anchored = true, nil, nil, is_boat(c.model)
	remember_pos(c.id, v)
	stand_at(c, v)
	commit(state :: Core.State)
	drop_blip(r)
	say(string.format("%s delivered (%s%s)", car_title(c), if same then "the same car, moved" else "made anew",
		if fixed then ", repaired" else ""))
	sky_for_oldest()
	-- short: the game cuts a notice's line at about 40 characters (the map marker says where it is)
	local name = Core.short_title(car_title(c))
	if dv and dv.phase == "here" then return sunshine("Your " .. name .. " is as good as new.") end
	sunshine(if dv and dv.free then Data.driver.name .. " brought your " .. name .. "." else "Your " .. name .. " is here.")
end

-- A replaced wreck goes once it's off screen (and not right beside you) or far off. The game may refuse to delete a
-- car you've driven: then it's let go, and the game clears it as it does any wreck.
local function tick_wrecks(dt: number, inside: string?)
	wreck_t += dt
	if wreck_t < 1 then return end
	wreck_t = 0
	for h, own in wrecks do
		if not G.exists(h) then
			wrecks[h] = nil
		elseif h ~= inside then
			local px, py, pz = G.pos(G.me())
			local x, y, z = G.pos(h)
			local d = G.dist(px, py, pz, x, y, z)
			if (d > CLEAR_NEAR_M and not G.on_screen(h)) or d > CLEAR_FAR_M then
				wrecks[h] = nil
				if own then G.remove_own(h) else G.remove(h) end
				G.release(h)
				say("cleared the wreck a delivery replaced")
			end
		end
	end
end

local function tick_delivery(dt: number, inside: string?)
	local dv = delivery
	local c = state and Core.car(state :: Core.State, dv.id)
	if not c then delivery = nil; return end
	local r = run(c.id)
	dv.t += dt
	if dv.phase ~= "wait" or dv.t < dv.eta then return end
	if inside and r.car == inside and not G.wrecked(inside) then return drop_delivery("you got to it first", "You got to it first. Money back.") end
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
	-- a wreck is a burnt-out shell no repair brings back: a new one is made, with its look
	if v and G.wrecked(v :: string) then
		r.dead, r.dead_own = v, r.made == v
		v = nil
	end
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
		local was = c.pos or out_pos[tostring(c.id)]
		if was then return was[1], was[2], was[3] end
	end
	local sl = slot_of(c)
	if sl then return sl[1], sl[2], sl[3] end
	return nil, nil, nil
end

-- What Sunshine can do for a vehicle from where you are: "repair" (near you and damaged), "replace" (near you and
-- wrecked), "deliver" (further off, repaired on the way), "rebuild" (a wrecked aircraft further off: back on its space,
-- since aircraft aren't delivered), or nil.
local function action_of(c: Core.Car, d: number?): string?
	local r = R[c.id]
	local h = if r then (if c.state == "out" then r.car else r.copy) else nil
	local there = G.exists(h)
	local wreck = if there then G.wrecked(h :: string) else c.eng == 0 and c.body == 0
	local near = d ~= nil and d < (if c.state == "out" then Data.delivery.near_m else Data.delivery.at_lot_m)
	if near and wreck then
		local x, y, z = car_pos(c)
		-- a car sunk in water is brought to a road instead: a new one there would sink too
		if c.state == "parked" or is_boat(c.model) or (G.water_z(x :: number, y :: number, z :: number) or -1000) < (z :: number) + 0.5 then
			return "replace"
		end
	elseif near then
		return if there and Core.damage(c) > 0 then "repair" else nil
	end
	if is_air(c.model) then return if wreck then "rebuild" else nil end
	return "deliver"
end

-- What that costs now: { action, total, delivery, repair, free, miles, damage (0-100) }.
local function quote(s: Core.State, c: Core.Car): any
	local px, py, pz = G.pos(G.me())
	local cx, cy, cz = car_pos(c)
	local far = if cx then G.dist(px, py, pz, cx, cy :: number, cz :: number) else nil
	local action = action_of(c, far)
	local miles = if far then far / 1609.344 else 1
	if options.free then
		return { action = action, total = 0, delivery = 0, repair = 0, free = false, miles = math.floor(miles * 10 + 0.5) / 10,
			damage = math.floor(Core.damage(c) * 100 + 0.5) }
	end
	local fee = fee_of(c.model) or 0
	local total, d, rp, free = Core.delivery_cost(s, c, Data, fee, if action ~= "deliver" then nil else miles)
	return { action = action, total = total, delivery = d, repair = rp, free = free, miles = math.floor(miles * 10 + 0.5) / 10,
		damage = math.floor(Core.damage(c) * 100 + 0.5) }
end

-- In-game days, for the driver's free runs: a new day when the clock runs back past midnight (by 12 hours or more,
-- so a loaded save that's earlier in the day doesn't count; last_hour is cleared on load).
local function tick_day()
	if garage_hold then return end -- Rafi's shop sets the clock (noon, night for lights) and puts it back before letting go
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
	local oks, a, b = pcall(GameUI.map.sprite, "ssr_lot", { image = "real_garages_phone/apps/sunshine/sunshine.png" })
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

-- Where Rafi's back door is: the data file's, unless the dev tools moved it (kept in the mod's storage).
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

-- A wrecked aircraft, from anywhere: off the books as damaged and back on its space, where a new one is shown with its
-- look. The wreck is cleared once you can't see it go. Paid by now.
local function rebuild(id: number)
	local c = state and Core.car(state :: Core.State, id)
	if not c then return end
	local r = run(id)
	for _, h in { r.car, r.copy } do
		if h and G.exists(h) and G.wrecked(h) then wrecks[h] = r.made == h end
	end
	r.car, r.copy, r.verify, r.heal, r.keep_health, r.stopped = nil, nil, nil, nil, nil, false
	c.eng, c.body = nil, nil
	go_home(c, r, " (rebuilt)")
	sunshine("Your " .. Core.short_title(car_title(c)) .. " is rebuilt, on its space.")
	tell_marv("wreck", c)
end

-- Repairs or replaces a vehicle near you, behind the look at the sky. Paid by now; drop_delivery pays back.
local function fix_here(id: number, q: any)
	local replace = q.action == "replace"
	delivery = { id = id, t = 0, eta = 0, phase = "here", paid = if q.free then 0 else q.total, free = q.free,
		fee_delivery = q.delivery, fee_repair = q.repair }
	local function go(): boolean
		local c = state and Core.car(state :: Core.State, id)
		if not c or not delivery then delivery = nil; return true end
		local r = run(id)
		local h = if c.state == "out" then r.car else r.copy
		if not replace then
			if not G.exists(h) or G.wrecked(h :: string) then
				drop_delivery("it's gone or wrecked now", "Repair called off. Money back.")
				return true
			end
			G.repair(h :: string)
			c.eng, c.body, r.heal, r.keep_health = nil, nil, nil, nil
			delivery = nil
			commit(state :: Core.State)
			say(car_title(c) .. " repaired where it stands")
			sunshine("Your " .. Core.short_title(car_title(c)) .. " is as good as new.")
			return true
		end
		if c.state == "parked" then
			-- on its space: off the books as damaged, and shown afresh there
			c.eng, c.body, r.heal, r.stopped = nil, nil, nil, false
			delivery = nil
			commit(state :: Core.State)
			tell_marv("wreck", c)
			say(car_title(c) .. " replaced on its space")
			sunshine("Your " .. Core.short_title(car_title(c)) .. " is as good as new.")
			return true
		end
		if job then return false end -- the spawn queue is busy with a lot car
		local x, y, z = car_pos(c)
		if not x then
			drop_delivery("nobody knows where the wreck is", "Called off. Money back.")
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
		local top = if is_boat(c.model) then G.water_z(x, y :: number, z :: number) else nil
		G.request_model(c.model)
		job = { id = id, phase = "load", t = 0, model = c.model, x = x, y = y, z = top or z, h = heading, deliver = true }
		return true
	end
	sky = { cam = nil, phase = "wait", t = 0, go = go }
	say(string.format("%s: %s near you (%s)", car_title(Core.car(state :: Core.State, id) :: Core.Car), q.action,
		if q.free then "a free run" else string.format("$%d", q.total)))
end

local function tick_world(dt: number)
	if not state then return end
	if settle_t then
		settle_wait += dt
		settle_t = if G.world_ready() then (settle_t :: number) + dt else 0
		if (settle_t :: number) < SETTLE_S and settle_wait < SETTLE_MAX_S then return end
		say(string.format("the world is ready, %.0f s after the load", settle_wait))
		settle_t = nil
	end
	local s = state :: Core.State
	local px, py, pz = G.pos(G.me())
	local inside = G.current_vehicle()
	if #painting > 0 then tick_paint(dt) end
	if inside then
		last_id[out_kind(G.model(inside))] = id_in(inside) or 0
	elseif next(last_id) == nil then
		-- after a script reload: at least the very last one
		local v = G.last_vehicle()
		local id = id_in(v)
		if v and id then last_id[out_kind(G.model(v))] = id end
	end
	for _, c in table.clone(s.cars) do
		local r = run(c.id)
		if c.state == "parked" then
			tick_parked(c, r, inside, px, py, pz, dt)
		elseif not (job and job.id == c.id and (job.deliver or job.stand)) then
			-- while it's being made anew, the new one is tick_spawn's to find, not "the car where you left it"
			tick_out(c, r, inside, dt)
			if c.state == "out" then tick_mark(c, r, inside) end
		end
	end
	tick_copies(dt, inside)
	tick_keep(inside)
	tick_day()
	tick_lot_blips(dt)
	tick_generators(dt)
	if delivery then tick_delivery(dt, inside) end
	if next(wrecks) then tick_wrecks(dt, inside) end
	if job then tick_spawn(dt) end
end

-- The app's calls ------------------------------------------------------------------------------------------------

-- A reply VISE won't take (too big) must not stop the script: the app gets the reason instead.
local function reply(id, ok, v)
	local sent, err = pcall(vise.events.emit, "rgvi_phone.reply", { id = id, ok = ok, v = v })
	if not sent then
		say("couldn't answer the app: " .. tostring(err))
		pcall(vise.events.emit, "rgvi_phone.reply", { id = id, ok = false, v = "Sunshine couldn't answer: " .. tostring(err) })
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
	o.fee = if fee then cost(fee) else nil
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
			id = lot.id, name = lot.name, area = lot.area, blurb = lot.blurb, price = cost(lot.price),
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
		-- `state` and `away` are for the app's own wording:
		-- parked, with_you (you're in it), wrecked (while out), out (left somewhere, `away` m from you if known), home (on its way back)
		local st, away
		if c.state == "parked" then
			st = "parked"
		elseif r and inside and r.car == inside then
			st = "with_you"
		elseif r and G.exists(r.car) then
			-- what the script sees: it goes home once the game clears it, after you've used another vehicle
			local cx, cy, cz = G.pos(r.car :: string)
			st, away = "out", math.floor(G.dist(px, py, pz, cx, cy, cz))
		else
			local was = c.pos or out_pos[tostring(c.id)]
			if was then
				st, away = "out", math.floor(G.dist(px, py, pz, was[1], was[2], was[3]))
			elseif r and r.other then
				st = "home"
			else
				st = "out" -- not seen since (your last car?)
			end
		end
		if r and r.fresh and st == "out" then st = "delivered" end
		-- wrecked while out, whether you're in it, beside it, or the game has cleared it away
		if c.state == "out" then
			local there = r and G.exists(r.car)
			if (there and G.wrecked((r :: Run).car :: string)) or (not there and c.eng == 0 and c.body == 0) then st = "wrecked" end
		end
		local coming = if delivery and delivery.id == c.id and delivery.phase ~= "here" then math.max(0, math.ceil(delivery.eta - delivery.t)) else nil
		local sl = slot_of(c)
		-- the vehicle a delivery of this one would send home
		local home = if c.state == "parked" and not is_air(c.model) then next_home(out_kind(c.model), 1, inside) else nil
		if home and is_last(home) then home = nil end -- not yet: only once you've used another
		table.insert(cars, {
			sends = if home then car_title(home) else nil,
			id = c.id, title = car_title(c), category = if info(c.model) then (info(c.model) :: any)[3] else "",
			standout = version_name(c.model, c.ver) ~= nil,
			parked = c.state == "parked", state = st, away = away, coming = coming,
			lot = c.lot, lot_name = if lot then lot.name else c.lot, slot = c.slot, space = space_name(lot, c.slot),
			boat = is_boat(c.model), air = is_air(c.model), kind = kind_of(c.model),
			distance = if sl then math.floor(G.dist(px, py, pz, sl[1], sl[2], sl[3])) else nil,
			quote = quote(s, c), spent = s.cost[c.id] or 0,
		})
	end
	local msgs, unread = {}, 0
	for _, rec in s.msgs do
		local m = if rec.read ~= "s" then render_msg(rec) else nil
		if m then
			table.insert(msgs, m)
			if not m.read then unread += 1 end
		end
	end
	-- the lists go as JSON text in pieces (see pack); the app joins and unpacks them
	pack_total = 0
	local out = {
		open = true, version = VERSION, llc = s.llc, llc_fee = cost(Data.llc_fee), keep = math.max(1, Data.keep_out.car), bank = G.bank(), packed = true,
		lots = pack(lots), cars = pack(cars), current = if s.llc then current_offer(s) else nil, notes = notes,
		from = Messages.from, messages = pack(msgs), unread = unread,
		spending = pack(spending(s)),
		driver = { name = Data.driver.name, hired = s.driver, price = cost(Data.driver.price), per_day = Data.driver.free_per_day,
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
-- extra: what else is on the bill (Rafi taking the tracker out), paid in the same payment: the bank takes one at a time.
local function register_car(s: Core.State, v: string, lot: any, slot: number, o: any, extra: number?): (boolean, string?)
	local t = Core.copy(s)
	local car: Core.Car = { id = t.next, model = G.model(v), lot = lot.id, slot = slot, state = "out" }
	t.next += 1
	table.insert(t.cars, car)
	Core.touch(t, car)
	update_look(car, v)
	car.ver = standout_of(car.model, G.read_look(v)) -- a standout keeps its name on the books
	Core.charge(t, "reg", o.fee, car_title(car), car.id)
	local ok, why = pay_for(s, t, o.fee + (extra or 0))
	if not ok then return false, why end
	local r = run(car.id)
	r.car, r.other, r.look_t = v, false, 0
	local eng, body = G.health(v)
	tell_marv("reg", { id = car.id, model = car.model, lot = car.lot, ver = car.ver, eng = eng, body = body })
	G.not_stolen(v)
	say(string.format("%s registered at %s (slot %d) for $%d%s", car_title(car), lot.name, car.slot, o.fee,
		if o.off_books then " (off the books; model " .. tostring(o.model) .. ")"
			elseif o.estimate then " (estimated; model " .. tostring(o.model) .. ")" else ""))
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
	local dev = string.sub(fn, 1, 8) == "ssr.dev_"
	if fn == "ssr.dev_tools" then return true, DEV_ON end
	if dev and not DEV_ON[DEV_TOOL[fn] or ""] then return false, "That tool isn't switched on." end
	if not state then return false, closed end
	local s = state :: Core.State
	if fn == "ssr.form_llc" then
		if s.llc then return false, "Your LLC is already formed." end
		local t = Core.copy(s)
		t.llc = true
		Core.charge(t, "llc", cost(Data.llc_fee), "-") -- the name comes from the kind (spend_what): fewer bytes in the save
		local ok, why = pay_for(s, t, cost(Data.llc_fee))
		if not ok then return false, why end
		say("Sunshine Storage & Registry LLC formed")
	elseif fn == "ssr.buy_lot" then
		local lot = LOTS[tostring(c.args and c.args[1])]
		if not s.llc then return false, "Form your LLC first." end
		if not lot then return false, "No such lot." end
		if s.lots[lot.id] then return false, "You already own " .. lot.name .. "." end
		local t = Core.copy(s)
		t.lots[lot.id] = true
		Core.charge(t, "lot", cost(lot.price), lot.id) -- the lot's id; its name is looked up when shown
		local ok, why = pay_for(s, t, cost(lot.price))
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
		if delivery or sky then
			local other = delivery and Core.car(s, delivery.id)
			return false, "Your " .. (if other then title(other.model) else "vehicle")
				.. (if delivery and delivery.phase == "wait" then " is already on its way." else " is being seen to. One moment.")
		end
		if G.wanted() > 0 then return false, "Not with the cops on you. Lose them first." end
		if garage_hold then return false, "Finish up at Rafi's first." end
		local r = run(car.id)
		local h = if car.state == "out" then r.car else r.copy
		if G.exists(h) and car.state == "out" then note_out(car, r, h :: string) end -- the bill is for the damage it has now
		local q = quote(s, car)
		local inside = G.current_vehicle()
		if q.action == nil then
			if is_air(car.model) and Core.damage(car) > 0 then return false, "Marv's guys don't fly. Get closer to it." end
			return false, "It's right here, and there's nothing to fix."
		elseif inside and inside == h then
			if q.action == "replace" then return false, "Get out of the wreck first." end
			local ok, speed = pcall(G.N, "ENTITY::GET_ENTITY_SPEED", "h->f32", inside)
			if ok and type(speed) == "number" and speed > 1 then return false, "Stop first." end
		end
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
		if q.action == "rebuild" then
			rebuild(car.id)
			return true, status()
		elseif q.action ~= "deliver" then
			fix_here(car.id, q)
			return true, status()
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
		Core.charge(t, "driver", cost(Data.driver.price), "-")
		local ok, why = pay_for(s, t, cost(Data.driver.price))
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
		say(Data.driver.name .. " let go (dev tool); Marv's offer will come again")
	elseif fn == "ssr.gps" then
		-- a map destination on the vehicle: its space, where it is now, or where it was last seen
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, "No such vehicle." end
		local r = R[car.id]
		if car.state == "out" and not (r and G.exists(r.car)) and not car.pos and not out_pos[tostring(car.id)] then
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
		tell_marv("cancel", car)
		say(car_title(car) .. "'s registration cancelled")
	elseif fn == "ssr.read_all" then
		local ok, why = read_all()
		if not ok then return false, why end
	elseif fn == "ssr.dev_replay_msgs" then
		-- dev tool: forgets every message so they arrive again, with their notices
		local t = Core.copy(s)
		t.msgs, t.said = {}, {}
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
		say(string.format("spot %d marked: %s", #marks, line))
	elseif fn == "ssr.dev_near" then
		-- every vehicle around you, and what Sunshine and the game think it is
		local px, py, pz = G.pos(G.me())
		local list, last = G.near_vehicles(), G.last_vehicle()
		local function away(h: string): number
			local x, y, z = G.pos(h)
			return G.dist(px, py, pz, x, y, z)
		end
		table.sort(list, function(a, b) return away(a) < away(b) end)
		for i, h in list do
			if i > 13 then break end -- VISE takes 16 log lines a tick, and cuts a long one
			local x, y, z = G.pos(h)
			local whose = "not ours"
			for id, r in R do
				local c = Core.car(s, id)
				if c and r.copy == h then whose = "ours, " .. car_title(c) .. " on its space" end
				if c and r.car == h then whose = "ours, " .. car_title(c) .. " out" end
			end
			vise.log(string.format("[real-garages] near %d: %s, %.1f %.1f %.1f (%.0f m), %s, type %d%s%s%s, found by %s", i, title(G.model(h)),
				x, y, z, away(h), whose, G.pop_type(h), if h == last then ", last car" else "",
				if G.game_registered(h) then ", the game's own" else "", if G.wrecked(h) then ", wrecked" else "", G.found_by(h)))
		end
		say(string.format("%d vehicles near you, listed in the log", #list))
	elseif fn == "ssr.dev_bay" then
		-- Rafi's bay where you are (in a car: where the car is), facing your way; 4 m counts as in it
		local me = G.me()
		local v = G.current_vehicle()
		local at = v or me
		local x, y, z = G.pos(at)
		vise.storage.set("garage_bay", { x, y, z, G.heading(at), 4 })
		vise.log(string.format("[real-garages] Rafi's bay put at { %.2f, %.2f, %.2f, %.2f }", x, y, z, G.heading(at)))
		say("Rafi's bay moved here")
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
	if dev then return true, notes[1] end -- the dev app shows what was just done
	return true, status()
end

vise.events.on("rgvi_phone.call", function(c)
	if type(c.fn) ~= "string" or string.sub(c.fn, 1, 4) ~= "ssr." then return end
	-- dev calls only from the dev app, and only those
	local dev = string.sub(c.fn, 1, 8) == "ssr.dev_"
	if not ((c.app == "sunshine" and not dev) or (DEV and c.app == DEV_APP and dev)) then return end
	if c.fn == "ssr.version" then return reply(c.id, true, VERSION) end
	table.insert(queued, c)
end)

-- The right stick scrolls the app, as it does the phone's own apps (the phone runtime passes only the d-pad and buttons).
-- Sent at most every 50 ms; the page scrolls by the amount, in CSS pixels.
local STICK_DEAD = 0.2 -- the speed is the page's (STICK_PX_S in index.html)
local scroll_acc, scroll_t = 0.0, 0.0

-- The camera's look controls (JOAAT32 of their names, like BLOCK in real_garages_phone), off while Sunshine is on screen so the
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
		vise.events.emit("rgvi_phone.to_page", { name = "ssr.stick", v = speed })
		scroll_acc, scroll_t = speed, 0
	end
end

-- Phone host check: Sunshine's page runs in our phone host, which plugins/rgvi-phone.asi starts; it lists the apps and their
-- tiles go on the phone. With the plugin missing (only the scripts copied) the scripts load, Marv's notices show, and no
-- app appears. Once a save is loaded we ask the host for its app list (a second list adds no tiles twice); no answer in
-- PK_WAIT_S means no host: one notice a session (VISE is out of date, or files are missing), and the log says what to do.
local PK_WAIT_S = 45
local pk = { asked = false, t = 0, answered = false, listed = false, warned = false }
vise.events.on("rgvi_phone.host", function(msg)
	if type(msg) ~= "table" or msg.t ~= "apps" then return end
	local was = pk.answered
	pk.answered = true
	pk.listed = false
	if type(msg.list) == "table" then
		for _, a in msg.list do if type(a) == "table" and a.id == "sunshine" then pk.listed = true end end
	end
	if not was then
		vise.log("[real-garages] the phone host answered" .. (if pk.listed then "; Sunshine is on its list"
			else "; Sunshine is NOT on its list (is scripts\\real_garages_phone\\apps\\sunshine there?)"))
	end
end)

-- Updated from 0.16.0 or older with phone-kit still installed: our old app folder is on phone-kit's list, and its tile opens a
-- Sunshine nobody answers. The zip replaces that app's app.json with one phone-kit skips
-- (mod/scripts/phone_kit); this is for when it wasn't copied: the player is told once a session.
local old_app = { found = false, said = false }
vise.events.on("phone_kit.host", function(msg)
	if type(msg) ~= "table" or msg.t ~= "apps" or type(msg.list) ~= "table" then return end
	old_app.found = false
	for _, a in msg.list do if type(a) == "table" and a.id == "sunshine" then old_app.found = true end end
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

local function tick_phone_host(dt: number)
	if old_app.found and not old_app.said then
		old_app.said = true
		say("an old Sunshine is still in phone-kit's folder: copy the zip's whole scripts folder, or delete "
			.. "scripts\\phone_kit\\apps\\sunshine (only that folder); until then there are two tiles and one does nothing")
		sunshine("Two Sunshine apps? Delete only the folder scripts\\phone_kit\\apps\\sunshine")
	end
	if pk.answered or pk.warned then return end
	if not pk.asked then
		pk.asked = true
		pcall(vise.events.emit, "rgvi_phone.to_host", { t = "hello" })
		return
	end
	pk.t += dt
	if pk.t < PK_WAIT_S then return end
	pk.warned = true
	-- an old VISE refuses the plugin though the file is there (GitHub issue 5), so don't send the player looking for it
	local got, v = pcall(vise.version)
	if got and Core.vise_too_old(v, Data.vise_abi_minor) then
		say(string.format("VISE is out of date: it refused the mod's plugins (it has ABI 1.%s, they need 1.%d). Update VISE to %s or later",
			tostring(v.abi_minor), Data.vise_abi_minor, Data.vise_min))
		sunshine("No app: VISE is out of date. Update it to " .. Data.vise_min .. " or later.")
		return
	end
	say("the phone host never answered: copy the zip's plugins folder too (plugins\\rgvi-phone.asi and the rgvi-phone "
		.. "folder), not just its scripts; see the README")
	sunshine("No app: some files are missing. Reinstall the mod.")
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
		door = Data.garage.door, gen = gen, free = options.free, armor = options.armor, book = if state then (state :: Core.State).book else nil }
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

-- This playthrough's id, for Rafi's book. A save with no Sunshine car has none until its first purchase at Rafi's (a car
-- the game registered): made and put in the ledger then. nil when the ledger can't be written.
pcall(vise.exports.provide, "real_garages.book_id", function()
	if not state then return nil end
	local s = state :: Core.State
	if s.book then return s.book end
	local t = Core.copy(s)
	t.book = new_book()
	local ok, why = commit(t)
	if not ok then say("no playthrough id for Rafi's book: " .. tostring(why)); return nil end
	return t.book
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
-- on the books at that lot (its first free space). The shop takes the tracker out right after.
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

-- What Rafi did to h, for Marv to write about: "preset", "factory", "tracker", "spent" or "armor".
pcall(vise.exports.provide, "real_garages.tell_marv", function(what: string, h: string)
	if not state or not h or not G.exists(h) then return false end
	for _, c in (state :: Core.State).cars do
		local r = R[c.id]
		if r and (r.car == h or r.copy == h) then tell_marv(what, c); return true end
	end
	if what == "tracker" then tell_marv(what, { model = G.model(h) }) end -- one of yours or not, he took it out
	return true
end)

pcall(vise.exports.provide, "real_garages.reg_register", function(h: string, lot_id: string, tracker: number?)
	local o = rafi_offer(h)
	if o.registered then return { ok = false, why = "Already registered." } end
	-- tracker: Rafi takes it out once this is paid; his price, on the same bill
	if not tracker and #G.trackers_on(h) > 0 then return { ok = false, why = "Marv: take the tracker out first." } end
	if not o.ok then return { ok = false, why = o.why or "Marv can't take this one." } end
	local pick = nil
	for _, l in o.lots or {} do if l.id == lot_id and l.slot then pick = l end end
	if not pick then return { ok = false, why = "No free space there." } end
	local ok, why = register_car(state :: Core.State, h, LOTS[pick.id], pick.slot, o, tracker)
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
	if type(p) == "table" then
		local armor, free = p.armored_vehicles == true, p.everything_free == true
		if armor ~= options.armor or free ~= options.free then
			vise.log(string.format("[real-garages] settings: armored_vehicles %s, everything_free %s",
				if armor then "yes" else "no", if free then "yes" else "no"))
		end
		options.armor, options.free = armor, free
		if p.keeps == true and not keeps then
			keeps = true
			vise.log("[real-garages] the game won't store Sunshine's vehicles; every one left out is held here")
		end
	end
end)
pcall(vise.events.emit, "rgvi.loadout.hello", nil)

local function tick_loadout(dt: number)
	loadout_t += dt
	if loadout_t < LOADOUT_EVERY_S then return end
	loadout_t = 0
	if not loadout_ready then pcall(vise.events.emit, "rgvi.loadout.hello", nil); return end
	local cars, bikes_out, seen, own = {}, {}, {}, {}
	for _, r in R do
		for _, v in { r.copy, r.car } do
			if v and not seen[v] and G.exists(v) and not G.game_registered(v) then
				seen[v] = true
				table.insert(own, hex(v))
				local model = G.model(v)
				local kind = kind_of(model)
				if kind ~= "water" and not Core.is_air(kind) then
					table.insert(if is_bike(model) then bikes_out else cars, hex(v))
				end
			end
		end
	end
	if keeps then vise.events.emit("rgvi.own", { cars = own }) end
	if #cars + #bikes_out > 0 then vise.events.emit("rgvi.loadout", { cars = cars, bikes = bikes_out }) end
end

-- Police and military builds tag the car law enforcement (79FBB0C5, from the preset): police who see you in one
-- go after you, on your books or not. Left as the game has it (the user's call, 2026-12-21: a police car the game
-- never lets you own is a workaround already). rgvi-loadout 1.6.0 can take the tag off (rgvi.untag) if that changes.

vise.on_tick(function(dt: number)
	if not vise.native.available() then return end
	G.now += dt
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
	pcall(G.pay_owed, dt)
	pcall(tick_phone_host, dt)
	pcall(tick_gates, dt)
	clock += dt
	world_dt += dt
	-- VISE stops the whole handler past 120,000 steps in one frame (the app's status plus the world did, with 12
	-- cars, 2026-12-18): a frame that answered the app leaves the world to the next frame, time and all
	local sok, serr = pcall(tick_sky, dt) -- every frame: it moves the camera
	if not sok then
		say("sky failed: " .. tostring(serr))
		pcall(sky_end)
	end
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
	pcall(vise.exports.revoke, "real_garages.book_id")
	pcall(vise.exports.revoke, "real_garages.set_version")
	pcall(vise.exports.revoke, "real_garages.tell_marv")
	pcall(vise.exports.revoke, "real_garages.swap_car")
	pcall(vise.exports.revoke, "real_garages.drop_car")
	pcall(vise.exports.revoke, "real_garages.garage_hold")
	pcall(forget_world)
	pcall(Chat.close)
	pcall(generators_back_on)
	lot_styles, mark_styles = nil, {}
	pcall(GameUI.close_all)
	for _, key in pics do if type(key) == "string" then pcall(vise.gameui.picture_release, key) end end
end)
