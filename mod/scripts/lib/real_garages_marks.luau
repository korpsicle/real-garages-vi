-- Real Garages VI: the map markers on vehicles that are out.

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local G = require("real_garages_game")
local GameUI = require("game_ui") -- VISE's: map styles of our own, so the lots show on the pause map
local Live = require("real_garages_live")
local Facts = require("real_garages_facts")

local Marks = {}

function Marks.drop_blip(r: Live.Run)
	local b = r.blip
	r.blip = nil
	if not b then return end
	if b.ui then pcall(GameUI.remove_blip, b.id) else G.blip_remove(b.id) end
end

-- Our marker on a vehicle that's out and that you're not in: our own styles, the app's drawing of its kind (car, bike,
-- boat, heli, plane) white on Sunshine orange, named after the vehicle. Without them (an older VISE), the game's own
-- personal vehicle marker.
Marks.mark_styles = {} :: { [string]: number | boolean }

local function mark_style(model: string): number?
	local kind = Facts.out_kind(model)
	if kind == "water" then kind = "boat" end
	if Marks.mark_styles[kind] == nil then
		Marks.mark_styles[kind] = false
		local ok, sprite, why = pcall(GameUI.map.sprite, "ssr_out_" .. kind, { image = "real_garages_phone/apps/sunshine/map_" .. kind .. ".png",
			shape = "circle", fit = "cover", rim_color = 0xFFFFFF })
		if ok and type(sprite) == "number" then
			local sok, style, swhy = pcall(GameUI.map.style, "ssr_out_" .. kind, { parent = Data.blips.parent, sprite = sprite })
			if sok and type(style) == "number" then Marks.mark_styles[kind] = style else why = if sok then swhy else style end
		elseif not ok then why = sprite end
		if not Marks.mark_styles[kind] then Live.say("marker for a " .. kind .. " not made (" .. tostring(why) .. "); the game's own is used") end
	end
	local style = Marks.mark_styles[kind]
	return if type(style) == "number" then style else nil
end

function Marks.tick_mark(c: Core.Car, r: Live.Run, inside: string?)
	local there = G.exists(r.car)
	local x, y, z
	if there then x, y, z = G.pos(r.car :: string) elseif c.pos then x, y, z = c.pos[1], c.pos[2], c.pos[3] end
	local wreck = if there then G.wrecked(r.car :: string) else c.eng == 0 and c.body == 0
	if not x or wreck or (there and (inside == r.car or Live.garage_hold == r.car)) then return Marks.drop_blip(r) end
	local b = r.blip
	if b then
		if b.id ~= 0 and math.abs(b.x - x) + math.abs(b.y - y) > 2 then
			b.x, b.y = x, y
			G.blip_move(b.id, x, y, z)
		end
		return
	end
	local style = mark_style(c.model)
	if style then
		local ok, id = pcall(GameUI.blip, { coords = { x = x, y = y, z = z }, style = style, text = Facts.car_title(c) })
		if ok and type(id) == "number" then r.blip = { id = id, ui = true, x = x, y = y }; return end
	end
	r.blip = { id = G.blip_add(Data.delivery.blip_style, x, y, z) or 0, ui = false, x = x, y = y } -- 0: refused, not tried again
end

return Marks
