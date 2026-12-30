-- The languages (mod/scripts/lib/real_garages_lang and its tables): luau tests/lang_test.luau. Must end "N passed, 0 failed".
-- What the tables say is checked by tools/gen_lang.py --check, and whole sessions in them by tests/sim/run.py --lang.
local Lang = require("../mod/scripts/lib/real_garages_lang")
local FR = require("../mod/scripts/lib/real_garages_lang_fr")
local ES = require("../mod/scripts/lib/real_garages_lang_es")
local ZH = require("../mod/scripts/lib/real_garages_lang_zh")
local Messages = require("../mod/scripts/lib/real_garages_messages")
local Marv = require("../mod/scripts/lib/real_garages_marv")

local passed, failed = 0, 0
local function check(ok: any, what: string)
	if ok then passed += 1 else failed += 1; print("FAILED: " .. what) end
end
local function is(got: any, want: any, what: string) check(got == want, what .. ": " .. tostring(got) .. ", not " .. tostring(want)) end

local function valid_utf8(s: string): boolean
	local i, n = 1, #s
	while i <= n do
		local b = string.byte(s, i)
		if b < 0x80 then
			i += 1
		elseif b >= 0xC2 and b <= 0xDF then
			if i + 1 > n or bit32.band(string.byte(s, i + 1), 0xC0) ~= 0x80 then return false end
			i += 2
		elseif b >= 0xE0 and b <= 0xEF then
			if i + 2 > n then return false end
			local b2, b3 = string.byte(s, i + 1), string.byte(s, i + 2)
			if bit32.band(b2, 0xC0) ~= 0x80 or bit32.band(b3, 0xC0) ~= 0x80 then return false end
			if (b == 0xE0 and b2 < 0xA0) or (b == 0xED and b2 >= 0xA0) then return false end
			i += 3
		elseif b >= 0xF0 and b <= 0xF4 then
			if i + 3 > n then return false end
			local b2, b3, b4 = string.byte(s, i + 1), string.byte(s, i + 2), string.byte(s, i + 3)
			if bit32.band(b2, 0xC0) ~= 0x80 or bit32.band(b3, 0xC0) ~= 0x80 or bit32.band(b4, 0xC0) ~= 0x80 then return false end
			if (b == 0xF0 and b2 < 0x90) or (b == 0xF4 and b2 >= 0x90) then return false end
			i += 4
		else
			return false
		end
	end
	return true
end

local T = Lang.t
Lang.load({ fr = FR, es = ES, zh = ZH })
Messages.load(Lang)
Marv.load({}, Lang)
is(T("Your {car} is here.", { car = "Banshee" }), "Your Banshee is here.", "English fills in")
is(Lang.name("Whatever 12"), "Whatever 12", "English names")
is(Lang.upper("Paint Shop"), "PAINT SHOP", "English capitals")
is(Lang.set("en"), false, "English to English is no change")
is(Lang.set("zz"), false, "a language there isn't is English")

is(Lang.set("fr"), true, "French")
is(T("Your {car} is here.", { car = "Banshee" }), "Votre Banshee est là.", "French fills in")
is(T("Not a line there is {n}", { n = 3 }), "Not a line there is 3", "what isn't translated stays English, filled in")
is(T("{lot} is full.", { lot = "{lot}" }), "{lot} est complet.", "a name with braces in it doesn't go round for ever")
is(Lang.name("Lower 2.5 in"), "Abaisser 2.5 po", "a number inside a name")
is(Lang.name("Livery 12"), "Livrée 12", "a number at the end")
is(Lang.name("Doors (Rear)"), "Portes (arrière)", "a side at the end")
local n, found = Lang.name("Zorrusso")
check(n == "Zorrusso" and found == false, "a name that isn't ours is said not to be")
is(select(2, Lang.name("Zorrusso")), false, "and the second time")
is(Lang.upper("Préréglages à côté"), "PREREGLAGES A COTE", "French capitals have no accents")
is(Lang.letters("élève"), 5, "letters, not bytes")
is(Lang.chop("abcé"), "abc", "the last letter goes whole")
is(Lang.chop("a"), "", "the only letter goes")

is(Lang.set("es"), true, "Spanish")
is(Lang.name("Doors (Rear)"), "Puertas (tras.)", "no names left over from the other language")
is(Lang.upper("Diseño"), "DISEÑO", "Spanish keeps its Ñ")

is(Lang.set("zh"), true, "Chinese")
check(valid_utf8("简体中文") and not valid_utf8(string.sub("简", 1, 2)) and not valid_utf8(string.sub("简", 2, 3)), "UTF-8 byte check")
is(Lang.letters("简体中文"), 4, "3-byte Chinese characters, not 12 bytes")
is(Lang.letters("Rafi 车行"), 7, "ASCII and Chinese characters counted together")
local chopped_zh = Lang.chop("车位甲")
check(chopped_zh == "车位" and valid_utf8(chopped_zh), "chop drops a whole 3-byte Chinese character")
is(Lang.chop("车"), "", "chop drops the only 3-byte character")
is(Lang.upper("Rafi 车行"), "RAFI 车行", "upper leaves 3-byte Chinese bytes intact")
check(ZH["Your {car} is here."] ~= nil and valid_utf8(ZH["Your {car} is here."]), "zh table has Your {car} is here.")
local here_zh = T("Your {car} is here.", { car = "Banshee" })
is(here_zh, (string.gsub(ZH["Your {car} is here."], "{car}", "Banshee")), "Chinese fills in {car}")
check(valid_utf8(here_zh) and string.find(here_zh, "Banshee", 1, true) ~= nil, "Chinese filled line is valid UTF-8")
is(T("Not a line there is {n}", { n = 7 }), "Not a line there is 7", "unknown key in zh stays English, filled in")
check(ZH["Lower {n} in"] ~= nil and ZH["Livery"] ~= nil and ZH["Doors"] ~= nil and ZH["(Front)"] ~= nil and ZH["(Rear)"] ~= nil,
	"zh part stems and sides exist")
is(Lang.name("Lower 2.5 in"), (string.gsub(ZH["Lower {n} in"], "{n}", "2.5")), "zh number inside a name")
is(Lang.name("Livery 12"), ZH["Livery"] .. " 12", "zh number at the end")
is(Lang.name("Doors (Front)"), ZH["Doors"] .. " " .. ZH["(Front)"], "zh Front side at the end")
is(Lang.name("Doors (Rear)"), ZH["Doors"] .. " " .. ZH["(Rear)"], "zh Rear side at the end")

do
	local s1 = string.rep("这辆车已经登记在公司的名下了", 2) .. "。"
	local s2 = string.rep("如果有人问起你就说这是公司采购的测试车", 2) .. "！"
	local s3 = string.rep("千万别开着它去法院门口兜风也别把我的名字供出来", 2) .. "？"
	local b = Messages.bubbles(s1 .. s2 .. s3, 240)
	check(#b == 2 and b[1] == s1 .. s2 and b[2] == s3, "bubbles split cleanly after CJK sentence punctuation")
	for idx, line in b do
		check(#line <= 240 and valid_utf8(line), "punctuated CJK bubble " .. idx .. " fits 240 bytes with valid UTF-8")
	end

	for _, prefix in { "", "A", "AB" } do
		local raw = prefix .. string.rep("汉", 170)
		local raw_b = Messages.bubbles(raw, 240)
		check(#raw_b >= 3 and table.concat(raw_b) == raw, "spaceless CJK bubbles keep all bytes (" .. #prefix .. ")")
		for idx, line in raw_b do
			check(#line > 0 and #line <= 240 and valid_utf8(line), "spaceless CJK bubble " .. idx .. " has valid UTF-8 (" .. #prefix .. ")")
		end
	end

	for _, prefix in { "", "A", "AB" } do
		local long_zh = prefix .. string.rep("这辆车很有意思", 8)
		local prev = Marv.preview(long_zh)
		check(#prev <= Marv.PREVIEW and string.sub(prev, -3) == "..." and valid_utf8(prev),
			"Marv preview on spaceless CJK ends in ... with valid UTF-8 (" .. #prefix .. ")")
	end
	local comma_zh = string.rep("车", 31) .. "，" .. string.rep("车", 20)
	local comma_prev = Marv.preview(comma_zh)
	check(valid_utf8(comma_prev) and string.sub(comma_prev, -3) == "..." and not string.find(comma_prev, "，...", 1, true),
		"Marv preview strips trailing CJK comma before ...")

	local rendered = Messages.render({ id = "house", read = "u" }, {
		lots = {},
		slots = function() return 0 end,
		title = function(x) return x end,
	})
	check(rendered ~= nil and valid_utf8(rendered.preview) and string.sub(rendered.preview, -3) == "..."
		and not string.find(rendered.preview, "。...", 1, true),
		"Messages.render strips trailing CJK period before ...")

	for n_cars = 29, 32 do
		local four_byte = string.rep("车", n_cars) .. "\240\159\152\128" .. "ABCDEF" .. string.rep("车", 10)
		local fb_prev = Marv.preview(four_byte)
		check(#fb_prev <= Marv.PREVIEW and string.sub(fb_prev, -3) == "..." and valid_utf8(fb_prev),
			"Marv preview keeps 4-byte UTF-8 before Latin intact (" .. n_cars .. ")")
	end

	local quote_zh = string.rep("车", 79) .. "。”测试一下后面内容"
	local quote_b = Messages.bubbles(quote_zh, 240)
	check(#quote_b >= 2 and table.concat(quote_b) == quote_zh and string.sub(quote_b[2], 1, 3) ~= "”",
		"Messages.bubbles doesn't orphan closing quote onto next bubble")
	for idx, line in quote_b do
		check(#line > 0 and #line <= 240 and valid_utf8(line), "quoted CJK bubble " .. idx .. " fits 240 bytes with valid UTF-8")
	end
end

for code, hash in { fr = 0xAA176149, es = 0xC15B10C4, en = 0x08659ED8 } do is(Lang.of_game(hash), code, "the game in " .. code) end
for label, hash in {
	["zh"] = 0xFD3F6CF4,
	["zh-cn"] = 0x137FA7AC,
	["zh_cn"] = 0x5E7ECB4C,
	["zh-hans"] = 0xB45136C5,
	["zh_hans"] = 0x6BE3E0F7,
	["zh-sg"] = 0x306BAA1C,
} do
	is(Lang.of_game(hash), "zh", "the game in " .. label)
end
is(Lang.of_game(0xDEADBEEF), nil, "a language Sunshine isn't in")
is(Lang.of_game(nil), nil, "no answer from the game")
is(Lang.pick("auto", "fr"), "fr", "as the game")
is(Lang.pick("auto", "zh"), "zh", "as the game in Chinese")
is(Lang.pick("auto", nil), "en", "the game's isn't ours")
is(Lang.pick("es", nil), "es", "picked, with the game in another")
is(Lang.pick("zh", "en"), "zh", "Chinese picked, with the game in English")
is(Lang.pick("en", "fr"), "en", "English picked, with the game in French")
is(Lang.pick("xx", "fr"), "fr", "a choice that isn't one")

print(passed .. " passed, " .. failed .. " failed")
if failed > 0 then error("failed") end
