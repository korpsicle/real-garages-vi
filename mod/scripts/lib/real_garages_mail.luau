-- Real Garages VI: Marv's messages: which are due, when they arrive, and the conversation on the phone. The words are in
-- real_garages_messages and real_garages_marvtexts.

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local G = require("real_garages_game")
local Models = require("real_garages_models")
local Messages = require("real_garages_messages")
local Chat = require("real_garages_chat")
local Marv = require("real_garages_marv")
local Versions = require("real_garages_versionlist")
local Live = require("real_garages_live")
local Facts = require("real_garages_facts")
local Notices = require("real_garages_notices")
local Lots = require("real_garages_lots")
local Books = require("real_garages_books")
local Lang = require("real_garages_lang")
local T = Lang.t

local Mail = {}

Marv.load(require("real_garages_marvtexts") :: any, Lang)
Messages.load(Lang)

-- What Marv's messages may ask about the game (real_garages_messages).
local function money(n: number): string
	local t = tostring(math.floor(n))
	while true do
		local k
		t, k = string.gsub(t, "^(%d+)(%d%d%d)", "%1,%2")
		if k == 0 then break end
	end
	return "$" .. t
end

Mail.msg_ctx = { lots = Data.lots, slots = function(lot) return #Lots.slots(lot) end, open = Live.lot_open, title = Facts.title,
	armed = function(model) return Facts.armed_class(model) end,
	driver_price = money(Data.driver.price), can_form = function() return G.bank() >= Live.cost(Data.llc_fee) end } :: Messages.Ctx

-- Marv's messages: when each due one arrives (seconds on `clock`), and no two within MSG_GAP_S of each other.
Mail.MSG_GAP_S = 12
local msg_check_t = 0

-- No text in a mission, a cutscene, a conversation or a phone call, and none until you've been out of them a while: the story opens with a character who
-- has no phone (user, 2026-12-23).
local FREE_S = 10
local free_t = 0
function Mail.tick_free(dt: number)
	free_t = if G.free_roam() then free_t + dt else 0
end

-- What you did lately that Marv may write about (tick_messages picks the words when it's time). In memory: a load drops it.
local MARV_WAIT_S, MARV_GAP_S, MARV_QUEUE = 40, 40, 4
local marv_next = 0 -- no text about what you did before this (on `clock`)
Mail.marv_queue = {} :: { any }

-- what: see Marv.pick. c: the vehicle's record, or a look-alike of one ({ model, lot, ver }) when it isn't on the books.
function Mail.tell_marv(what: string, c: any)
	if not Live.state or Live.state.texts then return end -- only with all his texts wanted
	local m = Facts.info(c.model)
	-- a custom vehicle: he has no words for it yet, and a text kept in the save would name a model that may be gone tomorrow
	if not m or Facts.is_custom(c.model) then return end
	local s = Live.state :: Core.State
	local standout = if Facts.is_standout(c.model, c.ver) then Facts.version_name(c.model, c.ver) else nil
	local armed = Facts.armed_class(c.model)
	-- the first of an armed class, and a company's first vehicle, have a message of their own
	if what == "reg" and armed and not Core.msg(s, "armed_" .. armed) then return end
	if what == "reg" and not standout and #s.cars <= 1 then return end
	local again = false
	for _, x in s.cars do
		if x.id ~= c.id and Marv.is_driveshaft(Facts.version_name(x.model, x.ver)) then again = true end
	end
	local build = what == "preset" or what == "factory"
	for i = #Mail.marv_queue, 1, -1 do -- only the last build of a visit counts
		if build and Mail.marv_queue[i].build and Mail.marv_queue[i].car == c.id then table.remove(Mail.marv_queue, i) end
	end
	table.insert(Mail.marv_queue, { what = what, at = Live.clock + MARV_WAIT_S, car = c.id, build = build, ver = c.ver, lot = c.lot,
		ref = if standout then string.format("%08X", c.ver) else m[1],
		v = { name = m[1], cat = m[3], kind = Facts.kind_of(c.model), year = tonumber(string.match(m[2], "%((%d%d%d%d)%)$") or ""),
			standout = standout, damaged = Core.damage(c) >= 0.3, armed = armed ~= nil, again = again } })
	if #Mail.marv_queue > MARV_QUEUE then
		local drop = 1
		for i, q in Mail.marv_queue do if not q.v.standout then drop = i; break end end
		table.remove(Mail.marv_queue, drop)
	end
end

-- What a text is about, from what the save holds: a model's name, or a standout's preset hash.
local subjects: { [string]: any } = {}
local function subject_of(ref: string): any
	if subjects[ref] == nil then
		local about, model = Marv.subject(ref, Models :: any, Versions.find)
		if about and model then
			local ok, fee = pcall(Facts.fee_of, model) -- the price list's, also when everything is free
			about.fee = if ok and type(fee) == "number" then money(Core.times(fee, Live.options.times)) else nil
		end
		subjects[ref] = about or false
	end
	return subjects[ref] or nil
end

local function render(rec: Core.Msg): any?
	if not Marv.is(rec.id) then
		Mail.msg_ctx.driver_price = money(Core.times(Data.driver.price, Live.options.times)) -- (the settings come after this script starts)
		return Messages.render(rec, Mail.msg_ctx)
	end
	local lot = if rec.lot then Live.LOTS[rec.lot] else nil
	local text = Marv.text(rec.id, if rec.param then subject_of(rec.param) else nil, if lot then lot.name else nil)
	if not text then return nil end
	return { id = rec.id, read = rec.read == "r", text = text, preview = Marv.preview(text) }
end

-- A message as shown, whichever kind it is. Kept once made: filling in the words takes thousands of steps a message, and the app's status
-- and the phone's conversation want every one of them again each second or so (2026-12-24, the script was stopped for it).
local shown: { [string]: any }, shown_n = {}, 0
function Mail.render_msg(rec: Core.Msg): any?
	local key = Lang.code .. "|" .. rec.id .. "|" .. rec.read .. "|" .. (rec.lot or "") .. "|" .. (rec.param or "")
	if shown[key] then return shown[key] end
	local m = render(rec)
	if m then
		if shown_n >= 200 then shown, shown_n = {}, 0 end
		shown[key] = m
		shown_n += 1
	end
	return m
end

-- Marv's conversation in the phone's own Messages, kept as the ledger has it. With no texts wanted he isn't in the phone at all.
local function sync_chat()
	local texts = {}
	local s = Live.state :: Core.State
	for _, rec in s.msgs do
		local m = if rec.read ~= "s" and s.texts ~= "none" then Mail.render_msg(rec) else nil
		if m then table.insert(texts, m.text) end
	end
	Chat.sync(Live.clock, Live.gen, texts, if #texts > 0 then Notices.picture("marv") else nil)
end

-- Every message read, in the app or in the phone's Messages.
function Mail.read_all(): (boolean, string?)
	local t = Core.copy(Live.state :: Core.State)
	local any = false
	for _, m in t.msgs do if m.read == "u" then m.read, any = "r", true end end
	if any then return Books.commit(t) end
	return true, nil
end

-- Which of his texts you want: "all", "some" (what matters) or "none".
function Mail.set_texts(want: any): (boolean, string?)
	if want ~= "all" and want ~= "some" and want ~= "none" then return false, T("No such choice.") end
	local s = Live.state :: Core.State
	if want == (s.texts or "all") then return true, nil end
	local t = Core.copy(s)
	t.texts = if want == "all" then nil else want
	local ok, why = Books.commit(t)
	if not ok then return false, why end
	table.clear(Mail.marv_queue)
	Live.say("Marv's texts: " .. want)
	return true, nil
end

local function deliver(d: any)
	local s = Live.state :: Core.State
	local as = "u"
	local t = Core.copy(s)
	if Marv.is(d.id) then
		local car, lot = Marv.uses(d.id)
		if not Core.add_text(t, d.id, Marv.number(d.id), if car then d.param else nil, if lot then d.lot else nil, Marv.KEEP) then return end
		if not Mail.render_msg(Core.msg(t, d.id) :: Core.Msg) then return end -- something it names is missing
	else
		as = Messages.filed_as(d.id, s.texts, Mail.msg_ctx)
		if not Core.add_msg(t, d.id, as, d.param) then return end
	end
	for _, id in Messages.settles(d.id, Mail.msg_ctx) do Core.add_msg(t, id, "s", nil) end
	Messages.grants(d.id, t, Mail.msg_ctx)
	Messages.tidy(t)
	local ok, why = Books.commit(t)
	if not ok then
		Live.say("couldn't file Marv's message: " .. tostring(why))
		return
	end
	local m = Mail.render_msg(Core.msg(t, d.id) :: Core.Msg)
	Live.say("message from Marv: " .. d.id .. (if as == "u" then "" else " (not shown)"))
	if not m or as ~= "u" then return end
	sync_chat() -- before the bubble: Up opens the conversation it's in
	if not Chat.bubble(m.preview, Notices.picture("marv")) then Notices.notice(m.preview) end
end

-- The next text about something you did, if one is due and he has something to say.
local function marv_says(): any
	if Live.clock < marv_next or Live.garage_hold then return nil end -- not while you're in Rafi's bay
	local s = Live.state :: Core.State
	while Mail.marv_queue[1] and Live.clock >= Mail.marv_queue[1].at do
		local q = table.remove(Mail.marv_queue, 1) :: any
		local c = if q.car then Core.car(s, q.car) else nil
		-- still so? (the registration cancelled meanwhile, another build since, wrecked again)
		local so = q.what == "tracker" or q.what == "cancel" or (c ~= nil and (q.what ~= "preset" or c.ver == q.ver)
			and (q.what ~= "wreck" or Core.damage(c) < 0.3))
		if so then
			local shown = {}
			for _, m in s.msgs do shown[m.id] = true end
			local id = Marv.pick(q.what, q.v, s.said, shown, math.random)
			if id then return { id = id, param = q.ref, lot = q.lot } end
		end
	end
	return nil
end

function Mail.tick_messages()
	if Live.clock < msg_check_t or not Live.state then return end
	msg_check_t = Live.clock + 1
	sync_chat()
	local did = Chat.poll()
	if did == "read" then Mail.read_all() elseif did == "call" then Notices.notice(T("I don't do calls. Check your messages.")) end
	local due: { any } = Messages.due(Live.state :: Core.State, Mail.msg_ctx)
	local open = {} -- "every lot" is every one this player can know of
	for _, l in Data.lots do if Live.lot_open(l) then table.insert(open, l) end end
	if not (Live.state :: Core.State).texts then for _, d in Marv.due(Live.state, open, Facts.kind_of, function(model)
		local m = Facts.info(model)
		return m ~= nil and m[3] == "Emergency & Military"
	end) do table.insert(due, d) end end
	local now_due = {}
	for _, d in due do
		now_due[d.id] = true
		if Live.pending[d.id] == nil then Live.pending[d.id] = Live.clock + d.delay end
	end
	for id in Live.pending do if not now_due[id] then Live.pending[id] = nil end end
	if Live.clock < Live.next_msg_t or free_t < FREE_S then return end
	for _, d in due do
		if Live.clock >= Live.pending[d.id] then
			-- the game shows no bubbles while the phone is out: it comes in once it's away
			if Chat.available() and Chat.phone_open() then return end
			Live.pending[d.id] = nil
			Live.next_msg_t = Live.clock + Mail.MSG_GAP_S
			deliver(d)
			return
		end
	end
	if Chat.available() and Chat.phone_open() then return end
	local d = marv_says()
	if d then
		Live.next_msg_t, marv_next = Live.clock + Mail.MSG_GAP_S, Live.clock + MARV_GAP_S
		deliver(d)
	end
end

return Mail
