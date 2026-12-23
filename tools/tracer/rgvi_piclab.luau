--!nonstrict
-- Dev only: shows some of the game's own single UI pictures side by side, to pick from (VISE docs/ui/pictures.md, "Single UI pictures").
-- Number pad 1 shows and hides them. Copy it into the game's scripts folder; delete it after.
local NAMES = { "payment_icon_logo", "app_icon_payment", "app_icon_payment_small", "payment_icon_cash", "payment_icon_card",
	"payment_icon_transfer" }
local SIG = "u64,u64,f32,f32,f32,f32,f32,i32,i32,i32,i32,f32,f32,f32,f32->"
local function say(s: string) vise.log("[piclab] " .. s) end

local shown = false
local told: { [string]: boolean } = {}
local function once(s: string)
	if not told[s] then told[s] = true; say(s) end
end
local keys: { any } = {}
for i, n in NAMES do keys[i] = vise.mm3_64(n) end

vise.on_tick(function()
	if vise.input.just_pressed(0x61) then
		shown = not shown
		say(if shown then "shown" else "hidden")
		if not shown then
			for _, k in keys do pcall(vise.gameui.texture_set_release, k) end
		end
	end
	if not shown then return end
	for i, k in keys do
		local ok, loaded, why = pcall(vise.gameui.texture_set, k)
		if ok and loaded then
			local dok, err = pcall(vise.native.call, "GRAPHICS::_DRAW_SPRITE_WITH_UV", SIG, k, k,
				0.14 * i, 0.4, 0.09, 0.16, 0.0, 255, 255, 255, 255, 0.0, 0.0, 1.0, 1.0)
			once(NAMES[i] .. (if dok then ": drawn" else ": " .. tostring(err)))
		elseif not ok or loaded == nil then
			once(NAMES[i] .. ": not loaded, " .. tostring(if ok then why else loaded))
		end
	end
end)
vise.on_unload(function()
	for _, k in keys do pcall(vise.gameui.texture_set_release, k) end
end)
say("ready: number pad 1")
