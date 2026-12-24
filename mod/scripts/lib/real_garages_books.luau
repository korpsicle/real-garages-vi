-- Real Garages VI: writing the ledger to the save (its rules are in real_garages_core), and what goes with it: looks,
-- health, where each car was last seen, paying.

local Core = require("real_garages_core")
local G = require("real_garages_game")
local Live = require("real_garages_live")

local Books = {}

-- Keeps a car's health in the ledger (in memory; written with the next commit). Near-perfect counts as undamaged.
function Books.note_health(c: Core.Car, h: string)
	local e, b = G.health(h)
	if not e then return end
	if (e :: number) >= 99 and (b :: number) >= 99 then c.eng, c.body = nil, nil else c.eng, c.body = e, b end
end

local function keep_set(): { [string]: boolean }
	local keep = {}
	if Live.state then for _, c in (Live.state :: Core.State).cars do if c.look then keep[c.look] = true end end end
	return keep
end

-- Every handle we hold, so one car is never claimed twice.
function Books.claimed(h: string, except: number?): boolean
	for id, r in Live.R do
		if id ~= except and (r.copy == h or r.car == h) then return true end
	end
	return false
end

-- Tells the look store which looks this save's cars use, under the save's book, so playing another save never drops them.
function Books.pin_looks(s: Core.State)
	if not s.book then return end
	local ids = {}
	for _, c in s.cars do if c.look then table.insert(ids, c.look) end end
	pcall(Live.looks.pin, s.book, ids)
end

function Books.new_book(): string
	return string.format("%04x%04x", math.random(0, 0xFFFF), math.random(0, 0xFFFF))
end

-- Writes the ledger into the save blob. The change counts only if this works.
function Books.commit(s: Core.State): (boolean, string?)
	if Live.gen == nil then return false, Live.closed end
	if not s.book and #s.cars > 0 then s.book = Books.new_book() end
	Core.make_room(s)
	local text = Core.encode(s)
	if #text > Core.MAX_BYTES then return false, "Sunshine's records are full." end
	local ok, why = vise.gameui.save_set(Live.BLOB, Live.gen, text)
	if not ok then return false, "Couldn't write Sunshine's records (" .. tostring(why) .. ")." end
	Live.state = s
	Books.pin_looks(s)
	return true, nil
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
	vise.storage.set("out_pos", Live.out_pos)
end

-- Reads the car's look; stores it if it's new. Returns true if the car's look id changed.
-- Parts previewed in Rafi's Garage and not bought, by car handle: left out of every look read from that car. Some
-- parts don't come off when the shop takes them off (a Rim Colorway on a car that had none: the game still lists it,
-- 2026-12-19), and the car's look must not keep what the player only looked at. For this session: the next copy of the
-- car is made from the look, so it doesn't have them.
Books.unwanted = {} :: { [string]: { [number]: boolean } }

function Books.update_look(c: Core.Car, h: string): boolean
	if G.refit.busy(h) then return false end -- some of its parts are off for a moment
	local items = G.read_look(h)
	local skip = Books.unwanted[h]
	if skip then
		local kept = {}
		for _, x in items do if not skip[x] then table.insert(kept, x) end end
		items = kept
	end
	local id = Live.looks.put(items, keep_set())
	if id == c.look then return false end
	c.look = id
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
