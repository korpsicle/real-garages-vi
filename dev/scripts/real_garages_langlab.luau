-- Real Garages VI letters check (dev only, never shipped). Can Rafi's menu show French, Spanish and Chinese? "Accented letters on / off" in
-- the dev tools app draws test lines with the drawing kit, in the fonts of Rafi's menu, and sends one of the game's notices with
-- the same letters. Writes to vise.log ([lang]) which letters the game's own font has and which VISE has to add from Windows' fonts.
-- Use it away from Rafi's: his menu and this together could pass the game's 400 sprites a frame.
-- "Chinese test A" (Linux issue 10: garbled characters) pages through our Chinese texts: slow pages, fast pages, then the first ones
-- again with nothing new on them. Logged per page: how many new characters, when all were there, VISE's picture of them. Garbled right
-- after a page comes up is loading; garbled on the pages shown again, or a top line that changes, is an old picture that stayed.
-- "Chinese test B" asks for every character before the first page. Each needs a fresh start of the game: VISE keeps what it was asked for.
local kit_ok, Kit: any = pcall(require, "ui_kit_draw")
local Notices = require("real_garages_notices")

local LINES = {
	{ "PEINTURE DÉGÂTS ÇA À LÀ", 24, "condensed" },
	{ "Français: é è ê ë à â ç î ï ô œ ù û ü ÿ É È Ç Œ", 17.6, "plain" },
	{ "Español: á é í ó ú ñ ü ¿Qué? ¡Sí! Ñ Á", 17.6, "plain" },
	{ "Où est garée ma voiture ? « Là-bas »", 14, "plain" },
	{ "RÉPARER AÑADIR", 17, "heavy" },
	{ "中文 车库 停车", 17.6, "plain" },
}
local WAIT_S = 20.0
local on, clock, told_font, told_done = false, 0.0, false, false

local function letters(s: string): { string }
	local list = {}
	for ch in string.gmatch(s, "[\194-\244][\128-\191]+") do table.insert(list, ch) end
	return list
end
-- the letters the kit can't draw yet
local function lacking(): string
	local seen: { [string]: boolean }, list = {}, {}
	for _, l in LINES do
		for _, ch in letters(l[1] :: string) do
			if not seen[ch] and not Kit.text_ready(ch) then table.insert(list, ch) end
			seen[ch] = true
		end
	end
	return if #list == 0 then "none" else table.concat(list, " ")
end

local function draw()
	local x, y = 90, 150
	Kit.rect(x - 24, y - 20, 760, 330, { 0, 0, 0, 0.8 })
	for _, l in LINES do
		local size = Kit.cap_size(l[2], l[3])
		Kit.text(l[1], x, y, { size = size, face = l[3], color = { 255, 255, 255, 1 } })
		y += Kit.line_height(size, l[3]) * 1.35
	end
end

-- The Chinese stress test.
local CONTROL = "轮毂与轮胎 喷漆车间 性能改装" -- shown all the time: it must never change
local ROWS, MOST_LETTERS, MOST_CODES = 10, 12, 900 -- VISE takes 1,024 characters for all mods together
local SLOW_PAGES, SLOW_S, FAST_S, GIVE_UP_S = 20, 2.5, 0.4, 10.0
local AGAIN_PAGES = 10
type Page = { rows: { string }, fresh: string, n: number }
local st: any = nil

local function picture(): string
	local ok, atlas = pcall((vise :: any).gameui.glyph_atlas)
	if not ok or type(atlas) ~= "table" then return "no picture" end
	return string.format("picture %dx%d, %d characters, %s", atlas.width, atlas.height, #atlas.fonts[1].glyphs // 7, tostring(atlas.key))
end

local function start_stress(first: boolean)
	local words, keys = require("real_garages_lang_zh") :: any, {}
	for k in words do table.insert(keys, k) end
	table.sort(keys) -- the same pages every time
	st = { first = first, words = words, keys = keys, at = 1, pages = {} :: { Page }, seen = {}, codes = 0, step = "sort", clock = 0.0, i = 0, t = 0.0, ready = nil, builds = 0 }
	for _, ch in letters(CONTROL) do st.seen[ch] = true end
	vise.log("[lang] stress test, " .. (if first then "all asked first" else "as the menu asks") .. "; before it: " .. picture())
end

-- A few texts per frame: only short ones that bring a character no page had yet.
local function sort_some()
	for _ = 1, 30 do
		local key = st.keys[st.at]
		if not key or st.codes >= MOST_CODES then st.step = "ask"; return end
		st.at += 1
		local text, fresh = st.words[key], {}
		if #text <= MOST_LETTERS * 3 then
			for _, ch in letters(text) do
				if not st.seen[ch] then st.seen[ch] = true; table.insert(fresh, ch) end
			end
		end
		if #fresh > 0 then
			local page = st.pages[#st.pages]
			if not page or #page.rows >= ROWS then page = { rows = {}, fresh = "", n = 0 }; table.insert(st.pages, page) end
			table.insert(page.rows, text)
			page.fresh ..= table.concat(fresh)
			page.n += #fresh
			st.codes += #fresh
		end
	end
end

local function page_of(i: number): (Page?, string, number)
	local all = #st.pages
	if i <= all then return st.pages[i], (if i <= SLOW_PAGES then "slow" else "fast"), (if i <= SLOW_PAGES then SLOW_S else FAST_S) end
	return if i - all <= math.min(AGAIN_PAGES, all) then st.pages[i - all] else nil, "AGAIN, nothing new", SLOW_S
end

local function stress(dt: number)
	local x, y = 90, 130
	Kit.rect(x - 24, y - 20, 760, 560, { 0, 0, 0, 0.85 })
	local function line(s: string, cap: number, lift: number, c: any?)
		local size = Kit.cap_size(cap, "plain")
		Kit.text(s, x, y, { size = size, face = "plain", color = c or { 255, 255, 255, 1 } })
		y += Kit.line_height(size, "plain") * lift
	end
	line(CONTROL, 20, 1.4)
	st.clock += dt
	if st.step == "sort" then sort_some(); return end
	if st.step == "ask" then
		if st.first then
			if not st.asked then
				st.asked, st.clock = true, 0
				for _, p in st.pages do Kit.need_text(p.fresh) end
			end
			local all = true
			for _, p in st.pages do if not Kit.text_ready(p.fresh) then all = false; break end end
			if not all and st.clock < GIVE_UP_S * 2 then line("asking for all of them", 14, 1); return end
			vise.log(string.format("[lang] all %d characters %s after %.2f s; %s", st.codes, if all then "there" else "NOT there", st.clock, picture()))
		end
		st.step, st.clock = "pages", 0
		vise.log(string.format("[lang] %d pages, %d characters", #st.pages, st.codes))
	end
	local page, kind, stay = page_of(st.i)
	st.t += dt
	if st.i == 0 or (page and st.t >= stay) then
		if page and not st.ready then vise.log(string.format("[lang] page %d (%s): left after %.2f s, NOT all there", st.i, kind, st.t)) end
		st.i += 1; st.t, st.ready = 0, nil
		page, kind = page_of(st.i)
		if not page then
			vise.log(string.format("[lang] stress test done in %.0f s, the characters' picture changed %d times; %s", st.clock, st.builds, picture()))
		end
	end
	if not page then line("DONE. Turn it off in the dev tools app.", 14, 1); return end
	if not st.ready and Kit.text_ready(page.fresh) then
		st.ready = st.t
		if kind ~= "fast" then vise.log(string.format("[lang] page %d (%s): %d new, all there after %.2f s; %s", st.i, kind, page.n, st.t, picture())) end
	end
	line(string.format("PAGE %d OF %d, %s, %s", st.i, #st.pages + math.min(AGAIN_PAGES, #st.pages), kind,
		if st.ready then string.format("LOADED AFTER %.2f s", st.ready) else "LOADING"), 12, 1.5)
	for _, row in page.rows do line(row, 17.6, 1.35) end
end
pcall(vise.events.on, "vise.ui_kit.glyph_atlas", function() if st then st.builds += 1 end end)

vise.on_tick(function(dt: number)
	if not on and not st then return end
	clock += dt
	local ok, err = pcall(function()
		Kit.begin_frame(dt)
		if Kit.backend() ~= "game" then return end
		if st then
			if Kit.font_source() == "game" or st.step ~= "sort" or clock > WAIT_S then stress(dt) end
			Kit.end_frame()
			return
		end
		if not told_font and Kit.font_source() == "game" then
			told_font = true
			-- before the first line is drawn, so nothing has been added yet
			vise.log("[lang] not in the game's own font: " .. lacking())
		end
		if told_font or clock > WAIT_S then
			draw()
			if not told_done and (Kit.text_ready() or clock > WAIT_S * 2) then
				told_done = true
				vise.log(string.format("[lang] after %.1f s, font %s, still missing: %s; %d pieces drawn", clock, Kit.font_source(), lacking(), Kit.count()))
			end
		end
		Kit.end_frame()
	end)
	if not ok then
		on, st = false, nil
		vise.log("[lang] stopped: " .. tostring(err))
	end
end)

vise.events.on("rgvi_phone.call", function(c)
	if c.app ~= "ssr-dev" or (c.fn ~= "lab.lang" and c.fn ~= "lab.zh" and c.fn ~= "lab.zhfirst") then return end
	if not kit_ok then
		vise.events.emit("rgvi_phone.reply", { id = c.id, ok = false, v = "VISE's drawing kit isn't there." })
		return
	end
	if c.fn ~= "lab.lang" then
		on, clock = false, 0
		if st then st = nil; vise.log("[lang] stress test off") else start_stress(c.fn == "lab.zhfirst") end
		vise.events.emit("rgvi_phone.reply", { id = c.id, ok = true,
			v = if st then (if st.first then "Test B" else "Test A") .. " is ON, at the top left. Close the phone and watch the top line." else "The Chinese test is OFF." })
		return
	end
	on, st = not on, nil
	clock, told_font, told_done = 0, false, false
	vise.log("[lang] " .. (if on then "on" else "off"))
	if on then pcall(Notices.sunshine, "Où est ma voiture ? ¿Dónde está? Ñ ç œ É") end
	vise.events.emit("rgvi_phone.reply", { id = c.id, ok = true,
		v = if on then "Test lines are ON, at the top left. Close the phone and look. One notice was sent too." else "Test lines are OFF." })
end)
vise.log("[lang] ready: its button is in the dev tools app")
