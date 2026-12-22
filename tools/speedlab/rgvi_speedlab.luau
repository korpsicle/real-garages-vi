-- Real Garages VI speed lab (dev only, never shipped): do engine and transmission parts make a car faster?
-- Copy into the game's scripts folder; delete it when done. In a car: come to a full stop, then full throttle in a
-- straight line. Each run's 0-30, 0-60, 200 m time and top speed show on screen and go to vise.log ([speedlab]).
-- Sunshine saves whatever is on the car: finish with the parts back ON, or a registered car loses them.
-- F9 (or LB + D-pad left) while stopped takes the engine and transmission upgrades off, and again puts them back.
local G = require("real_garages_game")
local MPH = 2.236936
local SLOTS = { 0x1324C9DA, 0x03BC4FB4 } -- engine, transmission
local STAGE4, LEVEL3 = 0x390A5705, 0x20D4DD0A
local car: string? = nil
local off: { [string]: { number } } = {} -- by car: the parts taken off, while they're off (getting out keeps them)
local moving = false
local run: any = nil
local lines: { string } = {}
local now_text, settle = "", 0.0

local function add(s: string)
	table.insert(lines, s)
	if #lines > 6 then table.remove(lines, 1) end
	vise.log("[speedlab] " .. s)
end

-- the car's engine and transmission parts, from the game's full list
local function power_parts(h: string): { number }
	local out = {}
	for _, x in G.parts_on(h) or {} do
		if table.find(SLOTS, G.slot_of_part(x)) then table.insert(out, x) end
	end
	table.sort(out)
	return out
end

local function setup(h: string): string
	local p = {}
	for _, x in power_parts(h) do table.insert(p, string.format("%08X", x)) end
	return if #p > 0 then "UPGRADED " .. table.concat(p, "+") else "NO UPGRADES"
end

local function toggle(h: string)
	if off[h] then
		for _, x in off[h] do G.add_part(h, x) end
		off[h] = nil
	else
		local on = power_parts(h)
		if #on == 0 then
			G.add_part(h, STAGE4)
			G.add_part(h, LEVEL3)
		else
			for _, x in on do pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", h, x) end
			off[h] = on
		end
	end
	settle = 1.0 -- parts change a moment later
end

local function finish()
	local r = run
	run = nil
	if not r or not r.t30 then return end
	add(string.format("%s: 0-30 %.2fs, 0-60 %s, 200 m %s, top %.0f mph", r.what, r.t30,
		if r.t60 then string.format("%.2fs", r.t60) else "-", if r.t200 then string.format("%.2fs", r.t200) else "-", r.top * MPH))
end

vise.on_tick(function(dt: number)
	local h = G.current_vehicle()
	if h ~= car then car, run, now_text = h, nil, "" end
	if not h then return end
	local v = G.N("ENTITY::GET_ENTITY_SPEED", "h->f32", h)
	if v < 0.3 then
		finish()
		if moving then moving, now_text = false, "" end -- read again at each stop: Rafi may have changed them
		if settle > 0 then
			settle -= dt
			now_text = "changing parts..."
			if settle <= 0 then now_text = setup(h); vise.log("[speedlab] now: " .. now_text) end
		elseif now_text == "" then
			now_text = setup(h)
			vise.log("[speedlab] stopped: " .. now_text)
		end
		local x, y, z = G.pos(h)
		if vise.input.just_pressed("F9") or (vise.input.pad_is_down("LB") and vise.input.pad_just_pressed("DPAD_LEFT")) then toggle(h) end
		if settle <= 0 then run = { t = 0, top = 0, what = now_text, x = x, y = y, z = z } end
		return
	end
	moving = true
	local r = run
	if not r then return end
	r.t += dt
	r.top = math.max(r.top, v)
	if not r.t30 and v * MPH >= 30 then r.t30 = r.t end
	if not r.t60 and v * MPH >= 60 then r.t60 = r.t end
	if not r.t200 then
		local x, y, z = G.pos(h)
		if G.dist(x, y, z, r.x, r.y, r.z) >= 200 then r.t200 = r.t end
	end
	if v < r.top - 3 then finish() end -- braked or crashed
end)

vise.ui.on_hud(function()
	if not car then return end
	local _, H = vise.ui.viewport_size()
	local y = H * 0.05
	local rows = { "SPEED LAB  now: " .. now_text .. "   (F9 or LB + D-pad left, stopped: parts off / on)" }
	for _, s in lines do table.insert(rows, s) end
	for _, s in rows do
		vise.ui.draw_text(H * 0.03, y, s, 1, 1, 1, 1)
		local _, th = vise.ui.measure_text(s)
		y += th * 1.3
	end
end)
vise.log("[speedlab] loaded")
