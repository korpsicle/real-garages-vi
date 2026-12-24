-- Real Garages VI: what Rafi charges, and his book of what each car has had done.

local G = require("real_garages_game")
local Data = require("real_garages_data")
local Core = require("real_garages_core")
local Marv = require("real_garages_marv")
local Now = require("real_garages_shop_now")
local Names = require("real_garages_shop_names")
local Sunshine = require("real_garages_shop_sunshine")
local Parts = require("real_garages_shop_parts")
local Slots = require("real_garages_shop_slots")

local Prices = {}

-- Prices and the per-car book --------------------------------------------------------------------------------------
-- What each car has had done at Rafi's lives in this script's own storage (not the game save: Sunshine's room there is
-- tight): book[key] = { spent = total, cash = how much of it was cash, log = { { part, price }, ... newest last, at most BOOK_LOG } }. The key
-- (Core.book_key) is the playthrough's id, then Sunshine's id for its cars, the model for one only the game registered
-- (no plate reader yet).
local PRICES = Data.garage.prices
local BOOK_LOG = 40

function Prices.money(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then out = out:sub(2) end
	return "$" .. out
end

local function class_mult(s: any): number
	return PRICES.class[s.class or ""] or 1
end

local function slot_base(slot: Parts.Slot): number
	if Parts.is_kit(slot) then return PRICES.slots[1][2] end
	local n = string.lower(slot.name)
	for _, e in PRICES.slots do
		if string.find(n, e[1], 1, true) then return e[2] end
	end
	return PRICES.default
end

-- index: the part's place in the slot's list (1 = first)
function Prices.price_of(s: any, slot: Parts.Slot, index: number): number
	if s.free then return 0 end
	local flat = Slots.armor_price[slot.parts[index] or 0]
	if flat then return flat end
	local step = math.min(1 + PRICES.step * (index - 1), PRICES.step_max)
	local p = slot_base(slot) * class_mult(s) * step
	p = math.floor(p / 50 + 0.5) * 50
	return math.clamp(p, 50, PRICES.cap)
end

-- a whole build: a flat price by the car's class, a standout more (Data.garage.prices.preset / .standout)
function Prices.preset_price(s: any, p: any): number
	if s.free then return 0 end
	local base = if p.standout then (PRICES.standout or 6000) else (PRICES.preset or 4000)
	return math.clamp(math.floor(base * class_mult(s) / 50 + 0.5) * 50, 50, PRICES.cap)
end

function Prices.tracker_price(s: any): number
	return if s.free then 0 else PRICES.tracker
end

-- a price on a menu row
function Prices.tag(n: number): string
	return if n == 0 then "FREE" else Prices.money(n)
end

function Prices.repair_price(s: any): number
	if s.free then return 0 end
	return math.clamp(math.floor(PRICES.repair * class_mult(s) / 50 + 0.5) * 50, 50, PRICES.cap)
end

local function make_book_id(): string?
	if not vise.exports.has("real_garages.book_id") then return nil end
	local ok, id = pcall(vise.exports.call, "real_garages.book_id")
	return if ok and type(id) == "string" then id else nil
end

-- make: a playthrough without an id gets one now (a purchase needs it; a look round doesn't)
function Prices.book_key(papers: any, make: boolean?): string?
	local id = papers.book or (if make then make_book_id() else nil)
	return (Core.book_key(id, papers.sunshine, papers.game == true, papers.model_name))
end

-- An entry from up to 0.14.0, when the key had no playthrough in it: this car's, if what it lists is on the car.
function Prices.book_carry_over(car: string, papers: any, presets: any, ver: number?)
	local _, old = Core.book_key(nil, papers.sunshine, papers.game == true, papers.model_name)
	local all = vise.storage.get("book")
	if not old or type(all) ~= "table" or type(all[old]) ~= "table" then return end
	local on_car: { [string]: boolean } = {}
	for _, x in G.parts_on(car) or {} do on_car[Names.part_name(x)] = true end
	for _, p in presets do if p.hash == ver then on_car[p.name] = true end end
	if not Core.book_matches(all[old].log, on_car) then
		Now.say(string.format("book %s: an old entry, but nothing in it is on this car; left alone", old))
		return
	end
	local key = Prices.book_key(papers, true)
	if key and Core.book_claim(all, key, old, on_car) then
		local ok, err = pcall(vise.storage.set, "book", all)
		Now.say(if ok then string.format("book %s: carried over to %s", old, key) else "book not saved: " .. tostring(err))
	end
end

function Prices.book_get(key: string?): any
	if not key then return { spent = 0, cash = 0, log = {} } end
	local all = vise.storage.get("book")
	local b = if type(all) == "table" then all[key] else nil
	if type(b) ~= "table" then return { spent = 0, cash = 0, log = {} } end
	b.spent, b.cash = tonumber(b.spent) or 0, tonumber(b.cash) or 0
	b.log = if type(b.log) == "table" then b.log else {}
	return b
end

function Prices.book_put(key: string?, b: any)
	if not key then return end
	local all = vise.storage.get("book")
	if type(all) ~= "table" then all = {} end
	all[key] = if b.spent > 0 or #b.log > 0 then b else nil
	local ok, err = pcall(vise.storage.set, "book", all)
	if not ok then Now.say("book not saved: " .. tostring(err)) end
end

function Prices.book_add(s: any, what: string, price: number, cash: number)
	if not s.book_key then s.book_key = Prices.book_key(Sunshine.garage(s.car) or {}, true) end
	local b = Prices.book_get(s.book_key)
	b.spent += price
	b.cash += cash
	table.insert(b.log, { what, price })
	while #b.log > BOOK_LOG do table.remove(b.log, 1) end
	Prices.book_put(s.book_key, b)
	if b.spent >= Marv.SPENT and b.spent - price < Marv.SPENT then Sunshine.tell_marv("spent", s.car) end
	Now.say(string.format("book %s: %s %s (spent on this car %s)", tostring(s.book_key), what, Prices.money(price), Prices.money(b.spent)))
end

-- Takes the last purchase off again: it was paid back.
function Prices.book_undo(key: string?, price: number, cash: number)
	local b = Prices.book_get(key)
	if price <= 0 or b.spent < price then return end
	b.spent -= price
	b.cash = math.max(0, b.cash - cash)
	table.remove(b.log)
	Prices.book_put(key, b)
end

return Prices
