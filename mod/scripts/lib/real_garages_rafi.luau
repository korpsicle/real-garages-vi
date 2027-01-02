-- Real Garages VI: what Rafi's Garage (real_garages_garage.luau) asks of the main script, as VISE exports.

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local G = require("real_garages_game")
local Plates = require("real_garages_plates")
local Live = require("real_garages_live")
local Facts = require("real_garages_facts")
local Lots = require("real_garages_lots")
local Books = require("real_garages_books")
local Mail = require("real_garages_mail")
local Out = require("real_garages_out")
local App = require("real_garages_app")
local Workshop = require("real_garages_workshop")
local Trailer = require("real_garages_trailer")
local Lang = require("real_garages_lang")
local T = Lang.t

local Rafi = {}

-- Rafi's Garage ---------------------------------------------------------------------------------------------
-- The shop is its own script (real_garages_garage.luau), so its camera and menu never share this script's step budget.
-- It asks here where the bay is and whose car it's looking at, and tells us when to leave a car's look alone.

local WORKSHOP_M = 400 -- this near to one of the workshop's spots, that's the Rafi you're coming to

local function garage_radius(): number
	local b = vise.storage.get("garage_bay")
	return if type(b) == "table" and #b >= 5 then b[5] else Data.garage.radius
end

pcall(vise.exports.provide, "real_garages.garage", function(h: string?)
	local b = Lots.garage_bay()
	local out: any = { name = Data.garage.name, x = b[1], y = b[2], z = b[3], heading = b[4], radius = garage_radius(),
		dev = App.DEV, lang = Lang.code, open = Live.gen ~= nil, inside = Data.garage.inside, inside_max = Data.garage.inside_max,
		long_exit = Data.garage.long_exit, long_min = Data.garage.long_min,
		door = Data.garage.door, gen = Live.gen, free = Live.options.free, times = Live.options.times, armor = Live.options.armor, book = if Live.state then (Live.state :: Core.State).book else nil,
		receipts_in = Live.state ~= nil and (Live.state :: Core.State).receipts_in == true }
	-- out at Wild Hog Point it's one of his places there: no door, no roof, the vehicle stays where it is
	local px, py, pz = G.pos(G.me())
	local spot = Workshop.spot(px, py, pz, WORKSHOP_M)
	if spot then
		out.name, out.hog, out.water, out.takes = spot.name, true, spot.water == true, spot.takes
		out.rate = spot.rate
		out.x, out.y, out.z, out.heading, out.radius = spot.at[1], spot.at[2], spot.at[3], spot.at[4], spot.radius
		out.inside, out.door, out.long_exit = nil, nil, nil
	end
	if h and G.exists(h) then
		out.title = Facts.title(G.model(h))
		out.base_title = out.title
		out.arm_fee = Facts.arm_fee(G.model(h))
		local mi = Facts.info(G.model(h))
		out.model_name = if mi and not Facts.is_custom(G.model(h)) then string.lower(mi[1]) else nil -- (Rafi has no parts for a custom vehicle)
		out.class = if mi then mi[3] else nil
		for id, r in Live.R do
			if r.car == h or r.copy == h then out.sunshine = id end
		end
		local c = if out.sunshine and Live.state then Core.car(Live.state :: Core.State, out.sunshine) else nil
		if c then
			out.arm_fee = Facts.arm_fee(G.model(h), (Live.state :: Core.State).cost[c.id])
			out.ver = c.ver
			out.title = Facts.car_title(c)
		else
			local ver = Facts.standout_seen(h)
			if ver then out.found_ver, out.title = ver, Facts.version_name(G.model(h), ver) or out.title end
		end
		out.game = G.game_registered(h)
	end
	return out
end)

-- This playthrough's id, for Rafi's book. A save with no Sunshine car has none until its first purchase at Rafi's (a car
-- the game registered): made and put in the ledger then. nil when the ledger can't be written.
pcall(vise.exports.provide, "real_garages.book_id", function()
	if not Live.state then return nil end
	local s = Live.state :: Core.State
	if s.book then return s.book end
	local t = Core.copy(s)
	t.book = Books.new_book()
	local ok, why = Books.commit(t)
	if not ok then Live.say("no playthrough id for Rafi's book: " .. tostring(why)); return nil end
	return t.book
end)

-- Rafi's receipts, for the refund: in the save with the rest of its records, so they go back with it (2026-12-23).
pcall(vise.exports.provide, "real_garages.receipt", function(key: string)
	return if Live.state and type(key) == "string" then (Live.state :: Core.State).receipts[key] else nil
end)

-- Whether the save has room for what Rafi is about to be paid for: his book, and the car's new look, are written after the payment.
-- A look of 207 parts, the most seen, 21 of them in full, is under 300 bytes; the game keeps the parts of a car it registered itself.
-- Without Sunshine's records it can't be told, and nothing of ours is at stake.
local LOOK_BYTES, RECEIPT_BYTES = 400, 60
pcall(vise.exports.provide, "real_garages.room", function(sunshine: boolean?)
	if not Live.state or Live.gen == nil then return true end
	local ok, why = Live.records.room(Live.gen :: number, Live.state, if sunshine then LOOK_BYTES + RECEIPT_BYTES else RECEIPT_BYTES)
	if not ok then Live.say("no room in the save for more of Rafi's work: " .. tostring(why)) end
	return ok
end)

-- b: { spent, cash } or nil for none. imported: with the last of what the old shared file had. True, or false and why.
pcall(vise.exports.provide, "real_garages.receipt_set", function(key: string?, b: any, imported: boolean?)
	if not Live.state then return false, T(Live.closed) end
	local s = Live.state :: Core.State
	local id = if key then tonumber(string.match(key, "^ss:(%d+):")) else nil
	if id and b and not Core.car(s, id) then return true end -- not on our books any more: nothing to keep
	local t = Core.copy(s)
	if key then t.receipts[key] = if b then { spent = b.spent, cash = b.cash } else nil :: any end
	if imported then t.receipts_in = true end
	return Books.commit(t)
end)

-- Rafi's Presets (0.13.0): h was made into version ver (0 or nil: Back to Factory Look, no version). Its name goes on
-- the books with it. Returns the car's name now, or nil when h isn't one of ours.
pcall(vise.exports.provide, "real_garages.set_version", function(h: string, ver: number?)
	if not Live.state or not h then return nil end
	local s = Live.state :: Core.State
	for _, c in s.cars do
		local r = Live.R[c.id]
		if r and (r.car == h or r.copy == h) then
			local new = if ver and ver ~= 0 then ver else nil
			if c.ver ~= new then
				c.ver = new
				Books.commit(s)
				Live.say(string.format("%s: version %s", Facts.car_title(c), if new then string.format("%08X", new) else "cleared"))
			end
			return Facts.car_title(c)
		end
	end
	return nil
end)

-- Rafi's fresh-car swap (0.13.0): a build on another mod kit (Valiant Tempesta) only takes on a newly made car, so
-- Rafi makes one, seats you in it and asks here to move the books over: old's record is new's now (same lot, same
-- space). True when old was one of ours.
pcall(vise.exports.provide, "real_garages.swap_car", function(old: string, new: string)
	if not Live.state or not old or not new then return false end
	for id, r in Live.R do
		if r.car == old or r.copy == old then
			if r.car == old then r.car = new end
			if r.copy == old then r.copy = new end
			if r.made == old then r.made = nil end
			r.built = new
			r.other, r.look_t = false, 0
			local c = Core.car(Live.state :: Core.State, id)
			Live.say((if c then Facts.car_title(c) else tostring(id)) .. ": swapped for a fresh car at Rafi's")
			return true
		end
	end
	return false
end)

-- Rafi's swap, the fallback: an old car Rafi's delete and the plugin's (which removes only cars no script holds)
-- both left is deleted by Sunshine, which may hold it. Off its books first (swap_car did that), never the car you're in.
pcall(vise.exports.provide, "real_garages.drop_car", function(h: string)
	if not h or not G.exists(h) then return true end
	if h == G.current_vehicle() then Live.say("drop_car: not the car you're in"); return false end
	for id, r in Live.R do
		if r.car == h or r.copy == h then Live.say("drop_car: still on the books (" .. tostring(id) .. ")"); return false end
	end
	pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
	pcall(G.N, "ENTITY::DETACH_ENTITY", "h,b,b->", h, false, false)
	G.remove(h)
	if G.exists(h) then G.remove_own(h) end
	return not G.exists(h)
end)

-- Registering at Rafi's (0.11.0). offer: what Marv would charge for h and the lots it could go to. register: puts h
-- on the books at that lot (its first free space). The shop takes the tracker out right after.
local function rafi_offer(h: string): any
	if not Live.state then return { why = T("Sunshine isn't open: {why}", { why = T(tostring(Live.closed)) }) } end
	local s = Live.state :: Core.State
	if not Core.in_business(s) then return { why = T("Marv: we haven't met. I'll be in touch.") } end
	if not G.exists(h) then return { why = T("No car here.") } end
	local o = App.current_offer(s, h)
	if o and o.registered then return { registered = o.registered } end
	return o or { why = T("No car here.") }
end

pcall(vise.exports.provide, "real_garages.reg_offer", function(h: string)
	local o = rafi_offer(h)
	return { ok = o.ok == true, fee = o.fee, why = o.why, lots = o.lots, registered = o.registered,
		off_books = o.off_books, estimate = o.estimate }
end)

-- h's real paint, from its saved look: what a cheap respray covers. nil when Sunshine doesn't know it.
pcall(vise.exports.provide, "real_garages.old_paint", function(h: string)
	if not Live.state or not h then return nil end
	for _, c in (Live.state :: Core.State).cars do
		local r = Live.R[c.id]
		if r and (r.car == h or r.copy == h) then return Books.old_paint(c) end
	end
	return nil
end)

-- The text of its own on h's license plate, or nil; and a new one (nil: none any more). True when it's in the save.
local function ours(h: string): Core.Car?
	if not Live.state or not h then return nil end
	for _, c in (Live.state :: Core.State).cars do
		local r = Live.R[c.id]
		if r and (r.car == h or r.copy == h) then return c end
	end
	return nil
end
pcall(vise.exports.provide, "real_garages.plate", function(h: string)
	local c = ours(h)
	return if c then c.plate else nil
end)
pcall(vise.exports.provide, "real_garages.set_plate", function(h: string, text: string?)
	local c = ours(h)
	if not c or G.game_registered(h) then return false end
	local t = Core.copy(Live.state :: Core.State)
	local car = Core.car(t, c.id) :: Core.Car
	car.plate = if text then Plates.clean(text) else nil
	local ok = Books.commit(t)
	if ok then Live.say(string.format("%s: plate %s", Facts.car_title(car), car.plate or "its own again")) end
	return ok
end)

-- What Rafi did to h, for Marv to write about: "preset", "factory", "tracker", "spent" or "armor".
pcall(vise.exports.provide, "real_garages.tell_marv", function(what: string, h: string)
	if not Live.state or not h or not G.exists(h) then return false end
	for _, c in (Live.state :: Core.State).cars do
		local r = Live.R[c.id]
		if r and (r.car == h or r.copy == h) then Mail.tell_marv(what, c); return true end
	end
	if what == "tracker" then Mail.tell_marv(what, { model = G.model(h) }) end -- one of yours or not, he took it out
	return true
end)

pcall(vise.exports.provide, "real_garages.reg_register", function(h: string, lot_id: string, tracker: number?)
	local o = rafi_offer(h)
	if o.registered then return { ok = false, why = T("Already registered.") } end
	-- tracker: Rafi takes it out once this is paid; his price, on the same bill
	if not tracker and #G.trackers_on(h) > 0 then return { ok = false, why = T("Marv: take the tracker out first.") } end
	if not o.ok then return { ok = false, why = o.why or T("Marv can't take this one.") } end
	local pick = nil
	for _, l in o.lots or {} do if l.id == lot_id and l.slot then pick = l end end
	if not pick then return { ok = false, why = T("No free space there.") } end
	local ok, why = App.register_car(Live.state :: Core.State, h, Live.LOTS[pick.id], pick.slot, o, tracker)
	if not ok then return { ok = false, why = why } end
	return { ok = true, lot = pick.name, space = pick.space, fee = o.fee }
end)

pcall(vise.exports.provide, "real_garages.fixing", function(h: string?)
	Live.fixing, Live.fixing_t = h, Live.clock
	return true
end)

-- h: the car going into the bay (its look is left alone until it leaves); nil: it left, so read what it kept now.
-- skipped: when the car leaves, the parts it was shown but didn't buy (to leave out of its look); kept: the ones bought.
pcall(vise.exports.provide, "real_garages.garage_hold", function(h: string?, skipped: { number }?, kept: { number }?)
	local was = Live.garage_hold
	Live.garage_hold = h
	if h == nil and was then
		local set = Books.unwanted[was] or {}
		for _, x in skipped or {} do set[x] = true end
		for _, x in kept or {} do set[x] = nil end
		Books.unwanted[was] = if next(set) then set else nil
		Books.unwanted_t[was] = Live.clock
	end
	if h == nil and was and Live.state then
		for _, c in (Live.state :: Core.State).cars do
			local r = Live.R[c.id]
			if r and r.car == was and G.exists(was) then
				if Books.update_look(c, was) then
					Books.commit(Live.state :: Core.State)
					Live.say(Facts.car_title(c) .. ": Rafi's work kept")
				end
				if c.trailer then Trailer.sync_paint(c, r, was) end
				r.look_t = Out.LOOK_EVERY_S - 1.5 -- and again shortly: the game fits parts a little after it's asked
			end
		end
	end
	return true
end)

return Rafi
