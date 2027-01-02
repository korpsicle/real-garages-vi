-- Real Garages VI: writing the ledger to the save (its rules are in real_garages_core), and what goes with it: looks,
-- health, where each car was last seen, paying.

local Core = require("real_garages_core")
local G = require("real_garages_game")
local Live = require("real_garages_live")
local Records = require("real_garages_records")
local Respray = require("real_garages_respray")
local Lang = require("real_garages_lang")
local T = Lang.t

local Books = {}

-- Keeps a car's health in the ledger (in memory; written with the next commit). Near-perfect counts as undamaged.
function Books.note_health(c: Core.Car, h: string)
	local e, b = G.health(h)
	if not e then return end
	if (e :: number) >= 99 and (b :: number) >= 99 then c.eng, c.body = nil, nil else c.eng, c.body = e, b end
end

-- Every handle we hold, so one car is never claimed twice.
function Books.claimed(h: string, except: number?): boolean
	for id, r in Live.R do
		if r.trailer == h then return true end
		if id ~= except and (r.copy == h or r.car == h) then return true end
	end
	return false
end

-- The parts of a look of this save's, by its id.
function Books.look(id: string?): { number }?
	return if id then Live.records.look(id) else nil
end

-- The paint in a car's saved look, for what a cheap respray covers; nil when it isn't known.
function Books.old_paint(c: Core.Car): { number }?
	local look = Books.look(c.look)
	return if look then Respray.paint_of(look, G.slot_of_part) else nil
end

function Books.new_book(): string
	return string.format("%04x%04x", math.random(0, 0xFFFF), math.random(0, 0xFFFF))
end

-- Writes the records into the save. The change counts only if this works.
local said: string? = nil
function Books.commit(s: Core.State): (boolean, string?)
	if Live.gen == nil then return false, T(Live.closed) end
	if not s.book and #s.cars > 0 then s.book = Books.new_book() end
	local ok, why = Live.records.save(Live.gen :: number, s)
	if not ok then
		if why ~= said then vise.log("[real-garages] not saved: " .. tostring(why)) end
		said = why
		return false, T(if why == Records.FULL then "Sunshine's records are full." elseif why == Records.TAKEN then "No save space left: other mods use it."
			else "Couldn't write Sunshine's records.")
	end
	said = nil
	Live.state = s
	return true, nil
end

function Books.store_pos()
	Live.out_pos_book = if Live.state then (Live.state :: Core.State).book else nil
	vise.storage.set("out_pos", { book = Live.out_pos_book, at = Live.out_pos })
end

function Books.remember_pos(id: number, h: string?)
	local key = tostring(id)
	if h then
		local x, y, z = G.pos(h)
		Live.out_pos[key] = { math.floor(x * 10) / 10, math.floor(y * 10) / 10, math.floor(z * 10) / 10 }
	else
		if Live.out_pos[key] == nil then return end
		Live.out_pos[key] = nil
	end
	Books.store_pos()
end

-- Reads the car's look; stores it if it's new. Returns true if the car's look id changed.
-- Parts previewed in Rafi's Garage and not bought, by car handle: left out of every look read from that car. Some
-- parts don't come off when the shop takes them off (a Rim Colorway on a car that had none: the game still lists it,
-- 2026-12-19), and the car's look must not keep what the player only looked at. For this session: the next copy of the
-- car is made from the look, so it doesn't have them. One that did come off is forgotten: on the car again later, it was
-- bought somewhere else. Not in the first seconds after Rafi's, while the game still fits and takes off parts.
Books.unwanted = {} :: { [string]: { [number]: boolean } }
Books.unwanted_t = {} :: { [string]: number } -- when it left Rafi's (Live.clock)
local SETTLED_S = 5

-- A new paint is in the look a second after it's on, also one only looked at in the game's shop. If the cheap respray comes next,
-- before the car has moved, what it covers is the paint from before. By car handle: that look, whose it is, and where.
local MOVED_M = 25
local before_paint: { [string]: { id: number, look: { number }, at: { number } } } = {}

local function paint_before(c: Core.Car, h: string): { number }?
	local b = before_paint[h]
	if not b then return nil end
	local x, y, z = G.pos(h)
	if b.id == c.id and G.dist(x, y, z, b.at[1], b.at[2], b.at[3]) <= MOVED_M then return b.look end
	before_paint[h] = nil
	return nil
end

function Books.update_look(c: Core.Car, h: string): boolean
	if G.refit.busy(h) then return false end -- some of its parts are off for a moment
	local items = G.read_look(h)
	local skip = Books.unwanted[h]
	if skip then
		local kept = {}
		local on = {}
		for _, x in items do
			on[x] = true
			if not skip[x] then table.insert(kept, x) end
		end
		items = kept
		if Live.clock - (Books.unwanted_t[h] or 0) > SETTLED_S then
			for x in table.clone(skip) do if not on[x] then skip[x] = nil end end
			if not next(skip) then Books.unwanted[h] = nil end
		end
	end
	-- a cheap respray isn't its paint, nor is one that's half taken off: the look keeps the one it had
	local old, set = Books.look(c.look), {}
	for _, x in items do set[x] = true end
	local before = paint_before(c, h)
	items = Respray.keep(items, if before and Respray.on(set) then before else old, G.slot_of_part)
	local id = Live.records.hold(items) -- written with the next commit
	if id == c.look then return false end
	-- this car's look couldn't be read, so it was made without: the save still has it, and keeps it
	if c.look and Live.records.guarded(c.look) then return false end
	c.look = id
	if old and not before then
		local was, now = Respray.paint_of(old, G.slot_of_part), Respray.paint_of(items, G.slot_of_part)
		if was and now and table.concat(was, " ") ~= table.concat(now, " ") then
			before_paint[h] = { id = c.id, look = old, at = { G.pos(h) } }
		end
	end
	return true
end

-- Pays a fee for a change already written to the ledger; puts the ledger back if the payment fails. Third: how much was cash.
function Books.pay_for(before: Core.State, after: Core.State, amount: number): (boolean, string?, number)
	local ok, why = Books.commit(after)
	if not ok then return false, why, 0 end
	local paid, pwhy, cash = G.pay(amount)
	if not paid then
		Books.commit(before)
		return false, pwhy, 0
	end
	return true, nil, cash
end

return Books
