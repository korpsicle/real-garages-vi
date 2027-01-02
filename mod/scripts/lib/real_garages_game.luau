-- Real Garages VI: thin wrappers over the game's natives. Every function here must run inside vise.on_tick.
-- What each call does and the traps found in M0 are in docs/research/m0-lot.md.

local Core = require("real_garages_core")
local Looks = require("real_garages_looks")
local Spots = require("real_garages_spots")
local Refit = require("real_garages_refit")
local BODY = require("real_garages_bodyparts")
local HOSTED = require("real_garages_hosted")
local SLOTS = require("real_garages_slots") -- every mod slot: { hash, group, name } (from Kerosene, MIT)
local Lang = require("real_garages_lang")
local T = Lang.t

local G = {}

G.BANK = 0x545AA73A -- PATHSET_PLAYER_CURRENCY_BANK
G.WALLET = 0x96F2DE61 -- PATHSET_PLAYER_CURRENCY

local function N(name: string, sig: string, ...: any): ...any
	return vise.native.call(name, sig, ...)
end
G.N = N

local function buf(h: string): buffer
	local b = buffer.create(16)
	buffer.writestring(b, 0, h, 16)
	return b
end

function G.exists(h: string?): boolean
	return h ~= nil and vise.native.handle_valid(h) and N("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end

function G.me(): string
	return N("PLAYER::PLAYER_PED_ID", "->h")
end

function G.pos(h: string): (number, number, number)
	local x, y, z = N("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
	return x, y, z
end

function G.heading(h: string): number
	return N("ENTITY::GET_ENTITY_HEADING", "h->f32", h)
end

function G.dist(ax, ay, az, bx, by, bz): number
	return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2)
end

function G.model(h: string): string
	return N("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
end

function G.current_vehicle(): string?
	local p = G.me()
	if not N("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", p, false, false, false) then return nil end
	local v = N("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", p, false)
	return if G.exists(v) then v else nil
end

-- The world is there to be looked at: you exist, and there's no loading screen or black screen.
function G.world_ready(): boolean
	if not G.exists(G.me()) then return false end
	for _, name in { "CAMERA::IS_SCREEN_FADED_OUT", "DLC::GET_IS_LOADING_SCREEN_ACTIVE" } do
		local ok, on = pcall(N, name, "->b")
		if ok and on == true then return false end
	end
	return true
end

-- Not in a mission (the game's own flag), a cutscene, a conversation or on the phone (from picking it up to putting it away).
-- A game call that isn't there counts as no.
function G.free_roam(): boolean
	for _, name in { "VISE::_IS_MISSION_ACTIVE", "ANIMSCENE::_IS_CUTSCENE_PLAYING" } do
		local ok, on = pcall(N, name, "->b")
		if ok and on == true then return false end
	end
	local tok, talk = pcall(N, "AUDIO::_IS_ANY_SCRIPTED_CONVERSATION_ONGOING", "b->b", false)
	if tok and talk == true then return false end
	local pok, phone = pcall(N, "PED::IS_PED_RUNNING_MOBILE_PHONE_TASK", "h,b->b", G.me(), false)
	if pok and phone == true then return false end
	return G.world_ready()
end

function G.last_vehicle(): string?
	local v = N("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
	return if G.exists(v) then v else nil
end

-- Finding vehicles near a point. Never with VEHICLE::GET_CLOSEST_VEHICLE: it looks into the seats of every vehicle in
-- reach without checking that they're there, so one that's still streaming in makes it fault while it holds the lock all
-- the game's calls share, and the game hangs (five times to 2026-12-24; docs/research/m0-lot.md, "Finding vehicles").
-- ENTITY::_GET_ENTITIES_NEAR_POINT lists them without looking inside.
G.CREATE_REST_S = 1.0 -- a boat or an aircraft just made is left alone this long
G.on_search_fault = nil :: ((err: string) -> ())?
local LIST_VEHICLES = 2 -- _GET_ENTITIES_NEAR_POINT's type (1 peds, 3 objects)
local search_off = false
function G.search_works(): boolean return not search_off end

-- Every vehicle within about 60 m of you, whatever its kind (the game's own nearby list).
function G.near_vehicles(): { string }
	local out, list = buffer.create(64), {}
	if not pcall(N, "PED::GET_PED_NEARBY_VEHICLES", "h,buf->", G.me(), out) then return list end
	local arr = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
	local head = if arr > 65536 then vise.memory.read(arr, 0x28) else nil
	if not head then return list end
	local count = buffer.readu32(head, 0x08)
	if count == 0 or count > 64 or buffer.readu32(head, 0x10) ~= 16 then return list end
	local data = vise.memory.read(arr + 0x28, count * 16)
	if not data then return list end
	for i = 0, count - 1 do
		local h = buffer.readstring(data, i * 16, 16)
		if G.exists(h) then table.insert(list, h) end
	end
	return list
end

-- Every vehicle within r metres of a point, whoever's it is and whatever its kind.
local function vehicles_at(x: number, y: number, z: number, r: number): { string }
	if search_off then return G.near_vehicles() end
	local out: { string } = {}
	local ok, err = pcall(function()
		local set = N("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
		if N("ITEMSETS::IS_ITEMSET_VALID", "i32->b", set) ~= true then return end
		N("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, r, set, LIST_VEHICLES)
		for i = 0, N("ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", set) - 1 do
			local item = N("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
			local h = if item ~= 0 then N("MISC::_GET_VEHICLE_FROM_INDEXED_ITEM", "i32->h", item) else nil
			if G.exists(h) then table.insert(out, h) end
		end
		N("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
	end)
	if not ok then
		search_off = true
		if G.on_search_fault then pcall(G.on_search_fault :: any, tostring(err)) end
		return G.near_vehicles()
	end
	return out
end

G.vehicles_at = vehicles_at

-- The nearest of them that `fits` says yes to. Never the one you're in.
local function nearest(x: number, y: number, z: number, r: number, fits: ((h: string) -> boolean)?): string?
	local best, best_d, mine = nil, r, G.current_vehicle()
	for _, h in vehicles_at(x, y, z, r) do
		if h ~= mine then
			local d = G.dist(x, y, z, G.pos(h))
			if d <= best_d and (fits == nil or fits(h)) then best, best_d = h, d end
		end
	end
	return best
end

-- Whether the search finds this vehicle where it stands (dev tools).
function G.found_by_search(h: string): boolean
	local x, y, z = G.pos(h)
	return table.find(vehicles_at(x, y, z, 3.0), h) ~= nil
end

-- A vehicle of this model within r metres of a point (ones we created included). Never one from the street with someone driving it.
function G.car_at(x: number, y: number, z: number, r: number, model: string): string?
	return nearest(x, y, z, r, function(h: string): boolean
		return G.model(h) == model and not (G.pop_type(h) == 6 and G.ped_in_seat(h, -1) ~= nil)
	end)
end

-- A car registered the game's way: the game sets decorator 0x05C88851 on it when it brings one out (trace,
-- 2026-12-18; docs/research/trunk-stash.md). Never one of ours: never claimed, never deleted.
G.GAME_REGISTERED_DECOR = 0x05C88851
function G.game_registered(h: string?): boolean
	if not G.exists(h) then return false end
	local ok, on = pcall(N, "DECORATOR::DECOR_EXIST_ON", "h,i32->b", h, G.GAME_REGISTERED_DECOR)
	if not (ok and on == true) then return false end
	local ok2, v = pcall(N, "DECORATOR::DECOR_GET_BOOL", "h,i32->b", h, G.GAME_REGISTERED_DECOR)
	return ok2 and v == true
end

-- The nearest vehicle to a point, whoever's it is.
function G.any_car_at(x: number, y: number, z: number, r: number): string?
	return nearest(x, y, z, r)
end

-- The nearest vehicle to a point, excluding `except` (and optional `except2`, e.g. relocating an existing trailer).
function G.any_car_at_except(x: number, y: number, z: number, r: number, except: string?, except2: string?): string?
	if not except and not except2 then return nearest(x, y, z, r) end
	return nearest(x, y, z, r, function(h: string): boolean return h ~= except and h ~= except2 end)
end

-- The nearest of the game's own vehicles (from the street, or placed) that isn't `ours`: one turning up on top of ours.
function G.game_car_at(x: number, y: number, z: number, r: number, ours: (h: string) -> boolean): string?
	return nearest(x, y, z, r, function(h: string): boolean
		local pop = G.pop_type(h)
		return (pop == 6 or pop == 8) and not ours(h)
	end)
end

-- The game's population type: 6 is a street car (ambient); a car you've driven reads 8. -1 if it can't be read.
function G.pop_type(h: string): number
	local ok, t = pcall(N, "ENTITY::GET_ENTITY_POPULATION_TYPE", "h->i32", h)
	return if ok and type(t) == "number" then t else -1
end

function G.driver_free(h: string): boolean
	local ok, free = pcall(N, "VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", h, -1)
	return ok and free == true
end

-- who sits there (-1 the driver's seat, then 0 to 14), or nil
function G.ped_in_seat(h: string, seat: number): string?
	local ok, ped = pcall(N, "VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", h, seat)
	return if ok and G.exists(ped) then ped else nil
end

function G.on_screen(h: string): boolean
	local ok, seen = pcall(N, "ENTITY::IS_ENTITY_ON_SCREEN", "h->b", h)
	return ok and seen == true
end

function G.claim(h: string) -- a mission car: the game won't clear it while we need it
	pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
end

-- no longer ours, left as it is (frozen stays frozen): the game may clean it up
function G.forget(h: string)
	pcall(N, "ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", buf(h))
end

-- Can't be damaged, or can again. Lasts as long as the vehicle; never saved.
function G.guard(h: string, on: boolean)
	pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", h, on)
end

function G.release(h: string) -- an ordinary game car again: the game may keep it or clean it up
	pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false) -- never left frozen (a car collected from far is)
	pcall(N, "ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", buf(h))
end

-- Asks the game to delete a car. Only cars we made go: a car the game keeps (the player's last car) stays, so
-- check with exists() a second later (DOES_ENTITY_EXIST lags a frame). Never pass "h->": DELETE_ENTITY takes a
-- pointer to the handle, and a handle faulted the game (2026-12-17).
function G.remove(h: string)
	if G.game_registered(h) then return end -- never one the game registered: its trunk opens the player's stash
	pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	pcall(N, "ENTITY::DELETE_ENTITY", "buf->", buf(h))
end

-- Keeps the game making and clearing a vehicle's loose cargo (rgvi-loadout 2.8.0): once the last loose thing has left its bed by
-- itself the game stops both, and loads neither show nor go (docs/research/mod-parts.md). For every frame it's being worked on.
local cargo_h, cargo_hex = "", ""
function G.cargo_again(h: string)
	if h ~= cargo_h then cargo_h, cargo_hex = h, (string.gsub(h, ".", function(ch) return string.format("%02x", string.byte(ch)) end)) end
	pcall(vise.events.emit, "rgvi.cargo", { car = cargo_hex })
end

-- A car the game built from a preset (rgvi-loadout): let go first, the plugin only removes one no script holds.
function G.remove_built(h: string)
	if G.game_registered(h) then return end -- never one the game registered: its trunk opens the player's stash
	G.release(h)
	pcall(vise.events.emit, "rgvi.delete", { car = (string.gsub(h, ".", function(ch) return string.format("%02x", string.byte(ch)) end)) })
end

-- The vehicle delete, for a car this mod made only: VISE's notes (entity-lifecycle) say it crashes the game on world
-- cars and is fine on cars a script created. The fallback when G.remove doesn't take on one of our copies.
function G.remove_own(h: string)
	if G.game_registered(h) then return end -- never one the game registered: its trunk opens the player's stash
	pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	pcall(N, "VEHICLE::DELETE_VEHICLE", "buf->", buf(h))
end

-- Yours, as the game makes a car it brings out for you: not stolen, no keys to clone, no hotwiring, owned by the
-- player. Rafi's fresh cars had all of it; Sunshine's deliveries had only "not stolen", and getting into one was
-- reported as a car theft (Stanier G2, 2026-12-21).
function G.not_stolen(h: string)
	pcall(N, "VEHICLE::SET_VEHICLE_IS_STOLEN", "h,b->", h, false)
	pcall(N, "VEHICLE::_SET_VEHICLE_NEEDS_KEYS", "h,b->", h, false)
	pcall(N, "VEHICLE::SET_VEHICLE_NEEDS_TO_BE_HOTWIRED", "h,b->", h, false)
	pcall(N, "VEHICLE::SET_VEHICLE_HAS_BEEN_OWNED_BY_PLAYER", "h,b->", h, true)
	-- the only one the game's theft test reads (docs/research/car-theft.md): without it every car of yours was a theft (2026-12-28).
	-- A law car still is, as before: true leaves it to the game.
	local ok, law = pcall(N, "VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE", "h->b", h)
	pcall(N, "VEHICLE::SET_VEHICLE_IS_WANTED", "h,b->", h, ok and law == true)
end

-- Moves a car (the real one, never a copy) to a spot. Frozen there, because the ground may not be loaded yet;
-- settle() unfreezes it and puts it on its wheels once the player is near.
function G.move(h: string, x: number, y: number, z: number, heading: number)
	pcall(N, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, x, y, z + 0.8, false, false, false, 0.0)
	pcall(N, "ENTITY::SET_ENTITY_HEADING", "h,f32->", h, heading)
	pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
end

-- boat: let it float and drop anchor, so it stays in its slip (never "on the ground": that's the sea floor).
function G.settle(h: string, boat: boolean?)
	pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
	if boat then
		G.anchor(h, true)
	else
		pcall(N, "VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", h, true, 0, true)
	end
end

-- A car moved to its space from afar (move): let down once the ground there is loaded. settle() alone left it hanging: on-ground says
-- yes and does nothing, and a car let go sleeps where it is until its physics is woken (in game, 2026-12-25). False: no ground yet.
function G.land(h: string, x: number, y: number, z: number): boolean
	if not G.ground_z(x, y, z) then return false end
	G.settle(h)
	pcall(N, "PHYSICS::ACTIVATE_PHYSICS", "h->", h)
	return true
end

-- Boats ---------------------------------------------------------------------------------------------------------

function G.anchor(h: string, on: boolean)
	pcall(N, "VEHICLE::SET_BOAT_ANCHOR", "h,b->", h, on)
end

-- Held where it floats with you at the wheel, as the game's docks do it.
function G.moor(h: string, on: boolean)
	pcall(N, "VEHICLE::SET_BOAT_REMAINS_ANCHORED_WHILE_PLAYER_IS_DRIVER", "h,b,b->", h, on, false)
	G.anchor(h, on)
end

-- The water's surface at (x, y), without waves, or nil where the game reports none. The reference height picks
-- the body of water: tried just above hint_z, then high up (as Kerosene's water teleports do).
function G.water_z(x: number, y: number, hint_z: number): number?
	for _, ref in { hint_z + 3, math.max(hint_z, 0) + 40 } do
		local out = buffer.create(16)
		local ok, hit = pcall(N, "WATER::GET_WATER_HEIGHT_NO_WAVES", "v3,buf->b", x, y, ref, out)
		if ok and hit == true then
			local w = buffer.readf32(out, 0)
			if w == w and w > -20 and w < 300 then return w end
		end
	end
	return nil
end

-- A model's size in metres: length (bow to stern, nose to tail), width (beam, wingspan, rotors?) and height; the
-- game answers for models not loaded too. nil if it won't.
-- The model's box, from its middle: { left, back, bottom }, { right, front, top }; nil when it can't be read.
function G.box(model: string): ({ number }?, { number }?)
	local mn, mx = buffer.create(32), buffer.create(32)
	if not pcall(N, "MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, mn, mx) then return nil end
	local a, b = {}, {}
	for i = 0, 2 do
		a[i + 1], b[i + 1] = buffer.readf32(mn, i * 4), buffer.readf32(mx, i * 4)
		local d = b[i + 1] - a[i + 1]
		if not (d == d and d > 0 and d < 100) then return nil end
	end
	return a, b
end

function G.dims(model: string): (number?, number?, number?)
	local mn, mx = buffer.create(32), buffer.create(32)
	local ok = pcall(N, "MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, mn, mx)
	if not ok then return nil end
	local w = buffer.readf32(mx, 0) - buffer.readf32(mn, 0)
	local l = buffer.readf32(mx, 4) - buffer.readf32(mn, 4)
	local h = buffer.readf32(mx, 8) - buffer.readf32(mn, 8)
	if not (l == l and l > 0.5 and l < 100) then return nil end
	return l, (if w == w and w > 0 and w < 100 then w else nil), (if h == h and h > 0 and h < 100 then h else nil)
end

-- What the game says a model is: "heli", "plane", "boat" (jet skis count), or nil for anything else (or no answer).
-- Categories can't be trusted for this: a Cargobob is filed under Emergency & Military.
function G.model_type(model: string): string?
	local function is(name: string): boolean
		local ok, r = pcall(N, name, "u64->b", model)
		return ok and r == true
	end
	if is("VEHICLE::IS_THIS_MODEL_A_HELI") then return "heli" end
	if is("VEHICLE::IS_THIS_MODEL_A_PLANE") then return "plane" end
	if is("VEHICLE::IS_THIS_MODEL_A_BOAT") or is("VEHICLE::_IS_THIS_MODEL_A_JETSKI") then return "boat" end
	return nil
end

-- Whether an aircraft stands on the ground: its lowest point no more than a metre over it. (Not for one on the water.)
function G.landed(h: string): boolean
	local x, y, z = G.pos(h)
	local lo = G.box(G.model(h))
	local ground = G.ground_z(x, y, z)
	return ground ~= nil and z + (if lo then lo[3] else -2) - (ground :: number) < 1.0
end

function G.engine_on(h: string): boolean
	local ok, on = pcall(N, "VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING", "h->b", h)
	return ok and on == true
end
-- off: at once, and it doesn't start by itself; on: as if you started it.
function G.engine(h: string, on: boolean)
	pcall(N, "VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", h, on, not on, not on)
end

-- Whether this vehicle (an entity, not a model) carries weapons of its own.
function G.has_weapons(h: string): boolean
	local ok, r = pcall(N, "VEHICLE::DOES_VEHICLE_HAVE_WEAPONS", "h->b", h)
	return ok and r == true
end

function G.length(model: string): number?
	local l = G.dims(model)
	return l
end

-- Open water at a point for a boat of length len: water there and around it (bow, stern, both sides), at least
-- depth deep everywhere (the ground under it that far below the surface, or no ground found). Returns the surface.
local function open_water(x: number, y: number, hint_z: number, h: number, len: number, depth: number): number?
	local w = G.water_z(x, y, hint_z)
	if not w or math.abs((w :: number) - hint_z) > 15 then return nil end
	local fx, fy = -math.sin(h), math.cos(h)
	local half, side = len / 2 + 2, math.max(3, len / 4)
	for _, p in { { 0, 0 }, { half, 0 }, { -half, 0 }, { 0, side }, { 0, -side } } do
		local px, py = x + fx * p[1] + fy * p[2], y + fy * p[1] - fx * p[2]
		local pw = G.water_z(px, py, w :: number)
		if not pw or math.abs((pw :: number) - (w :: number)) > 0.5 then return nil end
		local g = G.ground_z(px, py, (w :: number) - 0.5)
		if g and (g :: number) > (w :: number) - depth then return nil end
	end
	return w
end

-- One ring of the water search for a delivered boat (radius r around the player, from behind outwards): open water,
-- nothing within the boat's length. Faces away from the player, so it can motor off. Returns x, y, z, h or nil.
local WATER_ANGLES = { 0, 0.45, -0.45, 0.9, -0.9, 1.35, -1.35, 1.8, -1.8, 2.3, -2.3, math.pi }
function G.water_spot(px: number, py: number, pz: number, facing: number, r: number, len: number, depth: number): (number?, number?, number?, number?)
	for _, a in WATER_ANGLES do
		local h = facing + math.pi + a
		local x, y = px - math.sin(h) * r, py + math.cos(h) * r
		local boat_h = h -- pointing away from you
		local w = open_water(x, y, pz, boat_h, len, depth)
		if w and not G.any_car_at(x, y, w :: number, len) then
			if boat_h > math.pi then boat_h -= 2 * math.pi end
			if boat_h < -math.pi then boat_h += 2 * math.pi end
			return x, y, w, boat_h
		end
	end
	return nil, nil, nil, nil
end

-- Health --------------------------------------------------------------------------------------------------------
-- 1.0.2.1 gives engine and body health as 0.0-1.0 (not V's 0-1000). Kept as whole percents. Dents, glass and tyres
-- can't be read back or put back, so a car shown again drives as hurt as it was but looks clean.

-- Engine and body health, 0-100 each (a wreck that won't drive counts as 0/0), or nil when unreadable.
function G.health(h: string): (number?, number?)
	local ok_e, e = pcall(N, "VEHICLE::GET_VEHICLE_ENGINE_HEALTH", "h->f32", h)
	local ok_b, b = pcall(N, "VEHICLE::GET_VEHICLE_BODY_HEALTH", "h->f32", h)
	if not (ok_e and ok_b and type(e) == "number" and type(b) == "number") then return nil, nil end
	local ok_d, drives = pcall(N, "VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", h, false, false)
	if ok_d and drives == false then return 0, 0 end
	return math.clamp(math.floor(e * 100 + 0.5), 0, 100), math.clamp(math.floor(b * 100 + 0.5), 0, 100)
end

-- Puts saved health back on a car shown again. The engine never below ENGINE_FLOOR: lower, the game sets it alight
-- (a Patriot came back burning, 2026-12-17), so a near-dead engine comes back smoking and weak, not on fire.
local ENGINE_FLOOR, BODY_FLOOR = 30, 30
function G.set_health(h: string, eng: number, body: number)
	pcall(N, "VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", h, math.max(ENGINE_FLOOR, eng) / 100)
	pcall(N, "VEHICLE::SET_VEHICLE_BODY_HEALTH", "h,f32->", h, math.max(BODY_FLOOR, body) / 100)
end

-- A wreck: burnt out or destroyed, no longer drivable.
function G.wrecked(h: string): boolean
	local ok, drives = pcall(N, "VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", h, false, false)
	return ok and drives == false
end

-- A full repair: bodywork, engine, body and tank. A fitted part that came off needs G.refit after it.
function G.repair(h: string)
	pcall(N, "VEHICLE::SET_VEHICLE_FIXED", "h->", h)
	pcall(N, "VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", h, 1.0)
	pcall(N, "VEHICLE::SET_VEHICLE_BODY_HEALTH", "h,f32->", h, 1.0)
	pcall(N, "VEHICLE::SET_VEHICLE_PETROL_TANK_HEALTH", "h,f32->", h, 1.0)
end

-- Turns the game's parked-car generators in a box on or off (the spots where it parks street cars). Off over a
-- lot's spaces, so it stops parking new cars on them; cars already there are cleared by slot_clear. Not kept in
-- the save: the game turns them back on when it restarts. Returns false when the call isn't there.
function G.generators(x1: number, y1: number, z1: number, x2: number, y2: number, z2: number, on: boolean): boolean
	local ok = pcall(N, "VEHICLE::SET_ALL_VEHICLE_GENERATORS_ACTIVE_IN_AREA", "v3,v3,b->",
		math.min(x1, x2), math.min(y1, y2), math.min(z1, z2), math.max(x1, x2), math.max(y1, y2), math.max(z1, z2), on)
	return ok
end

-- The in-game clock's hour, 0-23 (for counting in-game days), or nil.
function G.clock_hour(): number?
	local ok, hr = pcall(N, "CLOCK::GET_CLOCK_HOURS", "->i32")
	return if ok and type(hr) == "number" then hr else nil
end

-- Delivery ------------------------------------------------------------------------------------------------------
-- A spot for a delivered car: on a road, empty, near the player's height, preferring behind the player so it
-- doesn't appear on screen. The game's road-node natives write to aligned out-pointers Luau can't give, so roads are
-- found with the pointer-free PATH::IS_POINT_ON_ROAD, as VISE's own examples do.

function G.on_road(x: number, y: number, z: number): boolean
	local ok, yes = pcall(N, "PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z)
	return ok and yes == true
end

-- Ground height at (x, y) near hint_z, or nil.
function G.ground_z(x: number, y: number, hint_z: number): number?
	pcall(N, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", x, y, hint_z)
	for _, up in { 3.0, 12.0, 40.0 } do
		local out_z, out_n = buffer.create(4), buffer.create(16)
		local ok, hit = pcall(N, "MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, hint_z + up, out_z, out_n)
		if ok and hit == true then
			local z = buffer.readf32(out_z, 0)
			if z == z and z > -200 and z < 4000 then return z end
		end
	end
	return nil
end

-- The road's direction at a point (radians, game convention: forward is (-sin h, cos h)), the one of its two ways
-- that points more toward (tx, ty); nil if no direction has road both ways.
function G.road_heading(x: number, y: number, z: number, tx: number, ty: number): number?
	local best, best_dot = nil, -math.huge
	for i = 0, 11 do
		local h = i * math.pi / 12
		local fx, fy = -math.sin(h), math.cos(h)
		if G.on_road(x + fx * 6, y + fy * 6, z) and G.on_road(x - fx * 6, y - fy * 6, z) then
			for _, hh in { h, h + math.pi } do
				local dot = -math.sin(hh) * (tx - x) + math.cos(hh) * (ty - y)
				if dot > best_dot then best, best_dot = hh, dot end
			end
		end
	end
	if best and best > math.pi then best -= 2 * math.pi end
	return best
end

-- The curb side of a road point: step right from (x, y) along heading h until the road ends, then pull in from the
-- edge by half a car and a bit. Traffic keeps right, so a car with the curb on its right faces the right way. Road
-- again just past the "edge" means a median, not a curb: that side is no good. Returns x, y, z or nil.
local CURB_IN_M = 1.4
local function curb_spot(x: number, y: number, z: number, h: number): (number?, number?, number?)
	local rx, ry = math.cos(h), math.sin(h) -- the car's right, for forward (-sin h, cos h)
	local edge = 0.0
	local d = 0.75
	while d <= 16 and G.on_road(x + rx * d, y + ry * d, z) do edge = d; d += 0.75 end
	if d > 16 then return nil, nil, nil end -- no edge found: a plaza or a very wide road
	for _, k in { 2.5, 5.0, 8.0 } do
		if G.on_road(x + rx * (edge + k), y + ry * (edge + k), z) then return nil, nil, nil end
	end
	local back = math.max(0, edge - CURB_IN_M)
	local cx, cy = x + rx * back, y + ry * back
	local cz = G.ground_z(cx, cy, z)
	if not cz or math.abs(cz - z) > 2.5 then return nil, nil, nil end
	return cx, cy, cz
end

-- One ring of the search (radius r around the player, angles from straight behind outwards). Returns x, y, z, h:
-- a spot at the curb, on the side nearer the player, with nothing within 7 m (a bus's middle is 6 m from its ends).
local ANGLES = { 0, 0.45, -0.45, 0.9, -0.9, 1.35, -1.35, 1.8, -1.8, 2.3, -2.3, math.pi }
function G.delivery_spot(px: number, py: number, pz: number, facing: number, r: number): (number?, number?, number?, number?)
	for _, a in ANGLES do
		local h = facing + math.pi + a
		local x, y = px - math.sin(h) * r, py + math.cos(h) * r
		local z = G.ground_z(x, y, pz)
		if z and math.abs(z - pz) < 12 and G.on_road(x, y, z) then
			local axis = G.road_heading(x, y, z, px, py)
			if axis then
				local best, bx, by, bz, bh = math.huge, nil, nil, nil, nil
				for _, hh in { axis, axis + math.pi } do
					local cx, cy, cz = curb_spot(x, y, z, hh)
					if cx then
						local dd = G.dist(px, py, pz, cx, cy :: number, cz :: number)
						if dd < best then best, bx, by, bz, bh = dd, cx, cy, cz, hh end
					end
				end
				if bx and not G.any_car_at(bx, by :: number, bz :: number, 7.0) then
					if (bh :: number) > math.pi then bh = (bh :: number) - 2 * math.pi end
					return bx, by, bz, bh
				end
			end
		end
	end
	return nil, nil, nil, nil
end

-- The fallback for roads the game doesn't call road (gravel and dirt tracks: IS_POINT_ON_ROAD is false all along one,
-- 2026-12-18, while PATH::_IS_POINT_NEAR_ROAD is true on it). Used only when no proper road with a curb was found
-- at any distance, since "near road" also takes in sidewalks and verges beside a real road.
function G.near_road(x: number, y: number, z: number): boolean
	local ok, yes = pcall(N, "PATH::_IS_POINT_NEAR_ROAD", "v3,b->b", x, y, z, false)
	return ok and yes == true
end

-- Flat, dry ground for a car at (x, y) facing h: its corners and ends within 0.6 m of its middle. Returns z or nil.
local function car_fits(x: number, y: number, z: number, h: number): number?
	local cz = G.ground_z(x, y, z)
	if not cz or math.abs(cz - z) > 3 then return nil end
	local w = G.water_z(x, y, cz)
	if w and w > cz - 0.2 then return nil end -- in the water, or a puddle deep enough to matter
	local fx, fy, rx, ry = -math.sin(h), math.cos(h), math.cos(h), math.sin(h)
	for _, p in { { 2.6, 0 }, { -2.6, 0 }, { 2.2, 1.2 }, { 2.2, -1.2 }, { -2.2, 1.2 }, { -2.2, -1.2 } } do
		local qz = G.ground_z(x + fx * p[1] + rx * p[2], y + fy * p[1] + ry * p[2], cz)
		if not qz or math.abs(qz - cz) > 0.6 then return nil end
	end
	return cz
end

-- Dry ground at a point, near z, or nil.
function G.dry_ground(x: number, y: number, z: number): number?
	local g = G.ground_z(x, y, z)
	if not g then return nil end
	local w = G.water_z(x, y, g)
	return if w and w > g - 0.2 then nil else g
end

-- The track's direction at a point, like G.road_heading but with "near road"; nil when it runs no clear way.
local function track_heading(x: number, y: number, z: number, tx: number, ty: number): number?
	local best, best_dot = nil, -math.huge
	for i = 0, 11 do
		local h = i * math.pi / 12
		local fx, fy = -math.sin(h), math.cos(h)
		if G.near_road(x + fx * 8, y + fy * 8, z) and G.near_road(x - fx * 8, y - fy * 8, z) then
			for _, hh in { h, h + math.pi } do
				local dot = -math.sin(hh) * (tx - x) + math.cos(hh) * (ty - y)
				if dot > best_dot then best, best_dot = hh, dot end
			end
		end
	end
	if best and best > math.pi then best -= 2 * math.pi end
	return best
end

-- One ring of the fallback search: a spot near a track, flat for a whole car, with nothing within 7 m.
function G.track_spot(px: number, py: number, pz: number, facing: number, r: number): (number?, number?, number?, number?)
	for _, a in ANGLES do
		local h = facing + math.pi + a
		local x, y = px - math.sin(h) * r, py + math.cos(h) * r
		local z = G.ground_z(x, y, pz)
		if z and math.abs(z - pz) < 12 and G.near_road(x, y, z) then
			local th = track_heading(x, y, z, px, py)
			if th then
				local cz = car_fits(x, y, z, th)
				if cz and not G.any_car_at(x, y, cz, 7.0) then return x, y, cz, th end
			end
		end
	end
	return nil, nil, nil, nil
end

-- The game's own search for a place to leave a vehicle (its delivery app's; docs/research/delivery-spots.md). It runs in the
-- background: road_search asks, road_found reads the answer once road_done says so. The settings are the app's, field by field: what each
-- number in the masks stands for isn't known, only that these are the kinds of road the app never leaves a vehicle on.
local function mask(...: number): (number, number)
	local lo, hi = 0, 0
	for _, b in { ... } do
		if b < 32 then lo = bit32.bor(lo, bit32.lshift(1, b)) else hi = bit32.bor(hi, bit32.lshift(1, b - 32)) end
	end
	return lo, hi
end
local NOT_NODES_LO, NOT_NODES_HI = mask(3, 4, 6, 13, 18, 19, 21, 24, 32, 34, 35, 38, 39, 44, 47, 50)
local NOT_ROADS = mask(7, 8, 9, 10, 12, 21)
local NOT_TYPES = mask(7, 8, 11, 12, 13)
local FOUND_SIZE, FOUND_READ = 80, 50 -- one spot's bytes, and how many are read at once (4,096 bytes at most)

function G.road_search(ask: any, model: string, len: number, width: number): number?
	local b = buffer.create(0xC0)
	local function v3(at: number, x: number, y: number, z: number)
		buffer.writef32(b, at, x); buffer.writef32(b, at + 4, y); buffer.writef32(b, at + 8, z)
	end
	buffer.writei32(b, 0x00, -1)
	v3(0x10, ask.x, ask.y, ask.z)
	buffer.writeu32(b, 0x20, bit32.lshift(1, ask.kind))
	buffer.writef32(b, 0x24, ask.radius)
	buffer.writei32(b, 0x28, 100)
	buffer.writef32(b, 0x30, -1)
	buffer.writef32(b, 0x34, math.max(2, len / 2 + 1))
	buffer.writef32(b, 0x38, 100)
	buffer.writef32(b, 0x3C, 5)
	buffer.writef32(b, 0x44, 180)
	v3(0x50, ask.dx, ask.dy, ask.dz)
	buffer.writeu8(b, 0x70, 1)
	buffer.writef32(b, 0x74, ask.reach)
	buffer.writeu32(b, 0x7C, bit32.bnot(NOT_TYPES))
	buffer.writeu32(b, 0x90, NOT_NODES_LO)
	buffer.writeu32(b, 0x94, NOT_NODES_HI)
	buffer.writeu32(b, 0xA4, NOT_ROADS)
	buffer.writeu32(b, 0xA8, tonumber(string.sub(model, -8), 16) or 0)
	buffer.writeu32(b, 0xAC, tonumber(string.sub(model, -16, -9), 16) or 0)
	buffer.writef32(b, 0xB0, width / 2)
	buffer.writeu8(b, 0xB5, 1)
	local ok, id = pcall(N, "PATH::_CREATE_ROAD_SPAWN_SEARCH", "buf->u32", b)
	return if ok and type(id) == "number" and id ~= 0 then id else nil
end

function G.road_done(id: number): boolean
	local ok, yes = pcall(N, "PATH::_IS_ROAD_SPAWN_SEARCH_COMPLETE", "u32->b", id)
	return not ok or yes == true
end

-- What it found: where, which way the road goes there, and how far by road. nil when the answer can't be read.
function G.road_found(id: number): { any }?
	local out = buffer.create(64)
	local ok, any = pcall(N, "PATH::_GET_ROAD_SPAWN_SEARCH_RESULTS", "u32,buf->b", id, out)
	if not ok then return nil end
	if any ~= true then return {} end
	local at = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
	local head = if at > 65536 then vise.memory.read(at, 0x28) else nil
	if not head then return nil end
	local count = buffer.readu32(head, 0x08)
	if count > 100 or buffer.readu32(head, 0x10) ~= FOUND_SIZE then return nil end
	local list = {}
	for from = 0, count - 1, FOUND_READ do
		local n = math.min(FOUND_READ, count - from)
		local data = vise.memory.read(at + 0x28 + from * FOUND_SIZE, n * FOUND_SIZE)
		if not data then return nil end
		for i = 0, n - 1 do
			local o = i * FOUND_SIZE
			local x, y, z = buffer.readf32(data, o), buffer.readf32(data, o + 4), buffer.readf32(data, o + 8)
			local dx, dy, way = buffer.readf32(data, o + 0x10), buffer.readf32(data, o + 0x14), buffer.readf32(data, o + 0x30)
			if x == x and y == y and z == z and math.abs(x) < 20000 and math.abs(y) < 20000 and dx == dx and dy == dy then
				table.insert(list, { x = x, y = y, z = z, dx = dx, dy = dy, way = if way == way and way > 0 and way < 10000 then way else 0 })
			end
		end
	end
	return list
end

function G.road_stop(id: number)
	pcall(N, "PATH::_CLEAR_ROAD_SPAWN_SEARCH", "u32->", id)
end

-- A point on a road to that road's edge on the side traffic for this heading keeps to. The heading goes in as radians and comes out as degrees.
function G.road_side(x: number, y: number, z: number, h: number): (number?, number?, number?, number?)
	local p, a = buffer.create(16), buffer.create(16)
	local ok, yes = pcall(N, "PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING", "v3,f32,buf,buf->b", x, y, z, h, p, a)
	if not (ok and yes == true) then return nil, nil, nil, nil end
	return buffer.readf32(p, 0), buffer.readf32(p, 4), buffer.readf32(p, 8), math.rad(buffer.readf32(a, 0))
end

-- Whether a vehicle of this model put there would be out of your sight. An unanswered question counts as no.
function G.unseen_at(model: string, x: number, y: number, z: number): boolean
	local ok, yes = pcall(N, "ENTITY::WOULD_ENTITY_BE_OCCLUDED", "u64,v3,b->b", model, x, y, z, true)
	return ok and yes == true
end

-- A way there on foot, looked for in the background: ask, then walk_found (nil: still looking), then walk_end.
function G.walk_ask(x: number, y: number, z: number): number?
	local me = G.me()
	local px, py, pz = G.pos(me)
	local ok, id = pcall(N, "PATH::NAVMESH_REQUEST_PATH", "h,v3,v3,i32->i32", me, px, py, pz, x, y, z, 25)
	return if ok and type(id) == "number" and id ~= 0 then id else nil
end

function G.walk_found(id: number): boolean?
	local ok, st = pcall(N, "PATH::_NAVMESH_REQUESTED_PATH_QUERY_STATUS", "i32->u32", id)
	if not ok then return true end
	if st == 2 then return nil end
	if st ~= 1 then return false end
	local ok2, yes = pcall(N, "PATH::_NAVMESH_REQUESTED_PATH_WAYPOINTS_FOUND", "i32->b", id)
	return not ok2 or yes == true
end

function G.walk_end(id: number)
	pcall(N, "PATH::_NAVMESH_CLEAR_REQUESTED_PATH", "i32->b", id)
end

-- Whether an object (a barrier, a bin) stands in a box on the ground. An unanswered question counts as no.
function G.box_object(x: number, y: number, z: number, h: number, half_w: number, half_l: number): boolean
	local hit = false
	pcall(function()
		local set = N("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
		if N("ITEMSETS::IS_ITEMSET_VALID", "i32->b", set) ~= true then return end
		N("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, half_l + 1, set, 3)
		for i = 0, math.min(N("ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", set), 40) - 1 do
			local item = N("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
			local o = if item ~= 0 then N("MISC::_GET_OBJECT_FROM_INDEXED_ITEM", "i32->h", item) else nil
			if G.exists(o) then
				local ox, oy, oz = G.pos(o :: string)
				if math.abs(oz - z) < 2.5 and Spots.touch(x, y, h, half_w, half_l, ox, oy, 0, 0.1, 0.1) then hit = true end
			end
		end
		N("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
	end)
	return hit
end

-- Whether someone on foot, you above all, stands in a box on the ground.
function G.box_person(x: number, y: number, z: number, h: number, half_w: number, half_l: number): boolean
	local function there(ped: string): boolean
		local px, py, pz = G.pos(ped)
		return math.abs(pz - z) < 3 and Spots.touch(x, y, h, half_w, half_l, px, py, 0, 0.3, 0.3)
	end
	if there(G.me()) then return true end
	local hit = false
	pcall(function()
		local set = N("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
		if N("ITEMSETS::IS_ITEMSET_VALID", "i32->b", set) ~= true then return end
		N("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, half_l + 2, set, 1)
		for i = 0, math.min(N("ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", set), 40) - 1 do
			local item = N("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
			local ped = if item ~= 0 then N("MISC::_GET_PED_FROM_INDEXED_ITEM", "i32->h", item) else nil
			if G.exists(ped) and there(ped :: string) then hit = true end
		end
		N("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
	end)
	return hit
end

-- Whether a box on the ground is free of vehicles (all but `but`): its middle, heading, half width and half length.
function G.box_free(x: number, y: number, z: number, h: number, half_w: number, half_l: number, but: { [string]: boolean }): boolean
	for _, v in vehicles_at(x, y, z, half_l + 12) do
		if not but[v] then
			local vx, vy, vz = G.pos(v)
			local l, w = G.dims(G.model(v))
			if math.abs(vz - z) < 4 and Spots.touch(x, y, h, half_w, half_l, vx, vy, G.heading(v), (w or 2) / 2, (l or 5) / 2) then return false end
		end
	end
	return true
end

function G.velocity(h: string): (number, number, number)
	local ok, x, y, z = pcall(N, "ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", h, -1)
	if not (ok and type(x) == "number") then return 0, 0, 0 end
	return x, y, z
end

-- The number of the interior you're in, 0 outside (and when the game has no answer).
function G.interior(): number
	local ok, id = pcall(N, "INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", G.me())
	return if ok and type(id) == "number" then id else 0
end

function G.wanted(): number
	local ok, n = pcall(N, "PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", G.me())
	return if ok and type(n) == "number" then n else 0
end

-- Map blips: coordinate blips (made, moved and removed in game in VISE's research). Which styles draw was only
-- partly checked there, so the style is a setting (real_garages_data.delivery.blip_style).
function G.blip_add(style: number, x: number, y: number, z: number): number?
	local ok, id = pcall(N, "MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", style, x, y, z)
	return if ok and type(id) == "number" and id ~= 0 then id else nil
end

function G.blip_move(id: number, x: number, y: number, z: number)
	pcall(N, "MAP::SET_BLIP_COORDS", "i32,v3->b", id, x, y, z)
end

function G.blip_remove(id: number)
	if id == 0 then return end
	local b = buffer.create(4)
	buffer.writei32(b, 0, id)
	pcall(N, "MAP::REMOVE_BLIP", "buf->", b)
end

-- Spawning: load the model, then ask the create queue. Returns "wait", "asked" or "refused", why.
function G.request_model(model: string)
	N("STREAMING::REQUEST_MODEL", "u64->", model)
end

-- Whether the game knows the model at all (a custom vehicle's mod may be gone). Yes when it can't be told.
function G.model_valid(model: string): boolean
	local ok, r = pcall(N, "STREAMING::IS_MODEL_VALID", "u64->b", model)
	return not (ok and r == false)
end

function G.model_loaded(model: string): boolean
	return N("STREAMING::HAS_MODEL_LOADED", "u64->b", model) == true
end

function G.model_done(model: string)
	pcall(N, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", model)
end

function G.create(model: string, x: number, y: number, z: number, h: number): (string, string?)
	local ok, taken = pcall(N, "VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", model, x, y, z, h)
	if ok and taken == 0 then return "wait", nil end
	if ok and taken == 1 then return "asked", nil end
	return "refused", tostring(taken)
end

-- Whether the story being played is over, by the game's own story percentage: it passes 99.9995 only after the ending, the test the
-- game's save code makes too (docs/research/story-completion.md). False when it can't be read. The id: the stat, "story", "story000".
function G.story_over(): boolean
	local id, out = buffer.create(16), buffer.create(16)
	buffer.writeu32(id, 0, 0xD3526971)
	buffer.writeu32(id, 4, 0xAE6E9C22)
	buffer.writeu32(id, 8, 0x5B5EEFFE)
	local ok, got = pcall(N, "STATS::STAT_ID_GET_FLOAT", "buf,buf->b", id, out)
	return ok and got == true and buffer.readf32(out, 0) > 99.9995
end

-- Money: the bank's balance, and a booking out of it. -1 / nil when the bank can't be read (a save is loading).
function G.bank(): number
	if not vise.native.resolve("VISE::_ADD_CASH") then return -1 end
	return N("VISE::_ADD_CASH", "u32,i64->i64", G.BANK, 0)
end

-- What's in the pocket of whoever you're playing: -1 when it can't be read.
function G.cash(): number
	if not vise.native.resolve("VISE::_ADD_CASH") then return -1 end
	return N("VISE::_ADD_CASH", "u32,i64->i64", G.WALLET, 0)
end

-- VISE 0.9.7+ books through BuckMe's own transactions. _ADD_CASH writes the balance past the game's books, and VISE's docs
-- say the game then refuses BuckMe (ATMs, purchases charged to it) until the next load: only for an older VISE.
local function buckme(): boolean
	local dok, debit = pcall(vise.native.resolve, "VISE::_BANK_DEBIT")
	local cok, credit = pcall(vise.native.resolve, "VISE::_BANK_CREDIT")
	return dok and cok and debit ~= nil and debit ~= false and credit ~= nil and credit ~= false
end

-- One payment at a time: the game books a debit a moment later, and until then VISE refuses the next one (-1, nothing
-- taken). So never pay twice in one frame; add the sums up.
G.payments = 0 -- counts up with each one BuckMe took: the game shows its own money display then
-- An account that isn't there yet (chapter 1) reads as an empty one: the words fit both.
local function short(amount: number, bank: number): string
	if amount < Core.CASH_BELOW then return T("Not enough cash, and not enough in BuckMe.") end
	return T(if bank <= 0 then "This takes BuckMe. You don't have it yet, or it's empty." else "Not enough in BuckMe.")
end

-- Whether G.pay would take this, and why not.
function G.can_pay(amount: number): (boolean, string?)
	if amount == 0 or Core.in_cash(amount, G.cash()) then return true, nil end
	local bank = G.bank()
	if bank < 0 then return false, T("BuckMe can't be reached right now.") end
	if amount > bank then return false, short(amount, bank) end
	return true, nil
end

-- Small bills in cash, the rest with BuckMe (Core.in_cash). Third: how much of it was cash, for G.refund.
function G.pay(amount: number): (boolean, string?, number)
	if amount == 0 then return true, nil, 0 end -- everything_free in the settings file
	local wallet = G.cash()
	if Core.in_cash(amount, wallet) then
		local left = N("VISE::_ADD_CASH", "u32,i64->i64", G.WALLET, -amount)
		if left == wallet - amount then return true, nil, amount end
		vise.log("[real-garages] your pocket didn't give up $" .. amount .. " (" .. tostring(left) .. ")")
		return false, T("That didn't go through. Try again in a moment."), 0
	end
	local can, no = G.can_pay(amount)
	if not can then return false, no, 0 end
	local before = G.bank()
	if buckme() then
		-- the balance still shows the old figure right after: only the return value counts
		local took = N("VISE::_BANK_DEBIT", "i64->i64", amount)
		if took == amount then G.payments += 1; return true, nil, 0 end
		if took == 0 then return false, short(amount, before), 0 end
		vise.log("[real-garages] the bank didn't take $" .. amount .. " (" .. tostring(took) .. ")")
		return false, T("BuckMe's busy. Try again in a moment."), 0
	end
	local after = N("VISE::_ADD_CASH", "u32,i64->i64", G.BANK, -amount)
	if after ~= before - amount then return false, T("BuckMe didn't take the payment."), 0 end
	return true, nil, 0
end

-- Refunds the bank couldn't take yet: tried again by G.pay_owed, and after OWED_MAX_S put on the balance the old way, so
-- the money is never lost. A load drops them (G.drop_owed): the payment rolled back with the save.
local OWED_EVERY_S, OWED_MAX_S = 0.5, 30.0
local owed: { { amount: number, t: number, cash: boolean } } = {}
local owed_t = 0

-- Pays in; true once it's settled.
local function credit(amount: number, cash: boolean): boolean
	if cash then
		local ok, now = pcall(N, "VISE::_ADD_CASH", "u32,i64->i64", G.WALLET, amount)
		return ok and type(now) == "number" and now >= 0
	end
	local ok, got = pcall(N, "VISE::_BANK_CREDIT", "i64->i64", amount)
	if not ok or type(got) ~= "number" or got < 0 then return false end
	if got < amount then vise.log("[real-garages] refund of $" .. amount .. ": the bank had room for $" .. got) end
	return true
end

-- cash: how much of it was paid in cash (G.pay's third): that goes back in your pocket, the rest to BuckMe.
function G.refund(amount: number, cash: number?)
	local pocket = math.clamp(cash or 0, 0, math.max(0, amount))
	if pocket > 0 and not credit(pocket, true) then table.insert(owed, { amount = pocket, t = 0, cash = true }) end
	amount -= pocket
	if amount <= 0 then return end
	if not buckme() then
		pcall(N, "VISE::_ADD_CASH", "u32,i64->i64", G.BANK, amount)
	elseif not credit(amount, false) then
		table.insert(owed, { amount = amount, t = 0, cash = false })
	end
end

function G.pay_owed(dt: number)
	if #owed == 0 then return end
	for _, o in owed do o.t += dt end
	owed_t += dt
	if owed_t < OWED_EVERY_S then return end
	owed_t = 0
	local o = owed[1]
	if credit(o.amount, o.cash) then
		table.remove(owed, 1)
	elseif o.t >= OWED_MAX_S then
		table.remove(owed, 1)
		pcall(N, "VISE::_ADD_CASH", "u32,i64->i64", G.BANK, o.amount)
		vise.log("[real-garages] refund of $" .. o.amount .. " put on the balance directly: the bank kept refusing it")
	end
end

function G.drop_owed() owed = {} end

-- The car's look ---------------------------------------------------------------------------------------------

local function u32(n: number): number
	return if n < 0 then n + 4294967296 else n
end

-- The part in a slot, 0 for none (an empty slot reads as the slot's own hash).
function G.part_in(h: string, slot: number): number
	local ok, item = pcall(N, "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->i32", h, slot)
	if not (ok and type(item) == "number") then return 0 end
	item = u32(item)
	return if item == slot then 0 else item
end

-- The game's list natives write a pointer to a script array in the first cell of the out buffer:
-- {vtable, u32 count at +0x08, u32 capacity at +0x0C, .., u32 hashes from +0x28}.
local function read_array(out: buffer, max: number?): { number }?
	local at = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
	if at == 0 then return {} end
	local head = vise.memory.read(at, 0x28)
	if not head then return nil end
	local count = buffer.readu32(head, 0x08)
	if count == 0 then return {} end
	if count > (max or 1000) or count > buffer.readu32(head, 0x0C) then return nil end
	local data = vise.memory.read(at + 0x28, count * 4)
	if not data then return nil end
	local list = {}
	for i = 0, count - 1 do
		local x = buffer.readu32(data, i * 4)
		if x ~= 0 then table.insert(list, x) end
	end
	return list
end

local function array_call(native: string, v: string): { number }?
	local out = buffer.create(64)
	local ok = pcall(N, native, "h,buf->", v, out)
	if not ok then return nil end
	return read_array(out)
end

-- The slots to read on a car: its own list (shop-only and model-only slots included) and every known slot.
function G.slots_of(v: string): { number }
	local own = array_call("VEHICLE::_GET_MOD_SLOTS_FOR_VEHICLE", v)
	local seen, list = {}, {}
	for _, x in own or {} do if not seen[x] then seen[x] = true; table.insert(list, x) end end
	for _, sl in SLOTS do if not seen[sl[1]] then seen[sl[1]] = true; table.insert(list, sl[1]) end end
	return list
end

-- Every part on a car, as the game lists them (_GET_MOD_ITEMS_ON_VEHICLE), or nil when it can't say. Reading slot by
-- slot misses parts: the slot reader hands back the slot's own hash when it can't answer (Kerosene's research), which
-- part_in can't tell from an empty slot (2026-12-19: every Rim Colorway, Tires... read as empty, even just bought).
function G.parts_on(h: string): { number }?
	return array_call("VEHICLE::_GET_MOD_ITEMS_ON_VEHICLE", h)
end

-- The slot a part goes in (0xAC7E989CA0303B7A, as Kerosene uses it), remembered; 0 when the game doesn't say.
local item_slots: { [number]: number } = {}
function G.slot_of_part(item: number): number
	local hit = item_slots[item]
	if hit then return hit end
	local ok, slot = pcall(N, "0xAC7E989CA0303B7A", "u32->u32", item)
	local v = if ok and type(slot) == "number" then u32(slot) else 0
	item_slots[item] = v
	return v
end

-- slot -> the part in it, from the game's list of parts on the car (nil when it can't say).
function G.fitted(h: string): { [number]: number }?
	local items = G.parts_on(h)
	if not items then return nil end
	local map = {}
	for _, x in items do
		local slot = G.slot_of_part(x)
		if slot ~= 0 then map[slot] = x end
	end
	return map
end

local doubles_told = "" -- the last look with doubles that was logged

-- Which of these parts, all for one slot, the car shows there
local function showing(h: string, on: { [number]: boolean }): (number, { number }) -> number?
	return function(slot, list)
		local cur = G.part_in(h, slot)
		if table.find(list, cur) then return cur end
		for _, x in list do if on[x] then return x end end
		return nil
	end
end

-- The look: every part on the car, one a slot, as a list of part hashes (a part knows its own slot): the game's list of parts on
-- it, and whatever the slot reader finds besides. Never a tracker (0.11.0: a tracker kept in a look came back on every
-- delivery, and a stolen car's tracker pinged the cops after it was registered).
function G.read_look(h: string): { number }
	local items, seen = {}, {}
	for _, x in G.parts_on(h) or {} do
		if x ~= 0 and not seen[x] and not G.is_tracker(x) then seen[x] = true; table.insert(items, x) end
	end
	for _, slot in G.slots_of(h) do
		local item = G.part_in(h, slot)
		if item ~= 0 and not seen[item] and not G.is_tracker(item) then seen[item] = true; table.insert(items, item) end
	end
	local all = items
	items = Looks.one_a_slot(all, G.slot_of_part, showing(h, seen))
	local told = string.format("%s %d %d", h, #all, #items)
	if #items < #all and told ~= doubles_told then
		doubles_told = told
		G.log_doubles(h, all, "a look as read")
	end
	table.sort(items) -- the same look always packs the same way
	return items
end

-- Puts a look on a car: takes off every part it shouldn't have, fits the missing ones. Returns how many of the
-- look's parts are on, how many parts are on that the look doesn't have, and how many should be on (no trackers, one a slot).
-- Fits a part with _ADD_MOD_ITEM_TO_VEHICLE. The native reads a third cell, a flag the game's scripts pass as false
-- (Kerosene calls it with four cells: vehicle, item, false); without it the flag is whatever the cell held, and a part
-- previewed in Rafi's Garage stuck on through removes (2026-12-19). If VISE refuses the three-argument form, the old one.
local add_with_flag = true
function G.add_part(h: string, item: number)
	if add_with_flag then
		local ok, err = pcall(N, "VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32,b->", h, item, false)
		if ok then return end
		add_with_flag = false
		vise.log("[real-garages] fit with its flag refused (" .. tostring(err) .. "): fitting without it")
	end
	pcall(N, "VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32->", h, item)
end

-- For the log: the parts a look has beside another one in the same slot, and which of them the car has and shows
function G.log_doubles(h: string, items: { number }, what: string)
	local on, by, out = {}, {}, {}
	for _, x in G.parts_on(h) or {} do on[x] = true end
	for _, x in items do
		local slot = G.slot_of_part(x)
		if slot ~= 0 and not G.is_tracker(x) then
			if by[slot] then table.insert(by[slot], x) else by[slot] = { x } end
		end
	end
	for slot, list in by do
		if #list > 1 and #out < 16 then
			local say = {}
			for _, x in list do table.insert(say, string.format("%08X%s", x, if on[x] then " on" else "")) end
			table.insert(out, string.format("%08X: %s (shows %08X)", slot, table.concat(say, ", "), G.part_in(h, slot)))
		end
	end
	for i = 1, #out, 2 do -- (a longer line is cut)
		vise.log(string.format("[real-garages] %s: two for a slot: %s", what, table.concat(out, "; ", i, math.min(i + 1, #out))))
	end
end

G.CARGO_SLOT = 0xF225A922 -- loose cargo in a bed or trunk; not known to be among the slots the game lists for a car
function G.apply_look(h: string, items: { number }): (number, number, number)
	local want, kept, now = {}, {}, {}
	for _, x in items do
		if not G.is_tracker(x) then table.insert(kept, x) end -- a look saved before 0.11.0 can hold one
	end
	for _, x in G.parts_on(h) or {} do now[x] = true end
	items = Looks.one_a_slot(kept, G.slot_of_part, showing(h, now)) -- one saved before 0.20.0-beta.4 can hold two for a slot
	for _, x in items do want[x] = true end
	local slots = G.slots_of(h)
	local have = {}
	for _, slot in slots do
		local cur = G.part_in(h, slot)
		if cur ~= 0 then
			if want[cur] then have[cur] = true
			else pcall(N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", h, cur) end
		end
	end
	for x in now do -- cargo the build brought and the look doesn't have (taken out at Rafi's)
		if not want[x] and G.slot_of_part(x) == G.CARGO_SLOT then pcall(N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", h, x) end
	end
	for _, x in items do
		if not have[x] then G.add_part(h, x) end
	end
	local took, extra, on = 0, 0, {}
	for _, slot in slots do
		local cur = G.part_in(h, slot)
		if cur ~= 0 then on[cur] = true; if not want[cur] then extra += 1 end end
	end
	-- a part from outside the car's kit reads back as an empty slot, but it is on the game's list of the car's parts
	for _, x in G.parts_on(h) or {} do on[x] = true end
	for _, x in items do if on[x] then took += 1 end end
	return took, extra, #items
end

-- Trackers: the five tracker parts and the slot (Kerosene's trackers.cpp, MIT: the game's scripts take them off with
-- _REMOVE_MOD_ITEM_FROM_VEHICLE; basic, integrated, advanced, military and one more), and 0x499DEBEC, which business jets carry: Rafi saw
-- it and couldn't take it off (a Nimbus's preset, 2026-12-27). Any other the game files under the tracker slot is one too, and joins the list.
G.TRACKERS = { 0x8BC8BE8D, 0x3A402C7E, 0xBCD8A25F, 0x6CFDDD3E, 0x2147F71C, 0x499DEBEC }
G.TRACKER_SLOT = 0x8C570222
local tracker_set: { [number]: boolean } = {}
for _, x in G.TRACKERS do tracker_set[x] = true end
function G.is_tracker(item: number): boolean
	if tracker_set[item] then return true end
	if item == 0 or G.slot_of_part(item) ~= G.TRACKER_SLOT then return false end
	tracker_set[item] = true
	table.insert(G.TRACKERS, item)
	return true
end
-- The trackers on a car (the game's list of parts, and the tracker slot), each once.
function G.trackers_on(h: string): { number }
	local out, seen = {}, {}
	for _, x in G.parts_on(h) or {} do
		if G.is_tracker(x) and not seen[x] then seen[x] = true; table.insert(out, x) end
	end
	local x = G.part_in(h, G.TRACKER_SLOT)
	if x ~= 0 and not seen[x] then
		if not tracker_set[x] then tracker_set[x] = true; table.insert(G.TRACKERS, x) end
		table.insert(out, x)
	end
	return out
end
function G.remove_trackers(h: string)
	G.trackers_on(h) -- (one not met before joins the list)
	for _, x in G.TRACKERS do pcall(N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", h, x) end
	pcall(N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", h, G.TRACKER_SLOT)
end

-- Rafi's Garage ---------------------------------------------------------------------------------------------

G.SLOTS = SLOTS

-- The parts the game offers for a slot on this car (its kit's list: what the game's own mod shop shows), or nil when
-- the game can't say. _GET_MOD_ITEMS_FOR_SLOT(vehicle, slot, filter array, out array). The filter is not optional: it is a
-- list of bit numbers (0-47) making a mask, and a part group is listed only if its flags share a bit with it (read from
-- the game, 2026-12-19). A null filter faults (hundreds in a row crashed the game); an empty one lists nothing. So the
-- filter holds every bit: count at +0x08, capacity +0x0C, item spacing +0x10, items from +0x28.
local ALL_PARTS_FILTER = buffer.create(0x28 + 48 * 4)
buffer.writeu32(ALL_PARTS_FILTER, 0x08, 48)
buffer.writeu32(ALL_PARTS_FILTER, 0x0C, 48)
buffer.writeu32(ALL_PARTS_FILTER, 0x10, 4)
for i = 0, 47 do buffer.writeu32(ALL_PARTS_FILTER, 0x28 + i * 4, i) end

function G.slot_parts(h: string, slot: number): ({ number }?, string?)
	local out = buffer.create(64)
	local ok, err = pcall(N, "VEHICLE::_GET_MOD_ITEMS_FOR_SLOT", "h,u32,buf,buf->", h, slot, ALL_PARTS_FILTER, out)
	if not ok then return nil, tostring(err) end
	local list = read_array(out)
	if list == nil then return nil, "the game's answer couldn't be read" end
	return list
end

-- Whether the game keeps a slot shut until another part opens it (a second livery layer without a livery that takes one): what's
-- fitted there is dropped without a word (docs/research/mod-parts.md, "Locked slots").
function G.slot_locked(h: string, slot: number): boolean
	local ok, locked = pcall(N, "VEHICLE::_GET_VEHICLE_MOD_FLAG", "h,u32->b", h, slot)
	return ok and locked == true
end

-- Puts a part in a slot the way the mod shop does: what's there off first, then the new one on (0: stock, i.e.
-- the slot emptied). Returns the part now in the slot (a new car can take a moment: check again later).
function G.fit_part(h: string, slot: number, item: number): number
	local cur = G.part_in(h, slot)
	if cur ~= 0 and cur ~= item then pcall(N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", h, cur) end
	if item ~= 0 and cur ~= item then G.add_part(h, item) end
	return G.part_in(h, slot)
end

-- Trailers -------------------------------------------------------------------------------------------------------
function G.trailer_of(h: string): string?
	if not G.exists(h) then return nil end
	local out = buffer.create(32)
	local ok, got = pcall(N, "VEHICLE::GET_VEHICLE_TRAILER_VEHICLE", "h,buf->b", h, out)
	if not (ok and got == true) then return nil end
	local th = buffer.readstring(out, 0, 16)
	return if G.exists(th) then th else nil
end

function G.is_attached_to_trailer(h: string): boolean
	if not G.exists(h) then return false end
	local ok, yes = pcall(N, "VEHICLE::IS_VEHICLE_ATTACHED_TO_TRAILER", "h->b", h)
	return ok and yes == true
end

function G.is_trailer_attached(th: string): boolean
	if not G.exists(th) then return false end
	local ok, yes = pcall(N, "VEHICLE::_IS_TRAILER_ATTACHED", "h->b", th)
	return ok and yes == true
end

function G.raise_trailer_legs(th: string)
	if G.exists(th) then pcall(N, "VEHICLE::SET_TRAILER_LEGS_RAISED", "h->", th) end
end

function G.attach_trailer(h: string, th: string, radius: number?)
	if not (G.exists(h) and G.exists(th)) then return end
	G.raise_trailer_legs(th)
	pcall(N, "VEHICLE::ATTACH_VEHICLE_TO_TRAILER", "h,h,f32->", h, th, radius or 12.0)
end

function G.detach_trailer(h: string)
	if G.exists(h) then pcall(N, "VEHICLE::DETACH_VEHICLE_FROM_TRAILER", "h->", h) end
end

function G.offset_world(h: string, ox: number, oy: number, oz: number): (number?, number?, number?)
	if not G.exists(h) then return nil, nil, nil end
	local ok, x, y, z = pcall(N, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", h, ox, oy, oz)
	if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then
		return x, y, z
	end
	return nil, nil, nil
end

-- Every game call this file and the mod use: listed at load if VISE can't find one.
G.NEEDED = {
	"VEHICLE::GET_VEHICLE_ENGINE_HEALTH", "VEHICLE::GET_VEHICLE_BODY_HEALTH", "VEHICLE::IS_VEHICLE_DRIVEABLE",
	"VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "VEHICLE::SET_VEHICLE_BODY_HEALTH", "VEHICLE::SET_VEHICLE_FIXED",
	"CLOCK::GET_CLOCK_HOURS", "VEHICLE::DELETE_VEHICLE", "VEHICLE::SET_ALL_VEHICLE_GENERATORS_ACTIVE_IN_AREA",
	"PLAYER::PLAYER_PED_ID", "PLAYER::GET_PLAYERS_LAST_VEHICLE", "ENTITY::GET_ENTITY_COORDS",
	"ENTITY::GET_ENTITY_HEADING", "ENTITY::GET_ENTITY_MODEL", "ENTITY::DOES_ENTITY_EXIST",
	"ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "ENTITY::DELETE_ENTITY",
	"PED::IS_PED_IN_ANY_VEHICLE", "PED::GET_VEHICLE_PED_IS_USING", "ENTITY::_GET_ENTITIES_NEAR_POINT",
	"ITEMSETS::CREATE_ITEMSET", "ITEMSETS::DESTROY_ITEMSET", "ITEMSETS::IS_ITEMSET_VALID", "ITEMSETS::GET_ITEMSET_SIZE",
	"ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "MISC::_GET_VEHICLE_FROM_INDEXED_ITEM", "PED::GET_PED_NEARBY_VEHICLES",
	"VEHICLE::SET_VEHICLE_IS_STOLEN", "STREAMING::REQUEST_MODEL", "STREAMING::HAS_MODEL_LOADED",
	"STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "VISE::_CREATE_VEHICLE", "VISE::_ADD_CASH",
	"VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE",
	"VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "PHYSICS::ACTIVATE_PHYSICS", "VEHICLE::_GET_MOD_SLOTS_FOR_VEHICLE", "ENTITY::IS_ENTITY_ON_SCREEN",
	"ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "ENTITY::SET_ENTITY_HEADING", "ENTITY::FREEZE_ENTITY_POSITION",
	"VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "ENTITY::GET_ENTITY_POPULATION_TYPE", "VEHICLE::IS_VEHICLE_SEAT_FREE",
	"VEHICLE::GET_PED_IN_VEHICLE_SEAT", "PED::SET_PED_INTO_VEHICLE", "TASK::CLEAR_PED_TASKS_IMMEDIATELY",
	"PATH::IS_POINT_ON_ROAD", "PATH::_IS_POINT_NEAR_ROAD", "PATH::_CREATE_ROAD_SPAWN_SEARCH", "PATH::_IS_ROAD_SPAWN_SEARCH_COMPLETE",
	"PATH::_GET_ROAD_SPAWN_SEARCH_RESULTS", "PATH::_CLEAR_ROAD_SPAWN_SEARCH", "PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING", "HUD::_SET_NEW_WAYPOINT_AT_COORD", "MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "STREAMING::REQUEST_COLLISION_AT_COORD",
	"PLAYER::GET_PLAYER_WANTED_LEVEL", "MAP::BLIP_ADD_FOR_COORDS", "MAP::SET_BLIP_COORDS", "MAP::REMOVE_BLIP",
	"VISE::_CREATE_OBJECT", "OBJECT::DELETE_OBJECT", "VEHICLE::SET_RANDOM_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING", "VEHICLE::SET_VEHICLE_ENGINE_ON", "ENTITY::SET_ENTITY_LOD_DIST", "PHYSICS::SET_DISABLE_BREAKING", "PHYSICS::SET_DISABLE_FRAG_DAMAGE", "MISC::_GET_OBJECT_FROM_INDEXED_ITEM", "VEHICLE::SET_BOAT_REMAINS_ANCHORED_WHILE_PLAYER_IS_DRIVER",
	"VEHICLE::SET_BOAT_ANCHOR", "WATER::GET_WATER_HEIGHT_NO_WAVES", "MISC::GET_MODEL_DIMENSIONS",
	"VEHICLE::IS_THIS_MODEL_A_HELI", "VEHICLE::IS_THIS_MODEL_A_PLANE", "VEHICLE::IS_THIS_MODEL_A_BOAT",
	"VEHICLE::_IS_THIS_MODEL_A_JETSKI", "VEHICLE::DOES_VEHICLE_HAVE_WEAPONS", "VEHICLE::_GET_MOD_ITEMS_FOR_SLOT", "VEHICLE::_GET_MOD_ITEMS_ON_VEHICLE",
	"CAMERA::GET_GAMEPLAY_CAM_COORD", "CAMERA::GET_GAMEPLAY_CAM_ROT", "CAMERA::GET_GAMEPLAY_CAM_FOV", "ENTITY::GET_ENTITY_SPEED",
	"CAMERA::CREATE_CAMERA_WITH_PARAMS", "CAMERA::SET_CAM_COORD", "CAMERA::SET_CAM_ROT", "CAMERA::RENDER_SCRIPT_CAMS",
	"VEHICLE::GET_VEHICLE_TRAILER_VEHICLE", "VEHICLE::SET_TRAILER_LEGS_RAISED", "VEHICLE::ATTACH_VEHICLE_TO_TRAILER",
	"VEHICLE::DETACH_VEHICLE_FROM_TRAILER", "VEHICLE::IS_VEHICLE_ATTACHED_TO_TRAILER", "VEHICLE::_IS_TRAILER_ATTACHED",
	"ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "ENTITY::DETACH_ENTITY", "ENTITY::SET_ENTITY_VELOCITY",
}

-- Brings back fitted body parts that came off: start(car) after G.repair, tick every frame, busy(car) until it's done.
G.refit = Refit.new({
	exists = G.exists,
	parts_on = G.parts_on,
	add_part = G.add_part,
	drop_part = function(h: string, x: number) pcall(N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", h, x) end,
	say = function(line: string) vise.log("[real-garages] " .. line) end,
	slot_of = G.slot_of_part,
	shown = G.part_in,
}, BODY, HOSTED)

-- The game's own words for a label, in its language: without its markup ("00~case_lower~S~case_end~" is 00s). nil when it has none.
function G.label(label: number): string?
	local buf = buffer.create(256)
	local ok = pcall(N, "VISE::_GET_TEXT_LABEL", "u32,buf,i32->i32", label, buf, 256)
	if not ok then return nil end
	local n = 0
	while n < 256 and buffer.readu8(buf, n) ~= 0 do n += 1 end
	local s = buffer.readstring(buf, 0, n)
	s = string.gsub(s, "~case_lower~(.-)~case_end~", string.lower)
	s = string.gsub(s, "~[a-z_]+~", "")
	s = string.gsub(string.gsub(s, "%s+", " "), "^ ", "")
	return if s ~= "" and s ~= "NULL" then s else nil
end

function G.missing(): { string }
	local list = {}
	for _, name in G.NEEDED do
		local ok, found = pcall(vise.native.resolve, name)
		if not (ok and found) then table.insert(list, name) end
	end
	return list
end

return G
