--!nonstrict
-- Dev only: lamps round the car, for a Rafi's visit before daylight, drawn by the game (GRAPHICS::DRAW_LIGHT_WITH_RANGE).
-- Number pad 5: on and off. 4 and 6: dimmer and brighter. 2 and 8: closer and further. The log has the settings.
-- Copy it into the game's scripts folder; delete it after.
local G = require("real_garages_game")
local SIG = "v3,i32,i32,i32,f32,f32->"
local on, power, far, told = false, 11259.00, 4.0, false
local function say() vise.log(string.format("[lamplab] %s, brightness %.2f, %.1f m away", if on then "on" else "off", power, far)) end
local function draw()
	local car = G.current_vehicle()
	if not car then return end
	local x, y, z = G.pos(car)
	local h = G.heading(car)
	-- four round the car, at its corners and above head height, and one over it
	for i = 0, 3 do
		local a = h + math.rad(45 + 90 * i)
		G.N("GRAPHICS::DRAW_LIGHT_WITH_RANGE", SIG, x + math.cos(a) * far, y + math.sin(a) * far, z + 2.2, 255, 244, 229, far * 2.5, power)
	end
	G.N("GRAPHICS::DRAW_LIGHT_WITH_RANGE", SIG, x, y, z + 3.2, 255, 244, 229, far * 2.5, power)
end
vise.on_tick(function()
	local key = vise.input.just_pressed
	local change = true
	if key(0x65) then on = not on
	elseif key(0x64) then power /= 1.6
	elseif key(0x66) then power *= 1.6
	elseif key(0x62) then far = math.max(2, far - 0.5)
	elseif key(0x68) then far = math.min(8, far + 0.5)
	else change = false end
	if change then say() end
	if not on then return end
	local ok, err = pcall(draw)
	if not ok and not told then
		told = true
		vise.log("[lamplab] failed: " .. tostring(err))
	end
end)
vise.log("[lamplab] ready: number pad 5 on/off, 4/6 brightness, 2/8 distance")
