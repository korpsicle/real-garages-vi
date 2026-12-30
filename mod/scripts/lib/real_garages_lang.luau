-- Real Garages VI: the player's language. No game calls: tests/lang_test.luau tests it.
--
-- The English words are in the code, where they're used, and are the key: T("Your {car} is here.", { car = name }). The other languages are
-- in languages/*.txt, which tools/gen_lang.py checks and turns into real_garages_lang_<code> (and the phone app's lang/<code>.js). What
-- isn't translated stays English, a piece at a time.
-- Names double as ids in Rafi's shop (his pages, slots and groups): they stay English in the code and are only translated where they're drawn.

local Lang = {}

type Words = { [string]: string }
local TABLES: { [string]: Words } = {}

Lang.LIST = { "en", "fr", "es", "zh" }
Lang.code = "en"
Lang.missed = nil :: { [string]: boolean }? -- a test puts a table here: what was asked for and isn't translated

local words: Words? = nil

-- The languages' words, given by each entry script (and the tests): scripts share no state, so each has its own.
function Lang.load(tables: { [string]: Words }) TABLES = tables end

local names: { [string]: string | false } = {} -- names as they're shown: asked every frame, so each is worked out once

-- One of LIST; anything else is English. True if it changed.
function Lang.set(code: any): boolean
	local want = if type(code) == "string" and TABLES[code] then code else "en"
	if want == Lang.code then return false end
	Lang.code, words = want, TABLES[want]
	table.clear(names)
	return true
end

function Lang.known(code: any): boolean return type(code) == "string" and table.find(Lang.LIST, code) ~= nil end

-- (gsub costs a step of VISE's 120,000 a frame for every character it goes through, a plain find none)
local function put(text: string, args: { [string]: any }): string
	for k, v in args do
		local what, with = "{" .. k .. "}", tostring(v)
		local from = 1
		while true do
			local at = string.find(text, what, from, true)
			if not at then break end
			text = string.sub(text, 1, at - 1) .. with .. string.sub(text, at + #what)
			from = at + #with
		end
	end
	return text
end

-- The words in the player's language, their {names} filled in.
function Lang.t(english: string, args: { [string]: any }?): string
	local out = english
	if words then
		local w = (words :: Words)[english]
		if w then out = w elseif Lang.missed then (Lang.missed :: any)[english] = true end
	end
	return if args then put(out, args) else out
end

-- A name, of a part or a page. The list has it as it is, or with one number in it ("Lower {n} in"); else it's put together from what
-- comes before a number or a side at its end ("Livery 12", "Doors (Rear)"). found: whether it's translated.
local function name_of(english: string): string?
	local list = words :: Words
	local w = list[english]
	if w then return w end
	local from, to = string.find(english, "%d[%d%.]*")
	if from then
		w = list[string.sub(english, 1, from - 1) .. "{n}" .. string.sub(english, (to :: number) + 1)]
		if w then return put(w, { n = string.sub(english, from, to) }) end
	end
	local base, number = string.match(english, "^(.+) (%(?%d+%)?)$")
	if base then
		w = name_of(base)
		return if w then w .. " " .. number else nil
	end
	local whole, side = string.match(english, "^(.+) (%(%a+%))$")
	if whole and list[side] then
		w = name_of(whole)
		return if w then w .. " " .. list[side] else nil
	end
	return nil
end
function Lang.name(english: string): (string, boolean)
	if not words or english == "" then return english, true end
	local w = names[english]
	if w == nil then
		w = name_of(english) or false
		names[english] = w
		if not w and Lang.missed then (Lang.missed :: any)["(name) " .. english] = true end
	end
	return w or english, w ~= false
end

-- Capitals, for the headings and hints, without their accents: the game's bold and narrow letters have none (docs/research/languages.md).
local PLAIN = { ["à"] = "A", ["â"] = "A", ["á"] = "A", ["ä"] = "A", ["ç"] = "C", ["é"] = "E", ["è"] = "E", ["ê"] = "E", ["ë"] = "E", ["í"] = "I", ["î"] = "I",
	["ï"] = "I", ["ó"] = "O", ["ô"] = "O", ["ö"] = "O", ["ú"] = "U", ["ù"] = "U", ["û"] = "U", ["ü"] = "U", ["ñ"] = "Ñ", ["œ"] = "OE",
	["À"] = "A", ["Â"] = "A", ["Á"] = "A", ["Ç"] = "C", ["É"] = "E", ["È"] = "E", ["Ê"] = "E", ["Í"] = "I", ["Î"] = "I", ["Ó"] = "O", ["Ô"] = "O",
	["Ú"] = "U", ["Ù"] = "U", ["Û"] = "U", ["Ü"] = "U", ["Œ"] = "OE" }
function Lang.upper(s: string): string
	local out = string.upper(s)
	if not words then return out end
	return (string.gsub(out, "[\195\197][\128-\191]", PLAIN))
end

-- How many letters: an accented one is two bytes.
function Lang.letters(s: string): number
	if not words then return #s end
	local _, more = string.gsub(s, "[\128-\191]", "")
	return #s - more
end

-- s without its last letter
function Lang.chop(s: string): string
	local n = #s - 1
	while n > 0 and bit32.band(string.byte(s, n + 1), 0xC0) == 0x80 do n -= 1 end
	return string.sub(s, 1, n)
end

-- What LOCALIZATION::GET_CURRENT_LANGUAGE answers: the joaat of the language's code, in one of these forms (docs/research/languages.md).
local GAME: { [number]: string } = {
	[0x08659ED8] = "en", [0x742DDC13] = "en",
	[0xAA176149] = "fr", [0xBFEAB481] = "fr", [0xADC3B73D] = "fr", [0xBB542388] = "fr", [0x02EBE644] = "fr", -- fr, fr-fr, fr_fr, fr-ca, fr_ca
	[0xC15B10C4] = "es", [0x4500CA9A] = "es", [0x11A1FBA3] = "es", [0xA39448F0] = "es", [0x5A7F0530] = "es", [0x56C83288] = "es", -- es, es-es, es_es, es-mx, es_mx, mx
	[0xDD3ECFEF] = "es", [0xADB4DC0D] = "es", -- es-419, es-la
	[0xFD3F6CF4] = "zh", [0x137FA7AC] = "zh", [0x5E7ECB4C] = "zh", [0xB45136C5] = "zh", [0x6BE3E0F7] = "zh", [0x306BAA1C] = "zh", -- zh, zh-cn, zh_cn, zh-hans, zh_hans, zh-sg
}
-- The game's language as one of ours, or nil when it's one Sunshine isn't in.
function Lang.of_game(hash: any): string? return if type(hash) == "number" then GAME[hash] else nil end

-- Which to use. choice: what's picked in Settings ("auto" or nothing: the game's).
function Lang.pick(choice: any, game: string?): string
	if Lang.known(choice) then return choice end
	return game or "en"
end

return Lang
