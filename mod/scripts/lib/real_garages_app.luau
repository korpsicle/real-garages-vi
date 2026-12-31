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
local Gear = require("real_garages_gear")
local Workshop = require("real_garages_workshop")
local Move = require("real_garages_move")
local Lang = require("real_garages_lang")
local Language = require("real_garages_language")
local T = Lang.t

local App = {}

-- The dev tools app (dev/scripts: marking spots, placing lots' spaces) is answered only with lib/real_garages_dev.luau
-- installed, which says which tools are on: tools/install.ps1 -Dev puts both there; they're never in a release.
local dev_ok, dev_conf = pcall(require, "real_garages_dev")
App.DEV = dev_ok == true
local DEV_ON: { [string]: boolean } = if App.DEV and type(dev_conf) == "table" and type(dev_conf.tools) == "table" then dev_conf.tools else {}
local DEV_APP = "ssr-dev"
local DEV_TOOL = { ["ssr.dev_mark"] = "mark", ["ssr.dev_near"] = "near", ["ssr.dev_add_slot"] = "slots", ["ssr.dev_reset_slots"] = "slots",
	["ssr.dev_bay"] = "bay", ["ssr.dev_bay_reset"] = "bay", ["ssr.dev_replay_msgs"] = "messages",
	["ssr.dev_fire_driver"] = "driver", ["ssr.dev_worst"] = "worst", ["ssr.dev_hide"] = "hide" }
local spending: (s: Core.State) -> any

-- Dev only: the lots' spaces empty, for pictures: your parked vehicles out of sight, and any empty one on a space or beside it (the game's own, one
-- of yours left out). They stay where they are, and nothing is saved. One you get into, or that's somewhere else by then, shows again.
local HIDE_NEAR_M, HIDE_ROUND_M = 90.0, 14.0
local hiding, hide_t = false, 0.0
local hidden: { [string]: boolean } = {}
function App.show_all()
	for h in hidden do if G.exists(h) then pcall(G.N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true) end end
	hidden, hiding = {}, false
end

function App.tick_hide(dt: number)
	hide_t -= dt
	if not hiding or hide_t > 0 or not Live.state then return end
	hide_t = 0.5
	local px, py, pz = G.pos(G.me())
	local spaces = {} -- those near you: there are too many to look at them all for each vehicle
	for _, lot in Data.lots do
		for _, p in Lots.slots(lot) do
			if G.dist(px, py, pz, p[1], p[2], p[3]) < HIDE_NEAR_M then table.insert(spaces, p) end
		end
	end
	local mine, last = G.current_vehicle(), G.last_vehicle()
	local function on_space(h: string): boolean
		local x, y, z = G.pos(h)
		for _, p in spaces do if G.dist(x, y, z, p[1], p[2], p[3]) < HIDE_ROUND_M then return true end end
		return false
	end
	local function show(h: string, on: boolean)
		hidden[h] = if on then nil else true
		if G.exists(h) then pcall(G.N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, on) end
	end
	local parked: { [string]: boolean } = {}
	for _, c in (Live.state :: Core.State).cars do
		local r = Live.R[c.id]
		local h = if r and c.state == "parked" then r.copy else nil
		if h and G.exists(h) and h ~= mine then parked[h] = true end
	end
	for h in hidden do
		if not G.exists(h) then hidden[h] = nil; continue end
		local x, y, z = G.pos(h)
		if h == mine or not parked[h] and (h == last or G.dist(px, py, pz, x, y, z) < HIDE_NEAR_M - HIDE_ROUND_M and not on_space(h)) then show(h, true) end
	end
	for h in parked do show(h, false) end
	for _, h in if #spaces > 0 then G.near_vehicles() else {} do
		if h ~= mine and h ~= last and not hidden[h] and G.driver_free(h) and on_space(h) then show(h, false) end
	end
end

-- A reply VISE won't take (too big) must not stop the script: the app gets the reason instead.
function App.reply(id, ok, v)
	local sent, err = pcall(vise.events.emit, "rgvi_phone.reply", { id = id, ok = ok, v = v })
	if not sent then
		Live.say("couldn't answer the app: " .. tostring(err))
		pcall(vise.events.emit, "rgvi_phone.reply", { id = id, ok = false, v = T("Sunshine couldn't answer: {why}", { why = tostring(err) }) })
	end
end

-- The nearest lot that takes this kind of vehicle (land, water; nil: any lot), and how far it is (lot_point).
local function lot_here(kind: string?): (any?, number?)
	local px, py, pz = G.pos(G.me())
	local best, best_d = nil, nil
	for _, lot in Data.lots do
		local s = Lots.lot_point(lot)
		if s and Live.lot_open(lot) and (kind == nil or Core.lot_takes(lot, kind :: string)) then
			local d = G.dist(px, py, pz, s[1], s[2], s[3])
			if best_d == nil or d < best_d then best, best_d = lot, d end
		end
	end
	return best, best_d
end

-- A free space at a lot for a model of this kind (or nil, and what to say): its number, "full" or the short reason, the long one.
local function space_for(s: Core.State, lot: any, model: string, kind: string): (number?, string?, string?)
	local n, land, size = #Lots.slots(lot), Facts.land_size(model), Facts.size_of(model)
	local slot, why, biggest
	if land then slot, why, biggest = Core.pick_land(s, lot, n, land) else slot, why, biggest = Core.pick_slot(s, lot, n, kind, size) end
	if slot then return slot, nil, nil end
	if why ~= "big" or not biggest then return nil, T("full"), T("{lot} is full.", { lot = lot.name }) end
	if land then
		local mine, most = T(Core.SIZES[land]), T(Core.SIZES[biggest])
		return nil, if biggest == 1 then T("takes standard size") else T("takes up to {size}", { size = most }),
			if biggest == 1 then T("This one's {size}. The free spaces at {lot} take standard size vehicles.", { size = mine, lot = lot.name })
				else T("This one's {size}. The free spaces at {lot} take vehicles up to {most}.", { size = mine, lot = lot.name, most = most })
	end
	return nil, T("takes up to {n} ft", { n = Core.feet(biggest) }),
		T("At {n} ft it's too big for {lot}. It takes up to {most} ft.", { n = Core.feet(size :: number), lot = lot.name, most = Core.feet(biggest) })
end

-- The vehicle you're in, and whether and where it can be registered. rafi: the car in Rafi's bay instead (0.11.0):
-- registered from there to one of your lots (o.lots, nearest first), and a tracker doesn't stop it (Rafi takes it out
-- as part of the job).
function App.current_offer(s: Core.State, rafi: string?): any
	local v = rafi or G.current_vehicle()
	if not v then return nil end
	local model = G.model(v)
	local o: any = { title = Facts.version_name(model, Facts.standout_seen(v)) or Facts.title(model),
		category = if Facts.info(model) then (Facts.info(model) :: any)[3] else "Unknown" } -- (a key too, here and on the page: the page translates it)
	for id, r in Live.R do
		if r.car == v or r.copy == v then
			o.registered = id
			return o
		end
	end
	-- one the game registered stays the game's: it keeps and brings that one itself (user, 2026-12-23)
	if G.game_registered(v) then
		o.why = T("Marv: the state already has this one on its books. I don't do seconds.")
		return o
	end
	local known = Facts.info(model)
	if not s.llc and known and Data.story_cars[(known :: any)[1]] then
		o.why = T("Marv: that one's yours already, and everybody in the Keys knows it. Bring me another.")
		return o
	end
	Facts.note_armed(v)
	local fee, exact = Facts.fee_of(model)
	o.fee = if fee then Live.cost(fee) else nil
	if not fee then o.why = T(tostring(exact)); return o end
	-- a car still carrying a tracker (a stolen one) isn't put on the books: Rafi takes trackers out (0.11.0)
	local trk = G.trackers_on(v)
	if #trk > 0 then
		-- "advanced" (the red icon, item 0xBCD8A25F, the one the tracker HUD names) or "standard" (yellow); the app
		-- shows which, either way Rafi takes it out first
		o.tracker = if table.find(trk, 0xBCD8A25F) then "advanced" else "standard"
		o.why = T("Marv: it's still carrying a tracker. Take it to Rafi's Garage first.")
		if not rafi then return o end
		o.why = nil
	end
	o.off_books = exact == "off_books"
	o.estimate = exact == false
	o.model = if Facts.info(model) then (Facts.info(model) :: any)[1] else model
	if exact == "armed" then
		local class = Facts.armed_class(model) :: string
		o.armed = { label = T(Data.armed.classes[class].label), listed = Data.armed.models[o.model] ~= nil or Data.armed.if_armed[o.model] ~= nil }
	end
	local kind = Facts.kind_of(model)
	if s.gift and kind == "land" then o.fee, o.gift, o.estimate = 0, true, false end -- the starter deal's free one
	local land = Facts.land_size(model)
	if land and land > 1 then o.size = T(Core.SIZES[land]) end
	local len = if kind == "water" or Core.is_air(kind) then Facts.length_of(model) else nil
	-- in an off-the-books category (a Cargobob, a Police Maverick), the size price times off_books_x
	local x = if Data.off_books[o.category] then Data.off_books_x else 1
	if x > 1 and (exact == "boat" or exact == "air") then o.off_books = true end
	if exact == "boat" then o.boat = { feet = Core.feet(len :: number), per_foot = Core.times(Data.boats.per_foot * x, Live.options.times) } end
	if kind == "water" and not rafi then o.scuba = Gear.offer(v, o.model) end
	if exact == "armed" then
		-- priced by its weapons, not its size: the size line still shows what it is
		o.air = { feet = Core.feet(len or 0), what = T(if kind == "heli" then "Helicopter" else "Plane") }
		o.off_books = false
	end
	if exact == "air" then
		o.air = { feet = Core.feet(len :: number),
			per_foot = Core.times(Data.aircraft[if kind == "heli" then "Helicopters" else "Planes"].per_foot * x, Live.options.times),
			what = T(if kind == "heli" then "Helicopter" else "Plane") }
	end
	if rafi then
		-- every lot you own that takes it, nearest first, with its free space (or why there's none)
		local px, py, pz = G.pos(v)
		local list = {}
		for _, lot in Data.lots do
			if s.lots[lot.id] and Core.lot_takes(lot, kind) then
				local slot, why = space_for(s, lot, model, kind)
				local p = Lots.lot_point(lot)
				table.insert(list, { id = lot.id, name = lot.name, slot = slot,
					space = if slot then Lots.space_name(lot, slot) else nil,
					d = if p then G.dist(px, py, pz, p[1], p[2], p[3]) else 1e9,
					why = why, full = why == T("full") }) -- (full: for Rafi's script, which may be a language behind)
			end
		end
		table.sort(list, function(a, b) return a.d < b.d end)
		o.lots = list
		for _, l in list do if l.slot then o.ok = true end end
		if #list == 0 then o.why = T("Marv: you need a Sunshine lot to keep it at first.")
		elseif not o.ok then o.why = T("Marv: no lot you own has a free space for this one.") end
		return o
	end
	local lot, d = lot_here(kind)
	if not (lot and s.lots[lot.id] and (d :: number) <= lot.radius) then
		o.why = T(if kind == "water" then "Bring it to one of your Sunshine slips to register it."
			elseif kind == "heli" then "Land it at one of your Sunshine helipads or hangars to register it."
			elseif kind == "plane" then "Bring it to one of your Sunshine hangars to register it."
			else "Drive it to one of your Sunshine lots, or Rafi's Garage, to register it.")
		return o
	end
	o.lot = lot.name
	-- the first free space that takes it and is big enough (an aircraft by its widest reach: length or wingspan)
	local slot, _, why = space_for(s, lot, model, kind)
	if not slot then o.why = why; return o end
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

-- The vehicles go to the page ahead of the status, in messages of their own (2026-12-29: with 64 spaces taken the status alone was over
-- 32 KiB). The status says which ones are its own (cars_at) and how many messages that was (cars_of); the page waits for all of them.
local PIECES = 5 -- a message: 19,000 bytes, and quotes are escaped again on the way
local cars_sent = 0
local function send_cars(cars: { any }): (string, number)
	local pieces = pack(cars)
	cars_sent += 1
	local at = string.format("%d-%d", math.floor(vise.time.clock() * 1000), cars_sent) -- the clock: a reloaded script counts from 0 again
	local of = math.ceil(#pieces / PIECES)
	for i = 1, of do
		vise.events.emit("rgvi_phone.to_page", { name = "ssr.cars", v = { at = at, i = i, of = of,
			text = table.move(pieces, (i - 1) * PIECES + 1, math.min(#pieces, i * PIECES), 1, {}) } })
	end
	return at, of
end

-- What a Spending entry is for, as shown: since 2026-12-21 the save keeps a lot's id, and "-" for the LLC and the
-- driver, instead of their names (the worst-case save was over our size target); older saves keep the full names.
local function spend_what(t: any): string
	if t.kind == "lot" then
		for _, lot in Data.lots do if lot.id == t.what then return lot.name end end
	elseif t.what == "-" and t.kind == "llc" then
		return "Sunshine Storage & Registry LLC"
	elseif t.what == "-" and t.kind == "driver" then
		return T("{name}, driver & mechanic", { name = Data.driver.name })
	end
	return if t.what == Gear.WHAT then T(t.what) else t.what
end

-- A vehicle's fields as the app gets them: the names once, then each vehicle's values in this order (false: hasn't got it)
local CAR_FIELDS = { "id", "title", "category", "standout", "parked", "state", "away", "coming", "lot", "slot", "space", "boat", "air", "kind",
	"out", "distance", "quote", "spent", "scuba", "pic" }

-- The pictures of your vehicles: rgvi-pictures puts the game's own beside the page (cars/<model>.jpg). Asked for when there's another model,
-- and now and then again: the game's file isn't always found the first time (the plugin skips what it has).
local pics_asked, pics_ago = "", 0
local function ask_pics(models: { [string]: boolean })
	local list = {}
	for m in models do table.insert(list, m) end
	table.sort(list)
	local all = table.concat(list, ",")
	pics_ago += 1
	if all == "" or (all == pics_asked and pics_ago < 40) then return end
	pics_asked, pics_ago = all, 0
	for i = 1, #list, 100 do -- (a text in an event is 4 KiB at most)
		pcall(vise.events.emit, "rgvi.pictures.want", { models = table.concat(list, ",", i, math.min(#list, i + 99)) })
	end
end

local function status(): any
	if not Live.state then return { open = false, why = T(Live.closed), version = Live.VERSION, lang = Lang.code } end
	local s = Live.state :: Core.State
	local px, py, pz = G.pos(G.me())
	local inside = G.current_vehicle()
	local lots = {}
	for _, lot in Data.lots do
		if lot.starter and not s.lots[lot.id] then continue end -- never listed: Marv gives it
		if not Live.lot_open(lot) then continue end
		local first = Lots.lot_point(lot)
		table.insert(lots, {
			id = lot.id, name = lot.name, area = lot.area, blurb = T(lot.blurb), price = Live.cost(lot.price),
			sell = if not lot.starter then Lots.sell_value(lot) else nil,
			owned = s.lots[lot.id] == true, slots = #Lots.slots(lot),
			water = Core.lot_takes(lot, "water"), max_ft = if lot.max_len_m then Core.feet(lot.max_len_m) else nil,
			spaces_text = if lot.spaces_text then T(lot.spaces_text) else nil, -- the listing's own line for a lot with mixed spaces (an airfield's stand and pad)
			-- "hangar" (takes planes) or "helipad" (helicopters only), nil for a lot or a marina
			air = if Core.lot_takes(lot, "land") then nil elseif Core.lot_takes(lot, "plane") then "hangar" elseif Core.lot_takes(lot, "heli") then "helipad" else nil,
			pad = if Core.lot_takes(lot, "land") and Core.lot_takes(lot, "heli") then true else nil, -- a lot with a helipad on it
			names = Lots.space_names(lot), sizes = Core.sizes_text(lot, #Lots.slots(lot), T),
			used = Core.used_slots(s, lot.id),
			distance = if first then math.floor(G.dist(px, py, pz, first[1], first[2], first[3])) else nil,
		})
	end
	-- A vehicle's row says nothing twice and leaves out what's false: it's all sent every 1.5 s. The page fills in the lot's name, and from `sends` the vehicle a delivery sends home.
	local cars, sends = {}, {}
	local pics: { [string]: boolean } = {}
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
		-- the vehicle a delivery of one of this kind would send home
		local kind = Facts.out_kind(c.model)
		if sends[kind] == nil and c.state == "parked" and not Facts.is_air(c.model) then
			local home = Out.next_home(kind, 1, inside)
			-- not yet if it's the last of its kind: only once you've used another
			sends[kind] = if home and not Facts.is_last(home) then Facts.car_title(home) else ""
		end
		local row: { [string]: any } = {
			id = c.id, title = Facts.car_title(c), category = if Facts.info(c.model) then (Facts.info(c.model) :: any)[3] else "",
			standout = if Facts.is_standout(c.model, c.ver) then true else nil,
			parked = if c.state == "parked" then true else nil, state = st, away = away, coming = coming,
			lot = c.lot, slot = c.slot, space = Lots.space_name(lot, c.slot),
			boat = if Facts.is_boat(c.model) then true else nil, air = if Facts.is_air(c.model) then true else nil, kind = Facts.kind_of(c.model), out = kind,
			distance = if sl then math.floor(G.dist(px, py, pz, sl[1], sl[2], sl[3])) else nil,
			quote = Delivery.quote(s, c), spent = s.cost[c.id] or 0,
			scuba = if Facts.is_boat(c.model) and Facts.info(c.model) then Gear.state(c, (Facts.info(c.model) :: any)[1]) else nil,
			pic = if Facts.info(c.model) then (Facts.info(c.model) :: any)[1] else nil, -- its model's name: its picture's
		}
		if row.pic then pics[row.pic] = true end
		local values = {}
		for i, k in CAR_FIELDS do values[i] = if row[k] == nil then false else row[k] end
		table.insert(cars, values)
	end
	ask_pics(pics)
	local msgs: { any }, unread = {}, 0
	for _, rec in s.msgs do
		local m = if rec.read ~= "s" then Mail.render_msg(rec) else nil
		if m then
			table.insert(msgs, m)
			if not m.read then unread += 1 end
		end
	end
	-- only the newest one's preview is shown (the home row): the others go without, on copies, since Mail keeps what it made
	for i = 1, #msgs - 1 do
		local m: any = table.clone(msgs[i])
		m.preview = nil
		msgs[i] = m
	end
	-- the lists go as JSON text in pieces (see pack); the app joins and unpacks them
	local cars_at, cars_of = send_cars(cars)
	pack_total = 0 -- the vehicles aren't in the status
	local out = {
		open = true, version = Live.VERSION, llc = s.llc, llc_fee = Live.cost(Data.llc_fee), scuba_price = Live.cost(Data.scuba.price), keep = math.max(1, Data.keep_out.car), bank = G.bank(), cash = G.cash(), packed = true,
		lots = pack(lots), cars_at = cars_at, cars_of = cars_of, car_fields = CAR_FIELDS, sends = sends, gift = s.gift, current = if Core.in_business(s) then App.current_offer(s) else nil, notes = Live.notes,
		from = Messages.from, messages = pack(msgs), unread = unread, texts = s.texts or "all", platform = Workshop.platform_on(),
		lang = Lang.code, lang_choice = Language.choice(), lang_game = Language.of_game() or false,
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
		table.insert(kinds, { id = k[1], name = T(k[2]), amount = v })
	end
	local recent = {}
	for i = #s.tx, 1, -1 do
		local t = s.tx[i]
		table.insert(recent, { kind = t.kind, amount = t.amount, what = spend_what(t), ago = math.max(0, s.day - t.day) })
	end
	return { total = total, kinds = kinds, recent = recent }
end

-- One that's off the books: whatever is in the world stays as an ordinary game car.
local function forget(id: number)
	local r = Live.R[id]
	if r then
		Marks.drop_blip(r)
		if G.exists(r.copy) then G.release(r.copy :: string) end
		if G.exists(r.car) then G.release(r.car :: string) end
		Live.R[id] = nil
	end
	Books.remember_pos(id, nil)
end

-- Puts v on the books at lot's space slot, for o.fee (o from current_offer). Shared by the app and Rafi's Garage.
-- extra: what else is on the bill (Rafi taking the tracker out), paid in the same payment: the bank takes one at a time.
-- scuba: the gear in the offer is wanted too, on the same bill.
function App.register_car(s: Core.State, v: string, lot: any, slot: number, o: any, extra: number?, scuba: boolean?): (boolean, string?)
	local gear = if scuba then o.scuba else nil
	local t = Core.copy(s)
	local car: Core.Car = { id = t.next, model = G.model(v), lot = lot.id, slot = slot, state = "out" }
	t.next += 1
	if o.gift then t.gift = false end
	table.insert(t.cars, car)
	Core.touch(t, car)
	Books.update_look(car, v)
	car.ver = Facts.standout_of(car.model, G.read_look(v)) -- a standout keeps its name on the books
	Core.charge(t, "reg", o.fee, Facts.car_title(car), car.id)
	if gear then
		Gear.in_look(car, gear.part)
		Core.charge(t, "reg", gear.price, Gear.WHAT, car.id)
	end
	local ok, why, cash = Books.pay_for(s, t, o.fee + (extra or 0) + (if gear then gear.price else 0))
	if not ok then return false, why end
	local r = Live.run(car.id)
	r.car, r.other, r.look_t = v, false, 0
	local eng, body = G.health(v)
	Mail.tell_marv("reg", { id = car.id, model = car.model, lot = car.lot, ver = car.ver, eng = eng, body = body })
	G.not_stolen(v)
	if gear then Gear.fit(car.id, v, gear.part, gear.price, cash > 0, { fee = o.fee, forget = forget }) end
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
	if not Live.state then return false, T(Live.closed) end
	local s = Live.state :: Core.State
	if fn == "ssr.form_llc" then
		if s.llc then return false, T("Your LLC is already formed.") end
		local t = Core.copy(s)
		t.llc = true
		Core.charge(t, "llc", Live.cost(Data.llc_fee), "-") -- the name comes from the kind (spend_what): fewer bytes in the save
		local ok, why = Books.pay_for(s, t, Live.cost(Data.llc_fee))
		if not ok then return false, why end
		Live.say("Sunshine Storage & Registry LLC formed")
	elseif fn == "ssr.buy_lot" then
		local lot = Live.LOTS[tostring(c.args and c.args[1])]
		if not s.llc then return false, T("Form your LLC first.") end
		if not lot or lot.starter or not Live.lot_open(lot) then return false, T("No such lot.") end
		if s.lots[lot.id] then return false, T("You already own {lot}.", { lot = lot.name }) end
		local t = Core.copy(s)
		t.lots[lot.id] = true
		Core.charge(t, "lot", Live.cost(lot.price), lot.id) -- the lot's id; its name is looked up when shown
		local ok, why = Books.pay_for(s, t, Live.cost(lot.price))
		if not ok then return false, why end
		Live.say("bought " .. lot.name)
	elseif fn == "ssr.sell_lot" then
		local lot = Live.LOTS[tostring(c.args and c.args[1])]
		if not lot or not Live.lot_open(lot) then return false, T("No such property.") end
		if lot.starter then return false, T("{lot} isn't yours to sell.", { lot = lot.name }) end
		if not s.lots[lot.id] then return false, T("You don't own {lot}.", { lot = lot.name }) end
		if Core.used_slots(s, lot.id) > 0 then
			return false, T("Move or cancel the vehicles kept at {lot} first.", { lot = lot.name })
		end
		local value = Lots.sell_value(lot)
		local t = Core.copy(s)
		t.lots[lot.id] = nil
		Core.charge(t, "lot", -value, lot.id) -- the lot's id; its name is looked up when shown
		local ok, why = Books.commit(t)
		if not ok then return false, why end
		if value > 0 then G.refund(value) end -- back to BuckMe (G.refund retries if the bank is busy)
		Live.lot_blip_t = 0 -- its marker changes at once (for sale again, or gone)
		Live.say(string.format("sold %s for $%d", lot.name, value))
	elseif fn == "ssr.register" then
		if not Core.in_business(s) then return false, T("You need a Sunshine space first.") end
		local o = App.current_offer(s)
		if not o then return false, T("Get in the vehicle you want to register.") end
		if o.registered then return false, T("This vehicle is already registered.") end
		if not o.ok then return false, o.why end
		local scuba = (c.args and c.args[1]) == "scuba"
		if scuba and not o.scuba then return false, T("The scuba gear doesn't go on this one any more.") end
		local v = G.current_vehicle() :: string
		local ok, why = App.register_car(s, v, lot_here(Facts.kind_of(G.model(v))), o.slot :: number, o, nil, scuba)
		if not ok then return false, why end
	elseif fn == "ssr.add_scuba" then
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, T("No such vehicle.") end
		local info = Facts.info(car.model) :: any
		if Gear.busy(car.id) then return false, T("One moment. It's being put on.") end
		if Live.delivery and Live.delivery.id == car.id then return false, T("Wait until it's here.") end
		-- it's put on for real, so the boat has to be there
		local r = Live.run(car.id)
		local h = if car.state == "out" then r.car else r.copy
		if not G.exists(h) then return false, T("Go to your boat first.") end
		local x, y, z = G.pos(h :: string)
		local px, py, pz = G.pos(G.me())
		if G.dist(px, py, pz, x, y, z) > Data.scuba.near_m then return false, T("Go to your boat first.") end
		if G.wrecked(h :: string) then return false, T("Not on a wreck. Have it fixed first.") end
		-- its look didn't load ("Builds not loaded"): with the gear written over it, its paint and parts would be gone for good
		if car.look and not Books.look(car.look) then return false, T("Its build didn't load. Load your save again.") end
		local gear = if info then Gear.offer(h :: string, info[1]) else nil
		if not gear then return false, T("It has scuba gear, or can't have any.") end
		local t = Core.copy(s)
		local mine = Core.car(t, car.id) :: Core.Car
		Books.update_look(mine, h :: string)
		Gear.in_look(mine, gear.part)
		Core.charge(t, "reg", gear.price, Gear.WHAT, car.id)
		local ok, why, cash = Books.pay_for(s, t, gear.price)
		if not ok then return false, why end
		Gear.fit(car.id, h :: string, gear.part, gear.price, cash > 0)
		Live.say(string.format("%s: scuba gear bought for $%d", Facts.car_title(car), gear.price))
	elseif fn == "ssr.deliver" then
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, T("No such vehicle.") end
		if Live.delivery or Live.sky then
			local other = Live.delivery and Core.car(s, Live.delivery.id)
			local car_name = if other then Facts.title(other.model) else T("vehicle")
			return false, if Live.delivery and Live.delivery.phase == "wait" then T("Your {car} is already on its way.", { car = car_name })
				else T("Your {car} is being seen to. One moment.", { car = car_name })
		end
		if G.wanted() > 0 then return false, T("Not with the cops on you. Lose them first.") end
		if Live.garage_hold then return false, T("Finish up at Rafi's first.") end
		local r = Live.run(car.id)
		local h = if car.state == "out" then r.car else r.copy
		if G.exists(h) and car.state == "out" then Out.note_out(car, r, h :: string) end -- the bill is for the damage it has now
		local q = Delivery.quote(s, car)
		local inside = G.current_vehicle()
		if q.action == nil then
			if Facts.is_air(car.model) and Core.damage(car) > 0 then return false, T("Marv's guys don't fly. Get closer to it.") end
			return false, T("It's right here, and there's nothing to fix.")
		elseif inside and inside == h then
			if q.action == "replace" then return false, T("Get out of the wreck first.") end
			local ok, speed = pcall(G.N, "ENTITY::GET_ENTITY_SPEED", "h->f32", inside)
			if ok and type(speed) == "number" and speed > 1 then return false, T("Stop first.") end
		end
		if s.due then return false, T("One moment. Your last order is being paid back.") end
		local t = Core.copy(s)
		-- in the save until it's done, so a load in between pays it back; a rebuild is done at once
		if q.action ~= "rebuild" and (q.free or q.total > 0) then
			t.due = { id = car.id, free = q.free, cash = Core.in_cash(q.total, G.cash()), delivery = q.delivery, repair = q.repair }
		end
		if q.free then
			t.runs += 1
			local ok, why = Books.commit(t)
			if not ok then return false, why end
		elseif q.total > 0 then
			local what = Facts.car_title(car)
			Core.charge(t, "delivery", q.delivery, what, car.id)
			Core.charge(t, "repair", q.repair, what, car.id)
			local ok, why = Books.pay_for(s, t, q.total)
			if not ok then return false, why end
		end
		if q.action == "rebuild" then
			Delivery.rebuild(car.id)
			return true, status()
		elseif q.action ~= "deliver" then
			Delivery.fix_here(car.id, q)
			return true, status()
		end
		-- a boat comes by water, and open water may be further off than a road
		local reach = if Facts.is_boat(car.model) then Data.water_delivery else Data.delivery
		local rings = {}
		local m = reach.min_m
		while m < reach.max_m do table.insert(rings, m); m += 20 end
		table.insert(rings, reach.max_m)
		Live.delivery = { id = car.id, t = 0, eta = Data.delivery.eta_s, phase = "wait", ring = 1, rings = rings, tries = 0, free = q.free }
		Live.say(string.format("%s requested for delivery (%s)", Facts.car_title(car),
			if q.free then "a free run" else string.format("$%d: $%d delivery, %.1f mi, $%d repairs", q.total, q.delivery, q.miles, q.repair)))
	elseif fn == "ssr.moves" then
		-- where a vehicle can be moved to; as JSON text in pieces, like the status's lists
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, T("No such vehicle.") end
		return true, pack(Move.places(s, car))
	elseif fn == "ssr.move" then
		local ok, why = Move.go(s, tonumber(c.args and c.args[1]), c.args and c.args[2], tonumber(c.args and c.args[3]),
			tonumber(c.args and c.args[4]), c.args and c.args[5])
		if not ok then return false, why end
	elseif fn == "ssr.hire_driver" then
		if s.driver then return false, T("{name} already works for you.", { name = Data.driver.name }) end
		local owns = false
		for id in s.lots do if not (Live.LOTS[id] and Live.LOTS[id].starter) then owns = true end end
		if not owns then return false, T("Marv only puts staff on a company that owns land.") end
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
		if not car then return false, T("No such vehicle.") end
		local r = Live.R[car.id]
		if car.state == "out" and not (r and G.exists(r.car)) and not car.pos and not Live.out_pos[tostring(car.id)] then
			return false, T("Nobody's seen it since you took it out, so there's no telling where it is.")
		end
		local x, y, z = Delivery.car_pos(car)
		if car.state == "parked" then
			local lot = Live.LOTS[car.lot]
			if lot and (lot.entrance or Core.lot_takes(lot, "water")) then
				local to = Lots.lot_gps(lot)
				if to then x, y, z = to[1], to[2], to[3] end
			end
		end
		if not x then return false, T("There's no telling where it is.") end
		local ok = pcall(G.N, "HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", x, y, z, 0)
		if not ok then return false, T("The map wouldn't take the destination.") end
		Live.say(Facts.car_title(car) .. ": map destination set")
	elseif fn == "ssr.gps_lot" then
		local lot = Live.LOTS[tostring(c.args and c.args[1])]
		if not lot or not Live.lot_open(lot) then return false, T("No such property.") end
		local to = Lots.lot_gps(lot)
		if not to then return false, T("There's no telling where it is.") end
		local ok = pcall(G.N, "HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", to[1], to[2], to[3], 0)
		if not ok then return false, T("The map wouldn't take the destination.") end
		Live.say(lot.name .. ": map destination set")
	elseif fn == "ssr.unregister" then
		local id = tonumber(c.args and c.args[1])
		local car = id and Core.car(s, id :: number)
		if not car then return false, T("No such vehicle.") end
		if Live.delivery and Live.delivery.id == car.id then
			Live.drop_delivery("its registration is being cancelled", nil)
			s = Live.state :: Core.State
			car = Core.car(s, car.id) :: Core.Car
		end
		local t = Core.copy(s)
		Core.remove_car(t, car.id)
		local ok, why = Books.commit(t)
		if not ok then return false, why end
		forget(car.id)
		Mail.tell_marv("cancel", car)
		Live.say(Facts.car_title(car) .. "'s registration cancelled")
	elseif fn == "ssr.read_all" then
		local ok, why = Mail.read_all()
		if not ok then return false, why end
	elseif fn == "ssr.set_texts" then
		local ok, why = Mail.set_texts(c.args and c.args[1])
		if not ok then return false, why end
	elseif fn == "ssr.set_platform" then
		local ok, why = Workshop.set_platform(c.args and c.args[1])
		if not ok then return false, why end
	elseif fn == "ssr.set_language" then
		local ok, why = Language.set(c.args and c.args[1])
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
	elseif fn == "ssr.dev_hide" then
		if hiding then App.show_all() else hiding, hide_t = true, 0 end
		Live.say("vehicles on the lots " .. (if hiding then "hidden" else "shown"))
		return true, if hiding then "What stands on the lots is hidden. It's still there: you can bump into it." else "The vehicles on the lots are back."
	elseif fn == "ssr.dev_worst" then
		-- to look at every space: the biggest vehicle each of your spaces takes, on all of them, in place of your own (back up the save first)
		-- one left out far off is held however far you go: let go (forget), and the game clears it
		local px, py, pz = G.pos(G.me())
		for _, c in s.cars do
			local r = Live.R[c.id]
			for _, h in (if r then { r.copy or "", r.car or "" } else {}) do
				if h == "" or not G.exists(h) or Facts.kind_of(c.model) ~= "land" then continue end
				local x, y, z = G.pos(h)
				local d = G.dist(px, py, pz, x, y, z)
				if d < 200 then return false, string.format("Your %s is %d ft away. Get 700 ft from it.", Facts.car_title(c), Core.feet(d)) end
			end
		end
		if Live.job or Live.delivery then return false, "Busy, try again in a moment." end
		local BIGGEST, keys = { "sandking_4dr", "brigade", "airbus", "dump" }, {}
		for key, m in require("real_garages_models") :: any do
			local i = table.find(BIGGEST, m[1])
			if i then keys[i] = key end
		end
		local t = Core.copy(s)
		local n = 0
		for i = #t.cars, 1, -1 do
			if Facts.kind_of(t.cars[i].model) == "land" then
				t.cost[t.cars[i].id] = nil
				table.remove(t.cars, i)
			end
		end
		for _, lot in Data.lots do
			for i = 1, if t.lots[lot.id] then #Lots.slots(lot) else 0 do
				if Core.slot_takes(lot, i, "land") and not Core.slot_owner(t, lot.id, i) then
					table.insert(t.cars, { id = t.next, model = keys[Core.slot_size(lot, i)], lot = lot.id, slot = i, state = "parked" })
					t.next += 1
					n += 1
				end
			end
		end
		for _, c in s.cars do if Facts.kind_of(c.model) == "land" then forget(c.id) end end
		local ok, why = Books.commit(t)
		if not ok then return false, why end
		Live.say(string.format("worst case: %d spaces have the biggest vehicle they take", n))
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
		App.reply(c.id, false, T("Something went wrong: {why}", { why = tostring(done) }))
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
