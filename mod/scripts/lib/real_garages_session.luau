-- Real Garages VI: which save is loaded: reading its ledger, and letting go of the world when it changes.

local Core = require("real_garages_core")
local LooksLib = require("real_garages_looks")
local G = require("real_garages_game")
local Messages = require("real_garages_messages")
local GameUI = require("game_ui") -- VISE's: map styles of our own, so the lots show on the pause map
local Live = require("real_garages_live")
local Books = require("real_garages_books")
local Sky = require("real_garages_sky")
local Marks = require("real_garages_marks")
local Mail = require("real_garages_mail")
local Notices = require("real_garages_notices")
local Trailer = require("real_garages_trailer")
local Lang = require("real_garages_lang")
local T = Lang.t

local Session = {}

-- Lets go of everything in the world: our copies are removed, game cars handed back.
function Session.forget_world()
	Live.story_over = false -- another story, maybe: looked at again
	Sky.sky_end()
	for h in Live.guarded do if G.exists(h) then G.guard(h, false) end end
	Live.guarded, Live.copies = {}, {}
	local last = G.last_vehicle()
	for id, r in Live.R do
		Marks.drop_blip(r)
		Trailer.clear(r)
		if G.exists(r.copy) then
			-- the last one you used is never deleted: the game keeps it or puts it back, and the script that starts next made a
			-- second (a Feroci, 2026-12-23, scripts reloaded in game). Left on its space, that script finds it there.
			local used = r.copy == last
			for _, l in Live.last_id do if l == id then used = true end end
			if r.theirs or used then G.release(r.copy :: string) else G.remove(r.copy :: string) end
		end
		if G.exists(r.car) then G.release(r.car :: string) end
	end
	for _, b in Live.lot_blips do
		if b.ui then pcall(GameUI.remove_blip, b.id) else G.blip_remove(b.id) end
	end
	Live.lot_blips, Live.lot_blip_t = {}, 0
	if Live.job then G.model_done(Live.job.model) end
	Trailer.clear_all()
	for h in Live.wrecks do if G.exists(h) then G.release(h) end end
	Live.wrecks = {}
	if Live.delivery and Live.delivery.spots then pcall(Live.delivery.spots.stop) end
	Live.R, Live.job, Live.painting, Live.delivery, Live.last_hour, Live.last_id = {}, nil, {}, nil, nil, {}
end

-- The records of the save just loaded. Those of an older version take a few frames: its looks are brought over some at a time.
local OLD_LOOKS_A_FRAME = 4
local opening, opening_lost = nil :: Core.State?, 0
function Session.open()
	local s = opening :: Core.State
	if Live.records.old then
		local done, gone = Live.records.bring(OLD_LOOKS_A_FRAME)
		opening_lost += gone
		if not done then
			Live.state = nil
			Live.closed = "One moment. Sunshine is reading your records."
			return
		end
	end
	local lost = opening_lost
	opening = nil
	Messages.tidy(s)
	Live.state = s
	if Live.out_pos_book ~= s.book and next(Live.out_pos) then Live.out_pos = {}; Books.store_pos() end
	if Live.records.old then
		-- in today's format, all of it, from the next save the player makes
		local ok, why = Books.commit(s)
		Live.say(if ok then "records from an older version brought over" else "records from an older version not brought over yet: " .. tostring(why))
	end
	if Live.records.unread then
		Live.say("some looks in the save couldn't be read: they're kept as they are, and come back when it's loaded again")
		Notices.sunshine(T("Builds not loaded. Load your save again."))
	end
	Live.pending, Live.next_msg_t = {}, Live.clock + Mail.MSG_GAP_S
	table.clear(Mail.marv_queue)
	-- a ledger from before messages (the LLC formed with no msg records): what's already happened is filed as read,
	-- so a long-standing business isn't greeted by a burst of notices
	if s.llc and #s.msgs == 0 then
		local t = Core.copy(s)
		for _, d in Messages.due(t, Mail.msg_ctx) do
			-- the free space comes with its text, so that one still arrives
			if d.id ~= "house_too" and Core.add_msg(t, d.id, "r", d.param) then
				for _, id in Messages.settles(d.id, Mail.msg_ctx) do Core.add_msg(t, id, "s", nil) end
			end
		end
		local ok, why = Books.commit(t)
		Live.say(if ok then string.format("filed %d earlier message(s) from Marv as read", #t.msgs) else "couldn't file Marv's earlier messages: " .. tostring(why))
	end
	local owned = 0
	for _ in s.lots do owned += 1 end
	Live.say(string.format("records loaded: %s, %d lot(s), %d vehicle(s)%s", if s.llc then "LLC formed" else "no LLC yet",
		owned, #s.cars, if lost > 0 then string.format(", %d look(s) lost", lost) else ""))
end

local told_taken = false
-- VISE says "unavailable" for as long as it isn't between the game and its saves. For a moment after the start that's normal. With a story
-- running it stays so where VISE can't reach the runner's saves (GitHub issue 16), or with its Story Save Blobs setting off (pause menu, Compatibility).
local UNREACHED_S = 30.0
local unreached, told_unreached = 0.0, false
local last_gen: number? = nil -- the generation seen last, kept across a moment save_get can't answer

function Session.sync(dt: number)
	local g, payload, unread = vise.gameui.save_get(Live.BLOB)
	if type(g) ~= "number" then
		Live.gen, opening = nil, nil
		-- VISE has 16 names for all mods together: with none left, this one can't keep anything in the save
		local taken = payload == "out_of_memory"
		Live.closed = if taken then "Other mods use all the space VISE has in your save. Take one out and start the game again to open Sunshine."
			else "Load a story save to open Sunshine."
		unreached = if payload == "unavailable" and G.exists(G.me()) then unreached + dt else 0
		if unreached > UNREACHED_S then
			Live.closed = "VISE can't reach your story saves, so Sunshine has nowhere to keep its records. Update VISE, or turn on Story Save Blobs in its settings, then start the game again."
			if not told_unreached then
				told_unreached = true
				Live.say("VISE has no way to the story's saves (save_get: unavailable): Sunshine stays closed. See its \"save blob\" lines")
				Notices.sunshine(T("Closed. VISE can't reach your saves."))
			end
		end
		if taken and not told_taken then
			told_taken = true
			Live.say("no name left for Sunshine's records in the save: other mods have all of VISE's")
			Notices.sunshine(T("Closed. Other mods fill your save."))
		end
		return
	end
	unreached = 0
	if g == Live.gen then
		if opening then Session.open() end
		return
	end
	opening = nil
	-- a story save was loaded (or the script just started)
	Session.forget_world()
	G.drop_owed()
	if last_gen ~= nil and g ~= last_gen then
		-- a load rebuilds the world: the cars we left out there are gone with it
		Live.out_pos = {}
		Books.store_pos()
	end
	Live.gen, last_gen = g, g
	Live.settle_t, Live.settle_wait = 0, 0
	local s, err, lost
	if unread == "not_read" then err = "VISE couldn't read them, load the save again" -- not the same as none: never start empty
	else s, err, lost = Live.records.load(g, payload) end
	if not s then
		Live.state = nil
		Live.closed = T("Sunshine's records in this save can't be read: {why}", { why = T(tostring(err)) })
		Live.say(Live.closed)
		return
	end
	-- a ledger from before 0.10.3 has no book: one made from the ledger itself, so loading the same save again (before
	-- it's saved with the book in it) names the same book
	if not s.book and #s.cars > 0 then s.book = LooksLib.id(payload or "") end
	opening, opening_lost = s, lost or 0
	Session.open()
end

-- A new game loads no save, so the ledger of the story before stays loaded and went into the new one's saves (seen
-- 2026-12-23). The game's id of the story tells: once the world is there, another id than the ledger's, several answers in a
-- row, is a new game, and it starts empty. A ledger without an id takes the current one. Without the plugin: no check.
local ANSWERS = 4 -- about 8 s: during a load the ledger comes first and the game's id a moment later
local other_id, other_n, answers = nil :: string?, 0, 0
function Session.check_story()
	if Live.story_n == answers then return end
	answers = Live.story_n
	local s, id = Live.state, Live.story
	if not s or not id or Live.settle_t or id == (s :: Core.State).story then other_id, other_n = nil, 0; return end
	if id ~= other_id then other_id, other_n = id, 0 end
	other_n += 1
	if other_n < ANSWERS then return end
	other_id, other_n = nil, 0
	local old = s :: Core.State
	if old.story == nil then
		local t = Core.copy(old)
		t.story = id
		if Books.commit(t) then Live.say("records tied to this story (" .. id .. ")") end
		return
	end
	-- nothing is lost by it: the older story's saves have their own records
	Session.forget_world()
	Live.out_pos = {}
	Books.store_pos()
	table.clear(Mail.marv_queue)
	Live.pending, Live.next_msg_t = {}, Live.clock + Mail.MSG_GAP_S
	local t = Core.new()
	t.story, t.receipts_in = id, true
	local ok, why = Books.commit(t)
	Live.say(if ok then string.format("a new game (story %s, the records were %s's): Sunshine starts empty", id, tostring(old.story))
		else "a new game, but its records couldn't be written: " .. tostring(why))
end

return Session
