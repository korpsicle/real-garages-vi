-- Real Garages VI: Rafi's tracker jammer.

local G = require("real_garages_game")
local Now = require("real_garages_shop_now")
local Sunshine = require("real_garages_shop_sunshine")

local Jammer = {}

-- Rafi's tracker jammer --------------------------------------------------------------------------------------------
-- Like Randy's in the story: near Rafi's (the bay out front, or inside Euroform) a tracker on the car you drive can't
-- call it in, and its icon goes flat grey. The game jams a tracker when the car is in a map zone of type 77 (Randy's
-- compound has one; docs/research/tracker-jammer.md). No native makes such a zone, so the companion plugin
-- rgvi-jammer.asi answers the game's zone check for Rafi's: this script sends it the zone (event rgvi.jammer) while a
-- tracked car is in range. Without the plugin there is no jammer, and the first tracked car in range says so once.
local JAM_M = 100 -- in range: the tracker is jammed
local JAM_OFF_M = 125 -- out of range again (further than JAM_M, so the edge doesn't flicker)
local jam_car: string? = nil -- the car being jammed now
local jam_t, jam_info_t, jam_send_t = 0.0, 99.0, 99.0
local jam_info: any = nil
local jammer_ready = false -- rgvi-jammer.asi answered
local jammer_hello = false
local jammer_missing_said = false

vise.events.on("rgvi.jammer.ready", function(p: any)
	if not jammer_ready then Now.say("jammer: rgvi-jammer " .. tostring(type(p) == "table" and p.version or "?") .. " is in") end
	jammer_ready = true
end)
vise.events.on("rgvi.jammer.state", function(p: any)
	Now.say("jammer: the game " .. (if type(p) == "table" and p.jammed then "jams" else "no longer jams") .. " a tracker")
end)

local function near_rafi(h: string, m: number): boolean
	local gi = jam_info
	if not gi or not gi.x then return false end
	local x, y, z = G.pos(h)
	if G.dist(x, y, z, gi.x, gi.y, gi.z) <= m then return true end
	local ins = gi.inside
	return type(ins) == "table" and G.dist(x, y, z, ins[1], ins[2], ins[3]) <= m
end

local function send_zone(on: boolean)
	local gi = jam_info
	if not on or not gi or not gi.x then
		vise.events.emit("rgvi.jammer", { on = false })
		return
	end
	local z: any = { on = true, x = gi.x, y = gi.y, z = gi.z, r = JAM_OFF_M }
	local ins = gi.inside
	if type(ins) == "table" then z.ix, z.iy, z.iz = ins[1], ins[2], ins[3] end
	vise.events.emit("rgvi.jammer", z)
end

function Jammer.tick_jam(dt: number)
	if not jammer_hello then
		jammer_hello = true
		vise.events.emit("rgvi.jammer.hello", nil)
	end
	jam_info_t += dt
	if jam_info_t >= 2 then
		jam_info_t = 0
		jam_info = Sunshine.garage(nil)
	end
	if not (jam_info and jam_info.open) then return end
	jam_t += dt
	jam_send_t += dt
	if jam_t < 0.25 then return end
	jam_t = 0
	local v = G.current_vehicle()
	if jam_car then
		if v ~= jam_car or not G.exists(jam_car) or not near_rafi(jam_car, JAM_OFF_M) then
			if v == jam_car then Now.note("Out of Rafi's range: the tracker's live again.") end
			send_zone(false)
			jam_car = nil
		elseif #G.trackers_on(jam_car) == 0 then
			send_zone(false)
			jam_car = nil -- Rafi took it out
		elseif jam_send_t >= 1 then
			jam_send_t = 0
			send_zone(true) -- the plugin drops a zone not renewed for 5 s
		end
	elseif v and near_rafi(v, JAM_M) and #G.trackers_on(v) > 0 then
		if not jammer_ready then
			if not jammer_missing_said then
				jammer_missing_said = true
				Now.note("Rafi's jammer needs rgvi-jammer.asi in the plugins folder.")
				Now.say("jammer: rgvi-jammer.asi didn't answer; no jammer")
			end
			return
		end
		jam_car = v
		jam_send_t = 0
		send_zone(true)
		Now.note("Rafi's jammer: tracker blocked.")
		Now.say(string.format("jammer: on for the %s", tostring(G.model(v))))
	end
end

return Jammer
