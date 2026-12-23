-- Real Garages VI: Marv in the game's own phone. His texts pop up in the game's message bubble, and Up opens his
-- conversation in Messages. Needs VISE 0.9.8; without it Chat.available() is false and the script shows its card notices.
--
-- Nothing here reaches the save: VISE keeps the contact and the thread in its own memory and adds them to the lists the
-- phone shows (docs/research/m0-phone.md). They're gone when the game closes, so the thread is built again from the
-- ledger after every load. Never use VISE::_ADD_TEXT_MESSAGE or a stock message hash: those are saved for good.

local Messages = require("real_garages_messages")

local Chat = {}

local TEXT_MAX = 240 -- VISE takes 255 bytes a message
local KEEP = 16 -- what the phone shows of a thread
local STORE_MAX = 48 -- VISE stores 64 a thread and then refuses: start it over before that
local RETRY_S = 2.0
local BUBBLE_MS = 8000
local SMS = 1 -- _PHONE_NOTIFY's flag for a text: the message bubble, with the phone's sound

local contact: number? = nil
local refused = false
local retry_t = 0
local built_for: any = nil -- the save generation the thread was built for
local filed = 0 -- messages of the ledger that are in it
local last_text: string? = nil -- the newest of them: the ledger drops old texts, so their number doesn't say what's new
local sent = 0 -- bubbles sent since it was built

local function say(line: string) vise.log("[real-garages] " .. line) end

local function cstr(s: string): buffer
	local b = buffer.create(#s + 1)
	buffer.writestring(b, 0, s)
	return b
end

local function phone(): any
	return if type(vise.gameui) == "table" then (vise.gameui :: any).phone else nil
end

-- app_dot came with 0.9.8, as did the bubble and opening the conversation with Up.
function Chat.available(): boolean
	local p = phone()
	if refused or type(p) ~= "table" or type(p.app_dot) ~= "function" or type(p.contact_add) ~= "function" then return false end
	for _, name in { "VISE::_PHONE_NOTIFY", "VISE::_SMS_SEND", "VISE::_SMS_POLL_REPLY", "VISE::_SMS_CLEAR_THREAD" } do
		local ok, found = pcall(vise.native.resolve, name)
		if not (ok and found) then return false end
	end
	return true
end

-- The game shows no bubbles while the phone is out.
function Chat.phone_open(): boolean
	local p = phone()
	if type(p) ~= "table" or type(p.is_open) ~= "function" then return false end
	local ok, open = pcall(p.is_open)
	return ok and open == true
end

local function give_up(why: string)
	refused = true
	say("Marv stays out of the phone's Messages (" .. why .. "); card notices are used")
	Chat.close()
end

local function clear_thread()
	if contact then pcall(vise.native.call, "VISE::_SMS_CLEAR_THREAD", "u32->b", contact) end
	built_for, filed, sent, last_text = nil, 0, 0, nil
end

-- Takes Marv out of the phone.
function Chat.close()
	clear_thread()
	local p = phone()
	if contact and type(p) == "table" then pcall(p.contact_remove, contact) end
	contact = nil
end

local function ensure_contact(now: number, picture: string?): boolean
	if contact then return true end
	if now < retry_t then return false end
	retry_t = now + RETRY_S
	local ok, id, why = pcall(phone().contact_add, Messages.from.name, Messages.from.firm, picture, nil, false)
	if ok and type(id) == "number" then
		contact = id
		return true
	end
	local reason = tostring(if ok then why else id)
	if string.find(reason, "unavailable", 1, true) == nil then give_up("contact: " .. reason) end
	return false
end

local function send(line: string): boolean
	-- incoming (0), no stock message (0): the one that would be saved
	local ok, id = pcall(vise.native.call, "VISE::_SMS_SEND", "u32,buf,i32,u32->u32", contact, cstr(line), 0, 0)
	if not ok or type(id) ~= "number" or id == 0 then
		give_up("text: " .. tostring(id))
		return false
	end
	sent += 1
	return true
end

-- Makes the thread match the ledger. texts: every message that has arrived, oldest first.
function Chat.sync(now: number, gen: any, texts: { string }, picture: string?)
	if not Chat.available() then return end
	if #texts == 0 then
		if contact then Chat.close() end
		return
	end
	if not ensure_contact(now, picture) then return end
	local at = 0 -- where the newest one filed is now
	for i = #texts, 1, -1 do if texts[i] == last_text then at = i; break end end
	if gen ~= built_for or #texts < filed or at == 0 or sent >= STORE_MAX then
		clear_thread()
		local lines = Messages.thread(texts, TEXT_MAX, KEEP)
		for _, line in lines do if not send(line) then return end end
		built_for, filed, last_text = gen, #texts, texts[#texts]
		say(string.format("Marv's conversation: %d message(s) in %d bubble(s)", #texts, #lines))
		return
	end
	for i = at + 1, #texts do
		for _, line in Messages.bubbles(texts[i], TEXT_MAX) do if not send(line) then return end end
		last_text = texts[i]
	end
	filed = #texts
end

-- The bubble for a text that just came in. False if it couldn't be shown: use the card.
function Chat.bubble(line: string, picture: string?): boolean
	if not contact or not Chat.available() or Chat.phone_open() then return false end
	local name = Messages.from.name
	local ok, id = pcall(vise.native.call, "VISE::_PHONE_NOTIFY", "u32,buf,buf,buf,u32,u64,u32->u32", contact, cstr(name),
		cstr(name), cstr(line), SMS, picture or 0, BUBBLE_MS)
	if ok and type(id) == "number" and id > 0 then return true end
	say("Marv's bubble was refused (" .. tostring(id) .. "), showing a card")
	return false
end

-- What the player did since the last look: "read" (opened the conversation), "call" (picked Marv in Contacts), or nil.
function Chat.poll(): string?
	if not contact or not Chat.available() then return nil end
	local ok, opened = pcall(vise.native.call, "VISE::_SMS_POLL_REPLY", "u32,i32->i32,u32", contact, -2)
	if ok and opened == 1 then return "read" end
	local pok, ev = pcall(phone().contact_poll, contact)
	if pok and type(ev) == "table" and (ev.kind == "call" or ev.kind == "select") then return "call" end
	return nil
end

return Chat
