-- Real Garages VI: talking to rgvi-loadout.asi: the trunk Loadout on our cars, and the player's settings.

local Core = require("real_garages_core")
local G = require("real_garages_game")
local Live = require("real_garages_live")
local Facts = require("real_garages_facts")

local Loadout = {}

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
		if armor ~= Live.options.armor or free ~= Live.options.free then
			vise.log(string.format("[real-garages] settings: armored_vehicles %s, everything_free %s",
				if armor then "yes" else "no", if free then "yes" else "no"))
		end
		Live.options.armor, Live.options.free = armor, free
		if p.keeps == true and not Live.keeps then
			Live.keeps = true
			vise.log("[real-garages] the game won't store Sunshine's vehicles; every one left out is held here")
		end
	end
end)
vise.events.on("rgvi.story", function(p: any)
	Live.story = Core.story_id(type(p) == "table" and p.id or nil)
	Live.story_n += 1
end)
pcall(vise.events.emit, "rgvi.loadout.hello", nil)

function Loadout.tick_loadout(dt: number)
	loadout_t += dt
	if loadout_t < LOADOUT_EVERY_S then return end
	loadout_t = 0
	if not loadout_ready then pcall(vise.events.emit, "rgvi.loadout.hello", nil); return end
	pcall(vise.events.emit, "rgvi.story.ask", nil)
	local cars, bikes_out, seen, own = {}, {}, {}, {}
	for _, r in Live.R do
		for _, v in { r.copy, r.car } do
			if v and not seen[v] and G.exists(v) and not G.game_registered(v) then
				seen[v] = true
				table.insert(own, hex(v))
				local model = G.model(v)
				local kind = Facts.kind_of(model)
				if kind ~= "water" and not Core.is_air(kind) then
					table.insert(if is_bike(model) then bikes_out else cars, hex(v))
				end
			end
		end
	end
	if Live.keeps then vise.events.emit("rgvi.own", { cars = own }) end
	if #cars + #bikes_out > 0 then vise.events.emit("rgvi.loadout", { cars = cars, bikes = bikes_out }) end
end

-- Police and military builds tag the car law enforcement (79FBB0C5, from the preset): police who see you in one
-- go after you, on your books or not. Left as the game has it (the user's call, 2026-12-21: a police car the game
-- never lets you own is a workaround already). rgvi-loadout 1.6.0 can take the tag off (rgvi.untag) if that changes.

return Loadout
