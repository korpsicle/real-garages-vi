-- A pretend story save for the tests: blobs by name as VISE keeps them, and the mod's records over them (real_garages_records).

local Core = require("../mod/scripts/lib/real_garages_core")
local Looks = require("../mod/scripts/lib/real_garages_looks")
local Bits = require("../mod/scripts/lib/real_garages_bits")
local Codes = require("../mod/scripts/lib/real_garages_codes") :: any
local LookCodes = require("../mod/scripts/lib/real_garages_lookcodes")
local Old = require("../mod/scripts/lib/real_garages_oldsaves")
local Records = require("../mod/scripts/lib/real_garages_records")
local old_text = require("./old_ledger") :: any

local Pretend = {}

local codec = LookCodes.new(Bits, require("../mod/scripts/lib/real_garages_partcodes_0") :: any, require("../mod/scripts/lib/real_garages_partcodes_1"))
local function ledger(s: any): string return old_text(Core, s) end -- all of it but Rafi's receipts, as text
local function from_old(text: string): any return (Old.ledger(Core, text)) end
local function list_of(t: any): string return if t then table.concat(t, ",") else "none" end

-- a pretend story save: blobs by name, as VISE keeps them. store: the file every playthrough shared up to 0.20.0-beta.2
local function blobs(store: any?)
	local b = { gen = 1, has = {} :: { [string]: string }, unread = {} :: { [string]: boolean }, left = 16, asked = {} :: { [string]: boolean },
		fail = nil :: string?, sets = 0, wrote = nil :: ((string) -> ())?, rec = nil :: any }
	local function known(name: string): boolean
		if not b.asked[name] then
			if b.left == 0 then return false end
			b.left -= 1
			b.asked[name] = true
		end
		return true
	end
	b.rec = Records.new({ Core = Core, Bits = Bits, Codes = Codes, Looks = Looks, Old = Old, codec = codec,
		old_look = function(id) return Old.look({ get = function(k) return (store or {})[k] end }, id) end },
		function(name)
			if not known(name) then return false, "out_of_memory" end
			if b.unread[name] then return b.gen, nil, "not_read" end
			return b.gen, b.has[name]
		end, function(name, gen, text)
			if not known(name) then return false, "out_of_memory" end
			if gen ~= b.gen or b.unread[name] or b.fail == name then return false, "not_found" end
			assert(#text <= 4096 and #text > 0, "a blob of " .. #text)
			b.has[name] = text
			b.sets += 1
			if b.wrote then b.wrote(name) end
			return true, nil
		end)
	return b
end
local function count(t: any): number local n = 0 for _ in t do n += 1 end return n end

-- a ledger as it comes back from the save
local function saved(s: any): any
	local b = blobs()
	assert(b.rec.save(1, s))
	local c = blobs()
	c.has = b.has
	local t, why = c.rec.load(1, c.has[""])
	assert(t, why)
	return t
end

Pretend.codec, Pretend.ledger, Pretend.from_old, Pretend.list_of, Pretend.count = codec, ledger, from_old, list_of, count
Pretend.blobs, Pretend.saved = blobs, saved
return Pretend
