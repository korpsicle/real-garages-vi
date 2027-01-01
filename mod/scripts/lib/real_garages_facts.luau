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
local Customs = require("real_garages_customs")

local Facts = {}

function Facts.info(model: string): { string }?
	return Models[model] or (Customs.rows[model] :: any)
end

-- One that isn't the game's own, with a file from its maker or without
function Facts.is_custom(model: string): boolean
	return Models[model] == nil
end

-- Its picture in the app: the model's name, or what the maker's was saved as
function Facts.pic(model: string): string?
	if Facts.is_custom(model) then return if Customs.rows[model] then Customs.rows[model].pic else nil end
	return (Models[model] :: any)[1]
end

-- A custom vehicle whose own mod isn't in the game: nothing of it can be made or measured
function Facts.gone(model: string): boolean
	return Facts.is_custom(model) and not G.model_valid(model)
end

-- What its trunk gets from us (Customs.trunk)
function Facts.trunk(model: string): string
	return Customs.trunk(if Facts.is_custom(model) then Customs.rows[model] else nil)
end

local bikes: { [string]: boolean } = {}
function Facts.is_bike(model: string): boolean
	if bikes[model] == nil then
		local function is(name: string): boolean
			local ok, r = pcall(G.N, name, "u64->b", model)
			return ok and r == true
		end
		bikes[model] = is("VEHICLE::IS_THIS_MODEL_A_BIKE") or is("VEHICLE::IS_THIS_MODEL_A_BICYCLE")
			or is("VEHICLE::IS_THIS_MODEL_A_QUADBIKE")
	end
	return bikes[model]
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

-- a named version that is one of the game's standouts, not a character's own car (Brian's Caracara 4x4)
function Facts.is_standout(model: string, ver: number?): boolean
	local v = if ver then Facts.versions_of(model) else nil
	return v ~= nil and v.n[ver :: number] ~= nil and not v.o[ver :: number]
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
-- The makers' files are read: what was said of a vehicle before that counts no more
function Facts.again() table.clear(kinds) end

-- What a vehicle counts as for you, each with its own icon: car, bike, water, heli, plane. Data.keep_out counts by these, and
-- our markers draw them. Which one the game keeps as its last is last_kind.
function Facts.out_kind(model: string): string
	local kind = Facts.kind_of(model)
	if kind ~= "land" then return kind end
	local m = Facts.info(model)
	if m and string.find(m[3], "Motorcycle", 1, true) then return "bike" end
	-- the game may call a race car's model a motorcycle (docs/design/custom-vehicles.md): its maker's category goes first
	return if Facts.is_custom(model) and (not m or m[3] == Customs.UNKNOWN) and Facts.is_bike(model) then "bike" else "car"
end

-- The kind the game files a vehicle under when it keeps the last one of each (Live.last_id). It doesn't know the makers' files, so
-- its own answer to "a motorcycle?" counts: with the maker's category a second one could be made on top of the first.
function Facts.last_kind(model: string): string
	local kind = Facts.out_kind(model)
	return if kind == "car" and Facts.is_custom(model) and Facts.is_bike(model) then "bike" else kind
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
	return Live.last_id[Facts.last_kind(c.model)] == c.id
end

-- Boats: kept at marinas, found with the boat search, anchored in their slips.
function Facts.is_boat(model: string): boolean
	return Facts.kind_of(model) == "water"
end

-- Aircraft: kept at helipads and hangars, never delivered.
function Facts.is_air(model: string): boolean
	return Core.is_air(Facts.kind_of(model))
end

G.on_search_fault = function(err: string)
	Live.say("the vehicle search failed (" .. err .. "); the game's nearby list instead, this session")
end

-- A boat or an aircraft: looked for a little wider, and left alone for a moment after it's made or you've jumped.
function Facts.is_craft(model: string): boolean
	return Facts.is_boat(model) or Facts.is_air(model)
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

-- A land vehicle's size: 1 standard, 2 large, 3 oversize, 4 giant (Core.land_size), asked of the game once a session. nil for a boat or aircraft.
local land_sizes: { [string]: number } = {}
function Facts.land_size(model: string): number?
	if Facts.kind_of(model) ~= "land" then return nil end
	if not land_sizes[model] then
		local l, w, h = G.dims(model)
		local m = Facts.info(model)
		if not l then return Core.land_size(Data, if m then m[1] else nil) end -- asked again next time
		land_sizes[model] = Core.land_size(Data, if m then m[1] else nil, l, w, h)
	end
	return land_sizes[model]
end

-- Aircraft the game said carry weapons (by model): asked of the aircraft you're in each time it's offered for registration, since the game
-- answers for a vehicle, not a model (asked once a session, a plain Buzzard made the armed one after it cheap, until 2026-12-27).
local armed_seen: { [string]: boolean } = {}
function Facts.note_armed(v: string)
	local model = G.model(v)
	if Facts.is_air(model) then
		local was = armed_seen[model]
		armed_seen[model] = Core.has_guns(Data, G.has_weapons(v), G.fitted(v) or {})
		if armed_seen[model] and not was then
			local class = Core.armed_class(Data, Facts.info(model), true)
			Live.say(string.format("%s carries weapons (%s)", Facts.title(model),
				if Data.armed.models[(Facts.info(model) or {})[1] or ""] or Data.armed.if_armed[(Facts.info(model) or {})[1] or ""] then "class " .. tostring(class) else "not in the armed list: charged as " .. tostring(class)))
		end
	end
end

function Facts.armed_class(model: string): string?
	return Core.armed_class(Data, Facts.info(model), armed_seen[model])
end

function Facts.fee_of(model: string): (number?, boolean | string)
	if Facts.is_custom(model) then return Core.custom_fee(Data, Customs.rows[model], Facts.armed_class(model)) end
	return Core.fee(Data, Facts.info(model), model, Fees, if Facts.is_boat(model) or Facts.is_air(model) then Facts.length_of(model) else nil,
		Facts.kind_of(model), armed_seen[model])
end

-- What weapons on an unarmed one of these would add to its registration: Rafi charges it for work that arms one (user, 2026-12-27: a
-- passenger helicopter registered cheap was armed for the price of a preset). 0 for anything that isn't armed, or always is.
-- paid: what this one has cost at Sunshine so far. As much as an armed one's registration: Marv had the money for its guns, so Rafi doesn't
-- ask for it again (registered armed and stripped since, or a passenger Valkyrie from when they were all $1,000,000).
function Facts.arm_fee(model: string, paid: number?): number
	if not Facts.is_air(model) or Facts.is_custom(model) then return 0 end -- (he changes nothing on a custom one)
	local function fee(armed: boolean): number
		return Live.cost((Core.fee(Data, Facts.info(model), model, Fees, Facts.length_of(model), Facts.kind_of(model), armed)) or 0)
	end
	if paid and paid >= fee(true) then return 0 end
	return math.max(0, fee(true) - fee(false))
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
