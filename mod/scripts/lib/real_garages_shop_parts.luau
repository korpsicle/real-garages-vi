-- Real Garages VI: putting parts on a car and taking them off, for Rafi's.

local G = require("real_garages_game")
local Now = require("real_garages_shop_now")

local Parts = {}

-- State -----------------------------------------------------------------------------------------------------------
export type Slot = { hash: number, name: string, group: string, parts: { number }, original: number, on: number, no_stock: boolean, tried: { [number]: boolean }, sweeps: { number }, extra: boolean? }
-- The game applies a part some time after it's asked to (reading the slot straight after says it's still empty,
-- 2026-12-19): an add still on its way can land after the remove meant for it, so taking off only "what's on" leaves
-- a preview behind. So the shop keeps its own record of what each slot should hold (slot.on), and every change takes
-- off every part tried in that slot this visit (and what it came in with) except the one wanted, then does that twice
-- more a moment later to catch adds that land late.
local SWEEP_AT = { 0.25, 0.6 }

local function sweep(car: string, slot: Slot)
	for x in slot.tried do
		if x ~= slot.on then pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", car, x) end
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
	end
	slot.sweeps = table.clone(SWEEP_AT)
end

-- the later sweeps (SWEEP_AT: seconds after the change)
function Parts.run_sweeps(car: string, slots: { [number]: Slot }, dt: number)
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

-- Kits: a part that fits other parts with it (Race Prep: tyres, rim size, camber, suspension). Taking the kit off
-- leaves those (2026-12-19: a Vitello stuck with Race Prep's big rear tyres and odd camber). So the shop remembers every
-- part on the car (s.base, renewed after a purchase) and, before each kit preview and when one isn't bought, takes off
-- whatever came since and fits the remembered parts again.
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

function Parts.undo_kit(s: any)
	if not s.base then return end
	-- only what changed: the kit's parts off, and back only the parts it knocked off. Refitting every part the car
	-- came in with (156 on a Patriot) on each Race Prep preview crashed the game after a minute of browsing (twice,
	-- 2026-12-19/20: no fault logged, the game just went).
	local took, put = 0, 0
	local now: { [number]: boolean } = {}
	for _, x in G.parts_on(s.car) or {} do
		now[x] = true
		if not s.base[x] then
			pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", s.car, x)
			took += 1
		end
	end
	for x in s.base do
		if not now[x] then G.add_part(s.car, x); put += 1 end
	end
	-- a kit's own tracker never stays on; the car's own tracker does (only Remove Tracker takes that out)
	for _, x in G.trackers_on(s.car) do
		if not s.base[x] then pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", s.car, x) end
	end
	s.kit_dirty = false
	Now.say(string.format("kit undone: %d parts off, %d put back", took, put))
end

return Parts
