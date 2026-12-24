-- Real Garages VI: the lots in the world: their spaces, map markers, street parking and entrance notes.

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local G = require("real_garages_game")
local GameUI = require("game_ui") -- VISE's: map styles of our own, so the lots show on the pause map
local Live = require("real_garages_live")
local Notices = require("real_garages_notices")

local Lots = {}

-- What a lot calls its spaces: its own names, else Space 1, 2, ...
function Lots.space_name(lot: any, i: number): string
	if lot and lot.space_names and lot.space_names[i] then return lot.space_names[i] end
	if lot and Core.lot_takes(lot, "water") then return "Slip " .. i end
	if lot and Core.lot_takes(lot, "plane") then return "Stand " .. i end
	if lot and Core.lot_takes(lot, "heli") then return "Pad " .. i end
	return "Space " .. i
end

-- Slots: the lot's data, or slots placed in game with the dev tools (kept in vise.storage while testing).
Lots.dev_slots = vise.storage.get("dev_slots")
if type(Lots.dev_slots) ~= "table" then Lots.dev_slots = {} end
-- Once, in 0.6.0: every space placed so far is in the data file now; the leftovers (the 10th Avenue Lot's old spaces,
-- the garage's spaces placed onto Vice Noveltease) showed as extra spaces.
if vise.storage.get("dev_slots_baked") ~= "0.6.0" then
	Lots.dev_slots = {}
	vise.storage.set("dev_slots", Lots.dev_slots)
	vise.storage.set("dev_slots_baked", "0.6.0")
	vise.log("[real-garages] placed spaces cleared: they're all in the data file now")
end

-- A lot's spaces: the data file's, then any placed with the dev tool that aren't one of those already (within
-- 1 m), so placing adds to the lot instead of starting it over, and a placed space later copied into the data file
-- isn't counted twice.
function Lots.slots(lot: any): { { number } }
	local dev = Lots.dev_slots[lot.id]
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
function Lots.lot_point(lot: any): { number }?
	return lot.marker or Lots.slots(lot)[1]
end

-- Where Set GPS sends you for a lot: GPS routes by road, so a lot with an entrance mark (a long pier) is reached from
-- there, a marina without one from its marker on the pier (a slip out on the water gets no route), a lot from its
-- marker or first space.
function Lots.lot_gps(lot: any): { number }?
	if lot.entrance then return lot.entrance end
	if Core.lot_takes(lot, "water") and lot.marker then return lot.marker end
	return Lots.lot_point(lot)
end

function Lots.slot_of(c: Core.Car): { number }?
	local lot = Live.LOTS[c.lot]
	return if lot then Lots.slots(lot)[c.slot] else nil
end

-- The lots' map markers, checked every 2 s: your lots, and lots for sale once you have an LLC, at the middle of the
-- lot's spaces, named. The game's garage and property styles are short-range (on the radar near by, never on the
-- pause map), so the markers use styles of our own, parented to Data.blips.parent (garage, for its filter row; the
-- safehouse parent is known to show on the pause map, VISE docs/ui/map.md): with the Sunshine logo as the icon where VISE can make one, else the safehouse house in
-- Sunshine colours. Without those (an older VISE), the plain styles in Data.blips.
local SAFEHOUSE = 0xFA79D23F
Lots.lot_styles = nil :: { [string]: number }?

local function make_lot_styles(): { [string]: number }
	local out = {}
	local sprite, swhy = nil, nil
	local oks, a, b = pcall(GameUI.map.sprite, "ssr_lot", { image = "real_garages_phone/apps/sunshine/sunshine.png" })
	if oks then sprite, swhy = a, b else swhy = a end
	if not sprite then Live.say("map icon: the Sunshine logo couldn't be made (" .. tostring(swhy) .. "); using the house icon") end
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
			Live.say("map style " .. kind .. " not made (" .. tostring(if okk then why else style) .. "); the game's own is used")
		end
	end
	return out
end

local function lot_blip_add(kind: string, name: string, x: number, y: number, z: number): (number?, boolean)
	if not Lots.lot_styles then Lots.lot_styles = make_lot_styles() end
	local style = (Lots.lot_styles :: { [string]: number })[kind]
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
	local sl = Lots.slots(lot)
	if #sl == 0 then return end
	local x1, y1, z1, x2, y2, z2 = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	for _, p in sl do
		x1, y1, z1 = math.min(x1, p[1]), math.min(y1, p[2]), math.min(z1, p[3])
		x2, y2, z2 = math.max(x2, p[1]), math.max(y2, p[2]), math.max(z2, p[3])
	end
	return x1 - GEN_PAD_M, y1 - GEN_PAD_M, z1 - 3, x2 + GEN_PAD_M, y2 + GEN_PAD_M, z2 + 6
end

function Lots.tick_generators(dt: number)
	gens_t -= dt
	if gens_t > 0 or not Live.state then return end
	gens_t = 10
	local s = Live.state :: Core.State
	local px, py, pz = G.pos(G.me())
	for _, lot in Data.lots do
		local b = { lot_box(lot) }
		if #b == 6 then
			if s.lots[lot.id] then
				local cx, cy, cz = (b[1] + b[4]) / 2, (b[2] + b[5]) / 2, (b[3] + b[6]) / 2
				if G.dist(px, py, pz, cx, cy, cz) < GEN_NEAR_M then
					local ok = G.generators(b[1], b[2], b[3], b[4], b[5], b[6], false)
					if not gens_off[lot.id] then
						Live.say(if ok then "street parking turned off on " .. lot.name .. "'s spaces" else "couldn't turn off street parking on " .. lot.name)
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

function Lots.generators_back_on()
	for _, lot in Data.lots do
		if gens_off[lot.id] then
			local b = { lot_box(lot) }
			if #b == 6 then G.generators(b[1], b[2], b[3], b[4], b[5], b[6], true) end
		end
	end
	gens_off, gens_t = {}, 0
end

-- Where Rafi's back door is: the data file's, unless the dev tools moved it (kept in the mod's storage).
function Lots.garage_bay(): { number }
	local b = vise.storage.get("garage_bay")
	if type(b) == "table" and #b >= 4 then return b end
	return Data.garage.bay
end

-- Rafi's Garage on the map, at the back door, from the start (no lot needed: anyone can use the shop).
local function tick_garage_blip()
	if Live.lot_blips["__garage"] then return end
	local b = Lots.garage_bay()
	local id, ui = lot_blip_add("garage", Data.garage.name, b[1], b[2], b[3])
	Live.lot_blips["__garage"] = { id = id or 0, kind = "garage", ui = ui } -- 0: refused, not tried again this session
	Live.say(if id then "map marker on " .. Data.garage.name else "the game refused a map marker for " .. Data.garage.name)
end

function Lots.tick_lot_blips(dt: number)
	Live.lot_blip_t -= dt
	if Live.lot_blip_t > 0 or not Live.state then return end
	Live.lot_blip_t = 2
	local s = Live.state :: Core.State
	for _, lot in Data.lots do
		local want = if s.lots[lot.id] then "owned" elseif s.llc and not lot.starter then "for_sale" else nil
		local have = Live.lot_blips[lot.id]
		if have and have.kind ~= want then
			if have.ui then pcall(GameUI.remove_blip, have.id) else G.blip_remove(have.id) end
			Live.lot_blips[lot.id], have = nil, nil
		end
		local sl = Lots.slots(lot)
		if want and not have and #sl > 0 then
			local x, y, z = 0, 0, 0
			for _, p in sl do x += p[1]; y += p[2]; z += p[3] end
			x, y, z = x / #sl, y / #sl, z / #sl
			if lot.marker then x, y, z = lot.marker[1], lot.marker[2], lot.marker[3] end
			local id, ui = lot_blip_add(want, lot.name, x, y, z)
			Live.lot_blips[lot.id] = { id = id or 0, kind = want, ui = ui } -- 0: refused, not tried again this session
			Live.say(if id then string.format("map marker on %s (%s, %s)", lot.name, if want == "owned" then "yours" else "for sale",
				if ui then "our style" else "the game's style") else "the game refused a map marker for " .. lot.name)
		end
	end
	tick_garage_blip()
end

-- At a lot's entrance (a long pier's gate) a short notice says where its spaces are (lot.entrance_note), once a
-- session: picking the map icon gives no route out to the slips, and a blurb is easy to miss.
local GATE_M = 15
local gate_said: { [string]: boolean } = {}
local gate_t = 0
function Lots.tick_gates(dt: number)
	gate_t += dt
	if gate_t < 1 then return end
	gate_t = 0
	if not (Live.state and (Live.state :: Core.State).llc) then return end -- before the LLC, the lots mean nothing to you
	local px, py, pz = G.pos(G.me())
	for _, lot in Data.lots do
		local e = lot.entrance
		if e and lot.entrance_note and not gate_said[lot.id] and G.dist(px, py, pz, e[1], e[2], e[3]) < GATE_M then
			gate_said[lot.id] = true
			Notices.sunshine(lot.entrance_note)
		end
	end
end

return Lots
