-- Real Garages VI: the black screen on the way in and out of Rafi's, and putting a car somewhere behind it.

local G = require("real_garages_game")
local Now = require("real_garages_shop_now")
local Slots = require("real_garages_shop_slots")

local Trip = {}

-- The trip into Euroform and back: the screen goes black (drawn by us: there's no fade native in VISE's list), the car
-- moves, and it comes back. fade.alpha is what's drawn; fade.go runs once it's fully black; fade.hold keeps it black
-- a moment more (the shop streams in).
Trip.fade = { alpha = 0, target = 0, go = nil :: (() -> ())?, hold = 0, after = nil :: (() -> ())? }
local FADE_S = 0.35

-- go: once black; after: when the hold is over, just before the picture comes back
function Trip.fade_then(go: () -> (), hold: number, after: (() -> ())?)
	Trip.fade.target, Trip.fade.go, Trip.fade.hold, Trip.fade.after = 1, go, hold, after
end

function Trip.tick_fade(dt: number)
	if Trip.fade.target >= 1 then
		if Trip.fade.alpha < 1 then
			Trip.fade.alpha = math.min(1, Trip.fade.alpha + dt / FADE_S)
			return
		end
		-- fully black: the move, then a moment for the place to stream in, then back
		if Trip.fade.go then
			local go = Trip.fade.go :: () -> ()
			Trip.fade.go = nil
			local ok, err = pcall(go)
			if not ok then Now.say("trip failed: " .. tostring(err)) end
			return
		end
		Trip.fade.hold -= dt
		if Trip.fade.hold <= 0 then
			if Trip.fade.after then
				local after = Trip.fade.after :: () -> ()
				if Slots.scan and not Slots.scan.done then
					Trip.fade.hold = 0.05 -- still reading the car's kit: stay black a moment more
					return
				end
				Trip.fade.after = nil
				local ok, err = pcall(after)
				if not ok then Now.say("trip failed: " .. tostring(err)) end
			end
			Trip.fade.target = 0
		end
	elseif Trip.fade.alpha > 0 then
		Trip.fade.alpha = math.max(0, Trip.fade.alpha - dt / (FADE_S * 1.6))
	end
end

-- The place is asked to load first, and the car held still on its mark (frozen) until it has: moved straight onto
-- the car park roof, it fell through to a floor below before the roof's collision was there (2026-12-19).
function Trip.put_car(car: string, at: { number }, hold: boolean)
	pcall(G.N, "STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", at[1], at[2], at[3], 0.0, 0.0, 0.0)
	pcall(G.N, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", at[1], at[2], at[3])
	pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, true)
	pcall(G.N, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", car, at[1], at[2], at[3] + 0.3, false, false,
		false, 0.0)
	pcall(G.N, "ENTITY::SET_ENTITY_HEADING", "h,f32->", car, at[4])
	if not hold then
		-- let go on the ground, awake: released in the air, a car that sat frozen floated a couple of seconds before
		-- its physics woke up and it dropped (2026-12-19)
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, false)
		pcall(G.N, "ENTITY::SET_ENTITY_DYNAMIC", "h,b->", car, true)
		pcall(G.N, "VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", car, false, 0, false)
		pcall(G.N, "PHYSICS::ACTIVATE_PHYSICS", "h->", car)
		-- and the world's streaming back on the player: left on the back door, everything round a player driving away
		-- dropped to low detail and textures (2026-12-19). In the shop the camera sets it again each frame.
		pcall(G.N, "STREAMING::CLEAR_FOCUS", "->")
	end
end

Trip.TRIP_HOLD_S = 1.5

return Trip
