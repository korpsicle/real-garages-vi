-- Real Garages VI: Rafi's menu: its pages, the buttons, buying.

local G = require("real_garages_game")
local Buttons = require("real_garages_buttons")
local Input = require("real_garages_input")
local Plates = require("real_garages_plates")
local Now = require("real_garages_shop_now")
local Names = require("real_garages_shop_names")
local Sunshine = require("real_garages_shop_sunshine")
local Parts = require("real_garages_shop_parts")
local Paint = require("real_garages_shop_paint")
local Light = require("real_garages_shop_light")
local Camera = require("real_garages_shop_camera")
local Presets = require("real_garages_shop_presets")
local Slots = require("real_garages_shop_slots")
local Restore = require("real_garages_shop_restore")
local Respray = require("real_garages_respray")
local PaintShop = require("real_garages_shop_paintshop")
local Prices = require("real_garages_shop_prices")
local Trip = require("real_garages_shop_trip")
local Visit = require("real_garages_shop_visit")
local Swap = require("real_garages_shop_swap")
local Perf = require("real_garages_shop_perf")
local Chart = require("real_garages_shop_chart")
local PlatePage = require("real_garages_shop_plate")
local Sections = require("real_garages_shop_sections")
local Panels = require("real_garages_shop_panels")
local Wraps = require("real_garages_shop_wraps")
local Livery = require("real_garages_shop_livery")
local Lang = require("real_garages_lang")
local T = Lang.t

local Menu = {}

local PREVIEW_DELAY_S = 0.12 -- a part goes on the car once the highlight rests this long (scrolling stays smooth)
local ROTATE_DEG_S, PITCH_DEG_S, ZOOM_M_S = 110, 55, 4.0
local REDRAW_S = 0.7 -- after Stock on a page of wheel sizes: the last part is off by then
local LENS_DEG_S = 30 -- zooming from inside the car
local PITCH_MIN, PITCH_MAX = 3, 65 -- degrees above the car
Menu.MOST_PIECES = 390 -- the game draws 400 script sprites a frame, and every letter is one; the kit keeps to 360 unless told
-- What the hints take at most (_shop_draw): 26 for the buttons and their letters; on the first page also the bar while B is held (in English 51 and 44).
function Menu.hints(first: boolean): number
	local n = 26 + (if first then 1 else 0)
	for _, word in { "Select", if first then "Hold to exit" else "Back", "Turn", "Zoom" } do n += Chart.pieces(T(word)) end
	return n
end
local ROWS_SHOWN, ROWS_FEWEST = 8, 5
-- a page of parts longer than this only has the rows near the highlight made: some have 1,700, and all of them twice a frame
-- would be past the steps VISE allows
local LONG_PAGE, NEAR = 60, 20
local BLANK: Now.Row = { text = "" }
local ROWS_SERVICES = 13 -- all Rafi's Services can have: none of them under the fold (user, 2026-12-25). More than 12 rows are drawn closer

-- The performance chart: only when the game draws the menu (VISE's drawing kit).
-- (not on the paint pages: paint changes no number, and the chart left 5 of their rows)
local function panel_of(s: any): any
	if s.level == 6 or s.level == PlatePage.LEVEL or s.level == Livery.LEVEL or ((s.level == 2 or s.level == 3 or s.level == Sections.KINDS) and (s.group == PaintShop.GROUP or s.group == PaintShop.REST)) then return nil end
	return if Now.paint_ready() then Perf.panel(s) else nil
end

-- How many rows fit beside the chart: as many as leave room for it, the hints and the notice wherever the page is
-- scrolled to. Worked out once a page: some have hundreds of rows.
local function rows_that_fit(s: any, rows: { Now.Row }, crumb: string, panel: any, foot: string): number
	-- (no chart there, but the letters are counted all the same)
	local services = s.level == 6 and s.pages[#s.pages].id == "restore"
	local mixing = Livery.mixing(s)
	if not panel and not services and not mixing then return ROWS_SHOWN end
	if s.level == 3 and #rows > LONG_PAGE then return ROWS_FEWEST end
	local most_rows, fewest = if services then ROWS_SERVICES elseif mixing then 6 else ROWS_SHOWN, if services then ROWS_SHOWN elseif mixing then 3 else ROWS_FEWEST
	local key = string.format("%d|%s|%s|%d|%d|%d", s.level, crumb, tostring(s.ver), #rows, #foot, s.bought)
	if s.rows_key == key then return s.rows_fit end
	local cost = {}
	for i, r in rows do
		local right = if s.level == 2 then "" else r.right or "" -- (there only the highlighted row has it: 22, below)
		cost[i] = 1 + math.min(Chart.pieces(r.text), 32) + math.min(Chart.pieces(right), 22) + (if r.tick then 2 else 0) + (if r.standout then 1 else 0)
	end
	-- the dark side 2, the highlight 2, the scroll bar 2, the count 7, the balance's icon 1; the first page's hints are 7 longer
	local room = Menu.MOST_PIECES - 14 - Menu.hints(s.level == 1) - (if panel then Chart.most(panel, s.level == 3 or s.level == 5) else Chart.pieces(s.bank or "$1,000,000")) - Chart.pieces(crumb) - (if string.find(crumb, "  >  ", 1, true) then 0 else Chart.pieces(s.place or "Rafi's Garage")) - Chart.pieces(s.bank or "$1,000,000") - Chart.pieces(foot)
		- (if foot ~= "" then 1 else 0) -- (the strip behind the notice)
		- (if s.level == 2 then 22 else 0) - (if mixing then Livery.STRIP_PIECES else 0)
	local fit = fewest
	for n = most_rows, fewest + 1, -1 do
		local sum, most = 0, 0
		for i, k in cost do
			sum += k - (if i > n then cost[i - n] else 0)
			most = math.max(most, sum)
		end
		if most <= room then fit = n; break end
	end
	s.rows_key, s.rows_fit = key, fit
	if fit < 6 and fit < #rows then Now.say(string.format("%s: %d of %d rows fit beside the chart", crumb, fit, #rows)) end
	return fit
end

-- The menu --------------------------------------------------------------------------------------------------------
-- The first page: Rafi's Services on top (user, 2026-12-25), Register with Sunshine for a car that isn't (with the tracker taken
-- out as part of it), then the part groups and Leave Rafi's. His services: (Remove Tracker when the car has one, Repair Vehicle only when it's hurt: a sound car can't
-- be paid for again and again; all that restores it, Back to Factory Look too).
type Root = { kind: string, group: string? }
local function name_of(slot: any): string return if slot.hash == Wraps.SLOT then T(Livery.STUDIO) else Lang.name(slot.name) end
local function root_of(s: any): { Root }
	local out: { Root } = { { kind = "group", group = Restore.GROUP } }
	if not s.keeps and s.reg and s.reg.fee then table.insert(out, { kind = "register" }) end
	if #s.presets > 0 then table.insert(out, { kind = "presets" }) end
	for _, g in s.groups do table.insert(out, { kind = "group", group = g }) end
	table.insert(out, { kind = "leave" })
	return out
end

-- What the first page depends on, asked twice a second: is there a tracker on it, is it hurt.
local function check_car(s: any)
	local was = #root_of(s)
	local trk = #G.trackers_on(s.car) > 0
	-- a model's preset looks (and kits) can fit a tracker (2026-12-20, a Comet 88): on a car that came in without one,
	-- or that Rafi took it out of, it comes straight off again. A car's own tracker stays until it's paid for.
	if trk and s.clean then
		Parts.strip_tracker(s)
		trk = false
		if not s.strip_said then s.strip_said = true; Now.say("a preset fitted a tracker: taken off again") end
	end
	s.tracker = trk
	local e, b = G.health(s.car)
	s.damaged = e ~= nil and ((e :: number) < 100 or (b :: number) < 100)
	local n = #root_of(s)
	if n ~= was and s.level == 1 then
		-- keep the highlight on the same row when Remove Tracker or Repair Vehicle comes or goes above it
		s.sel[1] = math.clamp(s.sel[1], 1, n)
		if s.top[1] > s.sel[1] then s.top[1] = s.sel[1] end
	end
end

-- under the Presets list: a preset takes armour off (Animus, 2026-12-22), and its price stays on the book
local PRESET_WARN = "A preset is a whole build: paint, parts and livery. It can replace parts you've bought, and takes armor and bulletproof tires and glass off. "
	.. "Back to Factory Look still pays you back for them."

local PRESET_WARN_SHORT = "A whole build: paint, parts, livery. Armor comes off." -- beside the panel: letters are counted

-- What a press on this row would do to a boat's scuba gear, when that takes it off (it may be Sunshine's: Rafi can't pay that back). Said
-- first, and done on a second press (user, 2026-12-28: a load bought took the gear off without a word).
local function gear_warning(s: any, service: string?, item: number?): string?
	if s.level == 3 and s.slot.hash == Slots.NO_WHEELS and s.keeps and item ~= nil and item ~= 0 and item ~= s.slot.original then
		return T("Rafi: that takes your wheels off. Not recommended! Press again if you're sure.")
	end
	if not s.keeps then return nil end
	-- a finished livery, or none, leaves no place for a design that was paid for
	if s.level == 3 and s.slot.hash == Wraps.SLOT and not s.pair and item ~= nil and item ~= s.slot.original and Livery.has_design(s) then
		return T("Rafi: that takes your livery's design off. Press again if you're sure.")
	end
	if s.level == 3 then
		if item == nil or not Slots.scuba[s.slot.original] or Slots.scuba[item] then return nil end
		return T("Rafi: that takes your scuba gear off. Press again if you're sure.")
	end
	if (s.level == 5 or service == "factory") and Slots.has_scuba(s.base) then
		return T("Rafi: that can take your scuba gear off. Press again if you're sure.")
	end
	return nil
end

-- the parts on the page: all of the slot's, or the family of colors that was picked
local function list_of(s: any): { number } return s.only or s.slot.parts end
-- whether the page starts with Stock (a livery with its colors doesn't: taking it off is a row of its own)
local function stock_rows(s: any): number return if s.slot.no_stock or s.pair then 0 else 1 end

local function rows_of(s: any): ({ Now.Row }, string, string?)
	local rows: { Now.Row } = {}
	if s.level == 1 then
		for _, e in root_of(s) do
			if e.kind == "group" and e.group == Restore.GROUP then
				table.insert(rows, { text = T(e.group), right = if s.tracker then T("TRACKER") elseif s.damaged then T("DAMAGED") elseif PaintShop.resprayed(s) then T("CHEAP PAINT") else nil })
			elseif e.kind == "group" then
				table.insert(rows, { text = T(e.group), right = if e.group == PaintShop.GROUP then nil else tostring(#s.by_group[e.group] + (if e.group == PlatePage.GROUP and s.keeps and not s.game then 1 else 0)) })
			elseif e.kind == "register" then
				table.insert(rows, { text = T(if s.tracker then "Remove Tracker & Register" else "Register with Sunshine"),
					right = Prices.tag(s.reg.fee + (if s.tracker then Prices.tracker_price(s) else 0)) })
			elseif e.kind == "presets" then
				table.insert(rows, { text = T("Presets"), right = tostring(#s.presets) })
			else table.insert(rows, { text = T("Leave Rafi's") }) end
		end
		return rows, s.title
	elseif s.level == 4 then
		-- where Marv keeps it: your lots, nearest first
		for _, l in s.reg.lots do
			table.insert(rows, { text = l.name, right = Lang.upper(if l.slot then l.space else l.why or T("full")) })
		end
		return rows, T("Register") .. "  >  " .. T("Keep it at")
	elseif s.level == 6 then
		return PaintShop.rows(s)
	elseif s.level == PlatePage.LEVEL then
		return PlatePage.rows(s)
	elseif s.level == 5 then
		for _, p in s.presets do
			table.insert(rows, { text = Lang.name(p.label), standout = p.standout, tick = p.hash == s.ver,
				right = if p.hash == s.ver then T("OWNED") elseif Swap.needs_new_car(s, p) then (if (Swap.SWAP_READY or s.dev) then T(if p.armed then "NEW, ARMED" elseif s.flies then "NEW" else "NEW CAR") .. "  " .. Prices.tag(Prices.build_price(s, p)) else T("NOT YET")) elseif Presets.preset_wont[p.hash] then T("WON'T FIT")
					else Prices.tag(Prices.preset_price(s, p)) })
		end
		return rows, T("Presets")
	elseif s.level == Livery.LEVEL then
		return Livery.rows(s)
	elseif s.level == Sections.LEVEL then
		for _, e in Sections.split(s) or {} do table.insert(rows, { text = T(e.name), right = tostring(#e.slots) }) end
		return rows, T(s.group)
	elseif s.level == Sections.KINDS then
		-- the menu with the rim that's on says which one that is
		for _, k in s.kinds do
			table.insert(rows, { text = T(k.name), right = if k.has[s.slot.original] then Names.show(s.slot.original) elseif s.tire_brand and k.name == s.tire_brand then T("YOUR TIRES")
				else tostring(if k.sub and not k.wrap then #k.sub else #k.parts) })
		end
		return rows, if s.kinds_up then name_of(s.slot) .. "  >  " .. T(s.kinds_up.name) else (if s.slot.hash == Wraps.SLOT then T("Paint Shop") else T(s.section or s.group)) .. "  >  " .. name_of(s.slot)
	elseif s.level == 2 then
		if PlatePage.on(s) then table.insert(rows, PlatePage.row(s)) end
		for _, slot in Sections.slots(s) do
			local cur = slot.on
			table.insert(rows, { text = Lang.name(slot.name), standout = Sections.KITS[slot.hash] ~= nil, right = if cur ~= 0 then Names.show(cur) elseif Slots.shut(s.car, slot) then T("LOCKED") else T(slot.stock or "Stock") })
		end
		return rows, if s.section then T(s.group) .. "  >  " .. T(s.section) else T(s.group)
	end
	if Livery.mixing(s) then return Livery.mix_rows(s) end
	local slot: Parts.Slot = s.slot
	local list, off = list_of(s), stock_rows(s)
	local from, to = 1, #list
	if #list > LONG_PAGE then
		rows = table.create(#list + off, BLANK)
		from, to = math.max(1, s.sel[3] - off - NEAR), math.min(#list, s.sel[3] - off + NEAR)
	end
	if off == 1 then rows[1] = { text = T(slot.stock or "Stock"), right = T("FREE"), tick = slot.original == 0 } end
	for i = from, to do
		local p = list[i]
		if s.pair then
			local on = Livery.owned(s, p)
			rows[i + off] = { text = Names.show(p), swatch = Slots.swatch(p), tick = on,
				right = if on then T("OWNED") elseif Livery.refused(s, p) then T("WON'T FIT") else Prices.tag(Livery.price(s, p)) }
			continue
		end
		rows[i + off] = { text = Names.show(p), swatch = Slots.swatch(p),
			right = if slot.original == p then T("OWNED") elseif Slots.won_t_fit[p] then T("WON'T FIT")
				else Prices.tag(Prices.price_of(s, slot, if s.only then table.find(slot.parts, p) or 1 else i)), -- (its place on the whole page: what it's charged by)
			tick = slot.original == p }
	end
	return rows, s.crumb or (T(s.section or s.group) .. "  >  " .. Lang.name(slot.name))
end

local function item_at(s: any, row: number): number
	if Livery.mixing(s) then return Livery.color(s) end
	local list = list_of(s)
	if stock_rows(s) == 0 then return list[row] or 0 end
	if row <= 1 then return 0 end
	return list[row - 1] or 0
end

local function enter_level(s: any, level: number)
	s.level = level
	if Livery.mixing(s) then
		s.shown, s.preview_item, s.preview_t = false, nil, PREVIEW_DELAY_S
		s.sel[3], s.top[3] = s.pair.at, math.max(1, s.pair.at - 2)
	elseif level == 3 then
		-- start on the part that's on now
		local cur = s.slot.on
		local p1 = s.slot.parts[1]
		Now.say(string.format("%s (%08X): came in with %08X, now %08X; the game files its first part %08X under %08X",
			s.slot.name, s.slot.hash, s.slot.original, cur, p1 or 0, if p1 then G.slot_of_part(p1) else 0))
		local off = stock_rows(s)
		local row = 1
		for i, p in list_of(s) do if p == cur then row = i + off end end
		if s.only and cur ~= 0 and row == 1 then row = 1 + off end -- (not on Stock: that would take off what's on)
		s.shown = false -- nothing previewed in this slot yet
		s.sel[3], s.top[3] = row, math.max(1, row - 2)
		-- a family of colors without the one that's on: the first is shown at once
		s.preview_item, s.preview_t = nil, if s.pair or (s.only and not table.find(s.only, cur)) then PREVIEW_DELAY_S else 0
	end
end

-- The menus of the page that's open, on the one with the part that's on.
local function open_kinds(s: any, kinds: any)
	s.kinds = kinds
	local row = Sections.kind_of(kinds, s.slot.on, s.tire_brand)
	s.sel[Sections.KINDS], s.top[Sections.KINDS] = row, math.max(1, row - 2)
	s.level = Sections.KINDS
end

-- The Livery Studio. again: coming back from the designs, on their row.
local function open_studio(s: any, again: boolean?)
	local kinds, at = Livery.studio(s, s.slot)
	open_kinds(s, kinds)
	if again then at = 1 end
	if at then s.sel[Sections.KINDS], s.top[Sections.KINDS] = at, 1 end
end

-- What the highlight would put on: a part of the page's slot, or a panel in the paint shop.
local function aim_of(s: any): (Parts.Slot?, number)
	if s.level == 3 then return s.slot, item_at(s, s.sel[3]) end
	if s.level == 6 then return PaintShop.aim(s) end
	if s.level == PlatePage.LEVEL then return PlatePage.look(), 0 end
	if s.level == Sections.KINDS then return s.slot, 0 end -- (the camera stays at the wheel)
	return nil, 0
end

local function buy(s: any, slot: Parts.Slot, item: number, price: number, done: string?)
	local paid, why, cash = true, nil, 0
	if item ~= slot.original and s.keeps and price > 0 and not Slots.won_t_fit[item] then paid, why, cash = Prices.pay_for_work(s, price) end
	if Slots.won_t_fit[item] then
		Now.note(T("Rafi: that one won't go on this vehicle."))
	elseif item == slot.original then
		Now.note(T("Already on."))
	elseif not s.keeps then
		Now.note(T("Register this car with Sunshine to keep parts."))
	elseif not paid then
		Now.note(why or T("That didn't go through."))
	else
		-- one that waited its turn is fitted while you're on another page: that page's slot is put back below (code review, 2026-12-31)
		local page = s.slot
		s.slot = slot
		if price > 0 then Prices.book_add(s, slot.name .. ": " .. Names.part_name(item), price, cash) end
		if slot.hash == Slots.ARMOR[1].slot and item ~= 0 then Sunshine.tell_marv("armor", s.car) end
		if slot.hash == Plates.SLOT then
			s.plate_was = nil
			if item ~= 0 then PlatePage.drop(s) end
		end
		s.touched[slot.hash] = slot
		if s.preview_t > 0 or Parts.settling() then
			-- bought before it was shown: what the last one brought along isn't part of the deal. It goes on when that's off
			s.preview_t = 0
			Parts.fit_later(s, slot, item)
		else
			Parts.set_part(s.car, slot, item)
		end
		s.redraw = if item == 0 and slot.redraw then { part = Slots.redraw_part(s, slot), t = REDRAW_S } else nil
		slot.original, slot.on = item, item
		s.bought_slot = slot
		s.bought += 1
		s.kit_dirty = false
		s.slot = page
		s.base_t = if slot.paint or done then 0.4 else 1.0 -- what's on the car a moment from now is the new "came in with"
		Now.note(done or (if item == 0 then T("Back to stock.") else T("{part} fitted.", { part = Names.show(item) })))
		Now.say(string.format("bought %s: %s", slot.name, if item == 0 then "stock" else Names.part_name(item)))
	end
end

-- Takes a cheap respray off: the car's real paint is part of its own again, and it's put right the way an undone preview is.
local function restore_paint(s: any)
	if not PaintShop.resprayed(s) then return end
	local price = Prices.price_of(s, PaintShop.OLD_PAINT, 1)
	local paid, why, cash = Prices.pay_for_work(s, price)
	if not paid then Now.note(why or T("That didn't go through.")); return end
	local items = {}
	for x in s.base do table.insert(items, x) end
	local base, color = {}, nil
	for _, x in Respray.without(items, s.old_paint, G.slot_of_part) do
		base[x] = true
		if G.slot_of_part(x) == 0xFDB508CB then color = Names.part_name(x) end
	end
	Prices.book_add(s, "Restore Paint: " .. (color or "its own"), price, cash)
	s.base, s.old_paint = base, nil
	s.preview_t, s.fit_check = 0, nil
	s.bought += 1
	s.bought_slot = nil
	Parts.settle(s)
	s.base_t = 0.4 -- (counted once it's all on: then every page says what's on again)
	Now.note(T("Rafi: your own paint's back."))
	Now.say("restored the paint under a cheap respray: " .. (color or "?"))
end

local function move(s: any, dir: number, n: number)
	s.want = nil
	if s.pair then s.pair.want = nil end
	local i = s.sel[s.level] + dir
	if i < 1 then i = n elseif i > n then i = 1 end
	s.sel[s.level] = i
	if Livery.mixing(s) then s.pair.at = i end
	if i < s.top[s.level] then s.top[s.level] = i end
	local shown = s.rows_shown or ROWS_SHOWN
	if i >= s.top[s.level] + shown then s.top[s.level] = i - shown + 1 end
	if s.level == 3 then s.preview_t = if Parts.is_kit(s.slot) then 0.45 else PREVIEW_DELAY_S end
	if s.level == 5 then s.preview_t = 0.45 end
	if s.level == 6 then s.preview_t = PREVIEW_DELAY_S end
end

function Menu.pressed(pad: string, vk: number): boolean
	return vise.input.pad_just_pressed(pad) or vise.input.just_pressed(vk)
end

-- The menu's buttons, read as the phone app reads its own (real_garages_input). Not Esc: the game's pause menu takes it here.
local MENU_BUTTONS = {}
local BACK: any = nil
Menu.HOLD_EXIT_S = 0.9
Menu.BANK_HIDE_S = 6.0 -- our balance is off this long after a payment or a refund
for _, b in Buttons.LIST do
	if b.id == "up" or b.id == "down" or b.id == "left" or b.id == "right" or b.id == "a" then
		table.insert(MENU_BUTTONS, b)
	elseif b.id == "b" then
		local back = table.clone(b)
		back.keys = { 0x08 }
		BACK = back
		table.insert(MENU_BUTTONS, back)
	end
end
-- on a design's page (LB, RB and Y; Q, E and Y)
table.insert(MENU_BUTTONS, { id = "lb", pad = "LB", keys = { 0x51 }, repeats = false, actions = { 0xCBD5B26E, 0xE885EF16 } })
table.insert(MENU_BUTTONS, { id = "rb", pad = "RB", keys = { 0x45 }, repeats = false, actions = { 0x110AD1D2, 0x17BEC168 } })
table.insert(MENU_BUTTONS, { id = "y", pad = "Y", keys = { 0x59 }, repeats = false, actions = { 0x7C0162C0 } })
-- never blocked again by the reader: block_controls does it right after the read
local menu_held = Input.reader(G.N, Now.TAG, function() return false end)

-- Leaving: black, the shop closes (the car goes back to the door), and the screen comes back.
local function leave()
	if not Now.shop then return end
	if Now.shop.door then
		Now.shop.leaving = true
		local car, door = Now.shop.car, Now.shop.door
		Trip.fade_then(function() Visit.close("left") end, Trip.TRIP_HOLD_S, function()
			if G.exists(car) then Trip.put_car(car, door, false) end
		end)
	else
		Visit.close("left")
	end
end

function Menu.tick_shop(dt: number)
	local s = Now.shop
	if not G.exists(s.car) or G.current_vehicle() ~= s.car then
		Visit.close("left the car")
		return
	end
	-- the pause menu's buttons aren't ours: A there would pick, or buy, here. What is held on coming back is no press.
	local pok, paused = pcall(G.N, "MISC::_GET_PAUSE_STATE_FLAGS", "->b")
	paused = pok and paused == true
	if paused ~= (s.paused or false) then
		s.paused = paused
		Now.say(if paused then "paused" else "back from the pause")
	end
	if paused then
		if s.rev then Camera.Rev.throttle(s.car, 0, 1) end
		s.buttons, s.back_t = nil, nil
		return
	end
	local got: { [string]: boolean } = {}
	if not s.buttons then
		s.buttons = Buttons.new(MENU_BUTTONS)
		s.again = Buttons.spot()
		s.buttons:reset(menu_held) -- what is held as the shop opens is no press
	elseif not s.leaving then
		for _, press in s.buttons:step(vise.time.clock(), menu_held) do got[press.b] = true end
	end
	Light.block_controls()
	if s.leaving then return end
	local fok, ferr = pcall(G.refit.tick, dt)
	if not fok then Now.say("refit failed: " .. tostring(ferr)); pcall(G.refit.flush) end
	if G.refit.busy(s.car) or s.factory_t or Now.swap then got = {}; s.back_t = nil end -- a second and a half after a repair: parts are off, so no buying or leaving; nor while a fresh car is coming (paid twice)
	-- B held drives out from any page, as in the game's shops; a tap is still one page back. Not while a build is settling.
	if got.b then s.back_t = 0 end
	if s.back_t then
		s.back_t = if menu_held(BACK) then s.back_t + dt else nil
		if s.back_t and s.back_t >= Menu.HOLD_EXIT_S and not s.preset_settle then
			s.back_t = nil
			leave()
			return
		end
	end
	s.check_t -= dt
	if s.check_t <= 0 then
		s.check_t = Now.INFO_EVERY_S
		check_car(s)
		local bok, bank = pcall(G.bank)
		local shown = if bok and type(bank) == "number" and bank >= 0 then Prices.money(bank) else nil
		if s.bank and shown and shown ~= s.bank then s.bank_hide = Menu.BANK_HIDE_S end
		s.bank = shown
	end
	-- money moved: the game brings up its own display in the same corner, and two on top of each other can't be read (user,
	-- 2026-12-23). Ours makes way for it.
	if s.payments ~= G.payments then
		if s.payments then s.bank_hide = Menu.BANK_HIDE_S end
		s.payments = G.payments
	end
	s.bank_hide = math.max(0, (s.bank_hide or 0) - dt)
	pcall(G.N, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", s.car, true)
	Parts.run_sweeps(s.car, s.touched, dt)
	Perf.tick(s, dt)

	-- camera: right stick turns and tilts, triggers zoom (keyboard: arrows turn, PageUp/PageDown zoom)
	local rx, ry = vise.input.pad_axis("RX"), vise.input.pad_axis("RY")
	if s.level == PlatePage.LEVEL or Livery.mixing(s) or (s.level == 3 and #list_of(s) > LONG_PAGE) then -- (the arrow keys go through the page there)
	elseif vise.input.is_key_down(0x25) then rx = -1 elseif vise.input.is_key_down(0x27) then rx = 1 end
	if s.inside then
		Camera.Inside.move(s, rx * ROTATE_DEG_S * dt, ry * PITCH_DEG_S * dt, 0)
	else
		if math.abs(rx) > 0.2 or math.abs(ry) > 0.2 then s.yaw_to, s.pitch_to = nil, nil end
		s.yaw -= rx * ROTATE_DEG_S * dt
		s.pitch = math.clamp(s.pitch - ry * PITCH_DEG_S * dt, PITCH_MIN, PITCH_MAX)
	end
	local browsing: Parts.Slot? = (aim_of(s))
	if browsing ~= s.browsing then
		s.browsing = browsing
		Camera.page(s, browsing)
	end
	Light.Night.tick(s, dt)
	local lit, why_not = pcall(Light.LAMPS.draw, s)
	if not lit and not Light.LAMPS.told then
		Light.LAMPS.told = true
		Now.say("the lamps failed: " .. tostring(why_not))
	end
	-- the triggers zoom (on the engine's pages the right one revs), and the game still takes them as throttle and brake (player control off doesn't stop that): the
	-- car is held still while one is pressed, and left to sit on its own weight otherwise
	local lt, rt = vise.input.pad_axis("LT"), vise.input.pad_axis("RT")
	if s.rev then
		if vise.input.is_key_down(0x57) then rt = 1 end -- W
		Camera.Rev.throttle(s.car, if rt > 0.05 then rt else 0, 1)
		lt, rt = 0, 0
	end
	local pinned = lt > 0.05 or rt > 0.05
	if pinned ~= (s.pinned or false) then
		s.pinned = pinned
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", s.car, pinned)
	end
	-- (paint, plates and lights don't change how it sits)
	Parts.tick_nudge(s, dt, s.leaving or s.level == 6 or s.level == PlatePage.LEVEL or (s.level == 3 and (s.group == PaintShop.GROUP or s.group == PaintShop.REST
		or s.group == "Lights" or s.group == "Plates")))
	if Parts.tick_bought(s, dt) and (s.level == 3 or s.level == 6) then s.preview_t = PREVIEW_DELAY_S end -- then what the highlight is on now
	local zoom = rt - lt
	if vise.input.is_key_down(0x21) then zoom = 1 elseif vise.input.is_key_down(0x22) then zoom = -1 end
	if s.inside then
		Camera.Inside.move(s, 0, 0, zoom * LENS_DEG_S * dt)
	else
		s.dist = math.clamp(s.dist - zoom * ZOOM_M_S * dt, if s.look then 1.4 else s.min_d, s.max_d)
	end
	Camera.cam_place(s, false)

	-- menu: d-pad (or keyboard up/down) moves, held repeats; A / Enter picks; B / Backspace goes back; or whatever the player bound
	Livery.tick(s)
	if s.later then
		-- a page of thousands: filled last frame, sorted in this one (the steps VISE allows a frame)
		local go = s.later
		s.later, got = nil, {}
		go()
	end
	local rows = rows_of(s)
	local n = #rows
	if s.level == 6 and s.sel[6] > n then s.sel[6] = n; s.top[6] = math.min(s.top[6], n) end -- a job that's done is off the list
	local dir = if got.up then -1 elseif got.down then 1 else 0
	PlatePage.tick(s, dt)
	if s.level == PlatePage.LEVEL then PlatePage.press(s, got) elseif dir ~= 0 then move(s, dir, n) end
	if Livery.mixing(s) then
		if dir ~= 0 then -- the style, above
		elseif got.lb or got.rb then Livery.turn(s, if got.lb then -1 else 1, PREVIEW_DELAY_S)
		elseif got.left or got.right then Livery.step(s, if got.left then -1 else 1, PREVIEW_DELAY_S)
		elseif got.y then Livery.shade(s, PREVIEW_DELAY_S) end
	elseif dir == 0 and s.level == 3 and n > LONG_PAGE and (got.left or got.right) then
		local at = s.sel[3]
		move(s, math.clamp(at + (if got.left then -10 else 10), 1, n) - at, n)
	end

	-- (not while the last part is still coming off, or what was bought still going on: it would be taken for the car's own)
	if (s.level == 3 or s.level == 6) and s.preview_t > 0 and not Parts.settling() and Parts.landed() and not s.base_t and not Parts.ordered(s) and not G.refit.busy(s.car) then
		s.preview_t -= dt
		if s.preview_t <= 0 and Livery.shows(s) then
			s.redraw = nil
			Livery.show(s, item_at(s, s.sel[3]))
		elseif s.preview_t <= 0 then
			local slot, item = aim_of(s)
			if slot then s.touched[slot.hash] = slot; s.slot = slot end
			local extra, gone = {}, {}
			if s.base then extra, gone = Parts.strays(s.car, s.base, slot) end
			if s.kit_dirty or #extra + #gone > 0 then
				-- what the last one brought along comes off first; this one goes on when that's done
				Parts.settle(s, nil, nil, true)
				s.preview_t = 0.01
				item = -1
			end
			if not slot then
				-- nothing to show on this row: what the last one put on is off
				if #extra + #gone == 0 then s.preview_t = 0 end
				item = -1
			end
			if item ~= -1 then
				s.kit_dirty = Parts.is_kit(s.slot) and item ~= s.slot.original
				local before = s.slot.on
				Parts.set_part(s.car, s.slot, item)
				if s.slot.redraw then
					s.redraw = if item == 0 and before ~= 0 then { part = Slots.redraw_part(s, s.slot), t = REDRAW_S } else nil
				elseif item ~= before then
					s.redraw = nil -- (one still due from another page would fit the car's own rims over these)
				end
				if s.slot.hash == Slots.NO_WHEELS and item ~= 0 then s.preset_browsed = true end -- a free repair once its own are back
				s.shown = true
			end
			-- a part from the model's looks may be another kit's: see whether it went on
			if item > 0 and s.slot.extra then s.fit_check = { slot = s.slot, item = item, look = Paint.main(item), t = 0.8 } else s.fit_check = nil end
		end
	end
	if s.level == 5 and s.preview_t > 0 and not s.preset_settle then
		s.preview_t -= dt
		if s.preview_t <= 0 then
			local p = s.presets[s.sel[5]]
			if p and p.hash == s.ver and not s.shown_preset then
				-- the build it already has: nothing to show
			elseif p and p.hash == s.ver and s.kit_dirty then
				s.pv = nil
				Parts.settle(s)
				s.shown_preset = nil
			elseif p and Swap.needs_new_car(s, p) then
				-- another kit's build (Valiant Tempesta: the police kit) is never tried on a car already made: in game
				-- (2026-12-21) it moved the Tempesta onto the police kit, which has none of its body parts, the body
				-- vanished, and no factory look brought it back. It needs a new car (not built yet).
				s.preview_t = 0
			elseif p then
				s.redraw = nil
				Presets.start_preset(s, p)
			end
		end
	end
	Presets.tick_preset(s, dt)
	if s.redraw and not Parts.settling() and Parts.landed() and not s.base_t and not Parts.ordered(s) then
		s.redraw.t -= dt
		if s.redraw.t <= 0 then
			if s.redraw.part then G.add_part(s.car, s.redraw.part) end
			s.redraw = nil
		end
	end
	if s.preset_fix_t and not Parts.settling() then
		s.preset_fix_t -= dt
		if s.preset_fix_t <= 0 then
			s.preset_fix_t = nil
			G.repair(s.car)
			s.check_t = 1.5 -- the game takes a moment to report the new health
			Now.say("presets left: repaired for free")
		end
	end
	if s.preset_settle then
		s.preset_settle -= dt
		if s.preset_settle <= 0 and not s.pv then
			-- a moment after buying a preset: what's on the car now is what it "came in with"
			s.preset_settle = nil
			s.groups, s.by_group = Slots.build_slots(s.car)
			s.touched, s.fits = {}, nil
			s.base, s.kit_dirty, s.shown_preset = Parts.snapshot(s.car), false, nil
			s.built, s.factory_gone = s.base, {} -- all of it belongs to the car now, also what a factory look took off before
			G.repair(s.car) -- a tyreless preset seen before it leaves the car on its rims until repaired
			check_car(s)
			PlatePage.again(s)
			Now.say("preset bought: the car's parts read again, repaired")
		end
	end

	if s.fit_check then
		local fc = s.fit_check
		fc.t -= dt
		if fc.t <= 0 then
			s.fit_check = nil
			local on, came = Parts.went_on(s.car, s.base or {}, fc.slot, fc.look)
			if on and #came > 0 then
				local list = {}
				for i = 1, math.min(#came, 10) do list[i] = string.format("%08X", came[i]) end
				Now.say(string.format("%s (%08X) isn't listed, what it brings is: %s", Names.part_name(fc.item), fc.item, table.concat(list, " ")))
			end
			Parts.tried(s, fc.item, on)
			if not on and fc.slot.on == fc.item then -- (not when it was taken off again meanwhile)
				Slots.won_t_fit[fc.item] = true
				Now.say(string.format("won't fit: %s (%08X)", Names.part_name(fc.item), fc.item))
				local _, aimed = aim_of(s)
				if aimed == fc.item then Now.note(T("Rafi: that one won't go on this vehicle.")) end
			end
		end
	end

	-- a moment after Back to Factory Look: what the game lists now becomes what the car "came in with"
	if s.factory_t then
		s.factory_t -= dt
		if s.factory_t <= 0 then
			s.factory_t = nil
			local after = {}
			s.built = {}
			local n_after, kept_old, new = 0, 0, 0
			for _, x in G.parts_on(s.car) or {} do
				after[x] = true; n_after += 1
				if s.factory_before[x] then kept_old += 1 else new += 1; s.built[x] = true end
			end
			local gone = 0
			for x in s.factory_before do
				if not after[x] then gone += 1; table.insert(s.factory_gone, x) end
			end
			Now.say(string.format("factory look: %d parts before, %d after (%d new, %d still listed, %d gone)",
				s.factory_n, n_after, new, kept_old, gone))
			s.groups, s.by_group = Slots.build_slots(s.car)
			s.touched, s.fits = {}, nil
			s.base, s.kit_dirty = after, false
			check_car(s) -- (a tracker the model's base preset carries comes off there; the car's own stays)
			s.sel[1] = math.min(s.sel[1], #root_of(s))
		end
	end

	if s.dev and s.level == 3 and Menu.pressed("X", 0x4E) then
		pcall(Names.probe_name, item_at(s, s.sel[3]))
	end

	-- a job that's done is off the list and the next one slides under the highlight: a quick second press would buy that
	local on_row = if s.level == 6 then rows[s.sel[6]] else nil
	if Buttons.slid(s.again, string.format("%d %d %d", s.level, if s.pages then #s.pages else 0, s.sel[6] or 0), if on_row then on_row.text else "", dt) then got.a = nil end

	if got.a then
		local on_job = if s.level == 6 then rows[s.sel[6]] else nil
		local gear = gear_warning(s, if on_job then on_job.service else nil, if s.level == 3 then item_at(s, s.sel[3]) else nil)
		local row_key = string.format("%d %d", s.level, s.sel[s.level] or 0)
		if gear and s.sure ~= row_key then
			s.sure = row_key
			Now.note(gear)
			got.a = nil
		end
	end
	if s.sure and s.sure ~= string.format("%d %d", s.level, s.sel[s.level] or 0) then s.sure = nil end -- another row: asked again

	if got.a then
		local entry = if s.level == 1 then root_of(s)[s.sel[1]] else nil
		local job = if s.level == 6 then rows[s.sel[6]] else nil
		local extra = if entry and entry.kind ~= "group" then entry.kind elseif job then job.service else nil
		if s.level == 4 then
			local l = s.reg.lots[s.sel[4]]
			local total = s.reg.fee + (if s.tracker then Prices.tracker_price(s) else 0)
			if not (l and l.slot) then
				local lot = if l then l.name else T("that lot")
				Now.note(if l and l.why and not l.full then T("Marv: {lot} only {why}.", { lot = lot, why = l.why }) else T("Marv: {lot} is full.", { lot = lot }))
			elseif not G.can_pay(total) then
				local _, no = G.can_pay(total)
				Now.note(T("{why} It's {price}.", { why = tostring(no), price = Prices.money(total) }))
			else
				-- one bill for both: two payments in a row, and the bank refuses the second (G.pay)
				local cut = s.tracker == true
				local r = Sunshine.reg_register(s.car, l.id, if cut then Prices.tracker_price(s) else nil)
				if r.ok then
					if cut then
						Parts.strip_tracker(s)
						s.tracker, s.clean = false, true
						Now.say("tracker removed for " .. Prices.money(Prices.tracker_price(s)) .. " (with registration)")
						Sunshine.tell_marv("tracker", s.car)
					end
					local papers = Sunshine.garage(s.car) or {}
					s.keeps, s.reg = true, nil
					s.book_key = Prices.book_key(papers)
					s.level, s.sel[1], s.top[1] = 1, 1, 1
					Now.note(T("Marv: on the books, kept at {lot}, {space}. {price}", { lot = tostring(r.lot), space = tostring(r.space), price = Prices.money(r.fee or 0) })
						.. (if cut then " " .. T("(tracker out: {price})", { price = Prices.money(Prices.tracker_price(s)) }) else ""))
					Now.say(string.format("registered here at %s, %s, for %s", tostring(r.lot), tostring(r.space), Prices.money(r.fee or 0)))
				else
					Now.note(tostring(r.why))
					Now.say("registration here failed: " .. tostring(r.why))
					s.reg = Sunshine.reg_offer(s.car)
					s.level = 1
				end
				check_car(s)
				s.sel[1] = math.clamp(s.sel[1], 1, #root_of(s))
			end
		elseif extra == "register" then
			s.reg = Sunshine.reg_offer(s.car) or s.reg -- spaces may have changed since the car came in
			if not s.reg.ok then
				Now.note(s.reg.why or T("Marv can't take this one."))
			else
				local first = 1
				for i, l in s.reg.lots do if l.slot then first = i; break end end
				s.sel[4], s.top[4] = first, math.max(1, first - ROWS_FEWEST + 1)
				s.level = 4
			end
		elseif extra == "tracker" then
			local paid, why = G.pay(Prices.tracker_price(s))
			if not paid then
				Now.note(why or T("That didn't go through."))
			else
				Parts.strip_tracker(s)
				s.tracker, s.clean = false, true
				Now.note(T("Rafi: tracker's out. Nobody's following this one. {price}", { price = Prices.money(Prices.tracker_price(s)) }))
				Now.say("tracker removed for " .. Prices.money(Prices.tracker_price(s)))
				Sunshine.tell_marv("tracker", s.car)
				check_car(s)
			end
		elseif extra == "repair" then
			check_car(s)
			if not s.damaged then
				Now.note(T("Rafi: nothing to fix on this one."))
			elseif Parts.at_work(s) then
				Now.note(T("Rafi: let me finish this first."))
			else
				local price = Prices.repair_price(s)
				local paid, why = G.pay(price)
				if not paid then
					Now.note(why or T("That didn't go through."))
				else
					G.repair(s.car)
					G.refit.start(s.car)
					s.damaged = false
					Now.note(T("Rafi: good as new. {price}", { price = Prices.money(price) }))
					Now.say("repaired for " .. Prices.money(price))
					s.check_t = 1.5 -- the game takes a moment to report the new health
					Buttons.again(s.again)
				end
			end
		elseif extra == "leave" and s.preset_settle then
			Now.note(T("Rafi: hang on, still putting that build on.")) -- its parts would count as only looked at
		elseif extra == "leave" then
			leave()
		elseif extra == "presets" and (s.base_t or Parts.ordered(s) or Parts.buying()) then
			Now.note(T("Rafi: let me finish this first.")) -- a preset looked at meanwhile would become the car's own
		elseif extra == "presets" then
			check_car(s)
			if s.damaged then
				-- some presets come without tyres (world-only builds): after one, the car drove on its rims (sparks,
				-- grinding) until repaired, tyres on or not (2026-12-21). Leaving the page repairs it for free, so the
				-- page opens only on a sound car (else it'd be a free repair).
				Now.note(T("Rafi: let's fix it up first. My services, Repair Vehicle, then the presets."))
			else
				s.preset_browsed = true
				s.level = 5
				local row = 1
				for i, p in s.presets do if p.hash == s.ver then row = i end end
				s.sel[5], s.top[5] = row, math.max(1, row - 2)
				s.preview_t, s.shown_preset = 0, nil
			end
		elseif extra == "factory" then
			if not s.keeps then
				Now.note(T("Register this car with Sunshine to keep parts."))
			elseif not s.factory_t and Parts.at_work(s) then
				-- Restore Everything's jobs are paid for one at a time: the rest would be charged, and go on, over the factory's
				Now.note(T("Rafi: let me finish this first."))
			elseif not s.factory_t and (Swap.on_other_kit(s) or s.stuck) and s.game then
				Now.note(T("Rafi: it's on the state's books. I can't swap that one out."))
			elseif not s.factory_t and (Swap.on_other_kit(s) or s.stuck) then
				-- on another kit: the factory preset can't go on over it (the body goes); a fresh car from the factory, and the money
				-- back once it's there (Swap)
				Now.say(string.format("factory look: on another kit, or with guns or a light; preset %08X on a fresh car", s.factory))
				Swap.start_swap(s, { hash = s.factory, name = "Factory look", factory = true }, 0, 0)
			elseif not s.factory_t then
				-- put back unbought previews first, then the factory preset
				for _, slot in s.touched do Parts.set_part(s.car, slot, slot.original) end
				local before, count = {}, 0
				for _, x in G.parts_on(s.car) or {} do before[x] = true; count += 1 end
				s.factory_before, s.factory_n = before, count
				s.factory_gone = s.factory_gone or {}
				-- armour isn't part of any kit, so the preset may leave it on, and it's refunded here: off first
				for _, a in Slots.ARMOR do
					for _, x in a.parts do
						if before[x] then pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", s.car, x) end
					end
				end
				for x in before do -- nor is a load, which is refunded too
					if G.slot_of_part(x) == G.CARGO_SLOT then pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", s.car, x) end
				end
				local ok, err = pcall(G.N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", s.car, s.factory)
				if ok then
					s.factory_t = 1.5
					PlatePage.drop(s, true)
					s.bought += 1
					-- everything spent on this car back: a fresh start for a car the parts made a mess of
					local b = Prices.book_get(s.book_key)
					if b.spent > 0 then
						G.refund(b.spent, b.cash)
						Now.say(string.format("factory look: refunded %s", Prices.money(b.spent)))
						Sunshine.tell_marv("factory", s.car)
						Now.note(T("Rafi: factory fresh. {price} back.", { price = Prices.money(b.spent) })) -- short: the first page is full of pieces already
					else
						Now.note(T("Rafi: back to how it left the factory."))
					end
					Prices.book_put(s.book_key, { spent = 0, cash = 0 })
					Now.say(string.format("factory look: preset %08X applied", s.factory))
					-- no version any more: plain "Tempesta" again
					if s.ver then
						s.ver = nil
						s.title = Sunshine.set_version(s.car, 0) or s.base_title
					end
				else
					Now.note(T("Rafi: couldn't do that one."))
					Now.say("factory look failed: " .. tostring(err))
				end
			end
		elseif s.level == 5 then
			local p = s.presets[s.sel[5]]
			if not p or s.preset_settle then
				-- still settling from the last one
			elseif p.hash == s.ver and not s.shown_preset then
				Now.note(T("Already on."))
			elseif Presets.preset_wont[p.hash] then
				Now.note(T("Rafi: that one won't go on this vehicle."))
			elseif not s.keeps then
				Now.note(T("Register this car with Sunshine to keep parts."))
			elseif Swap.needs_new_car(s, p) and not (Swap.SWAP_READY or s.dev) then
				Now.note(T("Rafi: can't build that one whole yet. Not taking your money for half a car."))
			elseif Swap.needs_new_car(s, p) and s.game then
				Now.note(T("Rafi: it's on the state's books. I can't swap that one out."))
			elseif Swap.needs_new_car(s, p) then
				local price = Prices.build_price(s, p)
				local paid, why, cash = Prices.pay_for_work(s, price)
				if not paid then
					Now.note(why or T("That didn't go through."))
				else
					Prices.book_add(s, "Preset: " .. p.name, price, cash)
					Now.say(string.format("bought preset %s (%08X) for %s: a fresh car", p.name, p.hash, Prices.money(price)))
					Swap.start_swap(s, p, price, cash)
				end
			else
				local price = Prices.preset_price(s, p)
				local paid, why, cash = Prices.pay_for_work(s, price)
				if not paid then
					Now.note(why or T("That didn't go through."))
				else
					Prices.book_add(s, "Preset: " .. p.name, price, cash)
					if not (s.pv and s.pv.p == p) and s.shown_preset ~= p.hash then Presets.start_preset(s, p) end
					s.ver = p.hash
					s.title = Sunshine.set_version(s.car, p.hash) or (if p.named then p.name else s.base_title)
					s.bought += 1
					s.preset_settle = 1.5
					Now.note(T("{name}: built.", { name = Lang.name(p.name) }))
					Now.say(string.format("bought preset %s (%08X) for %s", p.name, p.hash, Prices.money(price)))
					Sunshine.tell_marv("preset", s.car)
				end
			end
		elseif s.level == 1 and entry and entry.kind == "group" and s.preset_settle then
			Now.note(T("Rafi: hang on, still putting that build on.")) -- the pages would show the parts it had before
		elseif s.level == 1 and entry and entry.kind == "group" then
			s.group = entry.group
			if s.group == PaintShop.GROUP and PaintShop.resprayed(s) then
				Now.note(T("Rafi: that cheap paint comes off first."))
				s.group = Restore.GROUP
				PaintShop.open_restore(s)
			elseif s.group == PaintShop.GROUP then
				PaintShop.open(s)
			elseif s.group == Restore.GROUP then
				PaintShop.open_restore(s)
			else
				s.section = nil
				local at = if Sections.split(s) then Sections.LEVEL else 2
				s.sel[at], s.top[at] = 1, 1
				enter_level(s, at)
				PlatePage.enter(s)
			end
		elseif s.level == 6 then
			local row = PaintShop.pick(s)
			if row and row.fill and Slots.shut(s.car, row.list) then
				Now.note(Slots.shut_why(row.list))
			elseif row and row.list then
				if row.fill then -- (a page of its own, as from the plain list)
					Slots.fill(row.list, s.base)
					Slots.arrange(row.list)
					Slots.stock_row(s, row.list)
				end
				s.slot, s.only, s.crumb, s.from = row.list, row.only, row.crumb, 6
				enter_level(s, 3)
			elseif row and row.studio then
				s.slot, s.only, s.crumb, s.from, s.pair, s.kinds_up, s.tire_brand = row.studio, nil, nil, 6, nil, nil, nil
				Slots.fill(s.slot, s.base)
				Slots.arrange(s.slot)
				Slots.stock_row(s, s.slot)
				s.later = function() open_studio(s) end
			elseif row and row.rest then
				s.group, s.section = PaintShop.REST, nil
				s.sel[2], s.top[2] = 1, 1
				enter_level(s, 2)
			elseif row and row.panel then
				local p = row.panel
				s.slot = p.slot
				local on = p.slot.original ~= p.on
				Buttons.again(s.again) -- a second press by accident would take off what was just paid for
				Parts.order(s, p.slot, function()
					if on then PaintShop.remember(s, p.slot) end
					buy(s, p.slot, if on then p.on else PaintShop.before(p), if on then Prices.price_of(s, p.slot, table.find(p.slot.parts, p.on) or 1) else 0,
						T(if on then "{panel}: painted." else "{panel}: back as it was.", { panel = Lang.name(p.name) }))
				end)
			elseif row and row.wear and PaintShop.restoring(s) then
				-- a place still waiting for the last pick would end up as that one, the others as this one (user, 2026-12-26)
				Now.note(T("Rafi: let me finish this first."))
			elseif row and row.wear then
				if row.old_paint then Parts.order(s, PaintShop.OLD_PAINT :: any, function() restore_paint(s) end) end
				if #row.wear == 0 and not row.old_paint then Now.note(T("Already on.")) end
				local all, level = #row.wear > 1, row.level or 0
				for i, w in row.wear do
					Parts.order(s, w.slot, function()
						buy(s, w.slot, w.item, Prices.price_of(s, w.slot, 1), if not all then T(w.slot.place) .. ": " .. string.lower(T(Restore.WORDS[level])) .. "."
							elseif i < #row.wear then T("Rafi: working on it, {n} of {of}.", { n = i, of = #row.wear }) -- done when it's done
							else T(if level == 0 then "Rafi: it's all like new." elseif level > 2 then "Rafi: there. Looks like it's been through a war." else "Rafi: done, all of it."))
					end)
				end
			elseif row and row.all_back then
				for _, p in row.all_back do
					Parts.order(s, p.slot, function()
						buy(s, p.slot, PaintShop.before(p), 0, T("Rafi: panels are back as they were."))
					end)
				end
			end
		elseif s.level == PlatePage.LEVEL then
			PlatePage.buy(s)
		elseif s.level == Livery.LEVEL then
			local row = rows[s.sel[Livery.LEVEL]]
			if row and row.off then
				Livery.off(s)
			elseif row then
				s.kinds_up, s.tire_brand = nil, nil
				Livery.start(s, row.family)
				Slots.fill(s.slot, s.base)
				s.only, s.crumb, s.from = nil, nil, Livery.LEVEL
				s.later = function() Livery.mix(s); enter_level(s, 3) end
			end
		elseif s.level == Sections.LEVEL then
			local e = (Sections.split(s) or {})[s.sel[Sections.LEVEL]]
			if e then
				s.section = e.name
				s.sel[2], s.top[2] = 1, 1
				enter_level(s, 2)
			end
		elseif s.level == Sections.KINDS then
			local k = s.kinds[s.sel[Sections.KINDS]]
			if k.design then
				Livery.open(s)
			elseif k.sub then
				s.kinds_up = { kinds = s.kinds, at = s.sel[Sections.KINDS], name = k.name }
				open_kinds(s, k.sub)
			else
				if s.slot.hash == Wraps.SLOT and k.wrap then Livery.keep(s) end
				s.only, s.from = k.parts, Sections.KINDS
				s.crumb = (if s.kinds_up then T(s.kinds_up.name) else name_of(s.slot)) .. "  >  " .. T(k.name)
				enter_level(s, 3)
			end
		elseif s.level == 2 and not PlatePage.slot_at(s, s.sel[2]) then
			PlatePage.open(s)
		elseif s.level == 2 and Slots.shut(s.car, PlatePage.slot_at(s, s.sel[2])) then
			Now.note(Slots.shut_why(PlatePage.slot_at(s, s.sel[2])))
		elseif s.level == 2 and PlatePage.slot_at(s, s.sel[2]).hash == Slots.NO_WHEELS and s.damaged then
			-- (the look at it ends with a free repair, as with the presets)
			Now.note(T("Rafi: let's fix it up first. My services, Repair Vehicle, then this."))
		elseif s.level == 2 then
			s.slot, s.only, s.crumb, s.from, s.pair = PlatePage.slot_at(s, s.sel[2]), nil, nil, 2, nil
			Slots.fill(s.slot, s.base)
			Slots.arrange(s.slot)
			Slots.stock_row(s, s.slot)
			s.kinds_up, s.tire_brand = nil, if s.slot.hash == Sections.LETTERING then Sections.tire_brand(s, Names.part_name) else nil
			local kinds = Sections.kinds(s.slot, Names.part_name)
			if kinds then
				open_kinds(s, kinds)
			else
				enter_level(s, 3)
			end
		elseif Livery.shows(s) then
			Livery.press(s, item_at(s, s.sel[3]))
		else
			local item = item_at(s, s.sel[3])
			local slot: Parts.Slot = s.slot
			local price = 0
			if item ~= 0 then
				local idx = table.find(slot.parts, item) or 1
				price = Prices.price_of(s, slot, idx)
			end
			local function go() buy(s, slot, item, price) end
			if s.keeps and not Slots.won_t_fit[item] and Parts.try_first(s, slot, item, go) then
				if s.preview_t <= 0 and not s.fit_check then s.preview_t = 0.01 end -- not being tried yet
				Now.note(T("Rafi: let me see if it goes on."))
			else
				Parts.order(s, slot, go)
			end
		end
	elseif got.b then
		s.want = nil
		if s.level == PlatePage.LEVEL then
			PlatePage.undo(s)
			s.level = 2
		elseif s.level == 3 then
			if s.group == PlatePage.GROUP then PlatePage.again(s) end
			local slot: Parts.Slot = s.slot
			s.touched[slot.hash] = slot
			if slot.no_stock and slot.original == 0 and s.shown and slot.on ~= 0 then
				Now.note(T("Not kept: it shows until the car's put away."))
			end
			if slot.hash == Slots.NO_WHEELS and s.shown then s.preset_fix_t = 1.0 end
			if not s.base_t then s.redraw = nil end
			if not s.base_t then Parts.settle(s, if (slot.no_stock or slot.redraw) and s.shown then Slots.redraw_part(s, slot) else nil) end
			s.preview_t = 0
			s.fit_check = nil -- it's coming off again: not a part that won't fit
			if s.pair then s.pair.want = nil end
			local family = if Livery.mixing(s) then s.pair.name else nil
			s.pair, s.level, s.only, s.crumb = nil, s.from or 2, nil, nil
			if family then Livery.open(s, family) end
		elseif s.level == 6 then
			if not s.base_t then Parts.settle(s) end
			s.preview_t, s.fit_check = 0, nil
			if not PaintShop.back(s) then s.level = 1 end
		elseif s.level == 2 and s.group == PaintShop.REST then
			s.group, s.level = PaintShop.GROUP, 6
		elseif s.level == Sections.KINDS and s.kinds_up then
			local up = s.kinds_up
			s.kinds, s.kinds_up = up.kinds, nil
			s.sel[Sections.KINDS], s.top[Sections.KINDS] = up.at, 1
		elseif s.level == Livery.LEVEL then
			s.slot = s.paint.wrap
			open_studio(s, true)
		elseif s.level == Sections.KINDS then
			s.level = if s.slot.hash == Wraps.SLOT then 6 else 2
		elseif s.level == 2 and s.section then
			s.level, s.section = Sections.LEVEL, nil
		elseif s.level == 5 then
			if not s.preset_settle then
				s.pv = nil
				if s.kit_dirty then Parts.settle(s) end
				s.shown_preset = nil
			end
			s.preview_t = 0
			s.level = 1
			s.preset_fix_t = 1.0 -- free repair once its own parts (tyres too) are back on
		elseif s.level == 2 or s.level == 4 or s.level == Sections.LEVEL then
			s.level = 1
		end
		-- on the first page a tap of B does nothing (backing out too far drove you out): hold it, or pick Leave Rafi's
	end

	-- what the HUD draws this frame
	local list, crumb, shop_note = rows_of(s)
	local panel = panel_of(s)
	local paint_note = if s.level == 3 and s.slot.paint then Paint.note(s.slot.paint, s.base or {}, panel ~= nil) else nil
	-- what the highlighted page is for
	local page = if s.level == 2 then PlatePage.slot_at(s, s.sel[2]) else nil
	local about = if page then page.about or Names.ABOUT[page.hash] else nil
	-- (and on a wheel page itself: which ones go over another page isn't plain from the name, user, 2026-12-30)
	local gain = if s.level == 3 and not panel then Names.gain_line(s.slot, item_at(s, s.sel[3])) else nil
	local here_about = if (s.level == 3 or s.level == Sections.KINDS) and (s.slot.group == Sections.GROUP or not gain) then s.slot.about or Names.ABOUT[s.slot.hash] else nil
	local air = if s.level == 3 then Names.air_line(s.slot.hash, item_at(s, s.sel[3]), s.base) else nil
	local trim = if s.level == 3 then Panels.trim_note(s.slot.hash, s.by_group[PaintShop.GROUP]) else nil
	local warn = if s.level == 5 and s.flies and s.presets[s.sel[5]] and Swap.needs_new_car(s, s.presets[s.sel[5]]) then
			(if s.presets[s.sel[5]].armed and not s.armed then T("Guns included. A fresh one: same papers, none of this one's parts.") -- short: with 8 long rows the page passed 400 pieces
				else T("A fresh one: same papers, none of this one's parts."))
		elseif s.level == 5 and s.keeps then (if panel then T(PRESET_WARN_SHORT) else T(PRESET_WARN))
		elseif s.level == 6 then shop_note
		elseif s.level == PlatePage.LEVEL then T(PlatePage.HINT)
		elseif Livery.shows(s) then Livery.note(s)
		elseif s.level == Livery.LEVEL then T("Pick a design: its styles and colors are on its page.")
		elseif s.level == 3 and paint_note then T(paint_note)
		elseif trim then trim
		elseif s.level == 3 and s.slot.no_stock then (if panel then T("No way back to stock here.") else T("No going back to stock here once changed: pick one you like."))
		elseif s.level == 5 and s.presets[s.sel[5]] and s.presets[s.sel[5]].kit then
			(if not (Swap.SWAP_READY or s.dev) then T("Rafi can't build this one whole yet: it comes out with no body.")
				elseif panel then T("A fresh car: same papers, none of this car's parts.")
				else T("Rafi swaps in a fresh car for this build: same papers, none of this car's parts."))
		elseif s.level == 5 and not panel then T("A preset is a whole build: paint, parts and livery.")
		elseif s.level == 2 and about then T(about)
		elseif air then air
		elseif here_about and (#list <= LONG_PAGE or not panel) then T(here_about)
		elseif s.level == 3 and #list > LONG_PAGE then T("Left and right: 10 at a time.")
		elseif s.level == 3 then gain or Names.also_line(s.slot)
		else nil
	-- (the longest notice the page can have: it changes with the row, and the rows shouldn't)
	local foot = if s.level == 5 and not s.keeps then T("A fresh car: same papers, none of this car's parts.")
		elseif s.level == 2 and (s.group == "Wheels & Tires" or s.group == "Performance") then Names.about_most()
		else warn or (if s.level == 1 and not s.keeps and not s.repairs_only then T("Not registered: look all you like, Sunshine cars keep parts.") else "")
	if panel and s.level == 2 then
		-- what's fitted, on the highlighted row only: with it on all of them 3 of Body's 22 rows fitted (user, 2026-12-25)
		for i, r in list do if i ~= s.sel[2] then r.right = nil end end
	end
	if s.level == 1 and s.off then crumb ..= "  -  " .. T("{n}% off", { n = s.off }) end
	local shown = rows_that_fit(s, list, crumb, panel, foot)
	s.rows_shown = shown
	local at, last_top = s.sel[s.level], math.max(1, #list - shown + 1)
	s.top[s.level] = math.clamp(math.max(s.top[s.level], at - shown + 1), 1, last_top)
	-- the heading, as the game's shops have it: where you came from in grey, where you are in white
	local parent, here = string.match(crumb, "^(.-)  >  (.+)$")
	if s.level == 1 then parent, here = nil, s.place or "Rafi's Garage" elseif not parent then parent, here = s.place or "Rafi's Garage", crumb end
	Now.view = { title = Lang.upper(here), parent = if parent then Lang.upper(parent) else nil,
		sub = if s.level == 1 then Lang.upper(crumb) else nil, bank = if (s.bank_hide or 0) > 0 then nil else s.bank, rows = list, sel = s.sel[s.level],
		top = s.top[s.level], shown = shown, panel = panel, keeps = s.keeps, level = s.level,
		warn = warn, strip = if Livery.mixing(s) then Livery.strip(s) else nil }
end

return Menu
