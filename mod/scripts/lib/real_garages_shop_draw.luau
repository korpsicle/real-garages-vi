-- Real Garages VI: drawing Rafi's menu, notes and black screen.

local G = require("real_garages_game")
local Now = require("real_garages_shop_now")
local Trip = require("real_garages_shop_trip")
local Visit = require("real_garages_shop_visit")
local Menu = require("real_garages_shop_menu")
local Chart = require("real_garages_shop_chart")
local Lang = require("real_garages_lang")
local Letters = require("real_garages_letters") :: { [string]: string }
local T = Lang.t

local Draw = {}

-- Drawing ---------------------------------------------------------------------------------------------------------
-- Two painters with the same calls. NATIVE: the game's own script sprites, through VISE's ui_kit_draw (0.9.x; not shipped
-- with us), in the game's font and button icons, on the tick: it needs no overlay, so frame generation stays on.
-- OVERLAY: VISE's overlay in its HUD callback, for a VISE without the kit. A font is a table: { size, face } or { id }.
local ACCENT = { 0.96, 0.65, 0.14 } -- Sunshine's orange
-- The game's mod shops, measured on 2576x1449 screenshots (2026-12-23), in units of a screen 1080 high
local NAVY = { 0.125, 0.125, 0.173 } -- the dark side, and the words on the highlight
local WHITE = { 0.976, 0.976, 0.976 }
local LOOK = { x = 32, w = 488, text_x = 49, head_y = 33, head_step = 42, head_cap = 27, rows_y = 157, strip_y = 142, row_h = 62.5, rows_h = 750,
	solid = 380, dark_w = 900, foot_pad = 14,
	-- the balance: its right edge and the badge's middle, from the right of the screen; the middle of the line; badge size
	money_right = 77, badge_right = 48, money_mid = 45, badge = 33, money_cap = 23 }
-- BuckMe's own app icon, drawn from the player's game (docs/research/controls.md). Not there: the balance stands alone.
local BUCKME: any = { name = "app_icon_payment", key = nil, held = false }
function BUCKME.draw(W: number, H: number, x: number, y: number, size: number)
	local g = vise.gameui
	if BUCKME.failed or type(g) ~= "table" or type(g.texture_set) ~= "function" then return end
	BUCKME.key = BUCKME.key or vise.mm3_64(BUCKME.name)
	local ok, loaded, why = pcall(g.texture_set, BUCKME.key)
	if ok and loaded ~= nil then BUCKME.held = true end
	if ok and loaded then
		ok, why = pcall(G.N, "GRAPHICS::_DRAW_SPRITE_WITH_UV", "u64,u64,f32,f32,f32,f32,f32,i32,i32,i32,i32,f32,f32,f32,f32->",
			BUCKME.key, BUCKME.key, x / W, y / H, size / W, size / H, 0.0, 255, 255, 255, 255, 0.0, 0.0, 1.0, 1.0)
	end
	if not ok or (loaded == nil and why == "not_found") then
		BUCKME.failed = true
		Now.say("BuckMe's icon isn't drawn: " .. tostring(if ok then why else (why or loaded)))
	end
end
function BUCKME.release()
	if not BUCKME.held then return end
	BUCKME.held = false
	pcall(vise.gameui.texture_set_release, BUCKME.key)
end
local STANDOUT = { 0.878, 0.271, 0.482 } -- standouts: the Sunshine app's pink (#E0457B), never the highlight's orange

local KEYS = { { { "btn_a" }, "Select" }, { { "btn_b" }, "Back" }, { { "btn_rs" }, "Turn" }, { { "btn_lt", "btn_rt" }, "Zoom" } }
-- the hints for the page: B leaves from the first one, the right trigger revs on the engine's
local REV_KEY, EXIT_KEY = { { "btn_rt" }, "Rev" }, { { "btn_b" }, "Hold to exit" }
local PLATE_KEYS = { { { "btn_a" }, "Buy" }, { { "btn_b" }, "Back" }, { { "btn_rs" }, "Turn" }, { { "btn_lt", "btn_rt" }, "Zoom" } }
local LOOK_KEY = { { "btn_rs" }, "Look" } -- inside the car
local function keys_now(): { any }
	local s = Now.shop
	if s and s.level == 7 then return PLATE_KEYS end
	local strip = Now.view and Now.view.strip
	if strip then return if strip.jump then { { { "btn_y" }, "Next shade" }, PLATE_KEYS[1], PLATE_KEYS[2], PLATE_KEYS[3], PLATE_KEYS[4] } else PLATE_KEYS end
	return { KEYS[1], if s and s.level == 1 then EXIT_KEY else KEYS[2], if s and s.inside then LOOK_KEY else KEYS[3], if s and s.rev then REV_KEY else KEYS[4] }
end

local OVERLAY: any = {}
do
	-- The font: Windows' own Bahnschrift, copied next to the scripts by tools/install.ps1 (not shipped with the mod);
	-- without it, the overlay's default font.
	local fonts: any = nil
	function OVERLAY.fonts(h: number): any
		if fonts and fonts.h == h then return fonts end
		local function load(px: number): any
			local ok, f = pcall(vise.ui.load_font, "fonts/rg_bahnschrift.ttf", math.clamp(math.floor(px), 8, 128))
			return { id = if ok then f else nil }
		end
		fonts = { h = h, title = load(h * 0.036), row = load(h * 0.023), small = load(h * 0.018), money = load(h * 0.030) }
		return fonts
	end
	function OVERLAY.rect(...) vise.ui.draw_rect(...) end
	function OVERLAY.line(...) vise.ui.draw_line(...) end
	-- a colour going out to the right: the overlay has no such picture, so in steps
	function OVERLAY.fade(x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number)
		for i = 0, 23 do vise.ui.draw_rect(x + w * i / 24, y, w / 24, h, r, g, b, a * (1 - (i + 0.5) / 24), 0) end
	end
	function OVERLAY.money(W: number, u: number, s: string)
		local f = OVERLAY.fonts(1080 * u).money
		local w, h = OVERLAY.measure(s, f)
		local x, y = W - LOOK.money_right * u - w, LOOK.money_mid * u - h / 2
		OVERLAY.text(x + 2 * u, y + 2 * u, s, 0, 0, 0, 0.9, f)
		OVERLAY.text(x, y, s, WHITE[1], WHITE[2], WHITE[3], 1, f)
	end
	function OVERLAY.tick(x: number, y: number, size: number)
		vise.ui.draw_line(x + size * 0.15, y + size * 0.5, x + size * 0.4, y + size * 0.8, ACCENT[1], ACCENT[2], ACCENT[3], 1, 2.5)
		vise.ui.draw_line(x + size * 0.4, y + size * 0.8, x + size * 0.9, y + size * 0.2, ACCENT[1], ACCENT[2], ACCENT[3], 1, 2.5)
	end
	function OVERLAY.text(x: number, y: number, s: string, r: number, g: number, b: number, a: number, f: any)
		vise.ui.draw_text(x, y, s, r, g, b, a, f.id)
	end
	function OVERLAY.measure(s: string, f: any): (number, number) return vise.ui.measure_text(s, f.id) end
	function OVERLAY.button(name: string, x: number, y: number, _: number, f: any, from_right: boolean?)
		local s = string.upper(string.sub(name, 5))
		local w = OVERLAY.measure(s, f)
		OVERLAY.text(if from_right then x - w else x, y, s, 1, 1, 1, 1, f)
	end
	function OVERLAY.keys(W: number, H: number, pad: number)
		local F = OVERLAY.fonts(H)
		local shop, gap = Now.shop, "     "
		local strip = Now.view and Now.view.strip
		local keys = (if strip and strip.jump then "Y  " .. T("Next shade") .. gap else "") .. "A  " .. T(if shop and shop.level == 7 then "Buy" else "Select") .. gap .. (if shop and shop.level == 1 then T("Hold B  Exit") else "B  " .. T("Back"))
			.. gap .. T("Right stick") .. "  " .. T(if shop and shop.inside then "Look" else "Turn") .. gap .. (if shop and shop.rev then "RT  " .. T("Rev") else "LT / RT  " .. T("Zoom"))
		local kw, kh = OVERLAY.measure(keys, F.small)
		local kx, ky = W - kw - W * 0.03, H * 0.93
		OVERLAY.rect(kx - pad, ky - pad * 0.6, kw + pad * 2, kh + pad * 1.2, 0, 0, 0, 0.6, 4)
		OVERLAY.text(kx, ky, keys, 1, 1, 1, 0.9, F.small)
	end
end

local kit_ok, Kit: any = pcall(require, "ui_kit_draw")
local NATIVE: any = nil
if kit_ok and type(Kit) == "table" then
	NATIVE = {}
	local H = Kit.height()
	pcall(function() Kit.GAME.max_per_frame = Menu.MOST_PIECES end) -- the kit keeps to 360 of the game's 400; nobody else draws in the shop
	local fonts: any = nil
	-- sizes by the height of the capitals: they differ between the game's font and the kit's own
	function NATIVE.fonts(_: number): any
		if not fonts or fonts.source ~= Kit.font_source() then
			local function font(cap: number, face: string): any return { size = Kit.cap_size(cap, face), face = face } end
			fonts = { source = Kit.font_source(), title = font(LOOK.head_cap, "condensed"), row = font(17.6, "plain"),
				small = font(14, "plain"), money = font(20, "heavy"), hint = font(17, "heavy") }
		end
		return fonts
	end
	local function color(r: number, g: number, b: number, a: number): { number } return { r * 255, g * 255, b * 255, a } end
	function NATIVE.rect(x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number, _round: number?)
		Kit.rect(x, y, w, h, color(r, g, b, a))
	end
	function NATIVE.line(x1: number, y1: number, x2: number, y2: number, r: number, g: number, b: number, a: number, thick: number)
		Kit.line(x1, y1, x2, y2, thick, color(r, g, b, a))
	end
	function NATIVE.text(x: number, y: number, s: string, r: number, g: number, b: number, a: number, f: any)
		Kit.text(s, x, y, { size = f.size, face = f.face, color = color(r, g, b, a) })
	end
	function NATIVE.measure(s: string, f: any): (number, number)
		return Kit.measure(s, f.size, f.face), Kit.line_height(f.size, f.face)
	end
	function NATIVE.fade(x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number)
		Kit.shape("fade_right", x, y, w, h, color(r, g, b, a))
	end
	-- the bank balance where the game's shops have it, BuckMe's icon beside it (the face: the user's pick of the kit's four)
	function NATIVE.money(W: number, _u: number, s: string)
		local size = Kit.cap_size(LOOK.money_cap, "bold")
		local x, y = W - LOOK.money_right, LOOK.money_mid - LOOK.money_cap / 2
		local function put(dx: number, dy: number, c: any)
			Kit.text(s, x + dx, y + dy, { size = size, face = "bold", color = c, align = "right", capline = true })
		end
		if not (Now.view and Now.view.panel) then put(1.5, 1.5, color(0, 0, 0, 0.8)) end -- beside the chart letters are counted
		put(0, 0, color(WHITE[1], WHITE[2], WHITE[3], 1))
		BUCKME.draw(W, H, W - LOOK.badge_right, LOOK.money_mid, LOOK.badge)
	end
	function NATIVE.tick(x: number, y: number, size: number)
		Kit.shape("circle", x, y, size, size, color(WHITE[1], WHITE[2], WHITE[3], 1))
		Kit.shape("check", x + size * 0.18, y + size * 0.18, size * 0.64, size * 0.64, color(NAVY[1], NAVY[2], NAVY[3], 1))
	end
	-- A button. Without the game's own pictures the kit builds LT and RT from 16 pieces each, and every piece is a letter less elsewhere
	-- (2026-12-26): here a bar with round ends and the round buttons' dark edge, 8 with its letters.
	local PILLS = { btn_lt = "LT", btn_rt = "RT", btn_lb = "LB", btn_rb = "RB" }
	local function button(name: string, x: number, y: number, w: number, h: number)
		local letters = PILLS[name]
		if not letters or type(Kit.icon_size) ~= "function" or Kit.icon_size(name) ~= nil then
			Kit.icon(name, x, y, w, h)
			return
		end
		local light, ink = color(WHITE[1], WHITE[2], WHITE[3], 1), { 28, 28, 33, 1 } -- (the kit's own ink)
		local function bar(bx: number, by: number, bw: number, bh: number, c: any)
			Kit.shape("circle", bx, by, bh, bh, c)
			Kit.shape("circle", bx + bw - bh, by, bh, bh, c)
			Kit.rect(bx + bh / 2, by, bw - bh, bh, c)
		end
		local ring = w / 15 -- (w is a round button's height, and this its edge)
		bar(x, y, w, h, ink)
		bar(x + ring, y + ring, w - ring * 2, h - ring * 2, light)
		Kit.text(letters, x + w / 2, y + h * 0.16, { size = h * 0.72, face = "heavy", color = ink, align = "center" })
	end
	function NATIVE.button(name: string, x: number, y: number, size: number, _: any, from_right: boolean?)
		local w, h = Kit.button_size(name, size)
		button(name, if from_right then x - w else x, y + (size - h) / 2, w, h)
	end
	-- WORD (button), from the right edge, nothing behind them but a shadow
	function NATIVE.keys(W: number, _H: number, _pad: number)
		local f, size = NATIVE.fonts(H).hint, 31
		local x, y = W - 40, 1022
		local list = keys_now()
		-- a full page of long names: the words go without their shadow, or the notice under the list loses its last letters
		-- (396 pieces on a Shifter, 2026-12-23)
		local shadow = Kit.count() <= 240 and not (Now.view and Now.view.panel)
		for i = #list, 1, -1 do
			local k = list[i]
			for j = #k[1], 1, -1 do
				local bw, bh = Kit.button_size(k[1][j], size)
				x -= bw
				button(k[1][j], x, y + (size - bh) / 2, bw, bh)
				x -= if j > 1 then 5 else 11
			end
			local word = Lang.upper(T(k[2]))
			x -= Kit.measure(word, f.size, f.face)
			local ty = y + (size - Kit.line_height(f.size, f.face)) / 2
			if shadow then NATIVE.text(x + 1.5, ty + 1.5, word, 0, 0, 0, 0.8, f) end
			NATIVE.text(x, ty, word, WHITE[1], WHITE[2], WHITE[3], 1, f)
			if k[1][1] == "btn_b" and Now.shop and Now.shop.back_t and Now.shop.back_t > 0.15 then
				-- how far the hold is, under the hint
				local full = Kit.measure(word, f.size, f.face) + 11 + size
				Kit.rect(x, y + size + 5, full * math.clamp(Now.shop.back_t / Menu.HOLD_EXIT_S, 0, 1), 3, color(WHITE[1], WHITE[2], WHITE[3], 1))
			end
			x -= 18
		end
	end
	Now.paint_ready = function() return Kit.backend() == "game" end
	Now.paint_starting = function() return Kit.backend() == nil end
end

-- Optional external transparent WebView2 overlay (rgvi-overlay.asi + rgvi-overlay-host.exe) -----------------------
-- When rgvi-overlay.asi is not installed, ext_ready stays false and drawing falls straight back to native ui_kit_draw.
local base_paint_ready = Now.paint_ready
local base_paint_starting = Now.paint_starting
local ext_ready = false
local ext_dead = false
local ext_hello_sent = 0
local ext_hello_t = 0
local ext_hidden = true
local ext_last_struct = ""
local ext_last_anim = ""
local ext_anim_t = 0
local ext_clock = 0
Now.ext_overlay_ready = false
Now.paint_ready = function() return Now.ext_overlay_ready == true or base_paint_ready() end
Now.paint_starting = function() return not Now.ext_overlay_ready and base_paint_starting() end

if type(vise.events) == "table" and type(vise.events.on) == "function" then
	vise.events.on("rgvi_overlay.host", function(msg: any)
		local kind: string? = nil
		if type(msg) == "table" and type(msg.t) == "string" then
			kind = msg.t
		elseif type(msg) == "string" then
			if string.find(msg, '"t":"ready"', 1, true) then kind = "ready"
			elseif string.find(msg, '"t":"gone"', 1, true) then kind = "gone"
			elseif string.find(msg, '"t":"error"', 1, true) then kind = "error" end
		end
		if kind == "ready" then
			ext_ready = true
			ext_dead = false
			ext_last_struct = ""
			ext_last_anim = ""
			ext_hidden = true
			Now.ext_overlay_ready = true
			Now.say("external WebView2 overlay ready")
		elseif kind == "gone" or kind == "error" then
			local was = ext_ready
			ext_ready = false
			ext_dead = true
			ext_last_struct = ""
			ext_last_anim = ""
			Now.ext_overlay_ready = false
			if was then
				Now.say("external WebView2 overlay stopped; falling back to native drawer")
			elseif type(msg) == "table" and msg.msg then
				Now.say("external WebView2 overlay unavailable: " .. tostring(msg.msg))
			end
		end
	end)
end

local function ext_emit(tbl: any)
	if type(vise.events) == "table" and type(vise.events.emit) == "function" then
		pcall(vise.events.emit, "rgvi_overlay.to_host", tbl)
	end
end

function Draw.hide_overlay()
	if ext_ready then
		ext_hidden = true
		ext_last_struct = "H"
		ext_last_anim = ""
		ext_emit({ t = "hide" })
	end
end

local function ext_labels_payload(): any
	return {
		default_place = "Rafi's Garage",
		prompt_key = T("D-pad right"),
		offroad = Lang.upper(T("OFF-ROAD")),
		road = Lang.upper(T("ROAD")),
		foot_registered = T("Registered: Rafi's work stays on this car."),
		foot_unregistered = T("Not registered: look all you like, Sunshine cars keep parts."),
	}
end

local function ext_keys_payload(): { any }
	local out = {}
	for _, k in keys_now() do
		table.insert(out, { btns = k[1], label = T(k[2]) })
	end
	return out
end

local function ext_strip_payload(strip: any): any
	if not strip then return nil end
	return {
		tab = Lang.upper(strip.tab or ""),
		name = strip.name or "",
		right = strip.right or "",
		colors = strip.colors,
		at = strip.at,
	}
end

local function ext_panel_payload(p: any): any
	if not p then return nil end
	local bars = {}
	for _, b in p.bars do
		table.insert(bars, { name = b.name, value = b.value, change = b.change, stock = b.stock })
	end
	return {
		car = tostring(p.car or ""),
		class = p.class,
		title = p.title,
		bars = bars,
		road = p.road,
		road_change = p.road_change,
		off = p.off,
		off_change = p.off_change,
	}
end

local function ext_build_sigs(v: any, toast: any, fade: number, back_p: number): (string, string)
	if fade > 0 then
		local edge = if fade >= 0.999 then "F1" else "FM"
		return edge, string.format("%.2f", fade)
	end
	if not v then
		if toast then return "T:" .. Lang.code .. "|" .. toast.text, string.format("%.2f", toast.a) end
		return "H", ""
	end
	if v.prompt then
		local pname = v.name or "Rafi's Garage"
		return "P:" .. Lang.code .. "|" .. pname .. "|" .. (if toast then toast.text else ""), if toast then string.format("%.2f", toast.a) else ""
	end
	local last = math.min(#v.rows, v.top + v.shown - 1)
	local parts = {
		Lang.code,
		tostring(v.level), tostring(v.sel), tostring(v.top), tostring(v.shown), tostring(#v.rows),
		tostring(v.parent or ""), tostring(v.title or ""), tostring(v.sub or ""), tostring(v.bank or ""),
		tostring(v.warn or ""), tostring(v.keeps),
		tostring(if Now.shop and Now.shop.inside then 1 else 0),
		tostring(if Now.shop and Now.shop.rev then 1 else 0),
		if toast then toast.text else "",
	}
	if v.strip then
		local sc = ""
		if v.strip.colors then
			local cs = {}
			for _, c in v.strip.colors do
				table.insert(cs, string.format("%.2f,%.2f,%.2f", c[1] or 0, c[2] or 0, c[3] or 0))
			end
			sc = table.concat(cs, ";")
		end
		table.insert(parts, string.format("STR:%s|%s|%s|%s|%s", tostring(v.strip.tab or ""), tostring(v.strip.name or ""), tostring(v.strip.right or ""), tostring(v.strip.at or ""), sc))
	end
	for i = v.top, last do
		local r = v.rows[i]
		table.insert(parts, tostring(r.text or "") .. "|" .. tostring(r.right or "") .. "|" .. tostring(if r.tick then 1 else 0) .. "|" .. tostring(if r.standout then 1 else 0) .. "|" .. (if r.swatch then string.format("%.2f,%.2f,%.2f", r.swatch[1], r.swatch[2], r.swatch[3]) else ""))
	end
	if v.panel then
		local p = v.panel
		table.insert(parts, string.format("PNL:%s:%s:%s:%d:%d:%d:%d", tostring(p.car or ""), tostring(p.class or ""), tostring(p.title), p.road, p.road_change, p.off, p.off_change))
		for _, b in p.bars do
			table.insert(parts, string.format("%.1f:%.1f:%s", b.value, b.change, tostring(b.stock or "")))
		end
	end
	local anim = string.format("%.2f|%s", back_p, if toast then string.format("%.2f", toast.a) else "")
	return table.concat(parts, "\n"), anim
end

local function ext_sync(dt: number): boolean
	ext_clock += dt
	ext_anim_t += dt
	if not ext_ready and not ext_dead then
		-- Only probe the optional WebView2 host once the player is actually near/using Rafi's Garage.
		if not (Now.near_bay or Now.shop or Now.view or Now.toast) then
			return false
		end
		if ext_hello_sent == 0 then
			ext_hello_sent, ext_hello_t = 1, 0
			ext_emit({ t = "hello", lang = Lang.code })
		elseif ext_hello_sent > 0 and ext_hello_sent < 6 then
			ext_hello_t += dt
			if ext_hello_t >= 0.8 then
				ext_hello_sent += 1
				ext_hello_t = 0
				ext_emit({ t = "hello", lang = Lang.code })
			end
		end
		return false
	end
	if not ext_ready then return false end

	local paused = Now.shop ~= nil and Now.shop.paused == true
	local fade = if not paused and Trip.fade.alpha > 0 then Trip.fade.alpha else 0
	local toast = if not paused and Now.toast then { text = Now.toast.text, a = math.min(1, Now.toast.t / 0.4) } else nil
	local v = if paused then nil else Now.view
	local back_p = 0
	if not paused and Now.shop and Now.shop.level == 1 and Now.shop.back_t and Now.shop.back_t > 0.15 then
		back_p = math.clamp(Now.shop.back_t / Menu.HOLD_EXIT_S, 0, 1)
	end

	-- Instant delivery on any structural/selection/language change; throttle continuous alpha/hold ticks to ~30 Hz.
	local struct_sig, anim_sig = ext_build_sigs(v, toast, fade, back_p)
	local struct_changed = struct_sig ~= ext_last_struct
	local anim_changed = anim_sig ~= ext_last_anim
	if not struct_changed and not anim_changed then return true end
	if not struct_changed and ext_anim_t < 0.033 then return true end
	ext_anim_t = 0
	ext_last_struct = struct_sig
	ext_last_anim = anim_sig

	if fade > 0 then
		ext_hidden = false
		ext_emit({ t = "fade", a = fade })
	elseif not v then
		if toast then
			ext_hidden = false
			ext_emit({ t = "toast", lang = Lang.code, text = toast.text, a = toast.a })
		elseif not ext_hidden then
			ext_hidden = true
			ext_emit({ t = "hide" })
		end
	elseif v.prompt then
		ext_hidden = false
		ext_emit({
			t = "show",
			lang = Lang.code,
			labels = ext_labels_payload(),
			fade = 0,
			toast = toast,
			v = { prompt = true, name = v.name or "Rafi's Garage" },
		})
	else
		ext_hidden = false
		local rows = {}
		local last = math.min(#v.rows, v.top + v.shown - 1)
		for i = v.top, last do
			local r = v.rows[i]
			table.insert(rows, {
				text = r.text,
				right = r.right,
				tick = if r.tick then true else nil,
				standout = if r.standout then true else nil,
				swatch = r.swatch,
			})
		end
		ext_emit({
			t = "show",
			lang = Lang.code,
			labels = ext_labels_payload(),
			fade = 0,
			toast = toast,
			v = {
				title = v.title,
				parent = v.parent,
				sub = v.sub,
				bank = v.bank,
				strip = ext_strip_payload(v.strip),
				rows = rows,
				total = #v.rows,
				sel = v.sel,
				top = v.top,
				shown = v.shown,
				level = v.level,
				keeps = v.keeps,
				warn = v.warn,
				panel = ext_panel_payload(v.panel),
				keys = ext_keys_payload(),
				back_progress = back_p,
			},
		})
	end
	return true
end

local P: any = OVERLAY -- the painter in use while something is being drawn

local function text(x: number, y: number, s: string, r: number, g: number, b: number, a: number, f: any)
	P.text(x, y, s, r, g, b, a, f)
end

local function text_right(xr: number, y: number, s: string, r: number, g: number, b: number, a: number, f: any)
	P.text(xr - P.measure(s, f), y, s, r, g, b, a, f)
end

-- s, cut to max_w. What was cut is kept: the same rows are drawn every frame, and measuring costs steps.
local cuts: { [string]: string } = {}
local cuts_n = 0
local function forget_cuts() table.clear(cuts); cuts_n = 0 end
local function fit(s: string, max_w: number, f: any): string
	if P.measure(s, f) <= max_w then return s end
	local key = string.format("%s|%d|%s", s, max_w, tostring(f))
	if cuts[key] then return cuts[key] end
	local cut = s
	while #cut > 1 and P.measure(cut .. "...", f) > max_w do cut = Lang.chop(cut) end
	if cuts_n > 200 then forget_cuts() end
	cuts[key] = cut .. "..."
	cuts_n += 1
	return cuts[key]
end

-- Length in bytes of the UTF-8 character starting at i, and whether a 3-byte character is CJK closing punctuation.
local function utf8_step(s: string, i: number): number
	local j = i + 1
	while j <= #s and bit32.band(string.byte(s, j) :: number, 0xC0) == 0x80 do j += 1 end
	return j - i
end

local CJK_OPEN: { [string]: boolean } = {
	["\239\188\136"] = true, ["\226\128\156"] = true, ["\227\128\138"] = true,
}

local CJK_CLOSE: { [string]: boolean } = {
	["\239\188\140"] = true, ["\227\128\130"] = true, ["\239\188\159"] = true, ["\239\188\129"] = true,
	["\239\188\154"] = true, ["\239\188\155"] = true, ["\227\128\129"] = true, ["\239\188\137"] = true,
	["\226\128\157"] = true, ["\227\128\139"] = true,
}

-- A notice in as many lines as it needs, broken between words (or between CJK characters when a token has no spaces).
-- The last one is kept: it's drawn every frame.
local wrapped = { s = "", w = 0, f = nil :: any, lines = {} :: { string } }
local function wrap(s: string, max_w: number, f: any): { string }
	if wrapped.s == s and wrapped.w == max_w and wrapped.f == f then return wrapped.lines end
	local lines, line = {}, ""
	local function add_piece(piece: string, sep: string)
		local longer = if line == "" then piece else line .. sep .. piece
		if line ~= "" and P.measure(longer, f) > max_w then
			table.insert(lines, line)
			line = piece
		else
			line = longer
		end
	end
	for word in string.gmatch(s, "%S+") do
		local has_cjk = string.find(word, "[\227-\239]") ~= nil
		if not has_cjk and P.measure(word, f) <= max_w then
			add_piece(word, " ")
		else
			local i, first = 1, true
			while i <= #word do
				local j = i
				while has_cjk and j <= #word do
					local n = utf8_step(word, j)
					if not CJK_OPEN[string.sub(word, j, j + n - 1)] then break end
					j += n
				end
				if j <= #word then
					local b = string.byte(word, j) or 0
					if has_cjk and b < 227 and string.sub(word, j, j + 2) ~= "\226\128\157" then
						-- keep an embedded Latin/number run together when it fits on a line
						local k = j + utf8_step(word, j)
						while k <= #word and (string.byte(word, k) or 0) < 227 and string.sub(word, k, k + 2) ~= "\226\128\157" do
							k += utf8_step(word, k)
						end
						j = k
					else
						j += utf8_step(word, j)
					end
				end
				while has_cjk and j <= #word do
					local n = utf8_step(word, j)
					if not CJK_CLOSE[string.sub(word, j, j + n - 1)] then break end
					j += n
				end
				local step = if P.measure(string.sub(word, i, j - 1), f) <= max_w then j - i else utf8_step(word, i)
				add_piece(string.sub(word, i, i + step - 1), if first then " " else "")
				first = false
				i += step
			end
		end
	end
	table.insert(lines, line)
	wrapped = { s = s, w = max_w, f = f, lines = lines }
	return lines
end

-- Over a design's styles: LB FINISH RB, the colors around the one that's on (framed, in the middle), and its name between arrows.
local function draw_strip(strip: any, x: number, w: number, u: number, F: any)
	local y, size = LOOK.strip_y * u, 30 * u
	P.button("btn_lb", x, y, size, F.small)
	P.button("btn_rb", x + w, y, size, F.small, true)
	local tab = Lang.upper(strip.tab)
	local tw, th = P.measure(tab, F.row)
	text(x + (w - tw) / 2, y + (size - th) / 2, tab, WHITE[1], WHITE[2], WHITE[3], 1, F.row)
	if strip.colors then
		local step, top, h = w / #strip.colors, y + 46 * u, 30 * u
		for i, q in strip.colors do
			local cx = x + step * (i - 1)
			if i == strip.at then P.rect(cx - 3 * u, top - 7 * u, step + 3 * u, h + 14 * u, WHITE[1], WHITE[2], WHITE[3], 1, 0) end
			if q then P.rect(cx, if i == strip.at then top - 4 * u else top, step - 3 * u, if i == strip.at then h + 8 * u else h, q[1], q[2], q[3], 1, 0) end
		end
	end
	local ny = y + 94 * u
	text(LOOK.text_x * u, ny, fit("<  " .. strip.name .. "  >", w - 30 * u, F.row), WHITE[1], WHITE[2], WHITE[3], 1, F.row)
	text(LOOK.text_x * u, ny + 32 * u, strip.right, 0.8, 0.8, 0.82, 1, F.small)
end

local most_drawn = 0
local tight: any = nil -- the message that came on a page with no pieces left for it: other rows' prices wait while it's up
local function draw_all(W: number, H: number, dt: number)
	-- the trip's black, over everything: nothing else is worth its sprites meanwhile
	if Trip.fade.alpha > 0 then
		P.rect(0, 0, W, H, 0, 0, 0, Trip.fade.alpha, 0)
		return
	end
	local F = P.fonts(H)
	local v = Now.view

	if Now.toast then
		local a = math.min(1, Now.toast.t / 0.4)
		local tw, th = P.measure(Now.toast.text, F.row)
		local x, y = (W - tw) / 2, H * 0.08
		P.rect(x - H * 0.015, y - H * 0.008, tw + H * 0.03, th + H * 0.016, NAVY[1], NAVY[2], NAVY[3], 0.9 * a, 4)
		text(x, y, Now.toast.text, 1, 1, 1, a, F.row)
	end

	if not v then return end
	if v.prompt then
		local s = (v.name or "Rafi's Garage") .. "    [" .. T("D-pad right") .. "]"
		local tw, th = P.measure(s, F.row)
		local x, y = (W - tw) / 2, H * 0.86
		P.rect(x - H * 0.02, y - H * 0.01, tw + H * 0.04, th + H * 0.02, 0, 0, 0, 0.7, 4)
		P.rect(x - H * 0.02, y - H * 0.01, H * 0.006, th + H * 0.02, ACCENT[1], ACCENT[2], ACCENT[3], 1, 0)
		text(x, y, s, 1, 1, 1, 1, F.row)
		return
	end

	-- as the game's own mod shops: no box, a dark left side the scene shows through
	local u = H / 1080
	local x, w = LOOK.x * u, LOOK.w * u
	local pad = 12 * u
	P.rect(0, 0, LOOK.solid * u, H, NAVY[1], NAVY[2], NAVY[3], 0.86, 0)
	P.fade(LOOK.solid * u, 0, (LOOK.dark_w - LOOK.solid) * u, H, NAVY[1], NAVY[2], NAVY[3], 0.86)

	local hy = LOOK.head_y * u
	if v.parent then
		text(x, hy, v.parent .. " /", 0.6, 0.6, 0.62, 1, F.title)
		text(x, hy + LOOK.head_step * u, fit(v.title, w * 1.3, F.title), WHITE[1], WHITE[2], WHITE[3], 1, F.title)
	else
		text(x, hy, v.title, WHITE[1], WHITE[2], WHITE[3], 1, F.title)
		if v.sub then text(x, hy + LOOK.head_step * u, fit(v.sub, w * 1.3, F.title), 0.6, 0.6, 0.62, 1, F.title) end
	end
	if v.bank then
		P.money(W, u, v.bank)
	end

	if v.strip then draw_strip(v.strip, x, w, u, F) end
	local y, row_h = (if v.strip then LOOK.strip_y + 164 else LOOK.rows_y) * u, math.min(LOOK.row_h, LOOK.rows_h / math.min(v.shown, #v.rows)) * u
	local line = math.max(1, 1.5 * u)
	local last = math.min(#v.rows, v.top + v.shown - 1)
	-- five rows of very long names: even the smallest chart doesn't fit, so the prices on the other rows wait
	local crowded = false
	if v.panel and P == NATIVE then
		local n = Kit.count() + 11 + Menu.hints(v.level == 1) + Chart.least(v.panel) + (if v.warn then Chart.pieces(v.warn) + 1 else 0)
		for i = v.top, last do
			local r = v.rows[i]
			n += 1 + math.min(Chart.pieces(r.text), 32) + math.min(Chart.pieces(r.right or ""), 22) + (if r.tick then 2 else 0) + (if r.standout then 1 else 0)
		end
		crowded = n > Menu.MOST_PIECES
	end
	for i = v.top, last do
		local row = v.rows[i]
		local sel = i == v.sel
		if sel then
			-- white, going see-through to the right
			P.rect(x, y, w, row_h, WHITE[1], WHITE[2], WHITE[3], 0.6, 0)
			P.rect(x, y, w * 0.45, row_h, WHITE[1], WHITE[2], WHITE[3], 1, 0)
			P.fade(x + w * 0.45, y, w * 0.55, row_h, WHITE[1], WHITE[2], WHITE[3], 1)
		else
			P.rect(x, y + row_h - line, w, line, 1, 1, 1, 0.16, 0)
		end
		if row.standout then
			-- a standout: Vice pink down the row's edge (the Sunshine app frames them the same colour)
			P.rect(x, y, 5 * u, row_h - line, STANDOUT[1], STANDOUT[2], STANDOUT[3], 1, 0)
		end
		local c = if sel then NAVY else WHITE
		local left = LOOK.text_x * u
		local right = if not sel and (crowded or (tight and tight == Now.toast)) then "" else row.right or ""
		if right ~= "" then
			right = fit(right, w * 0.42, F.small)
			local _, sh = P.measure(right, F.small)
			text_right(x + w - pad, y + (row_h - sh) / 2, right, c[1], c[2], c[3], if sel then 1 else 0.75, F.small)
		end
		if row.tick then
			-- the part on the car now
			P.tick(left, y + (row_h - 24 * u) / 2, 24 * u)
			left += 34 * u
		end
		if row.swatch then
			-- what the color looks like, beside its name
			local q = row.swatch
			P.rect(left, y + (row_h - 24 * u) / 2, 44 * u, 24 * u, q[1], q[2], q[3], 1, 0)
			left += 56 * u
		end
		local _, rh = P.measure(row.text, F.row)
		if row.standout and not sel then c = STANDOUT end
		local room = x + w - left - pad * 2 - (if right ~= "" then P.measure(right, F.small) else 0)
		text(left, y + (row_h - rh) / 2, fit(row.text, room, F.row), c[1], c[2], c[3], 1, F.row)
		y += row_h
	end
	if #v.rows > v.shown then
		-- more above / below
		local h = 5 * u
		y += 8 * u
		P.rect(x, y, w, h, 1, 1, 1, 0.12, 0)
		local bar = math.max(w * v.shown / #v.rows, w * 0.06)
		P.rect(x + (w - bar) * (v.top - 1) / math.max(1, #v.rows - v.shown), y, bar, h, 1, 1, 1, 0.55, 0)
		y += h
	end
	y += LOOK.foot_pad * u
	text(LOOK.text_x * u, y, string.format("%d / %d", v.sel, #v.rows), 0.8, 0.8, 0.82, 1, F.row)
	local _, count_h = P.measure("0", F.row)
	y += count_h + LOOK.foot_pad * u

	-- short of pieces while a message is up: the hints wait, not the chart's header
	if not (Now.toast and v.panel and P == NATIVE and Kit.count() + Menu.hints(true) + Chart.needs(v.panel) > Menu.MOST_PIECES) then P.keys(W, H, pad) end
	-- after the rows and the hints, in what's left of the pieces, less what the notice needs (it waits while a message is up)
	-- (beside the chart only a warning is worth its letters, and the first page's "Not registered")
	local foot: string? = v.warn or (if not v.keeps then T("Not registered: look all you like, Sunshine cars keep parts.")
		elseif v.panel then nil else T("Registered: Rafi's work stays on this car."))
	if v.panel and not v.warn and v.level ~= 1 then foot = nil end
	if Now.toast and P ~= OVERLAY then foot = nil end
	if v.panel and P == NATIVE then Chart.draw(v.panel, Menu.MOST_PIECES - Kit.count() - (if foot then Chart.pieces(foot) + 1 else 0), dt) end
	if Now.toast and P == NATIVE and Kit.count() > Menu.MOST_PIECES then tight = Now.toast end

	-- a message is up: its letters come out of the same 400 (358 seen on a full page, 2026-12-23), so the notice waits
	if not foot then return end
	-- (nor on a page too full for it: other languages have longer words)
	if v.panel and P == NATIVE and Kit.count() + 1 + Chart.pieces(foot) > Menu.MOST_PIECES then return end
	-- the notice under the list: whether this car keeps what it gets, or a warning
	P.rect(x, y, w, line, 1, 1, 1, 0.16, 0)
	y += LOOK.foot_pad * u
	local _, fh = P.measure(foot, F.small)
	for i, l in wrap(foot, w - pad * 2, F.small) do
		text(LOOK.text_x * u, y + (i - 1) * fh * 1.15, l, 0.85, 0.85, 0.87, 1, F.small)
	end
end

-- Every letter of the menu the game's font may not have, asked for in one go, from 60 m off. Page by page VISE makes its picture of them
-- again each time and moves nearly all of them; after a few times the game went on showing an old one, sliced characters (Linux issue 10,
-- on Darner too, 2027-01-01).
local letters_for: string? = nil
local function ask_letters(font: string)
	local want = Lang.code .. " " .. font
	if letters_for == want then return end
	letters_for = want
	local all = Letters[Lang.code]
	if all and type(Kit.need_text) == "function" then Kit.need_text(all) end -- (not in a VISE from before 1.0)
end

local kit_font: string? = nil
local native_failed = false
function Draw.draw_native(dt: number)
	if not Now.shop then BUCKME.release() end
	if ext_sync(dt) then return end
	if not NATIVE or native_failed then return end
	if not (Now.view or Now.toast or Now.shop or Now.near_bay or Trip.fade.alpha > 0) then return end
	local ok, err = pcall(function()
		Kit.begin_frame(dt)
		if Kit.backend() ~= "game" then return end
		local font = Kit.font_source()
		if font ~= kit_font then
			-- the kit's own font until the game's is read: other widths
			kit_font = font
			forget_cuts()
			wrapped.s = ""
		end
		ask_letters(font)
		P = NATIVE
		draw_all(Kit.width(), Kit.height(), dt)
		if Kit.count() > math.max(most_drawn, 330) then
			most_drawn = Kit.count()
			Now.say(string.format("the menu drew %d of the %d pieces it may%s", most_drawn, Menu.MOST_PIECES, if Now.view and Now.view.panel then ", with the performance panel" else ""))
		end
		Kit.end_frame()
	end)
	if not ok then
		native_failed = true
		base_paint_ready = function() return false end
		base_paint_starting = base_paint_ready
		Now.say("drawing in the game failed, on to the overlay: " .. tostring(err))
		if Now.shop and Now.since_draw >= Now.NO_DRAW_S then pcall(Visit.close, "nothing to draw with") end
	end
end

vise.ui.on_hud(function()
	local W, H = vise.ui.viewport_size()
	if not W or W <= 0 then return end
	Now.since_draw = 0
	if Now.paint_ready() then return end -- the game draws it
	P = OVERLAY
	draw_all(W, H, 0)
end)

return Draw
