-- Real Garages VI: the lots in the world: their spaces, map markers, street parking and entrance notes.

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local G = require("real_garages_game")
local GameUI = require("game_ui") -- VISE's: map styles of our own, so the lots show on the pause map
local Live = require("real_garages_live")
local Notices = require("real_garages_notices")
local Lang = require("real_garages_lang")
local T = Lang.t

local Lots = {}

-- What a lot calls its spaces: its own names, else Space 1, 2, ...
function Lots.space_name(lot: any, i: number): string
	if lot and lot.space_names and lot.space_names[i] then return (Lang.name(lot.space_names[i])) end
	if lot and Core.lot_takes(lot, "water") then return T("Slip {n}", { n = i }) end
	if lot and Core.lot_takes(lot, "plane") then return T("Stand {n}", { n = i }) end
	if lot and Core.lot_takes(lot, "heli") then return T("Pad {n}", { n = i }) end
	return T("Space {n}", { n = i })
end

-- All of a lot's own names, or nil when it has none.
function Lots.space_names(lot: any): { string }?
	if not lot.space_names then return nil end
	local out = {}
	for i in lot.space_names do out[i] = Lots.space_name(lot, i) end
	return out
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

-- What a lot sells for: its price (with the player's settings), less Sunshine's cut (Data.lot_sell, 80% paid back).
function Lots.sell_value(lot: any): number
	local share = Data.lot_sell or 0.8
	return if lot.price > 0 then math.floor(Live.cost(lot.price) * share + 0.5) else 0
end

-- Where Set GPS sends you for a lot: GPS routes by road, so a lot with an entrance mark (a long pier) is reached from
-- there, a marina without one from its marker on the pier (a slip out on the water gets no route), a lot from its
-- marker or first space.
function Lots.lot_gps(lot: any): { number }?
	if lot.entrance then return lot.entrance end
	if Core.lot_takes(lot, "water") and lot.marker then return lot.marker end
	return Lots.lot_point(lot)
end

-- Whether a point is on a space of a lot, yours or for sale: nothing else is left there.
function Lots.on_space(x: number, y: number, z: number): boolean
	for _, lot in Data.lots do
		for _, sl in Lots.slots(lot) do
			if math.abs(sl[1] - x) < 6 and math.abs(sl[2] - y) < 6 and math.abs(sl[3] - z) < 4 then return true end
		end
	end
	return false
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
			text = if kind == "for_sale" then T("{lot} (for sale)", { lot = name }) else name })
		if ok and type(id) == "number" then return id, true end
	end
	local plain = (Data.blips :: any)[kind]
	if not plain then return nil, false end
	return G.blip_add(plain, x, y, z), false
end

-- The game's parked-car generators are off over the spaces of your lots (a box around them, 4 m out, 3 m down,
-- 6 m up; a long row gets one for each group of spaces, or the box would take in all that's beside it), set again every 10 s while you're within 400 m, and back on for a lot you no longer own and on unload.
-- An oversize vehicle reaches further out, so a lot for them gets 8 m.
local GEN_PAD_M, GEN_PAD_BIG_M, GEN_NEAR_M, GEN_LONG_M, GEN_APART_M = 4.0, 8.0, 400.0, 100.0, 12.0
local gens_off: { [string]: boolean } = {}
local gens_t = 0.0

local function box_of(sl: { { number } }, pad: number): { number }
	local x1, y1, z1, x2, y2, z2 = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	for _, p in sl do
		x1, y1, z1 = math.min(x1, p[1]), math.min(y1, p[2]), math.min(z1, p[3])
		x2, y2, z2 = math.max(x2, p[1]), math.max(y2, p[2]), math.max(z2, p[3])
	end
	return { x1 - pad, y1 - pad, z1 - 3, x2 + pad, y2 + pad, z2 + 6 }
end

local function lot_boxes(lot: any): { { number } }
	local sl = Lots.slots(lot)
	if #sl == 0 then return {} end
	local pad = if (lot.size or 1) >= 3 then GEN_PAD_BIG_M else GEN_PAD_M
	local all = box_of(sl, pad)
	if math.max(all[4] - all[1], all[5] - all[2]) < GEN_LONG_M then return { all } end
	local out, group = {}, { sl[1] }
	for i = 2, #sl do
		local p, q = sl[i - 1], sl[i]
		if G.dist(p[1], p[2], p[3], q[1], q[2], q[3]) > GEN_APART_M then table.insert(out, box_of(group, pad)); group = {} end
		table.insert(group, q)
	end
	table.insert(out, box_of(group, pad))
	return out
end

local function set_generators(boxes: { { number } }, on: boolean): boolean
	local ok = true
	for _, b in boxes do ok = G.generators(b[1], b[2], b[3], b[4], b[5], b[6], on) and ok end
	return ok
end

function Lots.tick_generators(dt: number)
	gens_t -= dt
	if gens_t > 0 or not Live.state then return end
	gens_t = 10
	local s = Live.state :: Core.State
	local px, py, pz = G.pos(G.me())
	for _, lot in Data.lots do
		if s.lots[lot.id] or gens_off[lot.id] then
			local boxes = lot_boxes(lot)
			if s.lots[lot.id] then
				local near = false
				for _, b in boxes do
					if G.dist(px, py, pz, (b[1] + b[4]) / 2, (b[2] + b[5]) / 2, (b[3] + b[6]) / 2) < GEN_NEAR_M then near = true end
				end
				if near then
					local ok = set_generators(boxes, false)
					if not gens_off[lot.id] then
						Live.say(if ok then "street parking turned off on " .. lot.name .. "'s spaces" else "couldn't turn off street parking on " .. lot.name)
					end
					gens_off[lot.id] = ok
				end
			else
				set_generators(boxes, true)
				gens_off[lot.id] = nil
			end
		end
	end
end

function Lots.generators_back_on()
	for _, lot in Data.lots do
		if gens_off[lot.id] then set_generators(lot_boxes(lot), true) end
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
	for i, w in Data.workshop.spots do
		local key = "__workshop" .. i
		if not Live.lot_blips[key] then
			local id, ui = lot_blip_add("garage", w.name, w.at[1], w.at[2], w.at[3])
			Live.lot_blips[key] = { id = id or 0, kind = "garage", ui = ui }
			Live.say(if id then "map marker on " .. w.name else "the game refused a map marker for " .. w.name)
		end
	end
	if Live.lot_blips["__garage"] then return end
	local b = Lots.garage_bay()
	local id, ui = lot_blip_add("garage", Data.garage.name, b[1], b[2], b[3])
	Live.lot_blips["__garage"] = { id = id or 0, kind = "garage", ui = ui } -- 0: refused, not tried again this session
	Live.say(if id then "map marker on " .. Data.garage.name else "the game refused a map marker for " .. Data.garage.name)
end

-- A lot beside a house (hide_inside_m) has no marker while you're in the house. Looked at twice a second, and the markers right after a change.
local INSIDE_S = 0.5
local inside_t, inside_at = 0.0, 0
local inside_of: string? = nil -- the lot whose marker is away
local function tick_inside(dt: number)
	inside_t -= dt
	if inside_t > 0 then return end
	inside_t = INSIDE_S
	local s = Live.state :: Core.State
	local now: string?, room = nil, 0
	for _, lot in Data.lots do
		local p = lot.hide_inside_m and s.lots[lot.id] and Lots.slots(lot)[1]
		if p then
			local x, y, z = G.pos(G.me())
			if G.dist(x, y, z, p[1], p[2], p[3]) < lot.hide_inside_m then
				room = G.interior()
				if room ~= 0 then now = lot.id end
			end
		end
	end
	if room ~= inside_at then
		inside_at = room
		Live.say(if room ~= 0 then "indoors (" .. room .. ") by " .. tostring(now) .. ": no marker on it" else "outdoors again: its marker is back")
	end
	if now ~= inside_of then inside_of, Live.lot_blip_t = now, 0 end
end

function Lots.tick_lot_blips(dt: number)
	if Live.state then tick_inside(dt) end
	Live.lot_blip_t -= dt
	if Live.lot_blip_t > 0 or not Live.state then return end
	Live.lot_blip_t = 2
	Live.story_over = G.story_over()
	local s = Live.state :: Core.State
	for _, lot in Data.lots do
		local want = if s.lots[lot.id] then "owned" elseif s.llc and not lot.starter and Live.lot_open(lot) then "for_sale" else nil
		if lot.id == inside_of then want = nil end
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
			Notices.sunshine(T(lot.entrance_note))
		end
	end
end

return Lots
