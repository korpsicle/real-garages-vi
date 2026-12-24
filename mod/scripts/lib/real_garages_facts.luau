-- Real Garages VI: what a vehicle is: its name, kind, size, preset and price.

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local Models = require("real_garages_models")
local Fees = require("real_garages_fees")
local BoatLengths = require("real_garages_boats")
local AirLengths = require("real_garages_aircraft")
local G = require("real_garages_game")
local Versions = require("real_garages_versionlist")
local Live = require("real_garages_live")

local Facts = {}

function Facts.info(model: string): { string }?
	return Models[model]
end

function Facts.title(model: string): string
	local m = Facts.info(model)
	return if m then m[2] else "Vehicle " .. string.sub(model, -6)
end

-- Versions (0.13.0): every model preset in the game (real_garages_versions, from the game files), the named ones being
-- the standouts (Valiant Tempesta, Drifter Elegy...). A car is called by the version it was last made into, at Rafi's
-- or as it was found (a stolen standout is known by its fingerprint: parts no other preset of its model has). Parts
-- bought on top keep the name; Rafi's Back to Factory Look clears it.
function Facts.versions_of(model: string): Versions.Model?
	local m = Facts.info(model)
	return if m then Versions.get(string.lower(m[1])) else nil
end

function Facts.version_name(model: string, ver: number?): string?
	if not ver then return nil end
	local v = Facts.versions_of(model)
	return if v then v.n[ver] else nil
end

function Facts.car_title(c: Core.Car): string
	return Facts.version_name(c.model, c.ver) or Facts.title(c.model)
end

-- The standout a car's parts say it is (items: its look), or nil. Every fingerprint part must be on (a standout keeps
-- its own livery, trim and parts until someone changes them).
function Facts.standout_of(model: string, items: { number }): number?
	return Versions.standout_of(Facts.versions_of(model), items)
end

-- What a model is (land, water, heli, plane): the game's answer first (a Cargobob is filed under Emergency &
-- Military but it's a helicopter), else its category. Asked once a session per model.
local kinds: { [string]: string } = {}
function Facts.kind_of(model: string): string
	if not kinds[model] then kinds[model] = Core.kind(Facts.info(model), G.model_type(model)) end
	return kinds[model]
end

-- The kinds the game keeps a last vehicle of, each with its own icon: car, bike, water, heli, plane. Data.keep_out counts
-- by these, and our markers draw them.
function Facts.out_kind(model: string): string
	local kind = Facts.kind_of(model)
	if kind ~= "land" then return kind end
	local m = Facts.info(model)
	return if m and string.find(m[3], "Motorcycle", 1, true) then "bike" else "car"
end

-- The game's "last vehicle" of each kind: the id of ours, 0 for one that isn't. The game keeps that one itself: it takes it
-- away when you go far and puts it back when you return. If we hold it as a mission car it can't be taken away, and is put
-- back all the same: two in one place, which blow up (a LAZER, a Comet, 2026-12-22). So that one is the game's to keep,
-- never held or moved home by us; we take over once you've used another of the kind.
-- With the plugin (rgvi-loadout 2.3.0 on: keeps) the game never stores ours, so none is its to keep and we hold them all.
function Facts.is_last(c: Core.Car): boolean
	return not Live.keeps and Facts.used_last(c)
end

-- Yours, and the one of its kind you used last, plugin or not. Deleted, the game puts it straight back: a parked one taken
-- away as you left stood there twice when you came back (a Rebel, a Granger, 2026-12-23; boats before that).
function Facts.used_last(c: Core.Car): boolean
	return Live.last_id[Facts.out_kind(c.model)] == c.id
end

-- Boats: kept at marinas, found with the boat search, anchored in their slips.
function Facts.is_boat(model: string): boolean
	return Facts.kind_of(model) == "water"
end

-- Aircraft: kept at helipads and hangars, never delivered.
function Facts.is_air(model: string): boolean
	return Core.is_air(Facts.kind_of(model))
end

-- The flags the game's nearest-vehicle search needs for this model (boats and aircraft have their own).
G.on_search_fault = function(flags: number, err: string)
	Live.say(string.format("the game's vehicle search faulted (flags %d: %s); not used again this session", flags, err))
end

function Facts.search(model: string): number?
	if Facts.is_boat(model) then return G.BOAT_FLAGS end
	if Facts.is_air(model) then return G.AIR_FLAGS end
	return nil
end

-- A model's length in metres: the measured tables, else asked of the game once a session.
local measured: { [string]: number | boolean } = {}
function Facts.length_of(model: string): number?
	local m = Facts.info(model)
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
		spans[model] = math.max(Facts.length_of(model) or l or 12, w or 0)
	end
	return spans[model]
end

-- How big a vehicle is for a space's limit (metres): a boat by its length, an aircraft by its widest reach; nil
-- for anything else (no limit applies).
function Facts.size_of(model: string): number?
	if Facts.is_air(model) then return air_span(model) end
	if Facts.is_boat(model) then return Facts.length_of(model) end
	return nil
end

-- Aircraft the game said carry weapons, this session (by model): asked of the aircraft you're in when it's offered
-- for registration, since the game answers for a vehicle, not a model.
local armed_seen: { [string]: boolean } = {}
function Facts.note_armed(v: string)
	local model = G.model(v)
	if Facts.is_air(model) and armed_seen[model] == nil then
		armed_seen[model] = G.has_weapons(v)
		if armed_seen[model] then
			local class = Core.armed_class(Data, Facts.info(model), true)
			Live.say(string.format("%s carries weapons (%s)", Facts.title(model),
				if Data.armed.models[(Facts.info(model) or {})[1] or ""] then "class " .. tostring(class) else "not in the armed list: charged as " .. tostring(class)))
		end
	end
end

function Facts.armed_class(model: string): string?
	return Core.armed_class(Data, Facts.info(model), armed_seen[model])
end

function Facts.fee_of(model: string): (number?, boolean | string)
	return Core.fee(Data, Facts.info(model), model, Fees, if Facts.is_boat(model) or Facts.is_air(model) then Facts.length_of(model) else nil,
		Facts.kind_of(model), armed_seen[model])
end

-- How far round a space nothing else may be before a vehicle is put there: a boat's hull reaches well past the
-- middle of its slip (a 700 GT came out under a moored boat, 2026-12-18), so half its length and a bit; an
-- aircraft, half its wingspan or rotors and a bit.
function Facts.clearance(model: string): number
	if Facts.is_air(model) then return math.max(2.5, air_span(model) / 2 + 1) end
	if not Facts.is_boat(model) then return 2.5 end
	return math.max(2.5, (Facts.length_of(model) or 10) / 2 + 3)
end

-- the standout the car you're in is, asked at most every few seconds per car (it reads every slot)
local found_ver: { [string]: { t: number, ver: number? } } = {}
function Facts.standout_seen(h: string): number?
	local hit = found_ver[h]
	local now = Live.clock
	if hit and now - hit.t < 5 then return hit.ver end
	local ver = Facts.standout_of(G.model(h), G.read_look(h))
	found_ver[h] = { t = now, ver = ver }
	return ver
end

return Facts
