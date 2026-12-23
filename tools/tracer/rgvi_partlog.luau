--!nonstrict
-- Dev only, beside rgvi-tracer: logs every part that appears on or leaves the player's car, half a second at the latest
-- after it happens. For the game's own mod shops ("Restore Finish"). Copy it into the game's scripts folder; delete it after.
local G = require("real_garages_game")

local car: string? = nil
local had: { [number]: boolean } = {}
local wait_s, clock = 0, 0

local function say(s: string) vise.log("[partlog] " .. s) end

vise.on_tick(function(dt: number)
	clock += dt
	wait_s -= dt
	if wait_s > 0 then return end
	wait_s = 0.5
	-- out of the car in a menu: keep watching the last one
	local ok, now = pcall(G.current_vehicle)
	local h = if ok and now then now else car
	if not h or not G.exists(h) then car = nil return end
	local list = G.parts_on(h)
	if not list then return end
	local set = {}
	for _, x in list do set[x] = true end
	if h ~= car then
		car, had = h, set
		local all = {}
		for x in set do table.insert(all, string.format("%08X", x)) end
		table.sort(all)
		say(string.format("%.1f car %s, model %s, %d parts", clock, h, G.model(h), #all))
		for i = 1, #all, 40 do say(table.concat(all, " ", i, math.min(i + 39, #all))) end
		return
	end
	local diff = {}
	for x in set do if not had[x] then table.insert(diff, string.format("+%08X@%08X", x, G.slot_of_part(x))) end end
	for x in had do if not set[x] then table.insert(diff, string.format("-%08X@%08X", x, G.slot_of_part(x))) end end
	had = set
	if #diff > 0 then say(string.format("%.1f %s", clock, table.concat(diff, " ", 1, math.min(#diff, 40)))) end
end)
