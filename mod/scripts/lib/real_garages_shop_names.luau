-- Real Garages VI: what Rafi calls a part.

local G = require("real_garages_game")
local Now = require("real_garages_shop_now")

local Names = {}

-- Names -----------------------------------------------------------------------------------------------------------
-- One long "HHHHHHHH Name" text: looked up a part at a time with string.find (a single C call), never split up
-- (23,000 lines in Luau would cost more steps than VISE allows a frame).
-- the names, in four files by the hash's top two bits (VISE refuses a module over 256 KiB), each loaded when needed
local NAMES: { [number]: string } = {}
local name_cache: { [number]: string } = {}

Names.SLOT_INFO = {} :: { [number]: { group: string, name: string } }
for _, s in G.SLOTS do Names.SLOT_INFO[s[1]] = { group = s[2], name = s[3] } end

Names.preset_label = {} :: { [number]: string } -- unnamed preset parts: "Preset Look N", set as the slot is built

function Names.part_name(h: number): string
	if Names.preset_label[h] then return Names.preset_label[h] end
	local hit = name_cache[h]
	if hit then return hit end
	local part = h // 1073741824
	local text = NAMES[part]
	if text == nil then
		local ok, got = pcall(require, "real_garages_partnames_" .. part)
		text = if ok and type(got) == "string" then "\n" .. got else "\n"
		NAMES[part] = text
		if not (ok and type(got) == "string") then Now.say("part names " .. part .. " didn't load: " .. tostring(got)) end
	end
	local key = string.format("\n%08X ", h)
	local at = string.find(text, key, 1, true)
	local name
	if at then
		local stop = string.find(text, "\n", at + 1, true)
		name = string.sub(text, at + #key, (stop or 0) - 1)
	else
		name = string.format("Part %08X", h)
	end
	name_cache[h] = name
	return name
end

-- Names from the game (research, dev installs only): X on a part asks the game for its words two ways, its
-- own hash as a text label (VISE::_GET_TEXT_LABEL) and every value _ITEMDATABASE_FILLOUT_UI_DATA writes for it.
local function game_text(label: number): string?
	local out = buffer.create(256)
	local ok, n = pcall(G.N, "VISE::_GET_TEXT_LABEL", "u32,buf,i32->i32", label, out, 256)
	if ok and type(n) == "number" and n > 0 then return buffer.readstring(out, 0, n) end
	return nil
end

function Names.probe_name(item: number)
	local own = game_text(item)
	Now.say(string.format("name probe %08X (%s): own hash as label -> %s", item, Names.part_name(item), tostring(own)))
	local ui = buffer.create(4096)
	local ok, err = pcall(G.N, "ITEMDATABASE::_ITEMDATABASE_FILLOUT_UI_DATA", "u32,buf,i32->", item, ui, 0)
	if not ok then Now.say("  ui data failed: " .. tostring(err)); return end
	local hex, hits, last = {}, {}, 0
	for o = 0, 4092, 4 do
		local v = buffer.readu32(ui, o)
		if v ~= 0 then
			last = o
			local words = game_text(v)
			if words then table.insert(hits, string.format("+%X %08X \"%s\"", o, v, words)) end
		end
	end
	for o = 0, math.min(last, 124), 4 do table.insert(hex, string.format("%08X", buffer.readu32(ui, o))) end
	Now.say(string.format("  ui data: last non-zero at +%X; first cells %s", last, table.concat(hex, " ")))
	Now.say("  words: " .. (if #hits > 0 then table.concat(hits, "; ") else "none"))
	-- the cells at +8 and +0x10 hold addresses (2026-12-19): what's there
	for _, o in { 8, 16 } do
		local at = buffer.readu32(ui, o) + buffer.readu32(ui, o + 4) * 4294967296
		if at ~= 0 then
			local mem = vise.memory.read(at, 64)
			if not mem then
				Now.say(string.format("  +%X -> %X: unreadable", o, at))
			else
				local cells, txt, found = {}, {}, {}
				for i = 0, 60, 4 do
					local v = buffer.readu32(mem, i)
					table.insert(cells, string.format("%08X", v))
					local w = if v ~= 0 then game_text(v) else nil
					if w then table.insert(found, string.format("+%X \"%s\"", i, w)) end
				end
				for i = 0, 63 do
					local c = buffer.readu8(mem, i)
					table.insert(txt, if c >= 32 and c < 127 then string.char(c) else ".")
				end
				Now.say(string.format("  +%X -> %X: %s", o, at, table.concat(cells, " ")))
				Now.say(string.format("    text %s; labels %s", table.concat(txt), if #found > 0 then table.concat(found, "; ") else "none"))
				-- a text object (2026-12-19): +0x10 length, +0x20 the characters' address
				local len = buffer.readu32(mem, 0x10)
				local sat = buffer.readu32(mem, 0x20) + buffer.readu32(mem, 0x24) * 4294967296
				local sm = if sat > 65536 and len > 0 and len < 512 then vise.memory.read(sat, len * 2) else nil
				if sm then
					local a, w = {}, {}
					for i = 0, len - 1 do
						local c = buffer.readu8(sm, i)
						table.insert(a, if c >= 32 and c < 127 then string.char(c) else ".")
					end
					for i = 0, len * 2 - 2, 2 do
						local c = buffer.readu16(sm, i)
						table.insert(w, if c >= 32 and c < 127 then string.char(c) else ".")
					end
					Now.say(string.format("    characters at %X (%d): \"%s\" / utf16 \"%s\"", sat, len, table.concat(a), table.concat(w)))
				end
				-- and one more hop: the first cell as an address
				local at2 = buffer.readu32(mem, 0) + buffer.readu32(mem, 4) * 4294967296
				local m2 = if at2 > 65536 then vise.memory.read(at2, 64) else nil
				if m2 then
					local t2 = {}
					for i = 0, 63 do
						local c = buffer.readu8(m2, i)
						table.insert(t2, if c >= 32 and c < 127 then string.char(c) else ".")
					end
					Now.say(string.format("    first cell -> %X: text %s", at2, table.concat(t2)))
				end
			end
		end
	end
end

return Names
