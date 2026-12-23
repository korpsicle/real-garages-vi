-- Real Garages VI: a model's presets (Rafi's Presets menu) and its standouts, read from real_garages_versions (one
-- string a model, tools/gen_versions.py) the first time that model is asked for. No game calls here
-- (tests/core_test.luau runs it outside the game).
--
-- Versions.get(name) -> { p = { preset, ... }, n = { [preset] = "name" }, k = { [preset] = kit },
--   f = { [preset] = { part, ... } }, s = { [preset] = true } } or nil when the model has no presets.

local Versions = {}

export type Model = { p: { number }, n: { [number]: string }, k: { [number]: number }, f: { [number]: { number } },
	s: { [number]: boolean } }

local raw: { [string]: string }? = nil
local cache: { [string]: Model | false } = {}

-- the data module, swappable for tests
function Versions.load(data: { [string]: string }?)
	raw = data
	cache = {}
end

local function hex(s: string): number?
	return if string.match(s, "^%x%x%x%x%x%x%x%x$") then tonumber(s, 16) else nil
end

function Versions.parse(line: string): Model
	local f = string.split(line, ";")
	local m: Model = { p = {}, n = {}, k = {}, f = {}, s = {} }
	for _, x in string.split(f[1] or "", ",") do
		local h = hex(x)
		if h then table.insert(m.p, h) end
	end
	for _, x in string.split(f[2] or "", ",") do
		local a, b = string.match(x, "^(%x+)=(%x+)$")
		if a and hex(a) and hex(b :: string) then m.k[hex(a) :: number] = hex(b :: string) :: number end
	end
	for _, x in string.split(f[3] or "", ",") do
		local a, b = string.match(x, "^(%x+)=([%x%.]+)$")
		local h = a and hex(a)
		if h then
			local parts = {}
			for _, y in string.split(b :: string, ".") do
				local q = hex(y)
				if q then table.insert(parts, q) end
			end
			if #parts > 0 then m.f[h] = parts end
		end
	end
	for _, x in string.split(f[4] or "", ",") do
		local h = hex(x)
		if h then m.s[h] = true end
	end
	-- names are the rest of the line (a name holds no ';', but take everything after the fourth one anyway)
	local names = table.concat(f, ";", 5)
	for _, x in string.split(names, "|") do
		local a, b = string.match(x, "^(%x%x%x%x%x%x%x%x)=(.+)$")
		if a then m.n[tonumber(a, 16) :: number] = b :: string end
	end
	return m
end

function Versions.get(name: string?): Model?
	if not name then return nil end
	local hit = cache[name]
	if hit ~= nil then return if hit then hit else nil end
	if raw == nil then
		local ok, t = pcall(require, "real_garages_versions")
		raw = if ok and type(t) == "table" then t else {}
	end
	local line = (raw :: { [string]: string })[name]
	local m = if type(line) == "string" then Versions.parse(line) else nil
	cache[name] = m or false
	return m
end

-- The model a named preset belongs to and its name, or nil. Looks for the hash as text: reading every model's list to
-- find one would be too much for a frame.
function Versions.find(ver: number): (string?, string?)
	if raw == nil then Versions.get("") end
	local want = string.format("%08X=", ver)
	for name, line in raw :: { [string]: string } do
		if string.find(line, want, 1, true) then
			local m = Versions.get(name)
			if m and m.n[ver] then return name, m.n[ver] end
		end
	end
	return nil, nil
end

-- The standout a car's parts say it is (items: its look), or nil: every fingerprint part on.
function Versions.standout_of(m: Model?, items: { number }): number?
	if not m then return nil end
	local on = {}
	for _, x in items do on[x] = true end
	for preset, fp in m.f do
		local all = #fp > 0
		for _, x in fp do
			if not on[x] then all = false; break end
		end
		if all then return preset end
	end
	return nil
end

return Versions
