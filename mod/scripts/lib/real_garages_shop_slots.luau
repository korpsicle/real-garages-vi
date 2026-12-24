-- Real Garages VI: what Rafi can sell for a car: its slots, what fits them, engine and gearbox stages, armor.

local G = require("real_garages_game")
local Data = require("real_garages_data")
local Now = require("real_garages_shop_now")
local Names = require("real_garages_shop_names")
local Sunshine = require("real_garages_shop_sunshine")
local Parts = require("real_garages_shop_parts")

local Slots = {}

Slots.HIDE_GROUPS = { Advanced = true } -- rental, taxi ads, wear...: not things a mechanic sells
local GROUP_ORDER = { "Performance", "Presets", "Armor", "Body", "Wheels & Tires", "Paint & Wraps", "Lights", "Windows & Interior",
	"Plates", "Police & Emergency" }

-- "Must pick one" slots: a paint, colourway, tint or wheel look the car came without. Taking a part off doesn't redraw
-- the car (the game's, not ours: Kerosene's shop does the same, 2026-12-19), so once changed there's no going back to
-- the factory look in the shop: no Stock row, and the panel says so. A car put away and brought back looks stock again.
local function looks_only(slot: Parts.Slot): boolean
	if slot.group == "Paint & Wraps" or slot.group == "Wheels & Tires" then return true end
	local n = string.lower(slot.name)
	if Parts.is_kit(slot) then return true end -- a kit (tyres, rim size, suspension, handling): no taking it back off
	return string.find(n, "tint", 1, true) ~= nil or string.find(n, "colo", 1, true) ~= nil
end

-- A slot of the car's own that Kerosene's slot list doesn't name (2026-12-19: a Vitello has 459 slots, 196 named;
-- bumpers, diffusers, skirts and their materials were among the rest): named after its parts ("Front Bumper 02" ->
-- "Front Bumper"), in the group its name points to. nil when it offers nothing.
local BODY_WORDS = { "bumper", "skirt", "diffuser", "spoiler", "wing", "hood", "bonnet", "grille", "grill", "fender",
	"splitter", "roof", "mirror", "exhaust", "intake", "scoop", "vent", "arch", "door", "trunk", "boot", "bar", "rack",
	"bed", "panel", "lip", "canard", "louver", "louvre", "cage", "chassis", "bodywork", "kit" }
local unnamed_cache: { [number]: any } = {}

local function slot_label(name: string): string
	local n = string.gsub(name, "%s*%b()", "")
	n = string.gsub(n, "[%s%d]+$", "")
	return if #n > 0 then n else name
end

-- Slots Kerosene's list doesn't have whose game name we found (joaat of the name; "rims", "window_tints", "plate_base")
-- or whose parts say what they are: { group, name }.
local MORE_SLOTS: { [number]: { string } } = {
	[0x5FBD8E4D] = { "Wheels & Tires", "Rims" },
	[0x84FC20A8] = { "Windows & Interior", "Window Tint" },
	[0xE6190438] = { "Plates", "Plate Mount" },
	-- named in game by the user, or plain from their parts (2026-12-19, a Vitello)
	[0x0796D948] = { "Body", "Hood Catches" },
	[0xFEE28844] = { "Windows & Interior", "Interior Trim" },
	[0x3997FAD5] = { "Windows & Interior", "Shifter Head" },
	[0x07E6C5F6] = { "Windows & Interior", "Seat Material" },
	[0x2E3ACCE1] = { "Windows & Interior", "Upholstery Coverage" },
	[0xA239AC32] = { "Plates", "Plate Style" },
	[0xDBA01671] = { "Lights", "Light Bulbs" },
	-- body panel materials (Painted, Black Plastic, carbon weaves...), named in game by the user
	[0x0C11AE5A] = { "Body", "Front Bumper Material" },
	[0x18EC47FB] = { "Body", "Rear Bumper Material" },
	[0x0D18AAB9] = { "Body", "Mirror Material" },
	[0x138DFF3F] = { "Body", "Roof Material" },
	[0x1B5879F1] = { "Body", "Spoiler Material" },
	[0x2D2757FB] = { "Body", "Exterior Trim Material" },
	[0xAD04B881] = { "Body", "Hood Material" },
	[0x1713BFAF] = { "Wheels & Tires", "Brake Caliper Color" },
	[0x9BBFB64C] = { "Paint & Wraps", "Preset Looks" }, -- the whole-build Presets have their own page (0.13.0)
	-- body parts, named in game by the user
	[0x473DDC0C] = { "Body", "Front Splitter" },
	[0x5A4394AB] = { "Body", "Side Skirts" },
	[0x75705483] = { "Windows & Interior", "Roll Cage" },
	[0xA44B452A] = { "Body", "Roof Scoop" },
	[0xB32AEA33] = { "Body", "Canards" },
	[0xE646752C] = { "Body", "Rear Diffuser" },
	[0xFF4FB4A6] = { "Body", "Roof Attachments" },
	-- underglow colours (Blue / Cyan / Gold...), placed by the user; underglow itself isn't switched on from here yet
	[0x15CEB2AA] = { "Lights", "Rear Underglow Color" },
	[0x52B492A1] = { "Lights", "Front Underglow Color" },
	[0xD0A6F538] = { "Lights", "Side Underglow Color" },
	-- named in game by the user on a Stockade (2026-12-22)
	[0x58EBCB76] = { "Paint & Wraps", "Frame Color" },
	[0xD0FABDA3] = { "Lights", "Turn Signal Tint" },
	[0xA4148D12] = { "Body", "Exhaust Tip Color" }, -- named in game by the user on a Shifter (2026-12-22)
}

-- Slots never shown: 9BBFB64C is a preset system (27 unnamed parts): each one repaints the car and swaps its suspension
-- kits, and they pile on each other as you browse (user, 2026-12-19).
local HIDE_SLOTS: { [number]: boolean } = {}

local function unnamed_slot(car: string, hash: number): any
	if HIDE_SLOTS[hash] then return nil end
	local parts = G.slot_parts(car, hash)
	if not parts or #parts == 0 then return nil end
	local known = MORE_SLOTS[hash]
	if known then return { group = known[1], name = known[2], found = true } end
	local label = string.format("Unnamed %04X: ", hash // 65536) .. slot_label(Names.part_name(parts[1]))
		.. (if #parts > 1 then ", ..." else "")
	if string.sub(Names.part_name(parts[1]), 1, 5) == "Part " then label = string.format("Unnamed slot %08X", hash) end
	local low, group = string.lower(label), "More Parts"
	for _, w in BODY_WORDS do
		if string.find(low, w, 1, true) then group = "Body"; break end
	end
	if string.find(low, "material", 1, true) or string.find(low, "finish", 1, true) then group = "Body" end
	local si = { group = group, name = label, found = true }
	if not unnamed_cache[hash] then
		unnamed_cache[hash] = si
		local some = {}
		for i = 1, math.min(#parts, 6) do table.insert(some, Names.part_name(parts[i])) end
		Now.say(string.format("unnamed slot %08X: %d parts, shown as %s > %s: %s", hash, #parts, group, label,
			table.concat(some, " | ")))
	end
	return si
end

-- The model scan: every part the model's factory looks use across all its kits (Kerosene's data, generated into
-- real_garages_modelparts_0..7), sorted by slot (the game's item->slot native) a batch a frame while the screen is
-- black; build_slots offers them in slots the shop's list call left empty. That call only gives parts with a shop
-- category, so a Mule's Truck Bed came back empty, and the game's kit list and model slot catalog didn't have them
-- either (2026-12-19). Some are another kit's, which the fit call refuses: a preview that doesn't show marks it.
local KIT_PER_TICK = 1500
Slots.scan = nil :: any
Slots.won_t_fit = {} :: { [number]: boolean }
local model_parts: { [number]: any } = {}

local function model_part_list(name: string): { number }
	local b = 0
	for i = 1, #name do b += string.byte(name, i) end
	b %= 8
	if model_parts[b] == nil then
		local ok, t = pcall(require, "real_garages_modelparts_" .. b)
		model_parts[b] = if ok and type(t) == "table" then t else false
		if not ok then Now.say("model parts " .. b .. " didn't load: " .. tostring(t)) end
	end
	local t = model_parts[b]
	local s = if t then t[name] else nil
	local out = {}
	if type(s) == "string" then
		for h in string.gmatch(s, "%x+") do table.insert(out, tonumber(h, 16) :: number) end
	end
	return out
end

-- What Rafi offers beyond the game's shop lists (real_garages_extras, tools/gen_extras.py): parts the car's own kit takes
-- that the shop leaves out of a slot it does list (71 of the Shifter's 72 liveries, 2026-12-22), and the game's generic
-- engine and transmission upgrades for land vehicles whose shop has none. The fit call has no kit check
-- (docs/research/mod-parts.md); these engine stages are the ones without an engine family's own sound record.
local ENGINE_SLOT, GEARBOX_SLOT = 0x1324C9DA, 0x03BC4FB4
local ENGINE_STAGES = { 0x13910C13, 0x21D5A89C, 0xEAB2BA57, 0x390A5705 }
local GEARBOX_LEVELS = { 0xFB581211, 0x31CA7EF5, 0x20D4DD0A }
for i, x in ENGINE_STAGES do Names.preset_label[x] = "Engine Upgrade Stage " .. i end
-- Armor (2026-12-22): the game's own armour parts, which no shop lists; plain parts, so they're saved and refunded like
-- any other. Only with armored_vehicles=yes in the settings file: strong, and not something the game sells. For land vehicles; a motorcycle has no panels or glass to speak of, only tires.
Slots.ARMOR = {
	{ slot = 0x76694229, name = "Body Armor", parts = { 0xCDFB47AB, 0xDB37E224, 0xF9951EE2, 0x06F8B9A9 },
		labels = { "Armor Level 1", "Armor Level 2", "Armor Level 3", "Armor Level 4" } },
	{ slot = 0xC496B855, name = "Bulletproof Tires", parts = { 0x814A5969 }, labels = { "Bulletproof Tires" }, bikes = true },
	{ slot = 0xBF7DCC43, name = "Bulletproof Glass", parts = { 0xB8F23806 }, labels = { "Bulletproof Glass" } },
}
Slots.armor_price = {} :: { [number]: number } -- by part: flat prices, whatever the car
do
	local p = Data.garage.prices.armor
	for i, x in Slots.ARMOR[1].parts do Slots.armor_price[x] = p.body[i] end
	Slots.armor_price[Slots.ARMOR[2].parts[1]], Slots.armor_price[Slots.ARMOR[3].parts[1]] = p.tires, p.glass
end
local NO_ARMOR = { ["Boats"] = true, ["Planes"] = true, ["Helicopters"] = true, ["Trailers & Trains"] = true }
local armor_slot: { [number]: any } = {}
for _, a in Slots.ARMOR do
	armor_slot[a.slot] = a
	Names.SLOT_INFO[a.slot] = { group = "Armor", name = a.name }
	for i, x in a.parts do Names.preset_label[x] = a.labels[i] end
end

local function armor_for(class: string?, hash: number): any
	local a = armor_slot[hash]
	if not a or not class or NO_ARMOR[class] or (class == "Motorcycles & Bicycles" and not a.bikes) then return nil end
	return a
end

-- slots whose nameless parts are numbered ("Livery 12") rather than shown by hash
local NUMBERED: { [number]: string } = { [0x805D8F10] = "Livery", [0x46268FEE] = "Livery", [0xD0FABDA3] = "Turn Signal Tint" }
local extras: any = nil

local function extras_for(name: string?): { engine: boolean, gearbox: boolean, set: { [number]: boolean } }
	if extras == nil then
		local ok, t = pcall(require, "real_garages_extras")
		extras = if ok and type(t) == "table" then t else {}
		if not ok then Now.say("extras didn't load: " .. tostring(t)) end
	end
	local out = { engine = false, gearbox = false, set = {} }
	local s = if name then extras[name] else nil
	if type(s) ~= "string" then return out end
	local cut = string.find(s, ";", 1, true) or #s + 1
	local stages = string.sub(s, 1, cut - 1)
	out.engine, out.gearbox = string.find(stages, "E", 1, true) ~= nil, string.find(stages, "T", 1, true) ~= nil
	for h in string.gmatch(string.sub(s, cut + 1), "%x+") do out.set[tonumber(h, 16) :: number] = true end
	return out
end

function Slots.start_scan(car: string)
	local p = Sunshine.garage(car) or {}
	local items = if p.model_name then model_part_list(p.model_name) else {}
	Slots.scan = { car = car, items = items, i = 1, by_slot = {}, done = false }
	Now.say(string.format("model parts: %d for %s", #items, tostring(p.model_name)))
end

function Slots.tick_scan()
	if not Slots.scan or Slots.scan.done then return end
	local items, by_slot = Slots.scan.items, Slots.scan.by_slot
	local stop = math.min(#items, Slots.scan.i + KIT_PER_TICK - 1)
	for k = Slots.scan.i, stop do
		local x = items[k]
		local sl = G.slot_of_part(x)
		if sl ~= 0 then
			local l = by_slot[sl]
			if not l then l = {}; by_slot[sl] = l end
			table.insert(l, x)
		end
	end
	Slots.scan.i = stop + 1
	if Slots.scan.i > #items then Slots.scan.done = true end
end

function Slots.build_slots(car: string): ({ string }, { [string]: { Parts.Slot } }, number)
	local groups, by_group, count = {}, {}, 0
	-- what each slot came in with: the game's list of parts on the car (the slot reader often can't answer)
	local fitted = G.fitted(car) or {}
	local on_car: { [number]: boolean } = {}
	local n_on = 0
	for _, x in G.parts_on(car) or {} do on_car[x] = true; n_on += 1 end
	Now.say(string.format("car has %d parts the game lists", n_on))
	local found = 0
	local papers = Sunshine.garage(car) or {}
	local more = extras_for(papers.model_name)
	local all = G.slots_of(car)
	for _, a in Slots.ARMOR do
		if not table.find(all, a.slot) then table.insert(all, a.slot) end
	end
	for _, hash in all do
		local si = Names.SLOT_INFO[hash] or unnamed_slot(car, hash)
		if si and si.found then found += 1 end
		if si and not Slots.HIDE_GROUPS[si.group] and not (armor_slot[hash] and not papers.armor) and hash ~= G.TRACKER_SLOT then -- a tracker is Rafi's paid job, not a part
			local parts, why = G.slot_parts(car, hash)
			if parts == nil then
				-- the game's list call failed: stop at once (repeated faults can take the game down)
				Now.say(string.format("the parts list failed on slot %08X (%s): giving up on this car", hash, tostring(why)))
				return {}, {}, 0
			end
			local extra = false
			local armor = armor_for(papers.class, hash)
			if armor then
				-- whatever the shop has for the slot, then ours (one that doesn't go on is marked WON'T FIT)
				local list = table.clone(parts)
				for _, x in armor.parts do if not table.find(list, x) then table.insert(list, x) end end
				Now.say(string.format("%s (%08X): %d from the shop, %d with ours", armor.name, hash, #parts, #list))
				parts, extra = list, true
			elseif (hash == ENGINE_SLOT and more.engine) or (hash == GEARBOX_SLOT and more.gearbox) then
				parts = table.clone(if hash == ENGINE_SLOT then ENGINE_STAGES else GEARBOX_LEVELS)
				extra = true
				Now.say(string.format("%s (%08X): the generic upgrades, the shop has none", si.name, hash))
			elseif #parts > 0 and Slots.scan and Slots.scan.done and Slots.scan.car == car and Slots.scan.by_slot[hash] then
				-- the shop's list first, then what it leaves out
				local have, add = {}, {}
				for _, x in parts do have[x] = true end
				for _, x in Slots.scan.by_slot[hash] do
					if more.set[x] and not have[x] and not Slots.won_t_fit[x] then table.insert(add, x) end
				end
				if #add > 0 then
					table.sort(add, function(a, b) return Names.part_name(a) < Names.part_name(b) end)
					for _, x in add do table.insert(parts, x) end
					extra = true
					Now.say(string.format("%s (%08X): %d parts the shop leaves out", si.name, hash, #add))
				end
			end
			if #parts == 0 and Slots.scan and Slots.scan.done and Slots.scan.car == car and Slots.scan.by_slot[hash] then
				parts = {}
				for _, x in Slots.scan.by_slot[hash] do
					if not Slots.won_t_fit[x] then table.insert(parts, x) end
				end
				table.sort(parts, function(a, b) return Names.part_name(a) < Names.part_name(b) end)
				extra = #parts > 0
				Now.say(string.format("%s (%08X): %d parts from the model's looks", si.name, hash, #parts))
			end
			if #parts > 0 then
				if hash == Parts.PRESET_SLOT then
					for i, x in parts do
						if string.sub(Names.part_name(x), 1, 5) == "Part " then Names.preset_label[x] = "Preset Look " .. i end
					end
				end
				local label = NUMBERED[hash]
				if label then
					for i, x in parts do
						if string.sub(Names.part_name(x), 1, 5) == "Part " then Names.preset_label[x] = label .. " " .. i end
					end
				end
				local list = by_group[si.group]
				if not list then list = {}; by_group[si.group] = list end
				table.insert(list, { hash = hash, name = si.name, group = si.group, parts = parts,
					original = fitted[hash] or G.part_in(car, hash), on = 0, no_stock = false, tried = {}, sweeps = {},
					extra = extra })
				-- the slot's own list says best which of the car's parts sits here (the item->slot native's answers
				-- didn't match the shop's slot hashes: Factory Rims read as empty on a Stanier, 2026-12-19)
				for _, x in parts do
					if on_car[x] then list[#list].original = x; break end
				end
				local made = list[#list]
				made.on = made.original
				made.no_stock = made.original == 0 and looks_only(made)
				list[#list].on = list[#list].original
				count += 1
			end
		end
	end
	for _, g in GROUP_ORDER do if by_group[g] then table.insert(groups, g) end end
	for g in by_group do if not table.find(groups, g) then table.insert(groups, g) end end
	for _, list in by_group do table.sort(list, function(a, b) return a.name < b.name end) end
	return groups, by_group, count
end

return Slots
