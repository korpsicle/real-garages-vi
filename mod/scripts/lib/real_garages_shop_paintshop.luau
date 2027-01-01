-- Real Garages VI: Rafi's paint shop (Paint & Wraps): pages by what you're painting, where a choice decides what comes next.
-- Whole Car, Body (the first paint), Two-Tone and Accent (the second and third, with the panels they're on), the fourth and fifth, a fabric
-- roof, Wheels, Materials & Trim, Livery Studio, Livery & Stickers.
-- The game's own slots say none of that: a color, a finish, a shift and a material for each of up to five paints
-- (docs/research/mod-parts.md, "How paint works").

local G = require("real_garages_game")
local Now = require("real_garages_shop_now")
local Names = require("real_garages_shop_names")
local Paint = require("real_garages_shop_paint")
local Restore = require("real_garages_shop_restore")
local Respray = require("real_garages_respray")
local Parts = require("real_garages_shop_parts")
local Slots = require("real_garages_shop_slots")
local Prices = require("real_garages_shop_prices")
local Livery = require("real_garages_shop_livery")
local Wraps = require("real_garages_shop_wraps")
local Lang = require("real_garages_lang")
local T = Lang.t

local Shop = {}

Shop.GROUP, Shop.REST = "Paint & Wraps", "Livery & Stickers"
local FACTORY, TYPE, TRIM = 0x45080836, 0x1B060A0C, 0xD2D6ADDC
local PLACES = { "Body", "Two-Tone", "Accent", "Fourth Paint", "Fifth Paint" }
local IN = { "", "In Two-Tone", "In Accent", "In Fourth Paint" }

-- What this vehicle has, gathered once as the paint shop opens: s.paint = { by paint: color, finish, shift, panels }, whole, rest
local function gather(s: any)
	local own: any = { { panels = {} }, { panels = {} }, { panels = {} }, { panels = {} }, { panels = {} } }
	local rest = {}
	s.paint = { own = own, whole = {}, wheels = {}, roofs = {}, materials = {} }
	for _, slot in s.by_group[Shop.GROUP] or {} do
		if slot.paint then own[slot.paint.paint][slot.paint.kind] = slot
		elseif slot.hash == FACTORY then s.paint.whole.color = slot
		elseif slot.material then table.insert(s.paint.materials, slot)
		elseif slot.hash == TRIM then s.paint.trim = slot
		elseif slot.hash == Wraps.SLOT then s.paint.wrap = slot
		elseif slot.hash == TYPE then s.paint.whole.finish = slot
		elseif slot.hash == Paint.CLOTH then s.paint.cloth = slot
		elseif Paint.FABRICS[slot.hash] then table.insert(s.paint.roofs, slot)
		elseif Paint.on_wheels(slot.hash) then
			local w = s.paint.wheels
			if slot.hash == Paint.RIM then w.color = slot
			elseif slot.hash == Paint.RIM_TYPE then w.finish = slot
			elseif slot.hash == Paint.RIM_LAYOUT then w.layout = slot
			else w.caliper = slot end
		else table.insert(rest, slot) end
	end
	for group, list in s.by_group do
		if group == Shop.REST then continue end
		for _, slot in list do
			for n = 2, 4 do
				local on, off = Paint.panel(slot.hash, slot.parts, n)
				if on and own[n].color then
					local ok, locked = pcall(G.N, "VEHICLE::_GET_VEHICLE_MOD_FLAG", "h,u32->b", s.car, slot.hash)
					if not (ok and locked == true) or slot.original == on then
						table.insert(own[n].panels, { slot = slot, on = on, off = off, name = slot.panel or (string.gsub(slot.name, " Material$", "")) })
					end
				end
			end
		end
	end
	for n = 2, 4 do table.sort(own[n].panels, function(a, b) return a.name < b.name end) end
	table.sort(s.paint.materials, function(a, b) return a.material < b.material end)
	-- its designs have a page of their own, with their colors: not the bare list as well
	local layer = if Livery.on(s) then table.find(rest, Livery.layer(s)) else nil
	if layer then table.remove(rest, layer) end
	s.by_group[Shop.REST] = if #rest > 0 then rest else nil
	Now.say(string.format("paint shop: panels for the second paint %d, third %d, fourth %d; %d other pages", #own[2].panels, #own[3].panels, #own[4].panels, #rest))
end

local function go(s: any, page: any)
	page.sel, page.top = 1, 1
	table.insert(s.pages, page)
	s.sel[6], s.top[6] = 1, 1
	s.preview_t = 0
end

function Shop.open(s: any)
	gather(s)
	s.pages = {}
	go(s, { id = "home" })
	s.level = 6
end

-- Whether there's a real paint to put back under a cheap respray: until then Rafi doesn't paint over it, as the save keeps the
-- real one and what was bought on top would be gone with the next load.
function Shop.resprayed(s: any): boolean
	return s.old_paint ~= nil and s.base ~= nil and Respray.on(s.base)
end
Shop.OLD_PAINT = { hash = 0, name = "Restore Paint", place = "Restore Paint", parts = {} } -- stands for it where a slot is asked for

-- Rafi's Services (user, 2026-12-25): the same kind of page, where a row does a job at once (the tracker out, a repair), or opens a
-- place's page with how worn it may look, like new to worn out ("someone might want to make a rust bucket").
function Shop.open_restore(s: any)
	s.pages = {}
	go(s, { id = "restore" })
	s.level = 6
end

-- Whether wear or a cheap respray that was paid for, or will be, still waits its turn.
function Shop.restoring(s: any): boolean
	for _, slot in s.by_group[Restore.GROUP] or {} do if Parts.ordered(s, slot) then return true end end
	return Parts.ordered(s, Shop.OLD_PAINT)
end

local function restore_rows(s: any): ({ any }, string, string?)
	local rows: { any } = {}
	local todo, total = {}, 0
	for _, slot in s.by_group[Restore.GROUP] or {} do
		local level, word = Restore.level(slot.original)
		if (level or 1) > 1 then table.insert(todo, { slot = slot, item = slot.parts[1] }); total += Prices.price_of(s, slot, 1) end
		table.insert(rows, { text = T(slot.place), right = if Parts.ordered(s, slot) then "..." else Lang.upper(T(word or "As built")), open = { id = "wear", slots = { slot }, where = T(slot.place) } })
	end
	local all = s.by_group[Restore.GROUP] or {}
	if #all > 1 then table.insert(rows, 1, { text = T("Whole Car"), open = { id = "wear", slots = all, where = T("Whole Car") } }) end
	local respray = Shop.resprayed(s)
	if respray then
		local price = Prices.price_of(s, Shop.OLD_PAINT, 1)
		total += price
		table.insert(rows, 1, { text = T("Restore Paint"), right = if Parts.ordered(s, Shop.OLD_PAINT) then "..." else Prices.tag(price), wear = {}, old_paint = true })
	end
	if #todo + (if respray then 1 else 0) > 1 then table.insert(rows, 1, { text = T("Restore Everything"), right = Prices.tag(total), wear = todo, old_paint = respray }) end
	-- (the menu does these two itself)
	if s.damaged then table.insert(rows, 1, { text = T("Repair Vehicle"), right = Prices.tag(Prices.repair_price(s)), service = "repair" }) end
	if s.tracker then table.insert(rows, 1, { text = T("Remove Tracker"), right = Prices.tag(Prices.tracker_price(s)), service = "tracker" }) end
	if s.factory then
		local spent = Prices.book_get(s.book_key).spent
		table.insert(rows, { text = T("Back to Factory Look"), right = if spent > 0 then "+" .. Prices.money(spent) else T("FREE"), service = "factory" })
	end
	if #rows == 0 then table.insert(rows, { text = T("Nothing to do"), right = "" }) end
	if s.repairs_only then return rows, T(Restore.GROUP), T("Rafi: never seen one of these. I'll fix it, but I'm not changing anything on it.") end
	return rows, T(Restore.GROUP), T(if respray then "Rafi: who did this to it? I'll get your own paint back."
		elseif s.base and Respray.on(s.base) then (if s.keeps then "Rafi: can't tell what was under that respray. Pick a new paint." else "Rafi: whoever sprayed that can take it off.")
		elseif #todo == 0 then "Rafi: nothing worn on this one. I can fix that too, if you like them rough." else "Rafi: like new or a rust bucket, your call. Won't go any faster.")
end

-- How worn one place looks, or all of them at once: a row for each level, 0 to 5.
local function wear_rows(s: any, page: any): ({ any }, string, string?)
	local rows: { any } = {}
	for level = 0, Restore.WORST do
		local todo, total, waits = {}, 0, false
		for _, slot in page.slots do
			waits = waits or Parts.ordered(s, slot)
			if Restore.level(slot.original) ~= level then
				table.insert(todo, { slot = slot, item = slot.parts[level + 1] })
				total += Prices.price_of(s, slot, 1)
			end
		end
		table.insert(rows, { text = T(Restore.WORDS[level]), tick = #todo == 0, wear = todo, level = level,
			right = if waits then "..." elseif #todo == 0 then T("ON") else Prices.tag(total) })
	end
	return rows, T(Restore.GROUP) .. "  >  " .. page.where, T(if #page.slots > 1 then "Everything at once. Pick a single place to see it first." else "Looks only: it drives the same.")
end

-- One page back; false: that was the first.
function Shop.back(s: any): boolean
	table.remove(s.pages)
	local page = s.pages[#s.pages]
	if not page then return false end
	s.sel[6], s.top[6] = page.sel, page.top
	return true
end

local function name_of(slot: any): string
	return if not slot or slot.original == 0 then T("Mixed") else Names.show(slot.original)
end

-- (the wheels' own look when it's none the shop sells: how the car came, or a preset's)
local function wheel_name(slot: any): string
	return if slot.original == 0 then T("As Fitted") else Names.show(slot.original)
end

local function on_count(panels: { any }): number
	local n = 0
	for _, p in panels do if p.slot.original == p.on then n += 1 end end
	return n
end

-- The panels that aren't in the body's paint, whichever they're in.
local function elsewhere(s: any): { any }
	local out = {}
	for n = 2, 4 do for _, p in s.paint.own[n].panels do if p.slot.original == p.on then table.insert(out, p) end end end
	return out
end

-- What a panel had before it was put in one of these paints: a window trim comes in black plastic. Only known for this visit;
-- after that, the body's paint.
function Shop.remember(s: any, slot: any)
	for n = 2, 4 do for _, p in s.paint.own[n].panels do if p.slot == slot and slot.original == p.on then return end end end
	slot.before = slot.original
end
function Shop.before(p: any): number
	local was = p.slot.before
	return if was and was ~= 0 and table.find(p.slot.parts, was) then was else p.off
end

-- The other paint a panel is in: "In Accent".
local function other_place(s: any, slot: any, paint: number): string?
	for n = 2, 4 do
		if n ~= paint then for _, p in s.paint.own[n].panels do if p.slot == slot and slot.original == p.on then return T(IN[n]) end end end
	end
	return nil
end

local function look_of(own: any): string
	return name_of(own.color) .. (if own.finish and own.finish.original ~= 0 then ", " .. name_of(own.finish) else "")
end

-- The rows of the page it's on, its heading, and the line under it. A row says where it goes: open (another page here), list
-- (a slot's parts, only: some of them), studio (the liveries' menus), rest (the plain list of what's left), or panel (switched on and off right here).
function Shop.rows(s: any): ({ any }, string, string?)
	local page = s.pages[#s.pages]
	local rows: { any } = {}
	if page.id == "restore" then return restore_rows(s) end
	if page.id == "wear" then return wear_rows(s, page) end
	local P = s.paint
	if page.id == "home" then
		if P.whole.color or P.whole.finish then
			table.insert(rows, { text = T("Whole Car"), right = if P.whole.color then name_of(P.whole.color) else nil, open = { id = "paint", n = 0 } })
		end
		for n, own in P.own do
			if own.color and (#own.panels > 0 or Paint.in_use(n, s.base or {})) then
				local on = on_count(own.panels)
				table.insert(rows, { text = T(PLACES[n]), right = if #own.panels == 0 then look_of(own) elseif on == 0 then T("On no panel")
					elseif on == 1 then T("{color}, 1 panel", { color = name_of(own.color) }) else T("{color}, {n} panels", { color = name_of(own.color), n = on }), open = { id = "paint", n = n } })
			end
		end
		for _, roof in P.roofs do
			table.insert(rows, { text = T(Paint.FABRICS[roof.hash]), right = if roof.original == 0 then T("None") else Names.show(roof.original), open = { id = "roof", slot = roof } })
		end
		local w = P.wheels
		local first = w.color or w.finish or w.layout or w.caliper
		if first then table.insert(rows, { text = T("Wheels"), right = wheel_name(first), open = { id = "wheels" } }) end
		local made = #P.materials + (if P.trim then 1 else 0)
		if made > 0 then table.insert(rows, { text = T("Materials & Trim"), right = tostring(made), open = { id = "materials" } }) end
		if P.wrap then table.insert(rows, { text = T(Livery.STUDIO), right = Livery.right(s), studio = P.wrap }) end
		local rest = s.by_group[Shop.REST]
		if rest then table.insert(rows, { text = T(Shop.REST), right = tostring(#rest), rest = true }) end
		return rows, T("Paint Shop"), T("Whole Car paints all but the wheels. Two-Tone and Accent go on the panels you pick.")
	elseif page.id == "roof" then
		-- the color is another part, and only some fabrics take it
		local roof, where = page.slot, T(Paint.FABRICS[page.slot.hash])
		local colored = Paint.takes_cloth(roof.original)
		table.insert(rows, { text = T("Fabric"), right = if roof.original == 0 then T("None") else Names.show(roof.original), list = roof, crumb = where .. "  >  " .. T("Fabric") })
		if colored and P.cloth then
			table.insert(rows, { text = T("Color"), right = if P.cloth.original == 0 then T("As Fitted") else Names.show(P.cloth.original), open = { id = "colors", slot = P.cloth, where = where } })
		end
		return rows, T("Paint Shop") .. "  >  " .. where, T(if roof.original == 0 then "Shows only on a roof made of fabric or vinyl."
			elseif colored then "The fabric and its color." else "Pick a Colored Fabric first, then you can choose its color.")
	elseif page.id == "materials" then
		local where = T("Materials & Trim")
		local set = T(if #P.materials > 0 then "Trim Set" else "Trim")
		if P.trim then table.insert(rows, { text = set, right = name_of(P.trim), list = P.trim, fill = true, crumb = where .. "  >  " .. set }) end
		for _, slot in P.materials do
			table.insert(rows, { text = Lang.name(slot.material), list = slot, fill = true, crumb = where .. "  >  " .. Lang.name(slot.material),
				right = if slot.original ~= 0 then Names.show(slot.original) elseif Slots.shut(s.car, slot) then T("LOCKED") else T("Stock") })
		end
		return rows, T("Paint Shop") .. "  >  " .. where, if P.trim and #P.materials > 0 then T("Trim Set changes all the trim at once. The others are one part each.") else nil
	elseif page.id == "wheels" then
		local w = P.wheels
		if w.color then table.insert(rows, { text = T("Color"), right = wheel_name(w.color), open = { id = "colors", slot = w.color, where = T("Wheels") } }) end
		for _, e in { { "Finish", w.finish }, { "Color Layout", w.layout }, { "Brake Calipers", w.caliper } } :: { { any } } do
			if e[2] then table.insert(rows, { text = T(e[1]), right = wheel_name(e[2]), list = e[2], crumb = T("Wheels") .. "  >  " .. T(e[1]) }) end
		end
		return rows, T("Paint Shop") .. "  >  " .. T("Wheels"), if w.layout then T("Color Layout: how much of the rim takes the color.") else nil
	elseif page.id == "paint" then
		local own = if page.n == 0 then P.whole else P.own[page.n]
		local where = T(if page.n == 0 then "Whole Car" else PLACES[page.n])
		if own.color then table.insert(rows, { text = T("Color"), right = name_of(own.color), open = { id = "colors", slot = own.color, where = where } }) end
		if own.finish then table.insert(rows, { text = T("Finish"), right = name_of(own.finish), list = own.finish, crumb = where .. "  >  " .. T("Finish") }) end
		if own.shift and Paint.shifts(page.n, s.base or {}) then
			table.insert(rows, { text = T("Shift Color"), right = name_of(own.shift), open = { id = "colors", slot = own.shift, where = where } })
		end
		for _, p in own.panels or {} do
			local on = p.slot.original == p.on
			table.insert(rows, { text = Lang.name(p.name), tick = on, panel = p,
				right = if Parts.ordered(s, p.slot) then "..." elseif on then T("ON") elseif Slots.won_t_fit[p.on] then T("WON'T FIT") else other_place(s, p.slot, page.n) or Prices.tag(Prices.price_of(s, p.slot, table.find(p.slot.parts, p.on) or 1)) })
		end
		local note = nil
		local away = if page.n < 2 then elsewhere(s) else {}
		if #away > 0 then
			table.insert(rows, { text = T("Put Panels Back"), right = T("FREE"), all_back = away })
			note = if #away == 1 then T("1 panel is in Two-Tone or Accent, with a paint of its own.")
				else T("{n} panels are in Two-Tone or Accent, with a paint of their own.", { n = #away })
		end
		if page.n > 1 and #own.panels > 0 then
			note = if on_count(own.panels) == 0 then T("Pick the panels it goes on, then its color and finish.")
				else T("Pick a panel to paint it, {price}. Pick one that's ON to take it off, free.", { price = Prices.tag(Prices.price_of(s, own.panels[1].slot, 2)) })
		end
		return rows, T("Paint Shop") .. "  >  " .. where, note
	end
	-- the families of a slot's colors
	for i, f in Paint.families(page.slot.hash) do
		local list = Paint.family_list(page.slot.hash, i)
		if #list > 0 then
			table.insert(rows, { text = T(f), right = tostring(#list), tick = table.find(list, page.slot.original) ~= nil, list = page.slot, only = list, crumb = page.where .. "  >  " .. T(f) })
		end
	end
	table.insert(rows, { text = T("All, A to Z"), right = tostring(#page.slot.parts), list = page.slot, crumb = page.where .. "  >  " .. T("All Colors") })
	local shift = page.slot.paint and page.slot.paint.kind == "shift"
	return rows, page.where .. "  >  " .. T(if shift then "Shift Color" else "Color"),
		T(if shift then "What the paint turns to in the light, named after the color it comes with." else "Each from light to dark.")
end

-- The panel under the highlight, to show it as it would be.
function Shop.aim(s: any): (Parts.Slot?, number)
	local row = (Shop.rows(s))[s.sel[6]]
	if row and row.panel then return row.panel.slot, row.panel.on end
	local page = s.pages[#s.pages]
	if row and page.id == "wear" and #page.slots == 1 then
		local todo = row.wear[1]
		if todo then return todo.slot, todo.item end
		return page.slots[1], page.slots[1].original
	end
	return nil, 0
end

-- A picked row: opens a page here, or is handed back for the menu to do (a list, the rest, a panel).
function Shop.pick(s: any): any
	local page = s.pages[#s.pages]
	local row = (Shop.rows(s))[s.sel[6]]
	page.sel, page.top = s.sel[6], s.top[6]
	if row and row.open then
		go(s, row.open)
		if row.open.id == "colors" then
			-- start on the family it's in
			for i, r in (Shop.rows(s)) do if r.tick then s.sel[6], s.top[6] = i, math.max(1, i - 2); break end end
		end
		if row.open.id == "wear" then
			-- start on how it is now; came without: on Good, what most vehicles come with
			if #row.open.slots == 1 and row.open.slots[1].original == 0 then s.sel[6] = 2 end
			for i, r in (Shop.rows(s)) do if r.tick then s.sel[6] = i end end
		end
		return nil
	end
	return row
end

return Shop
