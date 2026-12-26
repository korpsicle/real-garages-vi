-- Real Garages VI: what Rafi charges, and his book of what each car has had done.

local G = require("real_garages_game")
local Data = require("real_garages_data")
local Core = require("real_garages_core")
local Old = require("real_garages_oldsaves")
local Marv = require("real_garages_marv")
local Now = require("real_garages_shop_now")
local Names = require("real_garages_shop_names")
local Sunshine = require("real_garages_shop_sunshine")
local Parts = require("real_garages_shop_parts")
local Slots = require("real_garages_shop_slots")

local Prices = {}

-- Prices and the per-car book --------------------------------------------------------------------------------------
-- What each car has had done at Rafi's is in the save, with Sunshine's other records (real_garages.receipt): under its key,
-- { spent = total, cash = how much of it was cash }. The key (Core.book_key) is Sunshine's id for its cars, the model for one
-- only the game registered (no plate reader yet).
-- Up to 0.20.0-beta.2 this script's own storage had them, one file for every playthrough: a save takes its own over from
-- there once (Prices.bring_over), and the file is left as it is.
local PRICES = Data.garage.prices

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
	local wear = PRICES.wear[(slot :: any).place or ""]
	if wear then return wear end
	if slot.one_price then index = 1 end -- a color costs the same whatever its name starts with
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

function Prices.plate_price(s: any): number
	return if s.free then 0 else PRICES.plate_text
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

function Prices.book_key(papers: any): string?
	local _, key = Core.book_key(nil, papers.sunshine, papers.game == true, papers.model_name)
	return key
end

local function set_receipt(key: string?, b: any, imported: boolean?): boolean
	local ok, done, why = pcall(vise.exports.call, "real_garages.receipt_set", key, b, imported)
	if ok and done == true then return true end
	Now.say("book not saved: " .. tostring(if ok then why else done))
	return false
end

-- A save from before it had its own receipts: this playthrough's come over from the shared file, once.
function Prices.bring_over(papers: any)
	if papers.receipts_in ~= false then return end
	local n, all = 0, true
	for key, b in Old.receipts(vise.storage.get("book"), papers.book) do
		-- (one written since, in a visit where this couldn't be finished, is newer)
		if Prices.book_get(key).spent == 0 then all = set_receipt(key, b) and all end
		n += 1
	end
	-- only when every one is in: else the next visit tries again
	if all and set_receipt(nil, nil, true) then Now.say(string.format("book: %d car(s) brought over into the save", n)) end
end

-- An entry from up to 0.14.0, when the key had no playthrough in it: this car's, if what it lists is on the car.
function Prices.book_carry_over(car: string, papers: any, presets: any, ver: number?)
	local _, old = Core.book_key(nil, papers.sunshine, papers.game == true, papers.model_name)
	local all = vise.storage.get("book")
	if not old or type(all) ~= "table" then return end
	-- one this playthrough took over before, and then loaded a save from before that: still its own
	local mine = Core.book_key(papers.book, papers.sunshine, papers.game == true, papers.model_name)
	local taken = if mine and type(all[mine]) == "table" and all[mine].old == true then all[mine] else nil
	local entry = taken or all[old]
	if type(entry) ~= "table" or Prices.book_get(old).spent ~= 0 then return end
	local on_car: { [string]: boolean } = {}
	for _, x in G.parts_on(car) or {} do on_car[Names.part_name(x)] = true end
	for _, p in presets do if p.hash == ver then on_car[p.name] = true end end
	if not Core.book_matches(entry.log, on_car) then
		Now.say(string.format("book %s: an old entry, but nothing in it is on this car; left alone", old))
		return
	end
	local key = Core.book_key(papers.book or make_book_id(), papers.sunshine, papers.game == true, papers.model_name)
	-- taken in the file too, so no other playthrough's car gets it as well
	if not key then return end
	if not taken then
		if not Core.book_claim(all, key, old, on_car) then return end
		all[key].old = true
		local ok, err = pcall(vise.storage.set, "book", all)
		if not ok then Now.say("book not saved: " .. tostring(err)); return end
	end
	local b = Old.receipts({ ["x:" .. old] = entry }, "x")[old]
	if b and set_receipt(old, b) then Now.say(string.format("book %s: carried over into the save", old)) end
end

function Prices.book_get(key: string?): any
	if not key then return { spent = 0, cash = 0 } end
	local ok, b = pcall(vise.exports.call, "real_garages.receipt", key)
	if not ok or type(b) ~= "table" then return { spent = 0, cash = 0 } end
	return { spent = tonumber(b.spent) or 0, cash = tonumber(b.cash) or 0 }
end

function Prices.book_put(key: string?, b: any)
	if not key then return end
	set_receipt(key, if b.spent > 0 then b else nil)
end

-- Pays for work that goes in his book and on the car's look: not taken when the save has no room to keep them.
function Prices.pay_for_work(s: any, price: number): (boolean, string?, number)
	if price > 0 and not Sunshine.room(string.sub(s.book_key or "ss:", 1, 3) == "ss:") then return false, "Rafi: there's no room in your save to keep it. Not taking your money.", 0 end
	return G.pay(price)
end

function Prices.book_add(s: any, what: string, price: number, cash: number)
	if not s.book_key then s.book_key = Prices.book_key(Sunshine.garage(s.car) or {}) end
	local b = Prices.book_get(s.book_key)
	b.spent += price
	b.cash += cash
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
	Prices.book_put(key, b)
end

return Prices
