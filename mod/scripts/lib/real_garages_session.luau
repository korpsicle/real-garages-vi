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

local Session = {}

-- Lets go of everything in the world: our copies are removed, game cars handed back.
function Session.forget_world()
	Sky.sky_end()
	for h in Live.guarded do if G.exists(h) then G.guard(h, false) end end
	Live.guarded, Live.copies = {}, {}
	local last = G.last_vehicle()
	for id, r in Live.R do
		Marks.drop_blip(r)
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
	for h in Live.wrecks do if G.exists(h) then G.release(h) end end
	Live.wrecks = {}
	Live.R, Live.job, Live.painting, Live.delivery, Live.last_hour, Live.last_id = {}, nil, {}, nil, nil, {}
end

local last_gen: number? = nil -- the generation seen last, kept across a moment save_get can't answer

function Session.sync()
	local g, payload = vise.gameui.save_get(Live.BLOB)
	if type(g) ~= "number" then
		Live.gen = nil
		Live.closed = "Load a story save to open Sunshine."
		return
	end
	if g == Live.gen then return end
	-- a story save was loaded (or the script just started)
	Session.forget_world()
	G.drop_owed()
	if last_gen ~= nil and g ~= last_gen then
		-- a load rebuilds the world: the cars we left out there are gone with it
		Live.out_pos = {}
		vise.storage.set("out_pos", Live.out_pos)
	end
	Live.gen, last_gen = g, g
	Live.settle_t, Live.settle_wait = 0, 0
	local s, err = Core.decode(payload)
	if not s then
		Live.state = nil
		Live.closed = "Sunshine's records in this save can't be read: " .. tostring(err)
		Live.say(Live.closed)
		return
	end
	-- a ledger from before 0.10.3 has no book: one made from the ledger itself, so loading the same save again (before
	-- it's saved with the book in it) names the same book
	if not s.book and #s.cars > 0 then s.book = LooksLib.id(payload or "") end
	Messages.tidy(s)
	Books.pin_looks(s)
	Live.state = s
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
	Live.say(string.format("records loaded: %s, %d lot(s), %d vehicle(s)", if s.llc then "LLC formed" else "no LLC yet",
		owned, #s.cars))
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
	-- what's cleared is kept in our own storage, in case this is ever wrong: the last three
	local kept = vise.storage.get("other_stories")
	if type(kept) ~= "table" then kept = {} end
	table.insert(kept, { story = old.story, records = Core.encode(old) })
	while #kept > 3 do table.remove(kept, 1) end
	pcall(vise.storage.set, "other_stories", kept)
	Session.forget_world()
	Live.out_pos = {}
	vise.storage.set("out_pos", Live.out_pos)
	table.clear(Mail.marv_queue)
	Live.pending, Live.next_msg_t = {}, Live.clock + Mail.MSG_GAP_S
	local t = Core.new()
	t.story = id
	local ok, why = Books.commit(t)
	Live.say(if ok then string.format("a new game (story %s, the records were %s's): Sunshine starts empty", id, tostring(old.story))
		else "a new game, but its records couldn't be written: " .. tostring(why))
end

return Session
