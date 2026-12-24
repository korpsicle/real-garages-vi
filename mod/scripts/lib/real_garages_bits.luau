-- Real Garages VI: numbers, words and sets written in as few bits as they need, for the save (real_garages_records).
-- Every put has a get that reads it back; a get past the end errors, so read inside a pcall. No game calls here
-- (tests/save_test.luau).

local Bits = {}

export type Writer = { b: buffer, n: number } -- n: how many bits so far
export type Reader = { b: buffer, n: number }

function Bits.writer(): Writer return { b = buffer.create(256), n = 0 } end
function Bits.reader(text: string): Reader return { b = buffer.fromstring(text), n = 0 } end

-- What was written, as bytes: the last one filled up with zeros.
function Bits.text(w: Writer): string return buffer.readstring(w.b, 0, math.ceil(w.n / 8)) end

-- size bits, 32 at most
function Bits.put(w: Writer, size: number, v: number)
	if w.n + size > buffer.len(w.b) * 8 then
		local more = buffer.create(buffer.len(w.b) * 2)
		buffer.copy(more, 0, w.b)
		w.b = more
	end
	buffer.writebits(w.b, w.n, size, v)
	w.n += size
end
function Bits.get(r: Reader, size: number): number
	local v = buffer.readbits(r.b, r.n, size)
	r.n += size
	return v
end

function Bits.flag(w: Writer, v: any): boolean Bits.put(w, 1, if v then 1 else 0); return if v then true else false end
function Bits.get_flag(r: Reader): boolean return Bits.get(r, 1) == 1 end

-- A whole number from 0 up, three bits at a time, each three with a bit that says whether more follow: 4 bits up to 7, 8 up to 63.
function Bits.num(w: Writer, v: number)
	while v >= 8 do
		Bits.put(w, 4, v % 8 * 2 + 1)
		v //= 8
	end
	Bits.put(w, 4, v * 2)
end
function Bits.get_num(r: Reader): number
	local v, unit = 0, 1
	while true do
		local d = Bits.get(r, 4)
		v += d // 2 * unit
		if d % 2 == 0 then return v end
		unit *= 8
		if unit > 2 ^ 51 then error("a number that never ends") end
	end
end
function Bits.num_size(v: number): number
	local n = 4
	while v >= 8 do n += 4; v //= 8 end
	return n
end

-- A whole number, below 0 too: the small ones either side of 0 are the short ones.
function Bits.int(w: Writer, v: number) Bits.num(w, if v >= 0 then v * 2 else -v * 2 - 1) end
function Bits.get_int(r: Reader): number
	local v = Bits.get_num(r)
	return if v % 2 == 0 then v // 2 else -(v + 1) // 2
end

-- Dollars: most prices are a multiple of 50.
function Bits.money(w: Writer, v: number)
	v = math.round(v)
	if Bits.flag(w, v % 50 == 0) then Bits.int(w, v // 50) else Bits.int(w, v) end
end
function Bits.get_money(r: Reader): number
	return if Bits.get_flag(r) then Bits.get_int(r) * 50 else Bits.get_int(r)
end

-- Any text: 7 bits a character when it's plain.
function Bits.str(w: Writer, s: string)
	local size = if Bits.flag(w, string.find(s, "[\128-\255]") == nil) then 7 else 8
	Bits.num(w, #s)
	for i = 1, #s do Bits.put(w, size, string.byte(s, i)) end
end
function Bits.get_str(r: Reader): string
	local size, out = if Bits.get_flag(r) then 7 else 8, {}
	for i = 1, Bits.get_num(r) do out[i] = string.char(Bits.get(r, size)) end
	return table.concat(out)
end

-- Whole bytes, four at a time. How many isn't written: that's up to the caller.
function Bits.bytes(w: Writer, s: string)
	local b = buffer.fromstring(s)
	for i = 0, #s - 4, 4 do Bits.put(w, 32, buffer.readu32(b, i)) end
	for i = #s - #s % 4, #s - 1 do Bits.put(w, 8, buffer.readu8(b, i)) end
end
function Bits.get_bytes(r: Reader, n: number): string
	if n * 8 > buffer.len(r.b) * 8 - r.n then error("more bytes than there are") end
	local b = buffer.create(n)
	for i = 0, n - 4, 4 do buffer.writeu32(b, i, Bits.get(r, 32)) end
	for i = n - n % 4, n - 1 do buffer.writeu8(b, i, Bits.get(r, 8)) end
	return buffer.tostring(b)
end

-- One of `count` possibilities, 0 to count - 1: when that's no power of two, the first ones take a bit less.
local function one_size(v: number, count: number): (number, number) -- how many bits, and which
	local size = 31 - bit32.countlz(count)
	local short = bit32.lshift(2, size) - count
	if v < short then return size, v end
	v += short
	return size + 1, v // 2 + bit32.lshift(v % 2, size) -- (read as size bits and then one more)
end
function Bits.one(w: Writer, v: number, count: number)
	if count > 1 then Bits.put(w, one_size(v, count)) end
end
function Bits.get_one(r: Reader, count: number): number
	if count <= 1 then return 0 end
	local size = 31 - bit32.countlz(count)
	local short = bit32.lshift(2, size) - count
	local v = Bits.get(r, size)
	return if v < short then v else v * 2 + Bits.get(r, 1) - short
end

-- Different whole numbers from 0 to limit - 1, in rising order. The middle one first, which can only be where there's room
-- for the ones on either side; then the two halves the same way (binary interpolative coding). Numbers close together take few
-- bits, and a run without gaps takes none. VISE counts every call, so these do Bits.one's work themselves.
local function put_part(b: buffer, at: number, list: { number }, i: number, j: number, low: number, high: number): number
	local n = j - i + 1
	if high - low + 1 == n then return at end
	local m = (i + j) // 2
	local x, count = list[m], high - low + 2 - n
	if count > 1 then
		local size, v = 31 - bit32.countlz(count), x - low - (m - i)
		local short = bit32.lshift(2, size) - count
		if v >= short then
			v += short
			v = v // 2 + bit32.lshift(v % 2, size)
			size += 1
		end
		buffer.writebits(b, at, size, v)
		at += size
	end
	if i < m then at = put_part(b, at, list, i, m - 1, low, x - 1) end
	if m < j then at = put_part(b, at, list, m + 1, j, x + 1, high) end
	return at
end
local function get_part(b: buffer, at: number, list: { number }, i: number, j: number, low: number, high: number): number
	local n = j - i + 1
	if high - low + 1 == n then
		for k = i, j do list[k] = low + k - i end
		return at
	end
	local m = (i + j) // 2
	local x, count = low + (m - i), high - low + 2 - n
	if count > 1 then
		local size = 31 - bit32.countlz(count)
		local short = bit32.lshift(2, size) - count
		local v = buffer.readbits(b, at, size)
		at += size
		if v >= short then
			v = v * 2 + buffer.readbits(b, at, 1) - short
			at += 1
		end
		x += v
	end
	list[m] = x
	if i < m then at = get_part(b, at, list, i, m - 1, low, x - 1) end
	if m < j then at = get_part(b, at, list, m + 1, j, x + 1, high) end
	return at
end
function Bits.set(w: Writer, list: { number }, limit: number)
	Bits.num(w, #list)
	if #list == 0 then return end
	local room = math.ceil((w.n + #list * 32) / 8)
	if room > buffer.len(w.b) then
		local more = buffer.create(room)
		buffer.copy(more, 0, w.b)
		w.b = more
	end
	w.n = put_part(w.b, w.n, list, 1, #list, 0, limit - 1)
end
function Bits.get_set(r: Reader, limit: number): { number }
	local n = Bits.get_num(r)
	if n > limit then error("more of them than there can be") end
	local list = table.create(n, 0)
	if n > 0 then r.n = get_part(r.b, r.n, list, 1, n, 0, limit - 1) end
	return list
end

return Bits
