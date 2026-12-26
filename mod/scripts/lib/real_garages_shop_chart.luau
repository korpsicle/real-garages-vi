-- Real Garages VI: the performance chart at Rafi's, bottom right, after the one in the game's own mod shops.
--
-- Drawn with VISE's drawing kit only (user, 2026-12-25): the kit gives the game's own font where VISE can read it and Roboto
-- where it can't, and this asks for a face by its job, so it gets better by itself. No kit, no chart.
-- Everything here is in units of a screen 1080 high, measured on a 2576x1449 screenshot of the game's (2026-12-24).
-- The game draws 400 script sprites a frame and every letter is one: most() says what the chart may need, draw() stays in what's left.

local Chart = {}

local kit_ok, Kit: any = pcall(require, "ui_kit_draw")

local NAVY, TAB = { 32, 32, 44 }, { 52, 52, 68 }
local WHITE, GREY = { 249, 249, 249 }, { 158, 158, 166 }
local TRACK = { 122, 122, 134 }
local BETTER, WORSE = { 104, 224, 142 }, { 240, 74, 78 }
local ACCENT = { 245, 166, 36 } -- Sunshine's orange
local X_RIGHT, W, Y = 32, 418, 553
local HEAD_H, BODY_H, FOOT_H = 72, 319, 47
local PAD, BAR_W, BAR_H = 12, 393, 12
local ROW_1, ROW_H, BAR_DY = 21, 61.3, 26
local TAB_H = 30
local EASE = 9 -- how fast the bars slide to a new value

local function pieces(s: string): number
	local _, spaces = string.gsub(s, " ", "")
	return #s - spaces
end
Chart.pieces = pieces

local function color(c: { number }, a: number): { number } return { c[1], c[2], c[3], a } end

local FRAME = 5 + 5 * 6 + 12 + 2 -- the backgrounds; per bar its frame, track, fill, marker (2) and number's tab; ROAD and OFF-ROAD, and their tabs
local CHANGE = 6 -- a changed number: its part of the bar, tab, arrow and up to three digits

-- The most it may take for this vehicle. changes: on a page where parts are looked at.
function Chart.most(p: any, changes: boolean): number
	local n = FRAME + (if changes then 4 * CHANGE + 2 * 4 else 0) + 5 * 3 + 6 + pieces(p.title)
	for _, b in p.bars do n += pieces(b.name) end
	return n + (if p.class then pieces(p.class) else 0)
end

-- What it takes as it is now. Counted short, the header went missing with room to spare (2026-12-25).
function Chart.needs(p: any): number
	local n = FRAME + pieces(p.title) + (if p.class then pieces(p.class) else 0)
	local function add(value: string, change: number, places: string)
		n += #value + (if change ~= 0 then 3 + #string.format(places, math.abs(change)) else 0)
	end
	for _, b in p.bars do n += pieces(b.name); add(string.format("%.1f", b.value), b.change, "%.1f") end
	add(string.format("%d", p.road), p.road_change, "%d")
	add(string.format("%d", p.off), p.off_change, "%d")
	return n
end

local slid: { number } = {}
local slid_for: any = nil

-- room: how many pieces are left for it
function Chart.draw(p: any, room: number, dt: number)
	if not kit_ok then return end
	local x0 = Kit.width() - X_RIGHT - W
	local left, right = x0 + PAD, x0 + PAD + BAR_W
	local spare = room - Chart.needs(p)
	-- short of pieces: first the class goes, then the numbers beside the arrows, the name last
	local class = if p.class and spare >= 0 then string.upper(p.class) else nil
	if p.class and not class then spare += pieces(p.class) end
	local numbers = spare >= 0
	local names = spare >= -20

	local function put(s: string, x: number, y: number, cap: number, face: string, c: { number }, align: string?): number
		local size = Kit.cap_size(cap, face)
		Kit.text(s, x, y, { size = size, face = face, color = color(c, 1), align = align, capline = true })
		return (Kit.measure(s, size, face))
	end
	-- a number in its tab, ending at xr, and what changed beside it; back comes where it starts
	local function number(xr: number, y: number, value: string, change: number, places: string): number
		local vw = Kit.measure(value, Kit.cap_size(18, "condensed"), "condensed")
		Kit.rect(xr - vw - 12, y, vw + 12, TAB_H, color(NAVY, 0.95))
		put(value, xr - 6, y + 6, 18, "condensed", WHITE, "right")
		xr -= vw + 12
		if change == 0 then return xr end
		local c = if change > 0 then BETTER else WORSE
		local s = if numbers then string.format(places, math.abs(change)) else ""
		local cw = if s == "" then 0 else Kit.measure(s, Kit.cap_size(18, "condensed"), "condensed")
		Kit.rect(xr - cw - 30, y, cw + 30, TAB_H, color(TAB, 0.95))
		if s ~= "" then put(s, xr - 7, y + 6, 18, "condensed", c, "right") end
		Kit.shape("tri_down", xr - cw - 24, y + 9, 12, 12, color(c, 1), if change > 0 then 180 else 0)
		return xr - cw - 30
	end

	-- the header: what it is, what it's called
	Kit.rect(x0, Y, W, HEAD_H, color(NAVY, 0.96))
	Kit.rect(x0, Y, W, 3, color(ACCENT, 1))
	if class then put(class, left, Y + 15, 15, "condensed", GREY) end
	if names then put(string.upper(p.title), left, Y + (if class then 41 else 28), 18, "condensed", WHITE) end
	-- the body lets the scene through, darkest under the header
	local body = Y + HEAD_H
	Kit.rect(x0, body, W, BODY_H, color(NAVY, 0.55))
	Kit.shape("fade_down", x0, body, W, BODY_H, color(NAVY, 0.55))

	if slid_for ~= p.car then slid_for = p.car; table.clear(slid) end
	for i, b in p.bars do
		local y = body + ROW_1 + (i - 1) * ROW_H
		put(b.name, left, y + 1, 17, "condensed", WHITE)
		number(right, y - 7, string.format("%.1f", b.value), b.change, "%.1f")
		local by = y + BAR_DY
		local at = slid[i] or b.value
		at += (b.value - at) * math.min(1, dt * EASE)
		if math.abs(at - b.value) < 0.01 then at = b.value end
		slid[i] = at
		local function len(v: number): number return BAR_W * math.clamp(v / 10, 0, 1) end
		local own, now = len(b.value - b.change), len(at)
		if b.change == 0 then own = now end
		Kit.rect(left - 2, by - 2, BAR_W + 4, BAR_H + 4, color(NAVY, 1))
		Kit.rect(left, by, BAR_W, BAR_H, color(TRACK, 1))
		Kit.rect(left, by, math.min(own, now), BAR_H, color(WHITE, 1))
		if math.abs(now - own) > 0.5 then
			Kit.rect(left + math.min(own, now), by, math.abs(now - own), BAR_H, color(if now > own then BETTER else WORSE, 1))
		end
		if b.stock then
			-- how it comes from the factory
			local mx = left + len(b.stock)
			Kit.rect(mx - 4.5, by - 6, 9, BAR_H + 12, color(NAVY, 1))
			Kit.rect(mx - 2.5, by - 4, 5, BAR_H + 8, color(WHITE, 1))
		end
	end

	-- the two ratings
	local foot = body + BODY_H
	Kit.rect(x0, foot, W, FOOT_H, color(NAVY, 0.96))
	local ty = foot + (FOOT_H - TAB_H) / 2
	local xr = number(right, ty, string.format("%d", p.road), p.road_change, "%d")
	put("ROAD", xr - 6, ty + 7, 16, "condensed", GREY, "right")
	xr = number(left + 210, ty, string.format("%d", p.off), p.off_change, "%d")
	put("OFF-ROAD", xr - 6, ty + 7, 16, "condensed", GREY, "right")
end

return Chart
