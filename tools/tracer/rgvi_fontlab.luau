--!nonstrict
-- Dev only: the bank balance in each of the fonts VISE's kit takes from the game, to pick from. Number pad 1 shows and hides them.
-- Copy it into the game's scripts folder; delete it after.
local Kit = require("ui_kit_draw")
local function say(s: string) vise.log("[fontlab] " .. s) end
local MONEY = "$1,648,555"
local ROWS = {
	{ "1", "heavy", 20, true }, -- as it is now
	{ "2", "heavy", 20, false },
	{ "3", "condensed", 20, false },
	{ "4", "bold", 19, false },
	{ "5", "plain", 19, false },
	{ "6", "condensed", 25, false },
	{ "7", "bold", 23, false },
}
local shown, told = false, false
local KEY = vise.mm3_64("app_icon_payment")
local SIG = "u64,u64,f32,f32,f32,f32,f32,i32,i32,i32,i32,f32,f32,f32,f32->"

local function draw(dt: number)
	Kit.begin_frame(dt)
	local W, H = Kit.width(), Kit.height()
	for i, r in ROWS do
		local mid = 45 + (i - 1) * 62
		local size = Kit.cap_size(r[3], r[2])
		local x, y = W - 77, mid - r[3] / 2
		local function put(dx: number, dy: number, c: any, s: string, at: number)
			Kit.text(s, at + dx, y + dy, { size = size, face = r[2], color = c, align = "right", capline = true })
		end
		if r[4] then
			for _, o in { { -1.6, -1.6 }, { 1.6, -1.6 }, { -1.6, 1.6 }, { 1.6, 1.6 } } do put(o[1], o[2], { 13, 13, 15, 1 }, MONEY, x) end
		else
			put(1.5, 1.5, { 0, 0, 0, 0.8 }, MONEY, x)
		end
		put(0, 0, { 249, 249, 249, 1 }, MONEY, x)
		put(0, 0, { 245, 166, 36, 1 }, r[1], W - 290)
		if vise.gameui.texture_set(KEY) then
			vise.native.call("GRAPHICS::_DRAW_SPRITE_WITH_UV", SIG, KEY, KEY, (W - 48) / W, mid / H, 33 / W, 33 / H, 0.0,
				255, 255, 255, 255, 0.0, 0.0, 1.0, 1.0)
		end
	end
	Kit.end_frame()
end

vise.on_tick(function(dt: number)
	if vise.input.just_pressed(0x61) then
		shown = not shown
		say(if shown then "shown" else "hidden")
		if not shown then pcall(vise.gameui.texture_set_release, KEY) end
	end
	if not shown then return end
	local ok, err = pcall(draw, dt)
	if not ok and not told then
		told = true
		say("failed: " .. tostring(err))
	end
end)
vise.on_unload(function() pcall(vise.gameui.texture_set_release, KEY) end)
say("ready: number pad 1")
