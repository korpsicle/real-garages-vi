--!nonstrict
-- Dev only: sets the clock, to try Rafi's at other hours and to see what the fitness app makes of a jump. Not while in Rafi's shop.
-- Number pad 7: 07:00. Number pad 3: 03:00. Number pad 9: 1 hour passes, the date too, to find when the fitness app takes gains off.
-- Copy it into the game's scripts folder; delete it after.
local G = require("real_garages_game")
local added = 0
local function set(h: number)
	local was = G.N("CLOCK::GET_CLOCK_HOURS", "->i32")
	G.N("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", h, 0, 0, false)
	vise.log(string.format("[timelab] %02d:xx to %02d:00", was, h))
end
vise.on_tick(function()
	if not (vise.input.just_pressed(0x67) or vise.input.just_pressed(0x63) or vise.input.just_pressed(0x69)) then return end
	local open = vise.storage.get("shop_open")
	if vise.input.just_pressed(0x67) then if not open then set(7) end
	elseif vise.input.just_pressed(0x63) then if not open then set(3) end

	elseif vise.input.just_pressed(0x69) then
		if not open then
			added += 1
			G.N("CLOCK::ADD_TO_CLOCK_TIME", "i32,i32,i32->", 1, 0, 0)
			vise.log(string.format("[timelab] 1 hour added, %d time(s) since loading", added))
		end
	end
end)
vise.log("[timelab] ready: number pad 7 = 07:00, 3 = 03:00, 9 = 1 hour passes")
