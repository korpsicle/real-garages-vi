-- Real Garages VI: vehicle looks (every fitted mod part: paint, livery, wheels, tints, body parts...).
--
-- A look is the list of part hashes fitted in the car's mod slots. Packed, it's base64 of the u32 hashes (4 bytes a
-- part: a fully modded Euroform car, 196 parts, is about 1 KB), and its id is a hash of that text. Looks are kept in
-- the mod's own storage (vise.storage, 64 KiB), never overwritten, only added: the ledger in each save names the look
-- its car had when that save was made, so loading an older save still brings back the car as it was then. When the
-- store is nearly full, the oldest looks are dropped: first those no save refers to, and only then (oldest first) those
-- another save still uses. Each save's ledger carries a book id; pin() remembers, per book, the looks its ledger used
-- (look_refs), so a look stays put while you play a different save (0.10.3: before, only the save loaded in this session
-- was protected, and testing on a second save could drop the first save's looks: its cars came out in random colors).
--
-- No game calls here (tests/core_test.luau runs it outside the game with a stand-in storage).

local Looks = {}

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local DEC = {}
for i = 1, 64 do DEC[string.byte(B64, i)] = i - 1 end

local BUDGET = 48 * 1024 -- of vise.storage's 64 KiB, leaving room for everything else the script stores
local PIN_BOOKS = 8 -- saves (books) remembered in look_refs, the most recently seen kept
local PIN_IDS = 48 -- looks remembered per book, the most recently seen kept

local function refs_of(store: any): { [string]: any }
	local r = store.get("look_refs")
	return if type(r) == "table" then r else {}
end

function Looks.pack(items: { number }): string
	local n = #items
	local b = buffer.create(n * 4)
	for i, h in items do buffer.writeu32(b, (i - 1) * 4, h) end
	local out = table.create(math.ceil(n * 4 / 3))
	local len = n * 4
	for i = 0, len - 1, 3 do
		local a = buffer.readu8(b, i)
		local c1 = if i + 1 < len then buffer.readu8(b, i + 1) else 0
		local c2 = if i + 2 < len then buffer.readu8(b, i + 2) else 0
		local v = a * 65536 + c1 * 256 + c2
		local s1, s2 = bit32.rshift(v, 18), bit32.band(bit32.rshift(v, 12), 63)
		local s3, s4 = bit32.band(bit32.rshift(v, 6), 63), bit32.band(v, 63)
		table.insert(out, string.sub(B64, s1 + 1, s1 + 1) .. string.sub(B64, s2 + 1, s2 + 1)
			.. (if i + 1 < len then string.sub(B64, s3 + 1, s3 + 1) else "=")
			.. (if i + 2 < len then string.sub(B64, s4 + 1, s4 + 1) else "="))
	end
	return table.concat(out)
end

function Looks.unpack(packed: string): { number }?
	local bytes = {}
	for i = 1, #packed, 4 do
		local q = { string.byte(packed, i, i + 3) }
		if #q < 4 then return nil end
		local v, pad = 0, 0
		for k = 1, 4 do
			local d = DEC[q[k]]
			if q[k] == 61 then d = 0; pad += 1 elseif d == nil then return nil end
			v = v * 64 + d
		end
		table.insert(bytes, bit32.rshift(v, 16))
		if pad < 2 then table.insert(bytes, bit32.band(bit32.rshift(v, 8), 255)) end
		if pad < 1 then table.insert(bytes, bit32.band(v, 255)) end
	end
	if #bytes % 4 ~= 0 then return nil end
	local items = {}
	for i = 1, #bytes, 4 do
		table.insert(items, bytes[i] + bytes[i + 1] * 256 + bytes[i + 2] * 65536 + bytes[i + 3] * 16777216)
	end
	return items
end

-- FNV-1a, 32 bits, as 8 hex digits.
function Looks.id(packed: string): string
	local h = 2166136261
	for i = 1, #packed do
		h = bit32.bxor(h, string.byte(packed, i))
		-- h * 16777619 mod 2^32 without losing bits in a double
		h = ((h * 403) % 4294967296 + bit32.lshift(h, 24)) % 4294967296
	end
	return string.format("%08x", h)
end

-- store: { get(key) -> any, set(key, value), remove(key), keys() -> { string } } (vise.storage in game)
function Looks.new(store: any)
	local self = { store = store }

	function self.get(id: string): { number }?
		local e = store.get("look:" .. id)
		if type(e) ~= "table" or type(e.p) ~= "string" then return nil end
		return Looks.unpack(e.p)
	end

	-- Adds a look (if new) and returns its id. keep: ids the current ledger refers to (never dropped).
	function self.put(items: { number }, keep: { [string]: boolean }): string
		local packed = Looks.pack(items)
		local id = Looks.id(packed)
		if store.get("look:" .. id) ~= nil then return id end
		local seq = (tonumber(store.get("look_seq")) or 0) + 1
		store.set("look_seq", seq)
		store.set("look:" .. id, { s = seq, p = packed })
		self.prune(keep, id)
		return id
	end

	-- Remembers that the save with this book uses these looks (call it when a save loads and after its ledger is written).
	function self.pin(book: string?, ids: { string })
		if type(book) ~= "string" or book == "" then return end
		local refs = refs_of(store)
		local seq = (tonumber(store.get("look_pin_seq")) or 0) + 1
		store.set("look_pin_seq", seq)
		local e = refs[book]
		if type(e) ~= "table" or type(e.ids) ~= "table" then e = { ids = {} } end
		e.s = seq
		for _, id in ids do e.ids[id] = seq end
		local held = {}
		for id, q in e.ids do table.insert(held, { id = id, q = tonumber(q) or 0 }) end
		if #held > PIN_IDS then
			table.sort(held, function(a, b) return a.q > b.q end)
			for i = PIN_IDS + 1, #held do e.ids[held[i].id] = nil end
		end
		refs[book] = e
		local books = {}
		for k, v in refs do table.insert(books, { k = k, s = if type(v) == "table" then tonumber(v.s) or 0 else 0 }) end
		if #books > PIN_BOOKS then
			table.sort(books, function(a, b) return a.s > b.s end)
			for i = PIN_BOOKS + 1, #books do refs[books[i].k] = nil end
		end
		store.set("look_refs", refs)
	end

	-- Looks some save remembered by pin(): id -> when it was last seen.
	function self.pinned(): { [string]: number }
		local out = {}
		for _, e in refs_of(store) do
			if type(e) == "table" and type(e.ids) == "table" then
				for id, q in e.ids do out[id] = math.max(out[id] or 0, tonumber(q) or 0) end
			end
		end
		return out
	end

	function self.prune(keep: { [string]: boolean }, newest: string?)
		local pins = self.pinned()
		local list, total = {}, 0
		for _, k in store.keys() do
			if string.sub(k, 1, 5) == "look:" then
				local e = store.get(k)
				local size = if type(e) == "table" and type(e.p) == "string" then #e.p + 32 else 32
				total += size
				local id = string.sub(k, 6)
				if not keep[id] and id ~= newest then
					local pin = pins[id]
					table.insert(list, { k = k, size = size, tier = if pin then 1 else 0,
						s = pin or (if type(e) == "table" then tonumber(e.s) or 0 else 0) })
				end
			end
		end
		if total <= BUDGET then return end
		-- looks no save uses go first; then, oldest first, those another save still uses
		table.sort(list, function(a, b)
			if a.tier ~= b.tier then return a.tier < b.tier end
			return a.s < b.s
		end)
		for _, e in list do
			if total <= BUDGET then break end
			store.remove(e.k)
			total -= e.size
		end
	end

	return self
end

return Looks
