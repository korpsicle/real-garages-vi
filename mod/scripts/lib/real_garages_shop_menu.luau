-- Real Garages VI: Rafi's menu: its pages, the buttons, buying.

local G = require("real_garages_game")
local Buttons = require("real_garages_buttons")
local Input = require("real_garages_input")
local Now = require("real_garages_shop_now")
local Names = require("real_garages_shop_names")
local Sunshine = require("real_garages_shop_sunshine")
local Parts = require("real_garages_shop_parts")
local Light = require("real_garages_shop_light")
local Camera = require("real_garages_shop_camera")
local Presets = require("real_garages_shop_presets")
local Slots = require("real_garages_shop_slots")
local Prices = require("real_garages_shop_prices")
local Trip = require("real_garages_shop_trip")
local Visit = require("real_garages_shop_visit")
local Swap = require("real_garages_shop_swap")

local Menu = {}

local PREVIEW_DELAY_S = 0.12 -- a part goes on the car once the highlight rests this long (scrolling stays smooth)
local ROTATE_DEG_S, PITCH_DEG_S, ZOOM_M_S = 110, 55, 4.0
local PITCH_MIN, PITCH_MAX = 3, 65 -- degrees above the car
Menu.ROWS_SHOWN = 8 -- the game draws 400 script sprites a frame, and every letter is one

-- The menu --------------------------------------------------------------------------------------------------------
-- The first page: Register with Sunshine on top for a car that isn't (with the tracker taken out as part of it), then
-- Remove Tracker when the car has one, the part groups, then Back to Factory Look, Repair Vehicle (only when the car is
-- hurt: a sound car can't be paid for again and again) and Leave Rafi's.
type Root = { kind: string, group: string? }
local function root_of(s: any): { Root }
	local out: { Root } = {}
	if not s.keeps and s.reg and s.reg.fee then table.insert(out, { kind = "register" }) end
	if s.tracker then table.insert(out, { kind = "tracker" }) end
	if #s.presets > 0 then table.insert(out, { kind = "presets" }) end
	for _, g in s.groups do table.insert(out, { kind = "group", group = g }) end
	if s.factory then table.insert(out, { kind = "factory" }) end
	if s.damaged then table.insert(out, { kind = "repair" }) end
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
		G.remove_trackers(s.car)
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
local PRESET_WARN = "A preset can replace parts you've bought, and takes armor and bulletproof tires and glass off. "
	.. "Back to Factory Look still pays you back for them."

local function rows_of(s: any): ({ Now.Row }, string)
	local rows: { Now.Row } = {}
	if s.level == 1 then
		for _, e in root_of(s) do
			if e.kind == "group" then
				table.insert(rows, { text = e.group, right = tostring(#s.by_group[e.group]) })
			elseif e.kind == "register" then
				table.insert(rows, { text = if s.tracker then "Remove Tracker & Register" else "Register with Sunshine",
					right = Prices.tag(s.reg.fee + (if s.tracker then Prices.tracker_price(s) else 0)) })
			elseif e.kind == "tracker" then
				table.insert(rows, { text = "Remove Tracker", right = Prices.tag(Prices.tracker_price(s)) })
			elseif e.kind == "presets" then
				table.insert(rows, { text = "Presets", right = tostring(#s.presets) })
			elseif e.kind == "factory" then
				local spent = Prices.book_get(s.book_key).spent
				table.insert(rows, { text = "Back to Factory Look",
					right = if spent > 0 then "+" .. Prices.money(spent) else "FREE" })
			elseif e.kind == "repair" then table.insert(rows, { text = "Repair Vehicle", right = Prices.tag(Prices.repair_price(s)) })
			else table.insert(rows, { text = "Leave Rafi's" }) end
		end
		return rows, s.title
	elseif s.level == 4 then
		-- where Marv keeps it: your lots, nearest first
		for _, l in s.reg.lots do
			table.insert(rows, { text = l.name, right = if l.slot then string.upper(l.space) else string.upper(l.why or "full") })
		end
		return rows, "Register  >  Keep it at"
	elseif s.level == 5 then
		for _, p in s.presets do
			table.insert(rows, { text = p.name, standout = p.standout, tick = p.hash == s.ver,
				right = if p.hash == s.ver then "OWNED" elseif Swap.needs_new_car(s, p) then (if (Swap.SWAP_READY or s.dev) then "NEW CAR  " .. Prices.tag(Prices.preset_price(s, p)) else "NOT YET") elseif Presets.preset_wont[p.hash] then "WON'T FIT"
					else Prices.tag(Prices.preset_price(s, p)) })
		end
		return rows, "Presets"
	elseif s.level == 2 then
		for _, slot in s.by_group[s.group] do
			local cur = slot.on
			table.insert(rows, { text = slot.name, right = if cur == 0 then "Stock" else Names.part_name(cur) })
		end
		return rows, s.group
	end
	local slot: Parts.Slot = s.slot
	if not slot.no_stock then table.insert(rows, { text = "Stock", right = "FREE", tick = slot.original == 0 }) end
	for i, p in slot.parts do
		table.insert(rows, { text = Names.part_name(p),
			right = if slot.original == p then "OWNED" elseif Slots.won_t_fit[p] then "WON'T FIT" else Prices.tag(Prices.price_of(s, slot, i)),
			tick = slot.original == p })
	end
	return rows, s.group .. "  >  " .. slot.name
end

local function item_at(s: any, row: number): number
	if s.slot.no_stock then return s.slot.parts[row] or 0 end
	if row <= 1 then return 0 end
	return s.slot.parts[row - 1] or 0
end

local function enter_level(s: any, level: number)
	s.level = level
	if level == 3 then
		-- start on the part that's on now
		local cur = s.slot.on
		local p1 = s.slot.parts[1]
		Now.say(string.format("%s (%08X): came in with %08X, now %08X; the game files its first part %08X under %08X",
			s.slot.name, s.slot.hash, s.slot.original, cur, p1 or 0, if p1 then G.slot_of_part(p1) else 0))
		local off = if s.slot.no_stock then 0 else 1
		local row = 1
		for i, p in s.slot.parts do if p == cur then row = i + off end end
		s.shown = false -- nothing previewed in this slot yet
		s.sel[3], s.top[3] = row, math.max(1, row - math.floor(Menu.ROWS_SHOWN / 2))
		s.preview_item, s.preview_t = nil, 0
	end
end

local function move(s: any, dir: number, n: number)
	local i = s.sel[s.level] + dir
	if i < 1 then i = n elseif i > n then i = 1 end
	s.sel[s.level] = i
	if i < s.top[s.level] then s.top[s.level] = i end
	if i >= s.top[s.level] + Menu.ROWS_SHOWN then s.top[s.level] = i - Menu.ROWS_SHOWN + 1 end
	if s.level == 3 then s.preview_t = if Parts.is_kit(s.slot) then 0.45 else PREVIEW_DELAY_S end
	if s.level == 5 then s.preview_t = 0.45 end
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
	if b.id == "up" or b.id == "down" or b.id == "a" then
		table.insert(MENU_BUTTONS, b)
	elseif b.id == "b" then
		local back = table.clone(b)
		back.keys = { 0x08 }
		BACK = back
		table.insert(MENU_BUTTONS, back)
	end
end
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
		s.buttons:reset(menu_held) -- what is held as the shop opens is no press
	elseif not s.leaving then
		for _, press in s.buttons:step(vise.time.clock(), menu_held) do got[press.b] = true end
	end
	Light.block_controls()
	if s.leaving then return end
	local fok, ferr = pcall(G.refit.tick, dt)
	if not fok then Now.say("refit failed: " .. tostring(ferr)); pcall(G.refit.flush) end
	if G.refit.busy(s.car) then got = {}; s.back_t = nil end -- a second and a half after a repair: parts are off, so no buying or leaving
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

	-- camera: right stick turns and tilts, triggers zoom (keyboard: arrows turn, PageUp/PageDown zoom)
	local rx, ry = vise.input.pad_axis("RX"), vise.input.pad_axis("RY")
	if vise.input.is_key_down(0x25) then rx = -1 elseif vise.input.is_key_down(0x27) then rx = 1 end
	if math.abs(rx) > 0.2 or math.abs(ry) > 0.2 then s.yaw_to, s.pitch_to = nil, nil end
	s.yaw -= rx * ROTATE_DEG_S * dt
	s.pitch = math.clamp(s.pitch - ry * PITCH_DEG_S * dt, PITCH_MIN, PITCH_MAX)
	local browsing: Parts.Slot? = if s.level == 3 then s.slot else nil
	if browsing ~= s.browsing then
		s.browsing = browsing
		Camera.Rev.stop(s)
		if browsing and Camera.Rev.SLOTS[browsing.name] then Camera.Rev.start(s) else Camera.aim_part(s, browsing) end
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
	if s.base_t then
		s.base_t -= dt
		if s.base_t <= 0 then s.base_t = nil; s.base = Parts.snapshot(s.car) end
	end
	local zoom = rt - lt
	if vise.input.is_key_down(0x21) then zoom = 1 elseif vise.input.is_key_down(0x22) then zoom = -1 end
	s.dist = math.clamp(s.dist - zoom * ZOOM_M_S * dt, if s.look then 1.4 else s.min_d, s.max_d)
	Camera.cam_place(s, false)

	-- menu: d-pad (or keyboard up/down) moves, held repeats; A / Enter picks; B / Backspace goes back; or whatever the player bound
	local rows = rows_of(s)
	local n = #rows
	local dir = if got.up then -1 elseif got.down then 1 else 0
	if dir ~= 0 then move(s, dir, n) end

	if s.level == 3 and s.preview_t > 0 then
		s.preview_t -= dt
		if s.preview_t <= 0 then
			local item = item_at(s, s.sel[3])
			s.touched[s.slot.hash] = s.slot
			if Parts.is_kit(s.slot) then
				if s.kit_dirty then Parts.undo_kit(s) end
				s.slot.on = s.slot.original -- undo_kit put it back
				s.kit_dirty = item ~= s.slot.original
			end
			Parts.set_part(s.car, s.slot, item)
			s.shown = true
			-- a part from the model's looks may be another kit's: see whether it went on
			if s.slot.extra and item ~= 0 then s.fit_check = { item = item, t = 0.8 } else s.fit_check = nil end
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
				Parts.undo_kit(s)
				s.shown_preset = nil
			elseif p and Swap.needs_new_car(s, p) then
				-- another kit's build (Valiant Tempesta: the police kit) is never tried on a car already made: in game
				-- (2026-12-21) it moved the Tempesta onto the police kit, which has none of its body parts, the body
				-- vanished, and no factory look brought it back. It needs a new car (not built yet).
				s.preview_t = 0
			elseif p then
				Presets.start_preset(s, p)
			end
		end
	end
	Presets.tick_preset(s, dt)
	if s.preset_fix_t then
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
			s.touched = {}
			s.base, s.kit_dirty, s.shown_preset = Parts.snapshot(s.car), false, nil
			s.built, s.factory_gone = s.base, {} -- all of it belongs to the car now, also what a factory look took off before
			G.repair(s.car) -- a tyreless preset seen before it leaves the car on its rims until repaired
			check_car(s)
			Now.say("preset bought: the car's parts read again, repaired")
		end
	end

	if s.fit_check then
		local fc = s.fit_check
		fc.t -= dt
		if fc.t <= 0 then
			s.fit_check = nil
			local on = false
			for _, x in G.parts_on(s.car) or {} do if x == fc.item then on = true; break end end
			if not on then
				Slots.won_t_fit[fc.item] = true
				Now.say(string.format("won't fit: %s (%08X)", Names.part_name(fc.item), fc.item))
				if item_at(s, s.sel[3]) == fc.item then Now.note("Rafi: that one won't go on this vehicle.") end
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
			s.touched = {}
			s.base, s.kit_dirty = after, false
			G.remove_trackers(s.car) -- a model's base preset can carry one
			check_car(s)
			s.sel[1] = math.min(s.sel[1], #root_of(s))
		end
	end

	if s.dev and s.level == 3 and Menu.pressed("X", 0x4E) then
		pcall(Names.probe_name, item_at(s, s.sel[3]))
	end

	if got.a then
		local entry = if s.level == 1 then root_of(s)[s.sel[1]] else nil
		local extra = if entry and entry.kind ~= "group" then entry.kind else nil
		if s.level == 4 then
			local l = s.reg.lots[s.sel[4]]
			local total = s.reg.fee + (if s.tracker then Prices.tracker_price(s) else 0)
			if not (l and l.slot) then
				Now.note(string.format("Marv: %s %s.", if l then l.name else "that lot",
					if l and l.why and l.why ~= "full" then "only " .. l.why else "is full"))
			elseif not G.can_pay(total) then
				local _, no = G.can_pay(total)
				Now.note(string.format("%s It's %s.", tostring(no), Prices.money(total)))
			else
				-- one bill for both: two payments in a row, and the bank refuses the second (G.pay)
				local cut = s.tracker == true
				local r = Sunshine.reg_register(s.car, l.id, if cut then Prices.tracker_price(s) else nil)
				if r.ok then
					if cut then
						G.remove_trackers(s.car)
						s.tracker, s.clean = false, true
						Now.say("tracker removed for " .. Prices.money(Prices.tracker_price(s)) .. " (with registration)")
						Sunshine.tell_marv("tracker", s.car)
					end
					local papers = Sunshine.garage(s.car) or {}
					s.keeps, s.reg = true, nil
					s.book_key = Prices.book_key(papers)
					s.level, s.sel[1], s.top[1] = 1, 1, 1
					Now.note(string.format("Marv: on the books, kept at %s, %s. %s%s", tostring(r.lot), tostring(r.space),
						Prices.money(r.fee or 0), if cut then " (tracker out: " .. Prices.money(Prices.tracker_price(s)) .. ")" else ""))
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
				Now.note(s.reg.why or "Marv can't take this one.")
			else
				local first = 1
				for i, l in s.reg.lots do if l.slot then first = i; break end end
				s.sel[4], s.top[4] = first, math.max(1, first - Menu.ROWS_SHOWN + 1)
				s.level = 4
			end
		elseif extra == "tracker" then
			local paid, why = G.pay(Prices.tracker_price(s))
			if not paid then
				Now.note(why or "That didn't go through.")
			else
				G.remove_trackers(s.car)
				s.tracker, s.clean = false, true
				Now.note("Rafi: tracker's out. Nobody's following this one. " .. Prices.money(Prices.tracker_price(s)))
				Now.say("tracker removed for " .. Prices.money(Prices.tracker_price(s)))
				Sunshine.tell_marv("tracker", s.car)
				check_car(s)
			end
		elseif extra == "repair" then
			check_car(s)
			if not s.damaged then
				Now.note("Rafi: nothing to fix on this one.")
			else
				local price = Prices.repair_price(s)
				local paid, why = G.pay(price)
				if not paid then
					Now.note(why or "That didn't go through.")
				else
					G.repair(s.car)
					G.refit.start(s.car)
					s.damaged = false
					Now.note("Rafi: good as new. " .. Prices.money(price))
					Now.say("repaired for " .. Prices.money(price))
					s.check_t = 1.5 -- the game takes a moment to report the new health
					check_car(s)
				end
			end
		elseif extra == "leave" then
			leave()
		elseif extra == "presets" then
			check_car(s)
			if s.damaged then
				-- some presets come without tyres (world-only builds): after one, the car drove on its rims (sparks,
				-- grinding) until repaired, tyres on or not (2026-12-21). Leaving the page repairs it for free, so the
				-- page opens only on a sound car (else it'd be a free repair).
				Now.note("Rafi: let's fix it up first. Repair Vehicle, then the presets.")
			else
				s.preset_browsed = true
				s.level = 5
				local row = 1
				for i, p in s.presets do if p.hash == s.ver then row = i end end
				s.sel[5], s.top[5] = row, math.max(1, row - math.floor(Menu.ROWS_SHOWN / 2))
				s.preview_t, s.shown_preset = 0, nil
			end
		elseif extra == "factory" then
			if not s.keeps then
				Now.note("Register this car with Sunshine to keep parts.")
			elseif not s.factory_t and Swap.on_other_kit(s) then
				-- on another kit: the factory preset can't go on over it (the body goes); a fresh car from the factory
				local b = Prices.book_get(s.book_key)
				if b.spent > 0 then
					G.refund(b.spent, b.cash)
					Now.say(string.format("factory look: refunded %s for %d purchase(s)", Prices.money(b.spent), #b.log))
					Sunshine.tell_marv("factory", s.car)
				end
				Prices.book_put(s.book_key, { spent = 0, cash = 0, log = {} })
				Now.say(string.format("factory look: on another kit; preset %08X on a fresh car", s.factory))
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
				local ok, err = pcall(G.N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", s.car, s.factory)
				if ok then
					s.factory_t = 1.5
					s.bought += 1
					-- everything spent on this car back: a fresh start for a car the parts made a mess of
					local b = Prices.book_get(s.book_key)
					if b.spent > 0 then
						G.refund(b.spent, b.cash)
						Now.say(string.format("factory look: refunded %s for %d purchase(s)", Prices.money(b.spent), #b.log))
						Sunshine.tell_marv("factory", s.car)
						Now.note("Rafi: back to how it left the factory. " .. Prices.money(b.spent) .. " back.")
					else
						Now.note("Rafi: back to how it left the factory.")
					end
					Prices.book_put(s.book_key, { spent = 0, cash = 0, log = {} })
					Now.say(string.format("factory look: preset %08X applied", s.factory))
					-- no version any more: plain "Tempesta" again
					if s.ver then
						s.ver = nil
						s.title = Sunshine.set_version(s.car, 0) or s.base_title
					end
				else
					Now.note("Rafi: couldn't do that one.")
					Now.say("factory look failed: " .. tostring(err))
				end
			end
		elseif s.level == 5 then
			local p = s.presets[s.sel[5]]
			if not p or s.preset_settle then
				-- still settling from the last one
			elseif p.hash == s.ver and not s.shown_preset then
				Now.note("Already on.")
			elseif Presets.preset_wont[p.hash] then
				Now.note("Rafi: that one won't go on this vehicle.")
			elseif not s.keeps then
				Now.note("Register this car with Sunshine to keep parts.")
			elseif Swap.needs_new_car(s, p) and not (Swap.SWAP_READY or s.dev) then
				Now.note("Rafi: can't build that one whole yet. Not taking your money for half a car.")
			elseif Swap.needs_new_car(s, p) and s.game then
				Now.note("Rafi: it's on the state's books. I can't swap that one out.")
			elseif Swap.needs_new_car(s, p) then
				local price = Prices.preset_price(s, p)
				local paid, why, cash = G.pay(price)
				if not paid then
					Now.note(why or "That didn't go through.")
				else
					Prices.book_add(s, "Preset: " .. p.name, price, cash)
					Now.say(string.format("bought preset %s (%08X) for %s: a fresh car", p.name, p.hash, Prices.money(price)))
					Swap.start_swap(s, p, price, cash)
				end
			else
				local price = Prices.preset_price(s, p)
				local paid, why, cash = G.pay(price)
				if not paid then
					Now.note(why or "That didn't go through.")
				else
					Prices.book_add(s, "Preset: " .. p.name, price, cash)
					if not (s.pv and s.pv.p == p) and s.shown_preset ~= p.hash then Presets.start_preset(s, p) end
					s.ver = p.hash
					s.title = Sunshine.set_version(s.car, p.hash) or (if p.standout then p.name else s.base_title)
					s.bought += 1
					s.preset_settle = 1.5
					Now.note(p.name .. ": built.")
					Now.say(string.format("bought preset %s (%08X) for %s", p.name, p.hash, Prices.money(price)))
					Sunshine.tell_marv("preset", s.car)
				end
			end
		elseif s.level == 1 and entry and entry.kind == "group" then
			s.group = entry.group
			s.sel[2], s.top[2] = 1, 1
			enter_level(s, 2)
		elseif s.level == 2 then
			s.slot = s.by_group[s.group][s.sel[2]]
			enter_level(s, 3)
		else
			local item = item_at(s, s.sel[3])
			local slot: Parts.Slot = s.slot
			local price = 0
			if item ~= 0 then
				local idx = table.find(slot.parts, item) or 1
				price = Prices.price_of(s, slot, idx)
			end
			local paid, why, cash = true, nil, 0
			if item ~= slot.original and s.keeps and price > 0 and not Slots.won_t_fit[item] then paid, why, cash = G.pay(price) end
			if Slots.won_t_fit[item] then
				paid = true
				Now.note("Rafi: that one won't go on this vehicle.")
			elseif item == slot.original then
				Now.note("Already on.")
			elseif not s.keeps then
				Now.note("Register this car with Sunshine to keep parts.")
			elseif not paid then
				Now.note(why or "That didn't go through.")
			else
				if price > 0 then Prices.book_add(s, slot.name .. ": " .. Names.part_name(item), price, cash) end
				if slot.hash == Slots.ARMOR[1].slot and item ~= 0 then Sunshine.tell_marv("armor", s.car) end
				Parts.set_part(s.car, slot, item)
				slot.original = item
				s.bought += 1
				s.kit_dirty = false
				s.base_t = 1.5 -- what's on the car a moment from now is the new "came in with"
				Now.note(if item == 0 then "Back to stock." else Names.part_name(item) .. " fitted.")
				Now.say(string.format("bought %s: %s", slot.name, if item == 0 then "stock" else Names.part_name(item)))
			end
		end
	elseif got.b then
		if s.level == 3 then
			local slot: Parts.Slot = s.slot
			s.touched[slot.hash] = slot
			if slot.no_stock and s.shown and slot.on ~= slot.original then
				Now.note("Not kept: it shows until the car's put away.")
			end
			Parts.set_part(s.car, slot, slot.original)
			if Parts.is_kit(slot) and s.kit_dirty then Parts.undo_kit(s) end
			s.preview_t = 0
			s.level = 2
		elseif s.level == 5 then
			if not s.preset_settle then
				s.pv = nil
				if s.kit_dirty then Parts.undo_kit(s) end
				s.shown_preset = nil
			end
			s.preview_t = 0
			s.level = 1
			s.preset_fix_t = 1.0 -- free repair once its own parts (tyres too) are back on
		elseif s.level == 2 or s.level == 4 then
			s.level = 1
		end
		-- on the first page a tap of B does nothing (backing out too far drove you out): hold it, or pick Leave Rafi's
	end

	-- what the HUD draws this frame
	local list, crumb = rows_of(s)
	-- the heading, as the game's shops have it: where you came from in grey, where you are in white
	local parent, here = string.match(crumb, "^(.-)  >  (.+)$")
	if s.level == 1 then parent, here = nil, "Rafi's Garage" elseif not parent then parent, here = "Rafi's Garage", crumb end
	Now.view = { title = string.upper(here), parent = if parent then string.upper(parent) else nil,
		sub = if s.level == 1 then string.upper(crumb) else nil, bank = if (s.bank_hide or 0) > 0 then nil else s.bank, rows = list, sel = s.sel[s.level],
		top = s.top[s.level], keeps = s.keeps, level = s.level,
		warn = if s.level == 5 and s.keeps then PRESET_WARN
			elseif s.level == 3 and s.slot.no_stock then "No going back to stock here once changed: pick one you like."
			elseif s.level == 5 and s.presets[s.sel[5]] and s.presets[s.sel[5]].kit then
				(if (Swap.SWAP_READY or s.dev) then "Rafi swaps in a fresh car for this build: same papers, none of this car's parts."
					else "Rafi can't build this one whole yet: it comes out with no body.")
			elseif s.level == 5 then "A preset is a whole build: paint, parts and livery."
			else nil }
end

return Menu
