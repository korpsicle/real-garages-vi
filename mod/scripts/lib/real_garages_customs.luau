-- Real Garages VI: custom vehicles, the ones that aren't the game's own: what their makers' files say (custom-vehicles/README.md).
-- rgvi-loadout.asi reads the files (plugins\real-garages-vi\vehicles) and sends every line as it's written; what counts is decided here.
-- No game calls: the offline tests load it.

local Customs = {}

Customs.MOST_NAME = 32 -- characters
Customs.MOST_PRICE = 10000000
Customs.UNKNOWN = "Unknown"
Customs.CATEGORIES = { "Super", "Sports", "Sports Classics", "Muscle", "Coupes & Sedans", "SUVs & Pickups", "Off-Road", "Vans & Buses",
	"Motorcycles & Bicycles", "Industrial & Utility", "Emergency & Military", "Boats", "Helicopters", "Planes" }

-- { model, name, category, price =, register =, pic =, loadout =, loot_visible = } by model key: the first three as in real_garages_models
export type Row = { [any]: any }
Customs.rows = {} :: { [string]: Row }

local function characters(s: string): number
	local n = 0
	for i = 1, #s do
		local b = string.byte(s, i)
		if b < 0x80 or b >= 0xC0 then n += 1 end
	end
	return n
end

local function category_of(text: string): string?
	local low = string.lower(text)
	for _, c in Customs.CATEGORIES do if string.lower(c) == low then return c end end
	return nil
end

-- One file: its row, or nil; and what's wrong with it, for the log.
function Customs.read(f: any): (Row?, { string })
	local wrong: { string } = {}
	local model = string.lower(f.model or "")
	if model == "" then return nil, { "no model, skipped" } end
	if #model > 40 or not string.match(model, "^[%w_%-]+$") then return nil, { "the model isn't a model's name, skipped" } end
	-- (four bytes a character at most; a long one would take too many steps below)
	if #(f.name or "") > 4 * Customs.MOST_NAME then return nil, { "the name is over " .. Customs.MOST_NAME .. " characters, skipped" } end
	-- (the game reads ~ and < > in a text as orders, our own texts { and })
	local name = string.match((string.gsub(f.name or "", "[%c~<>{}]", "")), "^%s*(.-)%s*$") :: string
	if name == "" then return nil, { "no name, skipped" } end
	if characters(name) > Customs.MOST_NAME then return nil, { "the name is over " .. Customs.MOST_NAME .. " characters, skipped" } end
	local category = category_of(f.category or "")
	if not category and (f.category or "") ~= "" then table.insert(wrong, "no such category: " .. f.category) end
	local price = nil
	if (f.price or "") ~= "" then
		price = if #f.price <= 8 and string.match(f.price, "^%d+$") then tonumber(f.price) else nil
		if price and price > Customs.MOST_PRICE then price = nil end
		if not price then table.insert(wrong, "the price isn't a whole number from 0 to " .. Customs.MOST_PRICE) end
	end
	local said = string.lower(f.register or "")
	if said ~= "" and said ~= "yes" and said ~= "no" then table.insert(wrong, "register is yes or no") end
	local loadout, loot_visible = string.lower(f.trunk_loadout or ""), string.lower(f.trunk_loot_visible or "")
	if loadout ~= "" and loadout ~= "yes" and loadout ~= "no" then table.insert(wrong, "trunk_loadout is yes or no") end
	if loot_visible ~= "" and loot_visible ~= "yes" and loot_visible ~= "no" then table.insert(wrong, "trunk_loot_visible is yes or no") end
	if f.other then table.insert(wrong, "no such line: " .. tostring(f.other)) end
	if f.bad_pic then table.insert(wrong, "the picture isn't a JPG of 4 MB at most") end
	return { model, name, category or Customs.UNKNOWN, price = price, register = said ~= "no", loadout = loadout ~= "no", loot_visible = loot_visible ~= "no",
		pic = if f.pic == true then "custom_" .. model else nil } :: any, wrong
end

-- What a trunk gets from us: "full", "none" (trunk_loadout=no), and with nothing to see in it "bare" and "hide" (trunk_loot_visible=no, with a Loadout and without)
function Customs.trunk(row: Row?): string
	if not row then return "full" end
	if row.loot_visible == false then return if row.loadout == false then "hide" else "bare" end
	return if row.loadout == false then "none" else "full"
end

-- The lists of rgvi.loadout a vehicle with such a trunk goes on. What its maker says goes before the game's answer to "a motorcycle?", which can be yes
-- for a race car (docs/design/custom-vehicles.md). One that is on the bikes list all the same, or its wheel has no clothes.
function Customs.lists(trunk: string, bike: boolean): { string }
	if trunk == "none" then return {} end
	if trunk == "hide" then return { "hide" } end
	if bike then return if trunk == "bare" then { "bikes", "hide" } else { "bikes" } end
	return if trunk == "bare" then { "bare" } else { "cars" }
end

-- The files come in several events, and are gone through a few a frame. The old rows count until all the new ones are read.
local todo: { any }, at, whole = {}, 1, false
local building: { [string]: Row }, from, lines, count = {}, {} :: { [string]: string }, {} :: { string }, 0

function Customs.take(p: any)
	if type(p) ~= "table" or type(p.list) ~= "table" then return end
	if p.at == 1 then todo, at, building, from, lines, count = {}, 1, {}, {}, {}, 0 end
	for _, f in p.list do table.insert(todo, f) end
	whole = p.at == p.of
end

-- models: the game's own, never changed. hash: a name's model key. The lines for the log once it's all read, else nil.
function Customs.work(most: number, models: { [string]: any }, hash: (string) -> string): { string }?
	if not whole and at > #todo then return nil end
	for _ = 1, most do
		local f = todo[at]
		if not f then break end
		at += 1
		local row, wrong = Customs.read(f)
		if row then
			local key = hash(row[1])
			if models[key] then row, wrong = nil, { row[1] .. " is one of the game's own, skipped" }
			elseif building[key] then row, wrong = nil, { row[1] .. " is in " .. from[key] .. " already, skipped" }
			else
				building[key], from[key] = row, tostring(f.file)
				count += 1
			end
		end
		for _, w in wrong do table.insert(lines, tostring(f.file) .. ": " .. w) end
	end
	if at <= #todo or not whole then return nil end
	Customs.rows, whole = building, false
	local out = {}
	if #todo > 0 then table.insert(out, string.format("custom vehicles: %d of %d files read", count, #todo)) end
	for i, l in lines do
		if i > 10 then table.insert(out, string.format("and %d more", #lines - 10)); break end
		table.insert(out, l)
	end
	return out
end

return Customs
