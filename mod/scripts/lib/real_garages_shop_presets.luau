-- Real Garages VI: putting a preset on the car at Rafi's.

local G = require("real_garages_game")
local Versions = require("real_garages_versionlist")
local Now = require("real_garages_shop_now")
local Parts = require("real_garages_shop_parts")

local Presets = {}

-- The factory look: the first preset of the model's own kit (Field Tools test on a Vitello, 2026-12-19: preset 1 put
-- it back to its base look, kit leftovers like Race Prep's big rear tyres included). nil when the model isn't known.
local presets: any = nil
function Presets.factory_preset(name: string?): number?
	if not name then return nil end
	if presets == nil then
		local ok, t = pcall(require, "real_garages_presets")
		presets = if ok then t else {}
	end
	local p = presets[name]
	return if p and #p >= 2 then p[2] else nil
end

-- Presets (0.13.0): every preset the game has for the model, on any of its kits (real_garages_versions, from the game
-- files): the named ones (the standouts: Valiant Tempesta, Gold Rush Tempesta...) first, then the rest as "Preset N".
-- A preset is the game's own build: applying one swaps the car's parts, paint and livery for the preset's.
function Presets.preset_rows(name: string?): { any }
	local v = Versions.get(name)
	if not v then return {} end
	local rows, n = {}, 0
	for _, p in v.p do
		local named = v.n[p]
		if not named then n += 1 end
		table.insert(rows, { hash = p, name = named or ("Preset " .. n), standout = named ~= nil, kit = v.k[p], fp = v.f[p] })
	end
	return rows
end
Presets.preset_wont = {} :: { [number]: boolean } -- presets that didn't go on (another kit's, on a car already made)

-- Previewing a preset: the car goes back to its factory look first (parts pile up between builds otherwise, as they did
-- with Race Prep), then the preset goes on, and on again a moment later for the parts the game fits late. Backing out
-- puts back what the car came in with (Parts.settle). A preset on another mod kit than the car's can't go on a car that's
-- already made (the game changes kits only on a new car): its fingerprint parts never show, and it's marked WON'T FIT.
local PRESET_STEPS = { 0.0, 0.25, 0.85, 1.4 } -- factory look, the preset, the preset again, the check

local function apply_preset(car: string, p: number): boolean
	local ok, err = pcall(G.N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", car, p)
	if not ok then Now.say(string.format("preset %08X refused: %s", p, tostring(err))) end
	return ok
end

function Presets.start_preset(s: any, p: any)
	s.pv = { p = p, t = 0, step = 1 }
	s.kit_dirty = true
end

function Presets.tick_preset(s: any, dt: number)
	local pv = s.pv
	if not pv then return end
	if Parts.settling() or not Parts.landed() then return end -- one change at a time (_shop_parts)
	pv.t += dt
	while pv and pv.step <= #PRESET_STEPS and pv.t >= PRESET_STEPS[pv.step] do
		local step = pv.step
		pv.step += 1
		if step == 1 then
			if s.factory and s.factory ~= pv.p.hash then apply_preset(s.car, s.factory) end
		elseif step == 2 or step == 3 then
			apply_preset(s.car, pv.p.hash)
			s.shown_preset = pv.p.hash
		else
			s.pv = nil
			pv = nil
			-- did it go on? a named one has fingerprint parts: each sits in its own slot
			local p = s.shown_preset and s.presets[s.sel[5]]
			if p and p.hash == s.shown_preset and p.fp then
				local seen = 0
				for _, x in p.fp do
					local slot = G.slot_of_part(x)
					if slot ~= 0 and G.part_in(s.car, slot) == x then seen += 1 end
				end
				if seen == 0 then
					Presets.preset_wont[p.hash] = true
					Now.say(string.format("preset %s (%08X%s) didn't go on: none of its %d own parts show", p.name, p.hash,
						if p.kit then string.format(", kit %08X", p.kit) else "", #p.fp))
					Now.note(if p.kit then "Rafi: that build needs a car fresh off the line." else "Rafi: that one won't go on this vehicle.")
				else
					Now.say(string.format("preset %s (%08X) on: %d of %d own parts show", p.name, p.hash, seen, #p.fp))
				end
			end
		end
	end
end

return Presets
