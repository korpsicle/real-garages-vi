-- Real Garages VI: the Sunshine app's calls ("ssr.*") and their answers, and registering a vehicle.

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local G = require("real_garages_game")
local Messages = require("real_garages_messages")
local Live = require("real_garages_live")
local Facts = require("real_garages_facts")
local Lots = require("real_garages_lots")
local Books = require("real_garages_books")
local Marks = require("real_garages_marks")
local Mail = require("real_garages_mail")
local Out = require("real_garages_out")
local Delivery = require("real_garages_delivery")
local Session = require("real_garages_session")

local App = {}

-- The dev tools app (dev/scripts: marking spots, placing lots' spaces) is answered only with lib/real_garages_dev.luau
-- installed, which says which tools are on: tools/install.ps1 -Dev puts both there; they're never in a release.
local dev_ok, dev_conf = pcall(require, "real_garages_dev")
App.DEV = dev_ok == true
local DEV_ON: { [string]: boolean } = if App.DEV and type(dev_conf) == "table" and type(dev_conf.tools) == "table" then dev_conf.tools else {}
local DEV_APP = "ssr-dev"
local DEV_TOOL = { ["ssr.dev_mark"] = "mark", ["ssr.dev_near"] = "near", ["ssr.dev_add_slot"] = "slots", ["ssr.dev_reset_slots"] = "slots",
	["ssr.dev_bay"] = "bay", ["ssr.dev_bay_reset"] = "bay", ["ssr.dev_replay_msgs"] = "messages",
	["ssr.dev_fire_driver"] = "driver" }
local spending: (s: Core.State) -> any

-- A reply VISE won't take (too big) must not stop the script: the app gets the reason instead.
function App.reply(id, ok, v)
	local sent, err = pcall(vise.events.emit, "rgvi_phone.reply", { id = id, ok = ok, v = v })
	if not sent then
		Live.say("couldn't answer the app: " .. tostring(err))
		pcall(vise.events.emit, "rgvi_phone.reply", { id = id, ok = false, v = "Sunshine couldn't answer: " .. tostring(err) })
	end
end

-- The nearest lot that takes this kind of vehicle (land, water; nil: any lot), and how far it is (lot_point).
local function lot_here(kind: string?): (any?, number?)
	local px, py, pz = G.pos(G.me())
	local best, best_d = nil, nil
	for _, lot in Data.lots do
		local s = Lots.lot_point(lot)
		if s and (kind == nil or Core.lot_takes(lot, kind :: string)) then
			local d = G.dist(px, py, pz, s[1], s[2], s[3])
			if best_d == nil or d < best_d then best, best_d = lot, d end
		end
	end
	return best, best_d
end

-- The vehicle you're in, and whether and where it can be registered. rafi: the car in Rafi's bay instead (0.11.0):
-- registered from there to one of your lots (o.lots, nearest first), and a tracker doesn't stop it (Rafi takes it out
-- as part of the job).
function App.current_offer(s: Core.State, rafi: string?): any
	local v = rafi or G.current_vehicle()
	if not v then return nil end
	local model = G.model(v)
	local o: any = { title = Facts.version_name(model, Facts.standout_seen(v)) or Facts.title(model),
		category = if Facts.info(model) then (Facts.info(model) :: any)[3] else "Unknown" }
	for id, r in Live.R do
		if r.car == v or r.copy == v then
			o.registered = id
			return o
		end
	end
	-- one the game registered stays the game's: it keeps and brings that one itself (user, 2026-12-23)
	if G.game_registered(v) then
		o.why = "Marv: the state already has this one on its books. I don't do seconds."
		return o
	end
	local known = Facts.info(model)
	if not s.llc and known and Data.story_cars[(known :: any)[1]] then
		o.why = "Marv: that one's yours already, and everybody in the Keys knows it. Bring me another."
		return o
	end
	Facts.note_armed(v)
	local fee, exact = Facts.fee_of(model)
	o.fee = if fee then Live.cost(fee) else nil
	if not fee then o.why = exact; return o end
	-- a car still carrying a tracker (a stolen one) isn't put on the books: Rafi takes trackers out (0.11.0)
	local trk = G.trackers_on(v)
	if #trk > 0 then
		-- "advanced" (the red icon, item 0xBCD8A25F, the one the tracker HUD names) or "standard" (yellow); the app
		-- shows which, either way Rafi takes it out first
		o.tracker = if table.find(trk, 0xBCD8A25F) then "advanced" else "standard"
		o.why = "Marv: it's still carrying a tracker. Take it to Rafi's Garage first."
		if not rafi then return o end
		o.why = nil
	end
	o.off_books = exact == "off_books"
	o.estimate = exact == false
	o.model = if Facts.info(model) then (Facts.info(model) :: any)[1] else model
	if exact == "armed" then
		local class = Facts.armed_class(model) :: string
		o.armed = { label = Data.armed.classes[class].label, listed = Data.armed.models[o.model] ~= nil }
	end
	local kind = Facts.kind_of(model)
	if s.gift and kind == "land" then o.fee, o.gift, o.estimate = 0, true, false end -- the starter deal's free one
	local len = if kind == "water" or Core.is_air(kind) then Facts.length_of(model) else nil
	-- in an off-the-books category (a Cargobob, a Police Maverick), the size price times off_books_x
	local x = if Data.off_books[o.category] then Data.off_books_x else 1
	if x > 1 and (exact == "boat" or exact == "air") then o.off_books = true end
	if exact == "boat" then o.boat = { feet = Core.feet(len :: number), per_foot = Data.boats.per_foot * x } end
	if exact == "armed" then
		-- priced by its weapons, not its size: the size line still shows what it is
		o.air = { feet = Core.feet(len or 0), what = if kind == "heli" then "Helicopter" else "Plane" }
		o.off_books = false
	end
	if exact == "air" then
		o.air = { feet = Core.feet(len :: number),
			per_foot = Data.aircraft[if kind == "heli" then "Helicopters" else "Planes"].per_foot * x,
			what = if kind == "heli" then "Helicopter" else "Plane" }
	end
	if rafi then
		-- every lot you own that takes it, nearest first, with its free space (or why there's none)
		local px, py, pz = G.pos(v)
		local list = {}
		for _, lot in Data.lots do
			if s.lots[lot.id] and Core.lot_takes(lot, kind) then
				local slot, why, biggest = Core.pick_slot(s, lot, #Lots.slots(lot), kind, Facts.size_of(model))
				local p = Lots.lot_point(lot)
				table.insert(list, { id = lot.id, name = lot.name, slot = slot,
					space = if slot then Lots.space_name(lot, slot) else nil,
					d = if p then G.dist(px, py, pz, p[1], p[2], p[3]) else 1e9,
					why = if slot then nil elseif why == "big" and biggest then
						string.format("takes up to %d ft", Core.feet(biggest)) else "full" })
			end
		end
		table.sort(list, function(a, b) return a.d < b.d end)
		o.lots = list
		for _, l in list do if l.slot then o.ok = true end end
		if #list == 0 then o.why = "Marv: you need a Sunshine lot to keep it at first."
		elseif not o.ok then o.why = "Marv: every lot you own is full for this one." end
		return o
	end
	local lot, d = lot_here(kind)
	if not (lot and s.lots[lot.id] and (d :: number) <= lot.radius) then
		o.why = if kind == "water" then "Bring it to one of your Sunshine slips to register it."
			elseif kind == "heli" then "Land it at one of your Sunshine helipads or hangars to register it."
			elseif kind == "plane" then "Bring it to one of your Sunshine hangars to register it."
			else "Drive it to one of your Sunshine lots, or Rafi's Garage, to register it."
		return o
	end
	o.lot = lot.name
	-- the first free space that takes it and is big enough (an aircraft by its widest reach: length or wingspan)
	local slot, why, biggest = Core.pick_slot(s, lot, #Lots.slots(lot), kind, Facts.size_of(model))
	if not slot then
		o.why = if why == "big" and biggest then string.format("At %d ft it's too big for %s. It takes up to %d ft.",
			Core.feet(Facts.size_of(model) :: number), lot.name, Core.feet(biggest)) else lot.name .. " is full."
		return o
	end
	o.ok, o.slot = true, slot
	return o
end

-- One list as JSON text for the app, cut into pieces VISE takes: an event's text values are 4 KiB at most
-- (max_event_string_bytes), its values 512 and the whole message 32 KiB. A piece never ends inside a UTF-8
-- character. The page joins the pieces and parses them. A status near the 32 KiB cap is logged once a session.
local PIECE = 3800
local pack_total, pack_warned = 0, false
local function pack(v: any): { string }
	local j = Core.json(v)
	local out, at = {}, 1
	while at <= #j do
		local stop = math.min(#j, at + PIECE - 1)
		-- back off a continuation byte (10xxxxxx) so a character isn't split
		while stop < #j and stop > at and bit32.band(string.byte(j, stop + 1), 0xC0) == 0x80 do stop -= 1 end
		table.insert(out, string.sub(j, at, stop))
		at = stop + 1
	end
	pack_total += #j
	return out
end

-- What a Spending entry is for, as shown: since 2026-12-21 the save keeps a lot's id, and "-" for the LLC and the
-- driver, instead of their names (the worst-case save was over our size target); older saves keep the full names.
local function spend_what(t: any): string
	if t.kind == "lot" then
		for _, lot in Data.lots do if lot.id == t.what then return lot.name end end
	elseif t.what == "-" and t.kind == "llc" then
		return "Sunshine Storage & Registry LLC"
	elseif t.what == "-" and t.kind == "driver" then
		return Data.driver.name .. ", driver & mechanic"
	end
	return t.what
end

local function status(): any
	if not Live.state then return { open = false, why = Live.closed, version = Live.VERSION } end
	local s = Live.state :: Core.State
	local px, py, pz = G.pos(G.me())
	local inside = G.current_vehicle()
	local lots = {}
	for _, lot in Data.lots do
		if lot.starter and not s.lots[lot.id] then continue end -- never listed: Marv gives it
		local first = Lots.lot_point(lot)
		table.insert(lots, {
			id = lot.id, name = lot.name, area = lot.area, blurb = lot.blurb, price = Live.cost(lot.price),
			owned = s.lots[lot.id] == true, slots = #Lots.slots(lot),
			water = Core.lot_takes(lot, "water"), max_ft = if lot.max_len_m then Core.feet(lot.max_len_m) else nil,
			spaces_text = lot.spaces_text, -- the listing's own line for a lot with mixed spaces (an airfield's stand and pad)
			-- "hangar" (takes planes) or "helipad" (helicopters only), nil for a lot or a marina
			air = if Core.lot_takes(lot, "plane") then "hangar" elseif Core.lot_takes(lot, "heli") then "helipad" else nil,
			names = lot.space_names,
			used = Core.used_slots(s, lot.id),
			distance = if first then math.floor(G.dist(px, py, pz, first[1], first[2], first[3])) else nil,
		})
	end
	local cars = {}
	for _, c in s.cars do
		local r = Live.R[c.id]
		local lot = Live.LOTS[c.lot]
		-- `state` and `away` are for the app's own wording:
		-- parked, with_you (you're in it), wrecked (while out), out (left somewhere, `away` m from you if known), home (on its way back)
		local st, away
		if c.state == "parked" then
			st = "parked"
		elseif r and inside and r.car == inside then
			st = "with_you"
		elseif r and G.exists(r.car) then
			-- what the script sees: it goes home once the game clears it, after you've used another vehicle
			local cx, cy, cz = G.pos(r.car :: string)
			st, away = "out", math.floor(G.dist(px, py, pz, cx, cy, cz))
		else
			local was = c.pos or Live.out_pos[tostring(c.id)]
			if was then
				st, away = "out", math.floor(G.dist(px, py, pz, was[1], was[2], was[3]))
			elseif r and r.other then
				st = "home"
			else
				st = "out" -- not seen since (your last car?)
			end
		end
		if r and r.fresh and st == "out" then st = "delivered" end
		-- wrecked while out, whether you're in it, beside it, or the game has cleared it away
		if c.state == "out" then
			local there = r and G.exists(r.car)
			if (there and G.wrecked((r :: Live.Run).car :: string)) or (not there and c.eng == 0 and c.body == 0) then st = "wrecked" end
		end
		local coming = if Live.delivery and Live.delivery.id == c.id and Live.delivery.phase ~= "here" then math.max(0, math.ceil(Live.delivery.eta - Live.delivery.t)) else nil
		local sl = Lots.slot_of(c)
		-- the vehicle a delivery of this one would send home
		local home = if c.state == "parked" and not Facts.is_air(c.model) then Out.next_home(Facts.out_kind(c.model), 1, inside) else nil
		if home and Facts.is_last(home) then home = nil end -- not yet: only once you've used another
		table.insert(cars, {
			sends = if home then Facts.car_title(home) else nil,
			id = c.id, title = Facts.car_title(c), category = if Facts.info(c.model) then (Facts.info(c.model) :: any)[3] else "",
			standout = Facts.version_name(c.model, c.ver) ~= nil,
			parked = c.state == "parked", state = st, away = away, coming = coming,
			lot = c.lot, lot_name = if lot then lot.name else c.lot, slot = c.slot, space = Lots.space_name(lot, c.slot),
			boat = Facts.is_boat(c.model), air = Facts.is_air(c.model), kind = Facts.kind_of(c.model),
			distance = if sl then math.floor(G.dist(px, py, pz, sl[1], sl[2], sl[3])) else nil,
			quote = Delivery.quote(s, c), spent = s.cost[c.id] or 0,
		})
	end
	local msgs, unread = {}, 0
	for _, rec in s.msgs do
		local m = if rec.read ~= "s" then Mail.render_msg(rec) else nil
		if m then
			table.insert(msgs, m)
			if not m.read then unread += 1 end
		end
	end
	-- the lists go as JSON text in pieces (see pack); the app joins and unpacks them
	pack_total = 0
	local out = {
		open = true, version = Live.VERSION, llc = s.llc, llc_fee = Live.cost(Data.llc_fee), keep = math.max(1, Data.keep_out.car), bank = G.bank(), cash = G.cash(), packed = true,
		lots = pack(lots), cars = pack(cars), gift = s.gift, current = if Core.in_business(s) then App.current_offer(s) else nil, notes = Live.notes,
		from = Messages.from, messages = pack(msgs), unread = unread,
		spending = pack(spending(s)),
		driver = { name = Data.driver.name, hired = s.driver, price = Live.cost(Data.driver.price), per_day = Data.driver.free_per_day,
			left = math.max(0, Data.driver.free_per_day - s.runs), offered = Core.msg(s, "driver") ~= nil },
	}
	-- quotes in the pieces are escaped again in the event: about a fifth more
	if pack_total > 24000 and not pack_warned then
		pack_warned = true
		Live.say(string.format("the app's status is %d bytes, near VISE's 32 KiB cap for one message", pack_total))
	end
	return out
end

-- What the company has spent, for the app's Spending page: totals by kind (all time), and the recent payments,
-- newest first, with how many in-game days ago each was.
local SPEND_KINDS = { { "reg", "Registrations" }, { "delivery", "Deliveries" }, { "repair", "Repairs" },
	{ "lot", "Lots" }, { "driver", "Staff" }, { "llc", "LLC" } }
spending = function(s: Core.State): any
	local kinds, total = {}, 0
	for _, k in SPEND_KINDS do
		local v = s.paid[k[1]] or 0
		total += v
		table.insert(kinds, { id = k[1], name = k[2], amount = v })
	end
	local recent = {}
	for i = #s.tx, 1, -1 do
		local t = s.tx[i]
		table.insert(recent, { kind = t.kind, amount = t.amount, what = spend_what(t), ago = math.max(0, s.day - t.day) })
	end
	return { total = total, kinds = kinds, recent = recent }
end

-- Puts v on the books at lot's space slot, for o.fee (o from current_offer). Shared by the app and Rafi's Garage.
-- extra: what else is on the bill (Rafi taking the tracker out), paid in the same payment: the bank takes one at a time.
function App.register_car(s: Core.State, v: string, lot: any, slot: number, o: any, extra: number?): (boolean, string?)
	local t = Core.copy(s)
	local car: Core.Car = { id = t.next, model = G.model(v), lot = lot.id, slot = slot, state = "out" }
	t.next += 1
	if o.gift then t.gift = false end
	table.insert(t.cars, car)
	Core.touch(t, car)
	Books.update_look(car, v, true)
	car.ver = Facts.standout_of(car.model, G.read_look(v)) -- a standout keeps its name on the books
	Core.charge(t, "reg", o.fee, Facts.car_title(car), car.id)
	local ok, why = Books.pay_for(s, t, o.fee + (extra or 0))
	if not ok then return false, why end
	local r = Live.run(car.id)
	r.car, r.other, r.look_t = v, false, 0
	local eng, body = G.health(v)
	Mail.tell_marv("reg", { id = car.id, model = car.model, lot = car.lot, ver = car.ver, eng = eng, body = body })
	G.not_stolen(v)
	Live.say(string.format("%s registered at %s (slot %d) for $%d%s", Facts.car_title(car), lot.name, car.slot, o.fee,
		if o.off_books then " (off the books; model " .. tostring(o.model) .. ")"
			elseif o.estimate then " (estimated; model " .. tostring(o.model) .. ")" else ""))
	return true, nil
end

-- The app asks for its status every 1.5 s while it's open: that's how we know it's on screen (for the right stick).
App.app_seen_t = -100.0

function App.handle(c: any): (boolean, any)
	local fn = c.fn
	if fn == "ssr.status" then
		App.app_seen_t = vise.time.clock()
		return true, status()
	end
	local dev = string.sub(fn, 1, 8) == "ssr.dev_"
	if fn == "ssr.dev_tools" then return true, DEV_ON end
	if dev and not DEV_ON[DEV_TOOL[fn] or ""] then return false, "That tool isn't switched on." end
	if not Live.state then return false, Live.closed end
	local s = Live.state :: Core.State
	if fn == "ssr.form_llc" then
		if s.llc then return false, "Your LLC is already formed." end
		local t = Core.copy(s)
		t.llc = true
		Core.charge(t, "llc", Live.cost(Data.llc_fee), "-") -- the name comes from the kind (spend_what): fewer bytes in the save
		local ok, why = Books.pay_for(s, t, Live.cost(Data.llc_fee))
		if not ok then return false, why end
		Live.say("Sunshine Storage & Registry LLC formed")
	elseif fn == "ssr.buy_lot" then
		local lot = Live.LOTS[tostring(c.args and c.args[1])]
		if not s.llc then return false, "Form your LLC first." end
		if not lot or lot.starter then return false, "No such lot." end
		if s.lots[lot.id] then return false, "You already own " .. lot.name .. "." end
		local t = Core.copy(s)
		t.lots[lot.id] = true
		Core.charge(t, "lot", Live.cost(lot.price), lot.id) -- the lot's id; its name is looked up when shown
		local ok, why = Books.pay_for(s, t, Live.cost(lot.price))
		if not ok then return false, why end
		Live.say("bought " .. lot.name)
	elseif fn == "ssr.register" then
		if not Core.in_business(s) then return false, "You need a Sunshine space first." end
		local o = App.current_offer(s)
		if not o then return false, "Get in the vehicle you want to register." end
		if o.registered then return false, "This vehicle is already registered." end
		if not o.ok then return false, o.why end
		local v = G.current_vehicle() :: string
		local ok, why = App.register_car(s, v, lot_here(Facts.kind_of(G.model(v))), o.slot :: number, o)
		if not ok then return false, why end
	elseif fn == "ssr.deliver" then
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, "No such vehicle." end
		if Live.delivery or Live.sky then
			local other = Live.delivery and Core.car(s, Live.delivery.id)
			return false, "Your " .. (if other then Facts.title(other.model) else "vehicle")
				.. (if Live.delivery and Live.delivery.phase == "wait" then " is already on its way." else " is being seen to. One moment.")
		end
		if G.wanted() > 0 then return false, "Not with the cops on you. Lose them first." end
		if Live.garage_hold then return false, "Finish up at Rafi's first." end
		local r = Live.run(car.id)
		local h = if car.state == "out" then r.car else r.copy
		if G.exists(h) and car.state == "out" then Out.note_out(car, r, h :: string) end -- the bill is for the damage it has now
		local q = Delivery.quote(s, car)
		local inside = G.current_vehicle()
		if q.action == nil then
			if Facts.is_air(car.model) and Core.damage(car) > 0 then return false, "Marv's guys don't fly. Get closer to it." end
			return false, "It's right here, and there's nothing to fix."
		elseif inside and inside == h then
			if q.action == "replace" then return false, "Get out of the wreck first." end
			local ok, speed = pcall(G.N, "ENTITY::GET_ENTITY_SPEED", "h->f32", inside)
			if ok and type(speed) == "number" and speed > 1 then return false, "Stop first." end
		end
		local cash = 0
		if q.free then
			local t = Core.copy(s)
			t.runs += 1
			local ok, why = Books.commit(t)
			if not ok then return false, why end
		elseif q.total > 0 then
			local t = Core.copy(s)
			local what = Facts.car_title(car)
			Core.charge(t, "delivery", q.delivery, what, car.id)
			Core.charge(t, "repair", q.repair, what, car.id)
			local ok, why, took = Books.pay_for(s, t, q.total)
			if not ok then return false, why end
			cash = took
		end
		if q.action == "rebuild" then
			Delivery.rebuild(car.id)
			return true, status()
		elseif q.action ~= "deliver" then
			Delivery.fix_here(car.id, q, cash)
			return true, status()
		end
		-- a boat comes by water, and open water may be further off than a road
		local reach = if Facts.is_boat(car.model) then Data.water_delivery else Data.delivery
		local rings = {}
		local m = reach.min_m
		while m < reach.max_m do table.insert(rings, m); m += 20 end
		table.insert(rings, reach.max_m)
		Live.delivery = { id = car.id, t = 0, eta = Data.delivery.eta_s, phase = "wait", ring = 1, rings = rings, tries = 0,
			paid = if q.free then 0 else q.total, cash = cash, free = q.free, fee_delivery = q.delivery, fee_repair = q.repair }
		Live.say(string.format("%s requested for delivery (%s)", Facts.car_title(car),
			if q.free then "a free run" else string.format("$%d: $%d delivery, %.1f mi, $%d repairs", q.total, q.delivery, q.miles, q.repair)))
	elseif fn == "ssr.hire_driver" then
		if s.driver then return false, Data.driver.name .. " already works for you." end
		local owns = false
		for id in s.lots do if not (Live.LOTS[id] and Live.LOTS[id].starter) then owns = true end end
		if not owns then return false, "Marv only puts staff on a company that owns land." end
		local t = Core.copy(s)
		t.driver, t.runs = true, 0
		Core.charge(t, "driver", Live.cost(Data.driver.price), "-")
		local ok, why = Books.pay_for(s, t, Live.cost(Data.driver.price))
		if not ok then return false, why end
		Live.say(Data.driver.name .. " hired: driver & mechanic")
	elseif fn == "ssr.dev_fire_driver" then
		local t = Core.copy(s)
		t.driver, t.runs = false, 0
		local kept = {}
		for _, m in t.msgs do if m.id ~= "driver" and m.id ~= "driver_hired" then table.insert(kept, m) end end
		t.msgs = kept
		local ok, why = Books.commit(t)
		if not ok then return false, why end
		Live.say(Data.driver.name .. " let go (dev tool); Marv's offer will come again")
	elseif fn == "ssr.gps" then
		-- a map destination on the vehicle: its space, where it is now, or where it was last seen
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, "No such vehicle." end
		local r = Live.R[car.id]
		if car.state == "out" and not (r and G.exists(r.car)) and not car.pos and not Live.out_pos[tostring(car.id)] then
			return false, "Nobody's seen it since you took it out, so there's no telling where it is."
		end
		local x, y, z = Delivery.car_pos(car)
		if car.state == "parked" then
			local lot = Live.LOTS[car.lot]
			if lot and (lot.entrance or Core.lot_takes(lot, "water")) then
				local to = Lots.lot_gps(lot)
				if to then x, y, z = to[1], to[2], to[3] end
			end
		end
		if not x then return false, "There's no telling where it is." end
		local ok = pcall(G.N, "HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", x, y, z, 0)
		if not ok then return false, "The map wouldn't take the destination." end
		Live.say(Facts.car_title(car) .. ": map destination set")
	elseif fn == "ssr.gps_lot" then
		local lot = Live.LOTS[tostring(c.args and c.args[1])]
		if not lot then return false, "No such property." end
		local to = Lots.lot_gps(lot)
		if not to then return false, "There's no telling where it is." end
		local ok = pcall(G.N, "HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", to[1], to[2], to[3], 0)
		if not ok then return false, "The map wouldn't take the destination." end
		Live.say(lot.name .. ": map destination set")
	elseif fn == "ssr.unregister" then
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, "No such vehicle." end
		local t = Core.copy(s)
		Core.remove_car(t, car.id)
		local ok, why = Books.commit(t)
		if not ok then return false, why end
		local r = Live.R[car.id]
		if Live.delivery and Live.delivery.id == car.id then Live.delivery = nil end
		if r then
			Marks.drop_blip(r)
			-- whatever is in the world stays as an ordinary game car
			if G.exists(r.copy) then G.release(r.copy :: string) end
			if G.exists(r.car) then G.release(r.car :: string) end
			Live.R[car.id] = nil
		end
		Books.remember_pos(car.id, nil)
		Mail.tell_marv("cancel", car)
		Live.say(Facts.car_title(car) .. "'s registration cancelled")
	elseif fn == "ssr.read_all" then
		local ok, why = Mail.read_all()
		if not ok then return false, why end
	elseif fn == "ssr.dev_replay_msgs" then
		-- dev tool: forgets every message so they arrive again, with their notices
		local t = Core.copy(s)
		t.msgs, t.said = {}, {}
		local ok, why = Books.commit(t)
		if not ok then return false, why end
		Live.pending, Live.next_msg_t = {}, Live.clock + 3
		Live.say("Marv's messages cleared; they arrive again")
	elseif fn == "ssr.dev_mark" then
		-- just records where you stand and face, for a new lot (log and vise.storage "dev_marks")
		local me = G.me()
		local x, y, z = G.pos(me)
		local marks = vise.storage.get("dev_marks")
		if type(marks) ~= "table" then marks = {} end
		local line = string.format("{ %.2f, %.2f, %.2f, %.2f },", x, y, z, G.heading(me))
		table.insert(marks, line)
		vise.storage.set("dev_marks", marks)
		Live.say(string.format("spot %d marked: %s", #marks, line))
	elseif fn == "ssr.dev_near" then
		-- every vehicle around you, and what Sunshine and the game think it is
		local px, py, pz = G.pos(G.me())
		local list, last = G.near_vehicles(), G.last_vehicle()
		local function away(h: string): number
			local x, y, z = G.pos(h)
			return G.dist(px, py, pz, x, y, z)
		end
		table.sort(list, function(a, b) return away(a) < away(b) end)
		for i, h in list do
			if i > 13 then break end -- VISE takes 16 log lines a tick, and cuts a long one
			local x, y, z = G.pos(h)
			local whose = "not ours"
			for id, r in Live.R do
				local c = Core.car(s, id)
				if c and r.copy == h then whose = "ours, " .. Facts.car_title(c) .. " on its space" end
				if c and r.car == h then whose = "ours, " .. Facts.car_title(c) .. " out" end
			end
			vise.log(string.format("[real-garages] near %d: %s, %.1f %.1f %.1f (%.0f m), %s, type %d%s%s%s, %s by the search", i, Facts.title(G.model(h)),
				x, y, z, away(h), whose, G.pop_type(h), if h == last then ", last car" else "",
				if G.game_registered(h) then ", the game's own" else "", if G.wrecked(h) then ", wrecked" else "", if G.found_by_search(h) then "found" else "NOT found"))
		end
		Live.say(string.format("%d vehicles near you, listed in the log", #list))
	elseif fn == "ssr.dev_bay" then
		-- Rafi's bay where you are (in a car: where the car is), facing your way; 4 m counts as in it
		local me = G.me()
		local v = G.current_vehicle()
		local at = v or me
		local x, y, z = G.pos(at)
		vise.storage.set("garage_bay", { x, y, z, G.heading(at), 4 })
		vise.log(string.format("[real-garages] Rafi's bay put at { %.2f, %.2f, %.2f, %.2f }", x, y, z, G.heading(at)))
		Live.say("Rafi's bay moved here")
	elseif fn == "ssr.dev_bay_reset" then
		vise.storage.set("garage_bay", nil)
		Live.say("Rafi's bay back to the data file's")
	elseif fn == "ssr.dev_add_slot" or fn == "ssr.dev_reset_slots" then
		local lot = lot_here()
		if not lot then return false, "No lot." end
		local dev = Lots.dev_slots
		if fn == "ssr.dev_reset_slots" then
			dev[lot.id] = nil
			Live.say(lot.name .. ": slots back to the data file's")
		else
			local me = G.me()
			local x, y, z = G.pos(me)
			local first = Lots.lot_point(lot)
			if first and G.dist(x, y, z, first[1], first[2], first[3]) > lot.radius then
				return false, "No lot here. Use Mark spot for a new lot's spaces."
			end
			for i, q in Lots.slots(lot) do
				if G.dist(x, y, z, q[1], q[2], q[3]) < 1.5 then
					return false, string.format("Slot %d is already here.", i)
				end
			end
			local list = dev[lot.id] or {}
			table.insert(list, { math.floor(x * 100 + 0.5) / 100, math.floor(y * 100 + 0.5) / 100,
				math.floor(z * 100 + 0.5) / 100, math.floor(G.heading(me) * 100 + 0.5) / 100 })
			dev[lot.id] = list
			local lines = {}
			for _, p in list do table.insert(lines, string.format("{ %.2f, %.2f, %.2f, %.2f },", p[1], p[2], p[3], p[4])) end
			vise.log("[real-garages] " .. lot.name .. " placed slots for real_garages_data.luau:\n" .. table.concat(lines, "\n"))
			Live.say(string.format("%s: slot %d placed here", lot.name, #Lots.slots(lot)))
		end
		vise.storage.set("dev_slots", dev)
		-- cars on the lot are placed again
		Session.forget_world()
	else
		return false, "unknown call " .. tostring(fn)
	end
	if dev then return true, Live.notes[1] end -- the dev app shows what was just done
	return true, status()
end

-- Answers the app's oldest call, one a frame: VISE stops the script for good past 120,000 steps in a frame, and a status alone is a good part
-- of that. They pile up while the game is paused, or two just meet (2026-12-24: a delivery and the app's own look at the status). Every call
-- but a few is answered with the status, so the status calls right behind it get that same answer. True if there was one.
local WAITING = 4 -- the page asks every 1.5 s and gives up after 5: it doesn't wait for older ones any more
function App.answer(): boolean
	local c = table.remove(Live.queued, 1)
	if not c then return false end
	local ok, done, v = pcall(App.handle, c)
	if not ok then
		Live.say("call failed: " .. tostring(done))
		App.reply(c.id, false, "Something went wrong: " .. tostring(done))
		return true
	end
	App.reply(c.id, done, v)
	if not done or type(v) ~= "table" or v.open == nil then return true end -- (a dev tool's answer isn't a status)
	local n = 0
	while Live.queued[n + 1] and Live.queued[n + 1].fn == "ssr.status" do n += 1 end
	if n == 0 then return true end
	App.app_seen_t = vise.time.clock()
	for i = math.max(1, n - WAITING + 1), n do App.reply(Live.queued[i].id, true, v) end
	Live.queued = table.move(Live.queued, n + 1, #Live.queued, 1, {})
	return true
end

vise.events.on("rgvi_phone.call", function(c)
	if type(c.fn) ~= "string" or string.sub(c.fn, 1, 4) ~= "ssr." then return end
	-- dev calls only from the dev app, and only those
	local dev = string.sub(c.fn, 1, 8) == "ssr.dev_"
	if not ((c.app == "sunshine" and not dev) or (App.DEV and c.app == DEV_APP and dev)) then return end
	if c.fn == "ssr.version" then return App.reply(c.id, true, Live.VERSION) end
	table.insert(Live.queued, c)
end)

return App
