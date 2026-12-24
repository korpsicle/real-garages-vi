-- Real Garages VI: the phone around the app: the right stick scrolls it, and a missing phone host is noticed.

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local G = require("real_garages_game")
local Live = require("real_garages_live")
local Notices = require("real_garages_notices")
local App = require("real_garages_app")

local Screen = {}

-- The right stick scrolls the app, as it does the phone's own apps (the phone runtime passes only the d-pad and buttons).
-- Sent at most every 50 ms; the page scrolls by the amount, in CSS pixels.
local STICK_DEAD = 0.2 -- the speed is the page's (STICK_PX_S in index.html)
local scroll_acc, scroll_t = 0.0, 0.0

-- The camera's look controls (JOAAT32 of their names, like BLOCK in real_garages_phone), off while Sunshine is on screen so the
-- right stick scrolls the page instead of turning Jason's head.
local function joaat(name: string): number
	local h = 0
	for i = 1, #name do
		local c = string.byte(string.lower(name), i)
		h = bit32.band(h + c, 0xFFFFFFFF)
		h = bit32.band(h + bit32.lshift(h, 10), 0xFFFFFFFF)
		h = bit32.bxor(h, bit32.rshift(h, 6))
	end
	h = bit32.band(h + bit32.lshift(h, 3), 0xFFFFFFFF)
	h = bit32.bxor(h, bit32.rshift(h, 11))
	return bit32.band(h + bit32.lshift(h, 15), 0xFFFFFFFF)
end
local LOOK_CONTROLS = {}
for _, n in { "INPUT_LOOK_LR", "INPUT_LOOK_UD", "INPUT_LOOK_UP_ONLY", "INPUT_LOOK_DOWN_ONLY", "INPUT_LOOK_LEFT_ONLY",
	"INPUT_LOOK_RIGHT_ONLY", "INPUT_LOOK_UP", "INPUT_LOOK_DOWN", "INPUT_LOOK_LEFT", "INPUT_LOOK_RIGHT" } do
	table.insert(LOOK_CONTROLS, joaat(n))
end
local stick_logged = false
if joaat("INPUT_PHONE") ~= 0x4CF871D0 then vise.log("[real-garages] control name hashing is off; the camera isn't blocked") end

function Screen.tick_stick(dt: number)
	if vise.time.clock() - App.app_seen_t > 2.5 then scroll_acc = 0; return end
	if type(vise.gameui) == "table" and vise.gameui.phone and vise.gameui.phone.is_open() then
		for _, ctl in LOOK_CONTROLS do pcall(G.N, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, ctl, false) end
	end
	local ok, y = pcall(vise.input.pad_axis, "RY")
	if not stick_logged and ok and type(y) == "number" and math.abs(y) >= STICK_DEAD then
		stick_logged = true
		Live.say(string.format("right stick read %.2f with the app open: scrolling the page", y))
	end
	-- the page scrolls itself, frame by frame, at the speed sent here (-1..1, squared past the dead zone, up is
	-- negative): smooth whatever the tick rate. Sent when it changes, and every 0.15 s while held (the page stops
	-- on its own when the updates stop).
	local speed = 0
	if ok and type(y) == "number" and math.abs(y) >= STICK_DEAD then
		local push = (math.abs(y) - STICK_DEAD) / (1 - STICK_DEAD)
		speed = -math.sign(y) * push * push
	end
	speed = math.floor(speed * 100 + 0.5) / 100
	scroll_t += dt
	if speed ~= scroll_acc or (speed ~= 0 and scroll_t >= 0.15) then
		vise.events.emit("rgvi_phone.to_page", { name = "ssr.stick", v = speed })
		scroll_acc, scroll_t = speed, 0
	end
end

-- Phone host check: Sunshine's page runs in our phone host, which plugins/rgvi-phone.asi starts; it lists the apps and their
-- tiles go on the phone. With the plugin missing (only the scripts copied) the scripts load, Marv's notices show, and no
-- app appears. Once a save is loaded we ask the host for its app list (a second list adds no tiles twice); no answer in
-- PK_WAIT_S means no host: one notice a session (VISE is out of date, or files are missing), and the log says what to do.
local PK_WAIT_S = 45
local pk = { asked = false, t = 0, answered = false, listed = false, warned = false }
vise.events.on("rgvi_phone.host", function(msg)
	if type(msg) ~= "table" or msg.t ~= "apps" then return end
	local was = pk.answered
	pk.answered = true
	pk.listed = false
	if type(msg.list) == "table" then
		for _, a in msg.list do if type(a) == "table" and a.id == "sunshine" then pk.listed = true end end
	end
	if not was then
		vise.log("[real-garages] the phone host answered" .. (if pk.listed then "; Sunshine is on its list"
			else "; Sunshine is NOT on its list (is scripts\\real_garages_phone\\apps\\sunshine there?)"))
	end
end)

-- Updated from 0.16.0 or older with phone-kit still installed: our old app folder is on phone-kit's list, and its tile opens a
-- Sunshine nobody answers. The zip replaces that app's app.json with one phone-kit skips
-- (mod/scripts/phone_kit); this is for when it wasn't copied: the player is told once a session.
local old_app = { found = false, said = false }
vise.events.on("phone_kit.host", function(msg)
	if type(msg) ~= "table" or msg.t ~= "apps" or type(msg.list) ~= "table" then return end
	old_app.found = false
	for _, a in msg.list do if type(a) == "table" and a.id == "sunshine" then old_app.found = true end end
end)

function Screen.tick_phone_host(dt: number)
	if old_app.found and not old_app.said then
		old_app.said = true
		Live.say("an old Sunshine is still in phone-kit's folder: copy the zip's whole scripts folder, or delete "
			.. "scripts\\phone_kit\\apps\\sunshine (only that folder); until then there are two tiles and one does nothing")
		Notices.sunshine("Two Sunshine apps? Delete only the folder scripts\\phone_kit\\apps\\sunshine")
	end
	if pk.answered or pk.warned then return end
	if not pk.asked then
		pk.asked = true
		pcall(vise.events.emit, "rgvi_phone.to_host", { t = "hello" })
		return
	end
	pk.t += dt
	if pk.t < PK_WAIT_S then return end
	pk.warned = true
	-- an old VISE refuses the plugin though the file is there (GitHub issue 5), so don't send the player looking for it
	local got, v = pcall(vise.version)
	if got and Core.vise_too_old(v, Data.vise_abi_minor) then
		Live.say(string.format("VISE is out of date: it refused the mod's plugins (it has ABI 1.%s, they need 1.%d). Update VISE to %s or later",
			tostring(v.abi_minor), Data.vise_abi_minor, Data.vise_min))
		Notices.sunshine("No app: VISE is out of date. Update it to " .. Data.vise_min .. " or later.")
		return
	end
	Live.say("the phone host never answered: copy the zip's plugins folder too (plugins\\rgvi-phone.asi and the rgvi-phone "
		.. "folder), not just its scripts; see the README")
	Notices.sunshine("No app: some files are missing. Reinstall the mod.")
end

return Screen
