-- Real Garages VI: the fresh car Rafi builds for a preset of another kit.

local G = require("real_garages_game")
local Now = require("real_garages_shop_now")
local Sunshine = require("real_garages_shop_sunshine")
local Light = require("real_garages_shop_light")
local Prices = require("real_garages_shop_prices")
local Trip = require("real_garages_shop_trip")
local Visit = require("real_garages_shop_visit")

local Swap = {}

-- The fresh-car swap (0.13.0) ------------------------------------------------------------------------------------
-- A build on another mod kit (Valiant Tempesta: the police kit) only takes on a newly made car: tried on one already
-- made, the car moved onto that kit, lost its body and nothing brought it back (2026-12-21). So Rafi, with the screen
-- black: lifts the old car out of the way, makes a new one of the model where it stood, puts the build on it first,
-- moves Sunshine's record over to it (same lot, same space), seats you and whoever rides with you in it, takes the old one
-- away and opens the shop on the new car. Anything going wrong on the way: the money back and the old car where it was.
local SWAP_LIFT_M = 40 -- the old car waits this far above its spot (frozen, out of the new one's way)
local SWAP_WAIT_S = 12 -- the model loading, then the new car turning up, each this long at most
-- The game builds a swap's new car for the plugin's preset create and leaves it with no script owner, so no delete
-- native takes on it (2026-12-21): the plugin removes those (rgvi.delete)
local function plugin_delete(h: string)
	pcall(vise.events.emit, "rgvi.delete", { car = (string.gsub(h, ".", function(ch) return string.format("%02x", string.byte(ch)) end)) })
end
pcall(vise.events.on, "rgvi.car.preset.done", function(p: any)
	if not Now.shop or type(p) ~= "table" or type(p.car) ~= "string" then return end
	local hex = string.gsub(Now.shop.car, ".", function(ch) return string.format("%02x", string.byte(ch)) end)
	if p.car ~= hex then return end
	Now.shop.game_preset = tonumber(tostring(p.preset), 16)
	Now.say(string.format("the game built it with preset %s", tostring(p.preset)))
end)
pcall(vise.events.on, "rgvi.create.done", function(p: any)
	if Now.swap and type(p) == "table" then Now.swap.create_result = tonumber(p.result) end
end)
-- A build on another kit than the car's factory one goes on a fresh car the game builds from the preset itself
-- (rgvi-loadout's rgvi.create.preset): the kit only changes on a new car, and putting the build on a car already
-- made left it a bare frame (Valiant Tempesta, 2026-12-21). Confirmed in game on the Valiant, Enforcer Coquette, Alpha
-- Bison, Patriot, Riot, Stanier G2 and Stockade builds.
Swap.SWAP_READY = true
local SWAP_SETTLE_S = 1.0 -- the game-built car, a moment to be ready before you're put in it

-- Who's in the car, and where. Only the player used to be moved over: the partner stayed in the old car up in the air,
-- which was then deleted, and fell to their death (2026-12-23). Seats: -1 the driver's, 0 to 14 the others.
local LAST_SEAT = 14
local SEAT_AGAIN_S = 0.5 -- someone not in their seat yet is asked again this often
local SEAT_WAIT_S = 3 -- and set down beside the car after this long
local BESIDE_M = 2.5
local function note_riders(w: any)
	local me = G.me()
	w.seat, w.riders = -1, {}
	for seat = -1, LAST_SEAT do
		local ped = G.ped_in_seat(w.old, seat)
		if ped == me then w.seat = seat elseif ped then table.insert(w.riders, { ped = ped, seat = seat }) end
	end
	if #w.riders > 0 then Now.say(string.format("swap: %d riding with you", #w.riders)) end
end

local function seat_me(w: any, car: string)
	pcall(G.N, "PED::SET_PED_INTO_VEHICLE", "h,h,i32->", G.me(), car, w.seat or -1)
end

-- the riders who aren't in their seat in car
local function not_seated(w: any, car: string): { any }
	local out = {}
	for _, r in w.riders or {} do
		if G.exists(r.ped) and G.ped_in_seat(car, r.seat) ~= r.ped then table.insert(out, r) end
	end
	return out
end

local function seat_riders(w: any, car: string)
	for _, r in not_seated(w, car) do
		pcall(G.N, "PED::SET_PED_INTO_VEHICLE", "h,h,i32->", r.ped, car, r.seat)
	end
end

-- won't sit: on the ground beside the car, never left up in the air in the old one
local function set_down(w: any, r: any)
	local h = w.at[4]
	pcall(G.N, "TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", r.ped, false, false)
	pcall(G.N, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", r.ped, w.at[1] + math.cos(h) * BESIDE_M,
		w.at[2] + math.sin(h) * BESIDE_M, w.at[3] + 0.5, false, false, false, 0.0)
end

function Swap.swap_fail(why: string)
	local w = Now.swap
	if not w then return end
	Now.swap = nil
	if G.exists(w.old) then
		-- everyone back in the old car before the new one goes
		seat_me(w, w.old)
		seat_riders(w, w.old)
		if w.new and w.new ~= w.old and G.exists(w.new) then plugin_delete(w.new) end
		Trip.put_car(w.old, w.at, true)
		Trip.put_car(w.old, w.at, false)
	end
	G.model_done(w.model)
	G.refund(w.price, w.cash)
	Prices.book_undo(w.book_key, w.price, w.cash)
	Now.say("swap failed: " .. why .. string.format(" (refunded %s)", Prices.money(w.price)))
	if G.exists(w.old) then
		Visit.open(w.old)
		if Now.shop then Now.shop.door = w.door end
	else
		Light.set_player_control(true)
	end
	Now.note("Rafi: couldn't get a fresh one. Your money's back.")
	Trip.fade.hold = 0.2
end

-- whether the car is built on another kit than its factory one: its preset on the books, or the one the game built
-- it with, is a build that needs a fresh car
function Swap.on_other_kit(s: any): boolean
	for _, p in s.presets or {} do
		if p.kit and (p.hash == s.ver or p.hash == s.game_preset) then return true end
	end
	return false
end

-- A build that goes on a fresh car: one on another kit than the car's factory one, or any build at all while the
-- car is on another kit (a factory-kit preset over a police-kit Riot mixed the two, 2026-12-21). Read from the game
-- data and the car itself, so a new car with its own kits sorts itself.
function Swap.needs_new_car(s: any, p: any): boolean
	return p.kit ~= nil or Swap.on_other_kit(s)
end

function Swap.start_swap(s: any, p: any, price: number, cash: number)
	local car = s.car
	local x, y, z = G.pos(car)
	local model = G.model(car)
	-- a tracker of the car's own stays (only Remove Tracker takes it out); one the build brings never does
	local tracked = #G.trackers_on(car) > 0
	Now.swap = { phase = "wait", t = 0, old = car, model = model, tracked = tracked, ver = p.hash, name = p.name, price = price, cash = cash, book_key = s.book_key, factory = p.factory == true,
		at = { x, y, z, G.heading(car) }, door = s.door, tries = 0 }
	-- black first; the rest happens in the dark (tick_swap), which lets the fade back in when it's done
	Trip.fade_then(function()
		local w = Now.swap
		if not w then return end
		Visit.close("swap")
		note_riders(w)
		Light.set_player_control(false)
		G.request_model(w.model)
		-- the old car out of the way: up in the air, frozen, everyone still in it until the new one's there
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", w.old, true)
		pcall(G.N, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", w.old, w.at[1], w.at[2],
			w.at[3] + SWAP_LIFT_M, false, false, false, 0.0)
		w.phase, w.t = "load", 0
	end, 600, nil)
end

function Swap.tick_swap(dt: number)
	local w = Now.swap
	if not w or w.phase == "wait" then return end
	w.t += dt
	if w.phase == "load" then
		if not G.model_loaded(w.model) then
			G.request_model(w.model)
			if w.t > SWAP_WAIT_S then Swap.swap_fail("the model didn't load") end
			return
		end
		-- the game builds the car from the preset itself, as it builds the ones it spawns (rgvi-loadout 1.5.0)
		if w.create_result == nil then
			if not w.create_asked then
				w.create_asked, w.create_t = true, 0
				local ok = pcall(vise.events.emit, "rgvi.create.preset", { preset = string.format("%08X", w.ver), x = w.at[1], y = w.at[2], z = w.at[3] + 0.3, h = w.at[4] })
				if not ok then Swap.swap_fail("Rafi's lift isn't working (rgvi-loadout)") end
				return
			end
			w.create_t += dt
			if w.create_t > 2.0 then Swap.swap_fail("no answer from rgvi-loadout") end
			return
		end
		if w.create_result == 0 then w.create_result, w.create_asked = nil, false; return end -- busy: again
		if w.create_result ~= 1 then Swap.swap_fail("the game wouldn't build it from the preset"); return end
		Now.say("swap: made by the game from the preset")
		w.phase, w.t = "find", 0
	elseif w.phase == "find" then
		local v = G.car_at(w.at[1], w.at[2], w.at[3], 4.0, w.model)
		if not v or v == w.old then
			if w.t > SWAP_WAIT_S then Swap.swap_fail("made, but not found") end
			return
		end
		w.new = v
		-- yours, as the game makes a car it brings out for you: not stolen, no keys, no hotwiring, owned
		G.not_stolen(v)
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", v, true)
		w.phase, w.t = "build", 0
	elseif w.phase == "build" then
		if w.t < SWAP_SETTLE_S then return end
		if not G.exists(w.new) then Swap.swap_fail("the new car went away"); return end
		Now.say(string.format("swap: the game built it: %d parts", #(G.parts_on(w.new) or {})))
		-- police builds fit a tracker (Kerosene's notes; the Valiant came out with one, 2026-12-21): off, as a kit's
		if not w.tracked then
			local had = #G.trackers_on(w.new)
			if had > 0 then G.remove_trackers(w.new); Now.say(string.format("swap: the build's tracker off (%d)", had)) end
		end
		-- the books move over, then you and your riders, then the old car goes
		local moved = vise.exports.has("real_garages.swap_car")
			and select(2, pcall(vise.exports.call, "real_garages.swap_car", w.old, w.new)) == true
		if not moved then Swap.swap_fail("Sunshine didn't take the new car"); return end
		seat_me(w, w.new)
		seat_riders(w, w.new)
		Trip.put_car(w.new, w.at, true)
		Trip.put_car(w.new, w.at, false)
		Visit.stop_game_drive(w.new)
		pcall(G.N, "VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", w.new, true, true, false)
		Sunshine.set_version(w.new, if w.factory then 0 else w.ver)
		w.phase, w.t = "seat", 0
	elseif w.phase == "seat" then
		if w.t < 0.5 then return end
		if G.current_vehicle() ~= w.new then
			seat_me(w, w.new)
			if w.t < SEAT_WAIT_S then return end
			Now.say("swap: couldn't seat you in the new car")
		end
		local out = not_seated(w, w.new)
		if #out > 0 and w.t < SEAT_WAIT_S then
			w.again_t = (w.again_t or SEAT_AGAIN_S) + dt
			if w.again_t >= SEAT_AGAIN_S then w.again_t = 0; seat_riders(w, w.new) end
			return
		end
		for _, r in out do
			set_down(w, r)
			Now.say(string.format("swap: seat %d wouldn't take its rider: set down beside the car", r.seat))
		end
		-- the old car: the delete (a car you drove in goes with it)
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", w.old, false)
		G.remove(w.old)
		w.phase, w.t = "gone", 0
	elseif w.phase == "gone" then
		if w.t < 0.4 then return end
		-- a car the game built for Rafi (in an earlier swap, or before a reload) is the plugin's to remove: it removes only
		-- cars no script holds. Then Sunshine, which holds the cars on its books, for any other.
		if G.exists(w.old) and not w.asked_plugin then
			w.asked_plugin = true
			plugin_delete(w.old)
			w.t = 0.1
			return
		end
		if G.exists(w.old) and not w.asked_sunshine then
			w.asked_sunshine = true
			local ok, gone = pcall(vise.exports.call, "real_garages.drop_car", w.old)
			Now.say(string.format("swap: Sunshine asked to drop the old car: %s", if ok then tostring(gone) else "no answer"))
			w.t = 0.1
			return
		end
		if G.exists(w.old) then
			-- still there: out of sight, no collision, up out of the way, and the game's to clean up
			pcall(G.N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", w.old, false)
			pcall(G.N, "ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", w.old, false, false, false)
			pcall(G.N, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", w.old, w.at[1], w.at[2], w.at[3] + SWAP_LIFT_M + 60, false, false, false, 0.0)
			pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", w.old, true)
			G.forget(w.old)
			Now.say("swap: the old car wouldn't delete: hidden up out of the way")
		else
			Now.say("swap: the old car's gone")
		end
		if not w.tracked and #G.trackers_on(w.new) > 0 then
			G.remove_trackers(w.new)
			Now.say("swap: a tracker was still on: off again")
		end
		G.model_done(w.model)
		local new = w.new
		Now.swap = nil
		Visit.open(new)
		if Now.shop then
			Now.shop.door = w.door
			Now.shop.preset_browsed = true -- a free repair on the way out, like any preset visit
		end
		if not w.factory then Sunshine.tell_marv("preset", new) end
		Now.note(if w.factory then "Rafi: back to how it left the factory, on a fresh car." else w.name .. ": built on a fresh car.")
		Trip.fade.hold = 0.2
	end
end

return Swap
