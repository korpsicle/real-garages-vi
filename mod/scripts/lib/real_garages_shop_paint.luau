--!strict
-- Real Garages VI: Rafi's paint pages. No game calls: tests/paint_test.luau tests it.
--
-- A vehicle has up to five paints. Each has a color, a finish (gloss, chrome, flip...) and the color a pearl or flip finish
-- shifts to; which panel takes which paint is up to the panel's Material (docs/research/mod-parts.md, "How paint works").
-- The game sells a color as a bundle of the color and its shift, and a Paint Type as a finish for each paint. A bundle is
-- never on the car itself, so which one is on is read from what it brought.

local Paint = {}

local TABLE: { colors: { { any } }, families: { { any } }, finishes: { { any } }, panels: { { number } }, wheels: { [string]: { { any } } } } = require("real_garages_paints")

local FACTORY, TYPE = 0x45080836, 0x1B060A0C
local NAMES = { "Primary Paint", "Secondary Paint", "Third Paint", "Fourth Paint" }
type Page = { hash: number, name: string, paint: number, kind: string }
Paint.PAGES = {} :: { [number]: Page } -- by the slot the part itself goes in; hash: the slot the page sells from

-- a color's columns: 2 Factory Paint, 3 to 5 its premixes, 6 to 8 the colors, 9 the fourth paint, 10 to 12 the shifts
-- 13 what it looks like
-- a finish's: 2 the Paint Type, 3 to 5 the finishes, 6 whether it shows the shift color, 7 whether the shops sell it
local PREMIX: { [number]: number } = {} -- premix slot -> column
for n, s in { { 0xFDB508CB, 0x6111A819, 0xC22B0BD3, 0xACE68306 }, { 0x96853611, 0x0EE0D415, 0x1FD596CB, 0x7F520968 }, { 0x5A3D8325, 0xAF7C31EC, 0xDD9E4400, 0x05271C29 } } do
	Paint.PAGES[s[1]] = { hash = s[2], name = NAMES[n], paint = n, kind = "color" }
	Paint.PAGES[s[3]] = { hash = s[3], name = NAMES[n] .. " Finish", paint = n, kind = "finish" }
	Paint.PAGES[s[4]] = { hash = s[4], name = NAMES[n] .. " Shift", paint = n, kind = "shift" }
	PREMIX[s[2]] = n + 2
end
Paint.PAGES[0xE2A9482F] = { hash = 0xE2A9482F, name = NAMES[4], paint = 4, kind = "color" }

-- the wheels have paints of their own: a color, a finish and a layout (what of the rim takes which color), each a bundle
Paint.RIM, Paint.RIM_TYPE, Paint.RIM_LAYOUT = 0xE3BFB1AC, 0x69916BD7, 0x9377C44B
Paint.CALIPER = 0x1713BFAF
local WHEELS: { [number]: { { any } } } = { [Paint.RIM] = TABLE.wheels.color, [Paint.RIM_TYPE] = TABLE.wheels.finish, [Paint.RIM_LAYOUT] = TABLE.wheels.layout }
local WHEEL_COLORS = 3 -- a color's first three parts are the colors, the rest their shifts, which no wheel finish shows

-- Whether this slot's page is under Wheels in the paint shop.
function Paint.on_wheels(slot: number): boolean return WHEELS[slot] ~= nil or slot == Paint.CALIPER end

-- Which of a wheel slot's bundles is on: the one that differs in nothing from what's there. Layouts share most of their
-- parts, and a rim may not have every place; 0 when it's none of them, or it can't be told.
local function wheel_on(slot: number, set: { [number]: boolean }): number
	local rows = WHEELS[slot]
	local n = if slot == Paint.RIM then WHEEL_COLORS else #rows[1][4]
	local there: { [number]: number } = {}
	for _, r in rows do
		for i = 1, n do local x = r[4][i]; if x ~= 0 and set[x] then there[i] = x end end
	end
	local found = 0
	if next(there) == nil then return 0 end
	for _, r in rows do
		local same = true
		for i, x in there do if r[4][i] ~= x then same = false; break end end
		if same and r[3] then
			if found ~= 0 then return 0 end
			found = r[2]
		end
	end
	return found
end

local main_of: { [number]: number } = {} -- by bundle: the part that shows it's on
for _, c in TABLE.colors do
	main_of[c[2]] = c[6]
	for i = 3, 5 do main_of[c[i]] = c[i + 3] end
end
for _, f in TABLE.finishes do main_of[f[2]] = f[3] end
for _, l in { TABLE.wheels.color, TABLE.wheels.finish } do
	for _, r in l do main_of[r[2]] = r[4][1] end
end

-- the cheap respray of the game's shops, which lowers the heat (2026-12-25): their Restore Paint undoes it, or any finish here
local CHEAP = 0x0AFF3F59

-- Names for the parts the game has none for: it only names what the shop sells.
function Paint.label(into: { [number]: string })
	for _, c in TABLE.colors do
		for i = 3, 9 do into[c[i]] = c[1] end
		for i = 10, 12 do into[c[i]] = c[1] .. "'s Shift" end -- not the color itself: a flip finish turns a strong red's into teal
	end
	-- (some that aren't sold share a part with one that is: the shop's name wins)
	for _, sold in { false, true } do
		for _, f in TABLE.finishes do
			if f[7] == sold then for i = 3, 5 do into[f[i]] = f[1] end end
			if f[2] == CHEAP then for i = 2, 5 do into[f[i]] = "Cheap Respray" end end
		end
	end
	-- "Factory Paint 11" in the game's data: the bumper in the second paint
	for _, p in TABLE.panels do
		for n = 1, 4 do if p[n + 1] ~= 0 then into[p[n + 1]] = "In the " .. NAMES[n] end end
	end
end

-- What a page sells, by name.
function Paint.list(page: Page): { number }
	local out = {}
	if page.kind == "finish" then
		for _, f in TABLE.finishes do if f[7] then table.insert(out, f[page.paint + 2]) end end
	else
		local i = if page.kind == "shift" then page.paint + 9 elseif page.paint == 4 then 9 else page.paint + 2
		for _, c in TABLE.colors do table.insert(out, c[i]) end
	end
	return out
end

-- The materials that hand a panel to another paint, for the paints this vehicle has. No shop lists them (user, 2026-12-25:
-- "In the Secondary Paint" wasn't there), so they go beside the one that takes the first paint. parts: the page's list.
function Paint.add_materials(slot: number, parts: { number }, on_car: { [number]: boolean }): number
	local added = 0
	for _, p in TABLE.panels do
		local first = if p[1] == slot then table.find(parts, p[2]) else nil
		if not first and p[1] == slot and on_car[p[2]] then table.insert(parts, 1, p[2]); first = 1 end
		if first then
			for n = 4, 2, -1 do
				local x = p[n + 1]
				if x ~= 0 and Paint.has(n, on_car) and not table.find(parts, x) then
					table.insert(parts, first + 1, x)
					added += 1
				end
			end
		end
	end
	return added
end

-- Whether a vehicle has this paint at all.
function Paint.has(paint: number, on_car: { [number]: boolean }): boolean
	local i = if paint == 4 then 9 else paint + 5
	for _, c in TABLE.colors do if on_car[c[i]] then return true end end
	return false
end

-- A panel's materials in this slot's list: the one for this paint, and the one that gives it back to the first.
function Paint.panel(slot: number, parts: { number }, paint: number): (number?, number?)
	for _, p in TABLE.panels do
		if p[1] == slot and p[paint + 1] ~= 0 and table.find(parts, p[paint + 1]) and table.find(parts, p[2]) then return p[paint + 1], p[2] end
	end
	return nil, nil
end

-- The colors in families, each from light to dark.
local family_names: { string } = {}
for _, f in TABLE.families do table.insert(family_names, f[1]) end
function Paint.families(): { string } return family_names end

-- A wheel slot's parts as its page lists them: the named colors from A to Z, without the factory one that has no name.
function Paint.wheel_parts(slot: number, parts: { number }): { number }
	if slot ~= Paint.RIM then return parts end
	local out = {}
	for _, r in TABLE.wheels.color do if r[3] and table.find(parts, r[2]) then table.insert(out, r[2]) end end
	return if #out > 0 then out else parts
end

local column: { [number]: number } = { [FACTORY] = 2, [0xE2A9482F] = 9, [0xACE68306] = 10, [0x7F520968] = 11, [0x05271C29] = 12 }
for slot, i in PREMIX do column[slot] = i end
local family_lists: { [number]: { { number } } } = {}
-- family: its place in Paint.families(). slot: the page's (Paint.PAGES hash, or Factory Paint). The list is shared: don't change it.
function Paint.family_list(slot: number, family: number): { number }
	local lists = family_lists[slot]
	if not lists then
		lists = {}
		for _, f in TABLE.families do
			local l = {}
			for _, at in f[2] do table.insert(l, if slot == Paint.RIM then TABLE.wheels.color[at][2] else TABLE.colors[at][column[slot]]) end
			table.insert(lists, l)
		end
		family_lists[slot] = lists
	end
	return lists[family]
end

-- What a color looks like, 0 to 1 each; nil for anything else (a shift isn't the color it's named after).
local swatches: { [number]: { number } }? = nil
function Paint.swatch(item: number): { number }?
	if not swatches then
		swatches = {}
		for at, c in TABLE.colors do
			local rgb = { c[13] // 65536 / 255, c[13] // 256 % 256 / 255, c[13] % 256 / 255 }
			for i = 2, 9 do (swatches :: any)[c[i]] = rgb end
			;(swatches :: any)[TABLE.wheels.color[at][2]] = rgb
		end
	end
	return (swatches :: any)[item]
end

-- Slots that hold bundles.
function Paint.is_bundle(slot: number): boolean
	return PREMIX[slot] ~= nil or slot == FACTORY or slot == TYPE or WHEELS[slot] ~= nil
end

-- The parts a bundle puts on the car; none for anything else.
function Paint.brings(slot: number, item: number): { number }
	local out: { number } = {}
	if item == 0 or not Paint.is_bundle(slot) then return out end
	if WHEELS[slot] then
		for _, r in WHEELS[slot] do if r[2] == item then for _, x in r[4] do if x ~= 0 then table.insert(out, x) end end end end
		return out
	end
	if slot == TYPE then
		for _, f in TABLE.finishes do if f[2] == item then for i = 3, 5 do table.insert(out, f[i]) end end end
		return out
	end
	for _, c in TABLE.colors do
		if c[if slot == FACTORY then 2 else PREMIX[slot]] == item then
			for n = 1, 3 do
				if slot == FACTORY or PREMIX[slot] == n + 2 then table.insert(out, c[n + 5]); table.insert(out, c[n + 9]) end
			end
		end
	end
	return out
end

-- What to look for on the car after fitting this: a bundle's main part, or the part itself.
function Paint.main(item: number): number return main_of[item] or item end

-- Which bundle of this slot is on a car with these parts; 0: none (or one the shop doesn't have).
function Paint.on(slot: number, set: { [number]: boolean }): number
	local i = PREMIX[slot]
	if WHEELS[slot] then return wheel_on(slot, set) end
	if slot == TYPE then
		for _, f in TABLE.finishes do if set[f[3]] and set[f[4]] and set[f[5]] then return f[2] end end
		return 0
	end
	if not i and slot ~= FACTORY then return 0 end
	for _, c in TABLE.colors do
		if i then
			if set[c[i + 3]] then return c[i] end
		elseif set[c[6]] and set[c[7]] and set[c[8]] then
			return c[2]
		end
	end
	return 0
end

-- Whether this paint's finish shows its shift color (Premium Metallic, Pearlescent, the flips).
function Paint.shifts(paint: number, set: { [number]: boolean }): boolean
	for _, f in TABLE.finishes do if set[f[paint + 2]] then return f[6] end end
	return false
end

-- The line under a page's list; short: beside the performance chart there's room for one line.
function Paint.note(page: Page, set: { [number]: boolean }, short: boolean): string?
	if page.kind == "shift" and not Paint.shifts(page.paint, set) then
		return if short then "Shows on pearl and flip finishes only." else "Shows only with a Premium Metallic, Pearlescent or Flip finish on this paint."
	elseif page.kind == "shift" then
		return "What the paint turns to in the light."
	elseif page.paint > 1 then
		return if short then "Shows on the panels it's on." else "Shows on the panels you put it on, one page back."
	end
	return nil
end

return Paint
