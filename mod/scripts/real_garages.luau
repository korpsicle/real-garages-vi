-- Real Garages VI (VISE Luau). Sunshine Storage & Registry: form the LLC, buy a lot, register vehicles there, and
-- they stay parked on its slots for real. Answers the Sunshine phone app (real_garages_phone.luau) with "ssr.*" calls.
--
-- Where things live (docs/DESIGN.md, "Save safety"):
--   the records (LLC, lots, vehicles and their looks, Rafi's receipts) -> packed in the story save itself, so they go back
--                                       with it (real_garages_core has the rules, real_garages_records how it's written)
--   cars on the lot                  -> spawned while you're near, removed when you leave; never in the game's data
--
-- A registered vehicle is either
--   parked  on its slot at its lot. Near the lot we show it there; getting in takes it out.
--   out     in the world, where you left it, with our marker on the map (Data.keep_out at most of its kind). While you drive it it's
--           an ordinary game car; left standing it's held, so the game doesn't clear it, and put back if it's gone
--           anyway. It's back on its slot when you leave it on a free slot of its lot, or when one more goes out and
--           it's the one you've gone longest without using. A car you've driven is moved, never deleted
--           (research/m0-lot.md).

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local G = require("real_garages_game")
local Chat = require("real_garages_chat")
local GameUI = require("game_ui") -- VISE's: map styles of our own, so the lots show on the pause map
local Live = require("real_garages_live")
local Facts = require("real_garages_facts")
local Notices = require("real_garages_notices")
local Lots = require("real_garages_lots")
local Books = require("real_garages_books")
local Sky = require("real_garages_sky")
local Marks = require("real_garages_marks")
local Mail = require("real_garages_mail")
local Parked = require("real_garages_parked")
local Out = require("real_garages_out")
local Delivery = require("real_garages_delivery")
local Session = require("real_garages_session")
local App = require("real_garages_app")
local Screen = require("real_garages_screen")
local Loadout = require("real_garages_loadout")
require("real_garages_rafi") -- answers Rafi's script; nothing here calls it

local world_dt = 0 -- frame time the world hasn't been given yet (see on_tick)

-- After a load, nothing in the world is touched until it has stood there for SETTLE_S, and boats and aircraft not until
-- SEARCH_S after that: the search for a boat at that moment hung the game (2026-12-22). Cars don't wait for them (0.20).
local SETTLE_S, SETTLE_MAX_S, SEARCH_S = 1.0, 180.0, 3.0
local ready_t = 0 -- how long ago the world was ready
-- Moved far in one go (Rafi's trip to the roof, a teleport): the world round you is new then too, and the game's boat search
-- faulted and froze it on a black screen (2026-12-23). Boats and aircraft wait again, as after a load.
local JUMP_M, JUMP_M_S = 40.0, 150.0
local was_x, was_y, was_z = nil :: number?, 0, 0
local loading_s = 0 -- how long the loading or black screen was up

-- In-game days, for the driver's free runs: a new day when the clock runs back past midnight (by 12 hours or more,
-- so a loaded save that's earlier in the day doesn't count; last_hour is cleared on load).
local function tick_day()
	if Live.garage_hold then return end -- Rafi's shop sets the clock (noon, night for lights) and puts it back before letting go
	local hr = G.clock_hour()
	if not hr or not Live.state then return end
	if Live.last_hour and (hr :: number) < (Live.last_hour :: number) and (Live.last_hour :: number) - (hr :: number) >= 12 then
		local s = Live.state :: Core.State
		if s.runs > 0 then
			local t = Core.copy(s)
			t.day += 1
			t.runs = 0
			Books.commit(t)
			Live.say(Data.driver.name .. "'s free runs are back for the new day")
		else
			s.day += 1
		end
	end
	Live.last_hour = hr
end

local function tick_world(dt: number)
	if not Live.state then return end
	if Live.settle_t then
		Live.settle_wait += dt
		Live.settle_t = if G.world_ready() then (Live.settle_t :: number) + dt else 0
		if Live.settle_t == 0 then loading_s = Live.settle_wait end
		if (Live.settle_t :: number) < SETTLE_S and Live.settle_wait < SETTLE_MAX_S then return end
		Live.say(string.format("the world is ready, %.0f s after the load (its screen was up for %.0f s)", Live.settle_wait, loading_s))
		Live.settle_t = nil
		ready_t, loading_s = 0, 0
	end
	ready_t += dt
	local s = Live.state :: Core.State
	local px, py, pz = G.pos(G.me())
	if was_x and G.dist(px, py, pz, was_x :: number, was_y, was_z) > JUMP_M + JUMP_M_S * dt then ready_t = 0 end
	was_x, was_y, was_z = px, py, pz
	local resting = ready_t < SEARCH_S or Live.garage_hold ~= nil
	local inside = G.current_vehicle()
	if #Live.painting > 0 then Parked.tick_paint(dt) end
	if inside then
		Live.last_id[Facts.out_kind(G.model(inside))] = Out.id_in(inside) or 0
	elseif next(Live.last_id) == nil then
		-- after a script reload: at least the very last one
		local v = G.last_vehicle()
		local id = Out.id_in(v)
		if v and id then Live.last_id[Facts.out_kind(G.model(v))] = id end
	end
	for _, c in table.clone(s.cars) do
		local r = Live.run(c.id)
		if resting and Facts.search(c.model) then
			-- a boat or an aircraft, just after a load or a jump, or while you're in Rafi's shop: not yet
		elseif c.state == "parked" then
			Parked.tick_parked(c, r, inside, px, py, pz, dt)
		elseif not (Live.job and Live.job.id == c.id and (Live.job.deliver or Live.job.stand)) then
			-- while it's being made anew, the new one is tick_spawn's to find, not "the car where you left it"
			Out.tick_out(c, r, inside, dt)
			if c.state == "out" then Marks.tick_mark(c, r, inside) end
		end
	end
	Out.tick_copies(dt, inside)
	Out.tick_keep(inside)
	tick_day()
	Lots.tick_lot_blips(dt)
	Lots.tick_generators(dt)
	if Live.delivery and ready_t >= SEARCH_S then Delivery.tick_delivery(dt, inside) end
	if next(Live.wrecks) then Delivery.tick_wrecks(dt, inside) end
	if Live.job and not (resting and Facts.search(Live.job.model)) then Parked.tick_spawn(dt) end
end

-- The app's calls ------------------------------------------------------------------------------------------------

vise.on_tick(function(dt: number)
	if not vise.native.available() then return end
	G.now += dt
	pcall(GameUI.update)
	pcall(Screen.tick_stick, dt)
	Session.sync()
	local batch = Live.queued
	Live.queued = {}
	for _, c in batch do
		local ok, done, v = pcall(App.handle, c)
		if not ok then
			Live.say("call failed: " .. tostring(done))
			App.reply(c.id, false, "Something went wrong: " .. tostring(done))
		else
			App.reply(c.id, done, v)
		end
	end
	if Live.gen == nil then return end
	pcall(G.pay_owed, dt)
	pcall(Screen.tick_phone_host, dt)
	pcall(Lots.tick_gates, dt)
	Live.clock += dt
	world_dt += dt
	-- VISE stops the whole handler past 120,000 steps in one frame (the app's status plus the world did, with 12
	-- cars, 2026-12-18): a frame that answered the app leaves the world to the next frame, time and all
	local rok, rerr = pcall(G.refit.tick, dt)
	if not rok then
		Live.say("refit failed: " .. tostring(rerr))
		pcall(G.refit.flush)
	end
	local sok, serr = pcall(Sky.tick_sky, dt) -- every frame: it moves the camera
	if not sok then
		Live.say("sky failed: " .. tostring(serr))
		pcall(Sky.sky_end)
	end
	if #batch > 0 then return end
	local wdt = world_dt
	world_dt = 0
	local ok, err = pcall(tick_world, wdt)
	if not ok then Live.say("tick failed: " .. tostring(err)) end
	local lok, lerr = pcall(Loadout.tick_loadout, wdt)
	if not lok then Live.say("loadout failed: " .. tostring(lerr)) end
	local nok, nerr = pcall(Session.check_story)
	if not nok then Live.say("story check failed: " .. tostring(nerr)) end
	pcall(Mail.tick_free, wdt)
	local mok, merr = pcall(Mail.tick_messages)
	if not mok then Live.say("messages failed: " .. tostring(merr)) end
end)

local missing = G.missing()
vise.log("[real-garages] v" .. Live.VERSION .. " loaded" .. (if #missing > 0 then "; MISSING: " .. table.concat(missing, ", ") else "; all game calls found"))

-- On reload or unload: delete the cars we made, hand back the game's, so nothing is left as a "mission" car.
vise.on_unload(function()
	pcall(vise.exports.revoke, "real_garages.garage")
	pcall(vise.exports.revoke, "real_garages.book_id")
	pcall(vise.exports.revoke, "real_garages.set_version")
	pcall(vise.exports.revoke, "real_garages.tell_marv")
	pcall(vise.exports.revoke, "real_garages.swap_car")
	pcall(vise.exports.revoke, "real_garages.drop_car")
	pcall(vise.exports.revoke, "real_garages.garage_hold")
	pcall(G.refit.flush)
	pcall(Session.forget_world)
	pcall(Chat.close)
	pcall(Lots.generators_back_on)
	Lots.lot_styles, Marks.mark_styles = nil, {}
	pcall(GameUI.close_all)
	for _, key in Notices.pics do if type(key) == "string" then pcall(vise.gameui.picture_release, key) end end
end)
