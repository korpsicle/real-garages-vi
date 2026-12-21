-- Real Garages VI: Rafi's Garage, a mod shop for any car the game's own shops turn away.
--
-- Stop in Rafi's bay (Data.garage, or where Field Tools put it), press D-pad right: the car is held still, the camera
-- goes round it and a mod shop menu opens. Highlighting a part shows it on the car; A buys it (free for now), B goes
-- back and puts the slot back as it was. Any car can look; only a registered car (Sunshine's, or the game's) keeps
-- parts. Leaving puts back every part that wasn't bought.
--
-- Its own script, apart from real_garages.luau: the camera and menu run every frame and must never share that script's
-- step budget. Sunshine answers through two exports: real_garages.garage (where the bay is, whose car this is) and
-- real_garages.garage_hold (leave this car's look alone while it's in the bay; read it again when it leaves).
--
-- The parts a slot offers are the game's own list for the car (_GET_MOD_ITEMS_FOR_SLOT, what its mod shops show);
-- their names are Kerosene's (lib/real_garages_partnames.luau, MIT). Why not the game's shop: docs/research/
-- mod-shop-door.md.

local G = require("real_garages_game")
local Data = require("real_garages_data")

local TAG = "[rafi] "
-- VISE drops log lines past 16 in one tick: lines wait here and go out a few a tick (on_tick flushes them)
local log_queue: { string } = {}
local function say(s: string) table.insert(log_queue, TAG .. s) end
local function flush_log()
	for _ = 1, math.min(#log_queue, 8) do vise.log(table.remove(log_queue, 1) :: string) end
end

-- Tuning ----------------------------------------------------------------------------------------------------------
local STOP_SPEED = 1.0 -- m/s: slower than this counts as stopped in the bay
local INFO_EVERY_S = 0.5 -- how often the bay and the car's papers are asked for while driving around
local PREVIEW_DELAY_S = 0.12 -- a part goes on the car once the highlight rests this long (scrolling stays smooth)
local ROTATE_DEG_S, PITCH_DEG_S, ZOOM_M_S = 110, 55, 4.0
local PITCH_MIN, PITCH_MAX = 3, 65 -- degrees above the car
local REPEAT_FIRST_S, REPEAT_S = 0.35, 0.075 -- held d-pad: first repeat, then every
local ROWS_SHOWN = 11
local HIDE_GROUPS = { Advanced = true } -- rental, taxi ads, wear...: not things a mechanic sells
local GROUP_ORDER = { "Performance", "Presets", "Body", "Wheels & Tires", "Paint & Wraps", "Lights", "Windows & Interior",
	"Plates", "Police & Emergency" }
local HUD_ENABLED = "0xE51744387071BD00" -- the game's HUD on/off ("b->"), VISE's verified hash (photo mode uses it)
local CAM_HASH = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ORDER = 2

-- Controls the game must not get while the shop is open (the car is frozen, but the phone, the wheels, the horn,
-- getting out and the camera button would all still fire). Names the game doesn't know cost nothing.
local BLOCK = {}
for _, n in { "INPUT_LOOK_LR", "INPUT_LOOK_UD", "INPUT_LOOK_UP_ONLY", "INPUT_LOOK_DOWN_ONLY", "INPUT_LOOK_LEFT_ONLY",
	"INPUT_LOOK_RIGHT_ONLY", "INPUT_LOOK_UP", "INPUT_LOOK_DOWN", "INPUT_LOOK_LEFT", "INPUT_LOOK_RIGHT",
	"INPUT_VEH_ACCELERATE", "INPUT_VEH_BRAKE", "INPUT_VEH_EXIT", "INPUT_VEH_HORN", "INPUT_VEH_HEADLIGHT",
	"INPUT_VEH_RADIO_WHEEL", "INPUT_VEH_NEXT_RADIO", "INPUT_VEH_PREV_RADIO", "INPUT_VEH_SELECT_NEXT_WEAPON",
	"INPUT_VEH_SELECT_PREV_WEAPON", "INPUT_VEH_CIN_CAM", "INPUT_VEH_LOOK_BEHIND", "INPUT_VEH_HANDBRAKE",
	"INPUT_VEH_MOVE_LR", "INPUT_VEH_MOVE_UD", "INPUT_VEH_DUCK", "INPUT_VEH_AIM", "INPUT_VEH_ATTACK",
	"INPUT_VEH_ATTACK2", "INPUT_VEH_ROOF", "INPUT_VEH_JUMP", "INPUT_VEH_SPECIAL", "INPUT_PHONE", "INPUT_CELLPHONE_UP",
	"INPUT_CELLPHONE_DOWN", "INPUT_CELLPHONE_LEFT", "INPUT_CELLPHONE_RIGHT", "INPUT_CELLPHONE_SELECT",
	"INPUT_CELLPHONE_CANCEL", "INPUT_NEXT_CAMERA", "INPUT_CHARACTER_WHEEL", "INPUT_SELECT_WEAPON",
	"INPUT_SELECT_CHARACTER_FRANKLIN", "INPUT_MULTIPLAYER_INFO", "INPUT_ENTER", "INPUT_CONTEXT",
	"INPUT_CONTEXT_SECONDARY", "INPUT_SPECIAL_ABILITY", "INPUT_INTERACTION_MENU", "INPUT_MAP_POI", "INPUT_WHISTLE",
	"INPUT_GAME_MENU_UP", "INPUT_GAME_MENU_DOWN", "INPUT_GAME_MENU_LEFT", "INPUT_GAME_MENU_RIGHT",
	"INPUT_GAME_MENU_ACCEPT", "INPUT_GAME_MENU_CANCEL", "INPUT_FRONTEND_UP", "INPUT_FRONTEND_DOWN",
	"INPUT_FRONTEND_LEFT", "INPUT_FRONTEND_RIGHT", "INPUT_FRONTEND_ACCEPT", "INPUT_FRONTEND_CANCEL",
	-- from VISE's own menu, which blocks these (B in a car opens the door or hits a ped: one of the melee/context ones)
	"INPUT_FRONTEND_X", "INPUT_FRONTEND_Y", "INPUT_GAME_MENU_OPTION", "INPUT_GAME_MENU_TAB_LEFT",
	"INPUT_GAME_MENU_TAB_RIGHT", "INPUT_HUD_SPECIAL", "INPUT_JUMP", "INPUT_SPRINT", "INPUT_ATTACK", "INPUT_AIM",
	"INPUT_MELEE_ATTACK_LIGHT", "INPUT_MELEE_ATTACK_HEAVY", "INPUT_RELOAD", "INPUT_OPEN_WHEEL_MENU", "INPUT_CONTEXT_Y",
	"INPUT_COVER", "INPUT_VEH_MELEE_HOLD", "INPUT_VEH_MELEE_LEFT", "INPUT_VEH_MELEE_RIGHT", "INPUT_VEH_OPEN_DOOR" } do
	table.insert(BLOCK, vise.joaat(n))
end

-- Names -----------------------------------------------------------------------------------------------------------
-- One long "HHHHHHHH Name" text: looked up a part at a time with string.find (a single C call), never split up
-- (23,000 lines in Luau would cost more steps than VISE allows a frame).
-- the names, in four files by the hash's top two bits (VISE refuses a module over 256 KiB), each loaded when needed
local NAMES: { [number]: string } = {}
local name_cache: { [number]: string } = {}

local SLOT_INFO: { [number]: { group: string, name: string } } = {}
for _, s in G.SLOTS do SLOT_INFO[s[1]] = { group = s[2], name = s[3] } end

local preset_label: { [number]: string } = {} -- unnamed preset parts: "Preset Look N", set as the slot is built

local function part_name(h: number): string
	if preset_label[h] then return preset_label[h] end
	local hit = name_cache[h]
	if hit then return hit end
	local part = h // 1073741824
	local text = NAMES[part]
	if text == nil then
		local ok, got = pcall(require, "real_garages_partnames_" .. part)
		text = if ok and type(got) == "string" then "\n" .. got else "\n"
		NAMES[part] = text
		if not (ok and type(got) == "string") then say("part names " .. part .. " didn't load: " .. tostring(got)) end
	end
	local key = string.format("\n%08X ", h)
	local at = string.find(text, key, 1, true)
	local name
	if at then
		local stop = string.find(text, "\n", at + 1, true)
		name = string.sub(text, at + #key, (stop or 0) - 1)
	else
		name = string.format("Part %08X", h)
	end
	name_cache[h] = name
	return name
end

-- Names from the game (research, Field Tools builds only): X on a part asks the game for its words two ways, its
-- own hash as a text label (VISE::_GET_TEXT_LABEL) and every value _ITEMDATABASE_FILLOUT_UI_DATA writes for it.
local function game_text(label: number): string?
	local out = buffer.create(256)
	local ok, n = pcall(G.N, "VISE::_GET_TEXT_LABEL", "u32,buf,i32->i32", label, out, 256)
	if ok and type(n) == "number" and n > 0 then return buffer.readstring(out, 0, n) end
	return nil
end

local function probe_name(item: number)
	local own = game_text(item)
	say(string.format("name probe %08X (%s): own hash as label -> %s", item, part_name(item), tostring(own)))
	local ui = buffer.create(4096)
	local ok, err = pcall(G.N, "ITEMDATABASE::_ITEMDATABASE_FILLOUT_UI_DATA", "u32,buf,i32->", item, ui, 0)
	if not ok then say("  ui data failed: " .. tostring(err)); return end
	local hex, hits, last = {}, {}, 0
	for o = 0, 4092, 4 do
		local v = buffer.readu32(ui, o)
		if v ~= 0 then
			last = o
			local words = game_text(v)
			if words then table.insert(hits, string.format("+%X %08X \"%s\"", o, v, words)) end
		end
	end
	for o = 0, math.min(last, 124), 4 do table.insert(hex, string.format("%08X", buffer.readu32(ui, o))) end
	say(string.format("  ui data: last non-zero at +%X; first cells %s", last, table.concat(hex, " ")))
	say("  words: " .. (if #hits > 0 then table.concat(hits, "; ") else "none"))
	-- the cells at +8 and +0x10 hold addresses (2026-12-19): what's there
	for _, o in { 8, 16 } do
		local at = buffer.readu32(ui, o) + buffer.readu32(ui, o + 4) * 4294967296
		if at ~= 0 then
			local mem = vise.memory.read(at, 64)
			if not mem then
				say(string.format("  +%X -> %X: unreadable", o, at))
			else
				local cells, txt, found = {}, {}, {}
				for i = 0, 60, 4 do
					local v = buffer.readu32(mem, i)
					table.insert(cells, string.format("%08X", v))
					local w = if v ~= 0 then game_text(v) else nil
					if w then table.insert(found, string.format("+%X \"%s\"", i, w)) end
				end
				for i = 0, 63 do
					local c = buffer.readu8(mem, i)
					table.insert(txt, if c >= 32 and c < 127 then string.char(c) else ".")
				end
				say(string.format("  +%X -> %X: %s", o, at, table.concat(cells, " ")))
				say(string.format("    text %s; labels %s", table.concat(txt), if #found > 0 then table.concat(found, "; ") else "none"))
				-- a text object (2026-12-19): +0x10 length, +0x20 the characters' address
				local len = buffer.readu32(mem, 0x10)
				local sat = buffer.readu32(mem, 0x20) + buffer.readu32(mem, 0x24) * 4294967296
				local sm = if sat > 65536 and len > 0 and len < 512 then vise.memory.read(sat, len * 2) else nil
				if sm then
					local a, w = {}, {}
					for i = 0, len - 1 do
						local c = buffer.readu8(sm, i)
						table.insert(a, if c >= 32 and c < 127 then string.char(c) else ".")
					end
					for i = 0, len * 2 - 2, 2 do
						local c = buffer.readu16(sm, i)
						table.insert(w, if c >= 32 and c < 127 then string.char(c) else ".")
					end
					say(string.format("    characters at %X (%d): \"%s\" / utf16 \"%s\"", sat, len, table.concat(a), table.concat(w)))
				end
				-- and one more hop: the first cell as an address
				local at2 = buffer.readu32(mem, 0) + buffer.readu32(mem, 4) * 4294967296
				local m2 = if at2 > 65536 then vise.memory.read(at2, 64) else nil
				if m2 then
					local t2 = {}
					for i = 0, 63 do
						local c = buffer.readu8(m2, i)
						table.insert(t2, if c >= 32 and c < 127 then string.char(c) else ".")
					end
					say(string.format("    first cell -> %X: text %s", at2, table.concat(t2)))
				end
			end
		end
	end
end

-- Sunshine's answers ----------------------------------------------------------------------------------------------
local function garage(h: string?): any
	if not vise.exports.has("real_garages.garage") then return nil end
	local ok, info = pcall(vise.exports.call, "real_garages.garage", h)
	return if ok then info else nil
end

-- Registering from the bay (0.11.0): what Marv would charge and where it could go, and doing it.
local function reg_offer(h: string): any
	if not vise.exports.has("real_garages.reg_offer") then return nil end
	local ok, o = pcall(vise.exports.call, "real_garages.reg_offer", h)
	return if ok and type(o) == "table" then o else nil
end

local function reg_register(h: string, lot_id: string, cut: boolean): any
	if not vise.exports.has("real_garages.reg_register") then return { ok = false, why = "Sunshine isn't running." } end
	local ok, r = pcall(vise.exports.call, "real_garages.reg_register", h, lot_id, cut)
	if ok and type(r) == "table" then return r end
	return { ok = false, why = "Sunshine couldn't answer: " .. tostring(r) }
end

local function hold(h: string?, skipped: { number }?, kept: { number }?)
	if vise.exports.has("real_garages.garage_hold") then
		pcall(vise.exports.call, "real_garages.garage_hold", h, skipped, kept)
	end
end

-- State -----------------------------------------------------------------------------------------------------------
type Slot = { hash: number, name: string, group: string, parts: { number }, original: number, on: number, no_stock: boolean, tried: { [number]: boolean }, sweeps: { number }, extra: boolean? }
-- The game applies a part some time after it's asked to (reading the slot straight after says it's still empty,
-- 2026-12-19): an add still on its way can land after the remove meant for it, so taking off only "what's on" leaves
-- a preview behind. So the shop keeps its own record of what each slot should hold (slot.on), and every change takes
-- off every part tried in that slot this visit (and what it came in with) except the one wanted, then does that twice
-- more a moment later to catch adds that land late.
local SWEEP_AT = { 0.25, 0.6 }

local function sweep(car: string, slot: Slot)
	for x in slot.tried do
		if x ~= slot.on then pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", car, x) end
	end
end

local function set_part(car: string, slot: Slot, item: number)
	if slot.original ~= 0 then slot.tried[slot.original] = true end
	local was = slot.on
	slot.on = item
	sweep(car, slot)
	if item ~= 0 and item ~= was then
		G.add_part(car, item)
		slot.tried[item] = true
	end
	slot.sweeps = table.clone(SWEEP_AT)
end

-- the later sweeps (SWEEP_AT: seconds after the change)
local function run_sweeps(car: string, slots: { [number]: Slot }, dt: number)
	for _, slot in slots do
		local due = slot.sweeps
		if #due > 0 then
			for i = 1, #due do due[i] -= dt end
			if due[1] <= 0 then
				table.remove(due, 1)
				sweep(car, slot)
			end
		end
	end
end

-- Kits: a part that fits other parts with it (Race Prep: tyres, rim size, camber, suspension). Taking the kit off
-- leaves those (2026-12-19: a Vitello stuck with Race Prep's big rear tyres and odd camber). So the shop remembers every
-- part on the car (s.base, renewed after a purchase) and, before each kit preview and when one isn't bought, takes off
-- whatever came since and fits the remembered parts again.
-- 9BBFB64C: a model's preset looks (27 unnamed parts on the Vitello): each one repaints the car and swaps parts and
-- suspension kits. Hidden at first because they piled on each other while browsing; back (2026-12-19, user) as a kit,
-- so the snapshot undo takes the last one off before the next shows.
local PRESET_SLOT = 0x9BBFB64C

local function is_kit(slot: Slot): boolean
	return slot.hash == PRESET_SLOT or string.lower(slot.name) == "race prep"
end

local function snapshot(car: string): { [number]: boolean }
	local set = {}
	for _, x in G.parts_on(car) or {} do set[x] = true end
	return set
end

local function undo_kit(s: any)
	if not s.base then return end
	-- only what changed: the kit's parts off, and back only the parts it knocked off. Refitting every part the car
	-- came in with (156 on a Patriot) on each Race Prep preview crashed the game after a minute of browsing (twice,
	-- 2026-12-19/20: no fault logged, the game just went).
	local took, put = 0, 0
	local now: { [number]: boolean } = {}
	for _, x in G.parts_on(s.car) or {} do
		now[x] = true
		if not s.base[x] then
			pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", s.car, x)
			took += 1
		end
	end
	for x in s.base do
		if not now[x] then G.add_part(s.car, x); put += 1 end
	end
	-- a kit's own tracker never stays on; the car's own tracker does (only Remove Tracker takes that out)
	for _, x in G.trackers_on(s.car) do
		if not s.base[x] then pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", s.car, x) end
	end
	s.kit_dirty = false
	say(string.format("kit undone: %d parts off, %d put back", took, put))
end

type Row = { text: string, right: string?, tick: boolean?, dim: boolean? }

local info: any = nil -- the last answer about the bay (and the car you're in)
local info_t = INFO_EVERY_S

local shop: any = nil -- open: { car, model, groups, slots, level, ... }
local toast: { text: string, t: number }? = nil
local view: any = nil -- what the HUD draws, built on the tick (natives can't run in the HUD callback)

local function note(text: string)
	toast = { text = text, t = 3.0 }
end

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
	if not jammer_ready then say("jammer: rgvi-jammer " .. tostring(type(p) == "table" and p.version or "?") .. " is in") end
	jammer_ready = true
end)
vise.events.on("rgvi.jammer.state", function(p: any)
	say("jammer: the game " .. (if type(p) == "table" and p.jammed then "jams" else "no longer jams") .. " a tracker")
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

local function tick_jam(dt: number)
	if not jammer_hello then
		jammer_hello = true
		vise.events.emit("rgvi.jammer.hello", nil)
	end
	jam_info_t += dt
	if jam_info_t >= 2 then
		jam_info_t = 0
		jam_info = garage(nil)
	end
	if not (jam_info and jam_info.open) then return end
	jam_t += dt
	jam_send_t += dt
	if jam_t < 0.25 then return end
	jam_t = 0
	local v = G.current_vehicle()
	if jam_car then
		if v ~= jam_car or not G.exists(jam_car) or not near_rafi(jam_car, JAM_OFF_M) then
			if v == jam_car then note("Out of Rafi's range: the tracker's live again.") end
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
				note("Rafi's jammer needs rgvi-jammer.asi in the plugins folder.")
				say("jammer: rgvi-jammer.asi didn't answer; no jammer")
			end
			return
		end
		jam_car = v
		jam_send_t = 0
		send_zone(true)
		note("Rafi's jammer: tracker blocked.")
		say(string.format("jammer: on for the %s", tostring(G.model(v))))
	end
end

local function block_controls()
	-- groups 0 and 2, as VISE's own menu does
	for _, c in BLOCK do
		pcall(G.N, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, true)
		pcall(G.N, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 2, c, true)
	end
end

-- The player's own control off while the shop is open, as the game's cutscenes do: B is also the in-car open-door /
-- hit-a-ped button, no control name we tried blocked it, and locked doors didn't stop it either (2026-12-19). The menu
-- reads the pad itself, so it keeps working.
local function set_player_control(on: boolean)
	local ok, id = pcall(G.N, "PLAYER::PLAYER_ID", "->i32")
	if not ok or type(id) ~= "number" then return end
	local done, err = pcall(G.N, "PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", id, if on then 1 else 0, 0)
	if not done then say("player control " .. (if on then "on" else "off") .. " failed: " .. tostring(err)) end
end

-- Showroom light while the shop is open (2026-12-19, until there's an interior bay): noon on a paused clock, and the
-- car dry (wetness and puddles overridden); the clock goes back to the time it was and the overrides are cleared on
-- leaving. The weather type is left alone (no rain stopping yet: SET_WEATHER_TYPE's arguments aren't known).
local function showroom(s: any, on: boolean)
	if on then
		local okh, h = pcall(G.N, "CLOCK::GET_CLOCK_HOURS", "->i32")
		local okm, m = pcall(G.N, "CLOCK::GET_CLOCK_MINUTES", "->i32")
		if okh and okm and type(h) == "number" and type(m) == "number" then
			s.clock = { h, m }
			pcall(G.N, "CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", 12, 0, 0, false)
			pcall(G.N, "CLOCK::PAUSE_CLOCK", "b->", true)
		end
		pcall(G.N, "MISC::_SET_WEATHER_WETNESS_OVERRIDE", "f32->", 0.0)
		pcall(G.N, "MISC::_SET_WEATHER_PUDDLE_OVERRIDE", "f32->", 0.0)
	else
		if s.clock then
			pcall(G.N, "CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", s.clock[1], s.clock[2], 0, false)
			pcall(G.N, "CLOCK::PAUSE_CLOCK", "b->", false)
			s.clock = nil
		end
		pcall(G.N, "MISC::_SET_WEATHER_WETNESS_OVERRIDE", "f32->", -1.0)
		pcall(G.N, "MISC::_SET_WEATHER_PUDDLE_OVERRIDE", "f32->", -1.0)
	end
end

local function set_hud(on: boolean)
	pcall(G.N, HUD_ENABLED, "b->", on)
	pcall(G.N, "MAP::_SET_SHOW_MINIMAP_OVERRIDE", "b->", on)
end

-- Camera ----------------------------------------------------------------------------------------------------------
local function cam_place(s: any, snap: boolean)
	local cx, cy, cz = G.pos(s.car)
	cz += s.lift
	local yaw, pitch = math.rad(s.yaw), math.rad(s.pitch)
	if snap then s.cur_d = s.dist end
	s.cur_d += (s.dist - s.cur_d) * 0.25
	local d = s.cur_d
	local px = cx + d * math.cos(pitch) * -math.sin(yaw)
	local py = cy + d * math.cos(pitch) * math.cos(yaw)
	local pz = cz + d * math.sin(pitch)
	local dx, dy, dz = cx - px, cy - py, cz - pz
	local rz = math.atan2(-dx, dy)
	local rx = math.atan2(dz, math.sqrt(dx * dx + dy * dy))
	pcall(G.N, "CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, px, py, pz, false)
	pcall(G.N, "CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, rx, 0.0, rz, ROT_ORDER, false)
	pcall(G.N, "STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", cx, cy, cz, 0.0, 0.0, 0.0)
end

-- Opening and closing ---------------------------------------------------------------------------------------------
-- "Must pick one" slots: a paint, colourway, tint or wheel look the car came without. Taking a part off doesn't redraw
-- the car (the game's, not ours: Kerosene's shop does the same, 2026-12-19), so once changed there's no going back to
-- the factory look in the shop: no Stock row, and the panel says so. A car put away and brought back looks stock again.
local function looks_only(slot: Slot): boolean
	if slot.group == "Paint & Wraps" or slot.group == "Wheels & Tires" then return true end
	local n = string.lower(slot.name)
	if is_kit(slot) then return true end -- a kit (tyres, rim size, suspension, handling): no taking it back off
	return string.find(n, "tint", 1, true) ~= nil or string.find(n, "colo", 1, true) ~= nil
end

-- The factory look: the first preset of the model's own kit (Field Tools test on a Vitello, 2026-12-19: preset 1 put
-- it back to its base look, kit leftovers like Race Prep's big rear tyres included). nil when the model isn't known.
local presets: any = nil
local function factory_preset(name: string?): number?
	if not name then return nil end
	if presets == nil then
		local ok, t = pcall(require, "real_garages_presets")
		presets = if ok then t else {}
	end
	local p = presets[name]
	return if p and #p >= 2 then p[2] else nil
end

-- A slot of the car's own that Kerosene's slot list doesn't name (2026-12-19: a Vitello has 459 slots, 196 named;
-- bumpers, diffusers, skirts and their materials were among the rest): named after its parts ("Front Bumper 02" ->
-- "Front Bumper"), in the group its name points to. nil when it offers nothing.
local BODY_WORDS = { "bumper", "skirt", "diffuser", "spoiler", "wing", "hood", "bonnet", "grille", "grill", "fender",
	"splitter", "roof", "mirror", "exhaust", "intake", "scoop", "vent", "arch", "door", "trunk", "boot", "bar", "rack",
	"bed", "panel", "lip", "canard", "louver", "louvre", "cage", "chassis", "bodywork", "kit" }
local unnamed_cache: { [number]: any } = {}

local function slot_label(name: string): string
	local n = string.gsub(name, "%s*%b()", "")
	n = string.gsub(n, "[%s%d]+$", "")
	return if #n > 0 then n else name
end

-- Slots Kerosene's list doesn't have whose game name we found (joaat of the name; "rims", "window_tints", "plate_base")
-- or whose parts say what they are: { group, name }.
local MORE_SLOTS: { [number]: { string } } = {
	[0x5FBD8E4D] = { "Wheels & Tires", "Rims" },
	[0x84FC20A8] = { "Windows & Interior", "Window Tint" },
	[0xE6190438] = { "Plates", "Plate Mount" },
	-- named in game by the user, or plain from their parts (2026-12-19, a Vitello)
	[0x0796D948] = { "Body", "Hood Catches" },
	[0xFEE28844] = { "Windows & Interior", "Interior Trim" },
	[0x3997FAD5] = { "Windows & Interior", "Shifter Head" },
	[0x07E6C5F6] = { "Windows & Interior", "Seat Material" },
	[0x2E3ACCE1] = { "Windows & Interior", "Upholstery Coverage" },
	[0xA239AC32] = { "Plates", "Plate Style" },
	[0xDBA01671] = { "Lights", "Light Bulbs" },
	-- body panel materials (Painted, Black Plastic, carbon weaves...), named in game by the user
	[0x0C11AE5A] = { "Body", "Front Bumper Material" },
	[0x18EC47FB] = { "Body", "Rear Bumper Material" },
	[0x0D18AAB9] = { "Body", "Mirror Material" },
	[0x138DFF3F] = { "Body", "Roof Material" },
	[0x1B5879F1] = { "Body", "Spoiler Material" },
	[0x2D2757FB] = { "Body", "Exterior Trim Material" },
	[0xAD04B881] = { "Body", "Hood Material" },
	[0x1713BFAF] = { "Wheels & Tires", "Brake Caliper Color" },
	[0x9BBFB64C] = { "Presets", "Preset Looks" },
	-- body parts, named in game by the user
	[0x473DDC0C] = { "Body", "Front Splitter" },
	[0x5A4394AB] = { "Body", "Side Skirts" },
	[0x75705483] = { "Windows & Interior", "Roll Cage" },
	[0xA44B452A] = { "Body", "Roof Scoop" },
	[0xB32AEA33] = { "Body", "Canards" },
	[0xE646752C] = { "Body", "Rear Diffuser" },
	[0xFF4FB4A6] = { "Body", "Roof Attachments" },
	-- underglow colours (Blue / Cyan / Gold...), placed by the user; underglow itself isn't switched on from here yet
	[0x15CEB2AA] = { "Lights", "Rear Underglow Color" },
	[0x52B492A1] = { "Lights", "Front Underglow Color" },
	[0xD0A6F538] = { "Lights", "Side Underglow Color" },
}

-- Slots never shown: 9BBFB64C is a preset system (27 unnamed parts): each one repaints the car and swaps its suspension
-- kits, and they pile on each other as you browse (user, 2026-12-19).
local HIDE_SLOTS: { [number]: boolean } = {}

local function unnamed_slot(car: string, hash: number): any
	if HIDE_SLOTS[hash] then return nil end
	local parts = G.slot_parts(car, hash)
	if not parts or #parts == 0 then return nil end
	local known = MORE_SLOTS[hash]
	if known then return { group = known[1], name = known[2], found = true } end
	local label = string.format("Unnamed %04X: ", hash // 65536) .. slot_label(part_name(parts[1]))
		.. (if #parts > 1 then ", ..." else "")
	if string.sub(part_name(parts[1]), 1, 5) == "Part " then label = string.format("Unnamed slot %08X", hash) end
	local low, group = string.lower(label), "More Parts"
	for _, w in BODY_WORDS do
		if string.find(low, w, 1, true) then group = "Body"; break end
	end
	if string.find(low, "material", 1, true) or string.find(low, "finish", 1, true) then group = "Body" end
	local si = { group = group, name = label, found = true }
	if not unnamed_cache[hash] then
		unnamed_cache[hash] = si
		local some = {}
		for i = 1, math.min(#parts, 6) do table.insert(some, part_name(parts[i])) end
		say(string.format("unnamed slot %08X: %d parts, shown as %s > %s: %s", hash, #parts, group, label,
			table.concat(some, " | ")))
	end
	return si
end

-- The model scan: every part the model's factory looks use across all its kits (Kerosene's data, generated into
-- real_garages_modelparts_0..7), sorted by slot (the game's item->slot native) a batch a frame while the screen is
-- black; build_slots offers them in slots the shop's list call left empty. That call only gives parts with a shop
-- category, so a Mule's Truck Bed came back empty, and the game's kit list and model slot catalog didn't have them
-- either (2026-12-19). Some are another kit's, which the fit call refuses: a preview that doesn't show marks it.
local KIT_PER_TICK = 1500
local scan: any = nil
local won_t_fit: { [number]: boolean } = {}
local model_parts: { [number]: any } = {}

local function model_part_list(name: string): { number }
	local b = 0
	for i = 1, #name do b += string.byte(name, i) end
	b %= 8
	if model_parts[b] == nil then
		local ok, t = pcall(require, "real_garages_modelparts_" .. b)
		model_parts[b] = if ok and type(t) == "table" then t else false
		if not ok then say("model parts " .. b .. " didn't load: " .. tostring(t)) end
	end
	local t = model_parts[b]
	local s = if t then t[name] else nil
	local out = {}
	if type(s) == "string" then
		for h in string.gmatch(s, "%x+") do table.insert(out, tonumber(h, 16) :: number) end
	end
	return out
end

local function start_scan(car: string)
	local p = garage(car) or {}
	local items = if p.model_name then model_part_list(p.model_name) else {}
	scan = { car = car, items = items, i = 1, by_slot = {}, done = false }
	say(string.format("model parts: %d for %s", #items, tostring(p.model_name)))
end

local function tick_scan()
	if not scan or scan.done then return end
	local items, by_slot = scan.items, scan.by_slot
	local stop = math.min(#items, scan.i + KIT_PER_TICK - 1)
	for k = scan.i, stop do
		local x = items[k]
		local sl = G.slot_of_part(x)
		if sl ~= 0 then
			local l = by_slot[sl]
			if not l then l = {}; by_slot[sl] = l end
			table.insert(l, x)
		end
	end
	scan.i = stop + 1
	if scan.i > #items then scan.done = true end
end

local function build_slots(car: string): ({ string }, { [string]: { Slot } }, number)
	local groups, by_group, count = {}, {}, 0
	-- what each slot came in with: the game's list of parts on the car (the slot reader often can't answer)
	local fitted = G.fitted(car) or {}
	local on_car: { [number]: boolean } = {}
	local n_on = 0
	for _, x in G.parts_on(car) or {} do on_car[x] = true; n_on += 1 end
	say(string.format("car has %d parts the game lists", n_on))
	local found = 0
	for _, hash in G.slots_of(car) do
		local si = SLOT_INFO[hash] or unnamed_slot(car, hash)
		if si and si.found then found += 1 end
		if si and not HIDE_GROUPS[si.group] and hash ~= G.TRACKER_SLOT then -- a tracker is Rafi's paid job, not a part
			local parts, why = G.slot_parts(car, hash)
			if parts == nil then
				-- the game's list call failed: stop at once (repeated faults can take the game down)
				say(string.format("the parts list failed on slot %08X (%s): giving up on this car", hash, tostring(why)))
				return {}, {}, 0
			end
			local extra = false
			if #parts == 0 and scan and scan.done and scan.car == car and scan.by_slot[hash] then
				parts = {}
				for _, x in scan.by_slot[hash] do
					if not won_t_fit[x] then table.insert(parts, x) end
				end
				table.sort(parts, function(a, b) return part_name(a) < part_name(b) end)
				extra = #parts > 0
				say(string.format("%s (%08X): %d parts from the model's looks", si.name, hash, #parts))
			end
			if #parts > 0 then
				if hash == PRESET_SLOT then
					for i, x in parts do
						if string.sub(part_name(x), 1, 5) == "Part " then preset_label[x] = "Preset Look " .. i end
					end
				end
				local list = by_group[si.group]
				if not list then list = {}; by_group[si.group] = list end
				table.insert(list, { hash = hash, name = si.name, group = si.group, parts = parts,
					original = fitted[hash] or G.part_in(car, hash), on = 0, no_stock = false, tried = {}, sweeps = {},
					extra = extra })
				-- the slot's own list says best which of the car's parts sits here (the item->slot native's answers
				-- didn't match the shop's slot hashes: Factory Rims read as empty on a Stanier, 2026-12-19)
				for _, x in parts do
					if on_car[x] then list[#list].original = x; break end
				end
				local made = list[#list]
				made.on = made.original
				made.no_stock = made.original == 0 and looks_only(made)
				list[#list].on = list[#list].original
				count += 1
			end
		end
	end
	for _, g in GROUP_ORDER do if by_group[g] then table.insert(groups, g) end end
	for g in by_group do if not table.find(groups, g) then table.insert(groups, g) end end
	for _, list in by_group do table.sort(list, function(a, b) return a.name < b.name end) end
	return groups, by_group, count
end

-- Prices and the per-car book --------------------------------------------------------------------------------------
-- What each car has had done at Rafi's lives in this script's own storage (not the game save: Sunshine's room there is
-- tight): book[key] = { spent = total, log = { { part, price }, ... newest last, at most BOOK_LOG } }. The key is
-- Sunshine's id for its cars, the model for one only the game registered (no plate reader yet).
local PRICES = Data.garage.prices
local BOOK_LOG = 40

local function money(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then out = out:sub(2) end
	return "$" .. out
end

local function class_mult(s: any): number
	return PRICES.class[s.class or ""] or 1
end

local function slot_base(slot: Slot): number
	if is_kit(slot) then return PRICES.slots[1][2] end
	local n = string.lower(slot.name)
	for _, e in PRICES.slots do
		if string.find(n, e[1], 1, true) then return e[2] end
	end
	return PRICES.default
end

-- index: the part's place in the slot's list (1 = first)
local function price_of(s: any, slot: Slot, index: number): number
	local step = math.min(1 + PRICES.step * (index - 1), PRICES.step_max)
	local p = slot_base(slot) * class_mult(s) * step
	p = math.floor(p / 50 + 0.5) * 50
	return math.clamp(p, 50, PRICES.cap)
end

local function repair_price(s: any): number
	return math.clamp(math.floor(PRICES.repair * class_mult(s) / 50 + 0.5) * 50, 50, PRICES.cap)
end

local function book_key(papers: any): string?
	if papers.sunshine then return "ss:" .. tostring(papers.sunshine) .. ":" .. tostring(papers.model_name) end
	if papers.game then return "game:" .. tostring(papers.model_name) end
	return nil
end

local function book_get(key: string?): any
	if not key then return { spent = 0, log = {} } end
	local all = vise.storage.get("book")
	local b = if type(all) == "table" then all[key] else nil
	if type(b) ~= "table" then return { spent = 0, log = {} } end
	b.spent = tonumber(b.spent) or 0
	b.log = if type(b.log) == "table" then b.log else {}
	return b
end

local function book_put(key: string?, b: any)
	if not key then return end
	local all = vise.storage.get("book")
	if type(all) ~= "table" then all = {} end
	all[key] = if b.spent > 0 or #b.log > 0 then b else nil
	local ok, err = pcall(vise.storage.set, "book", all)
	if not ok then say("book not saved: " .. tostring(err)) end
end

local function book_add(s: any, what: string, price: number)
	local b = book_get(s.book_key)
	b.spent += price
	table.insert(b.log, { what, price })
	while #b.log > BOOK_LOG do table.remove(b.log, 1) end
	book_put(s.book_key, b)
	say(string.format("book %s: %s %s (spent on this car %s)", tostring(s.book_key), what, money(price), money(b.spent)))
end

-- The trip into Euroform and back: the screen goes black (drawn by us: there's no fade native in VISE's list), the car
-- moves, and it comes back. fade.alpha is what's drawn; fade.go runs once it's fully black; fade.hold keeps it black
-- a moment more (the shop streams in).
local fade = { alpha = 0, target = 0, go = nil :: (() -> ())?, hold = 0, after = nil :: (() -> ())? }
local FADE_S = 0.35

-- go: once black; after: when the hold is over, just before the picture comes back
local function fade_then(go: () -> (), hold: number, after: (() -> ())?)
	fade.target, fade.go, fade.hold, fade.after = 1, go, hold, after
end

local function tick_fade(dt: number)
	if fade.target >= 1 then
		if fade.alpha < 1 then
			fade.alpha = math.min(1, fade.alpha + dt / FADE_S)
			return
		end
		-- fully black: the move, then a moment for the place to stream in, then back
		if fade.go then
			local go = fade.go :: () -> ()
			fade.go = nil
			local ok, err = pcall(go)
			if not ok then say("trip failed: " .. tostring(err)) end
			return
		end
		fade.hold -= dt
		if fade.hold <= 0 then
			if fade.after then
				local after = fade.after :: () -> ()
				if scan and not scan.done then
					fade.hold = 0.05 -- still reading the car's kit: stay black a moment more
					return
				end
				fade.after = nil
				local ok, err = pcall(after)
				if not ok then say("trip failed: " .. tostring(err)) end
			end
			fade.target = 0
		end
	elseif fade.alpha > 0 then
		fade.alpha = math.max(0, fade.alpha - dt / (FADE_S * 1.6))
	end
end

-- The place is asked to load first, and the car held still on its mark (frozen) until it has: moved straight onto
-- the car park roof, it fell through to a floor below before the roof's collision was there (2026-12-19).
local function put_car(car: string, at: { number }, hold: boolean)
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

local TRIP_HOLD_S = 1.5

local function open(car: string)
	local groups, by_group, count = build_slots(car)
	if count == 0 then
		note("Rafi: nothing I can change on this one.")
		local all, known, hidden = G.slots_of(car), 0, 0
		for _, hash in all do
			local si = SLOT_INFO[hash]
			if si then known += 1; if HIDE_GROUPS[si.group] then hidden += 1 end end
		end
		say(string.format("no slots with parts on this vehicle (%d slots, %d known, %d hidden)", #all, known, hidden))
		return
	end
	local model = G.model(car)
	local len, _, hgt = G.dims(model)
	len = len or 4.5
	local ok, cam = pcall(G.N, "CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", CAM_HASH,
		0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 50.0, true, ROT_ORDER)
	if not ok or type(cam) ~= "number" or cam == 0 then
		note("Rafi: can't set up the camera.")
		say("camera create failed: " .. tostring(cam))
		return
	end
	local papers = garage(car) or {}
	local keeps = papers.sunshine ~= nil or papers.game == true
	shop = {
		car = car, cam = cam, title = papers.title or "Vehicle",
		class = papers.class, book_key = book_key(papers),
		keeps = keeps,
		clean = #G.trackers_on(car) == 0, -- no tracker of its own: any a preset brings comes off
		reg = if keeps then nil else reg_offer(car), -- registering here: Marv's fee and your lots
		factory = factory_preset(papers.model_name),
		door = nil,
		dev = papers.dev == true,
		groups = groups, by_group = by_group,
		level = 1, sel = { 1, 1, 1, 1 }, top = { 1, 1, 1, 1 }, group = nil, slot = nil,
		touched = {}, bought = 0,
		yaw = math.deg(G.heading(car)) + 40, pitch = 14, dist = math.clamp(len * 1.15, 3.5, 14),
		min_d = math.clamp(len * 0.6, 2.2, 8), max_d = math.clamp(len * 2.2, 6, 25), cur_d = 0,
		lift = (hgt or 1.5) * 0.35, preview_t = 0, preview_item = nil,
		rep_t = 0, rep_dir = 0,
	}
	-- held by the handbrake, not frozen: a frozen car can't settle, and a suspension or Race Prep change only shows when
	-- the car sits on its own weight (the player's controls are off meanwhile, so it doesn't drive off)
	pcall(G.N, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", car, true)
	-- B is also the game's open-door / hit-a-ped button, and a script can't keep a pad button from the game (VISE has
	-- no input block for Luau; no control name we tried stopped it): locked doors, so it opens nothing
	local lk_ok, lk = pcall(G.N, "VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", car)
	shop.lock = if lk_ok and type(lk) == "number" then lk else 1
	pcall(G.N, "VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, 4)
	hold(car)
	set_hud(false)
	set_player_control(false)
	showroom(shop, true)
	shop.base = snapshot(car)
	shop.check_t = 0
	cam_place(shop, true)
	pcall(G.N, "CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
	pcall(G.N, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 600, true, false, 0)
	say(string.format("open: %s, %d slots in %d groups, %s", shop.title, count, #groups,
		if shop.keeps then "registered (parts kept)" else "not registered (look only)"))
end

local function close(why: string)
	local s = shop
	if not s then return end
	shop = nil
	local put_back = 0
	if G.exists(s.car) then
		for _, slot in s.touched do
			if slot.on ~= slot.original then
				set_part(s.car, slot, slot.original)
				put_back += 1
			end
		end
		if s.kit_dirty then undo_kit(s) end
		-- a tracker stays on unless Rafi was paid to take it out (Remove Tracker); previews never touch the tracker slot
		pcall(G.N, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", s.car, false)
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", s.car, false)
		-- back at Euroform's back door: held while it loads on a normal leave (the fade lets it go), else let go now
		if s.door then put_car(s.car, s.door, why == "left") end
		pcall(G.N, "VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.car, s.lock or 1)
	end
	pcall(G.N, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 600, true, false, 0)
	pcall(G.N, "CAMERA::SET_CAM_ACTIVE", "i32,b->", s.cam, false)
	pcall(G.N, "CAMERA::DESTROY_CAM", "i32,b->", s.cam, false)
	pcall(G.N, "STREAMING::CLEAR_FOCUS", "->")
	set_hud(true)
	set_player_control(true)
	showroom(s, false)
	-- what was only looked at, for Sunshine to leave out of the car's look; and whether it really came off
	local skipped, kept = {}, {}
	local still = {}
	for _, x in (if G.exists(s.car) then G.parts_on(s.car) else nil) or {} do still[x] = true end
	local stuck = {}
	for _, slot in s.touched do
		if slot.on ~= 0 then table.insert(kept, slot.on) end
		for x in slot.tried do
			if x ~= slot.on then
				table.insert(skipped, x)
				if still[x] then table.insert(stuck, string.format("%s %08X", slot.name, x)) end
			end
		end
	end
	if #stuck > 0 then say("still on after taking off: " .. table.concat(stuck, ", ")) end
	for _, x in s.factory_gone or {} do table.insert(skipped, x) end
	for _, x in G.TRACKERS do table.insert(skipped, x) end
	hold(nil, skipped, kept)
	view = nil
	if s.bought > 0 then note(string.format("Rafi: %d part%s fitted.", s.bought, if s.bought == 1 then "" else "s")) end
	say(string.format("closed (%s): %d bought, %d put back", why, s.bought, put_back))
end

-- The menu --------------------------------------------------------------------------------------------------------
-- The first page: Register with Sunshine on top for a car that isn't (with the tracker taken out as part of it), then
-- Remove Tracker when the car has one, the part groups, then Back to Factory Look, Repair Vehicle (only when the car is
-- hurt: a sound car can't be paid for again and again) and Leave Rafi's.
type Root = { kind: string, group: string? }
local function root_of(s: any): { Root }
	local out: { Root } = {}
	if not s.keeps and s.reg and s.reg.fee then table.insert(out, { kind = "register" }) end
	if s.tracker then table.insert(out, { kind = "tracker" }) end
	for _, g in s.groups do table.insert(out, { kind = "group", group = g }) end
	if s.factory then table.insert(out, { kind = "factory" }) end
	if s.damaged then table.insert(out, { kind = "repair" }) end
	table.insert(out, { kind = "leave" })
	return out
end

-- What the first page depends on, asked twice a second: is there a tracker on it, is it hurt.
local function check_car(s: any)
	local was = #root_of(s)
	local trk = #G.trackers_on(s.car) > 0
	-- a model's preset looks (and kits) can fit a tracker (2026-12-20, a Comet 88): on a car that came in without one,
	-- or that Rafi took it out of, it comes straight off again. A car's own tracker stays until it's paid for.
	if trk and s.clean then
		G.remove_trackers(s.car)
		trk = false
		if not s.strip_said then s.strip_said = true; say("a preset fitted a tracker: taken off again") end
	end
	s.tracker = trk
	local e, b = G.health(s.car)
	s.damaged = e ~= nil and ((e :: number) < 100 or (b :: number) < 100)
	local n = #root_of(s)
	if n ~= was and s.level == 1 then
		-- keep the highlight on the same row when Remove Tracker or Repair Vehicle comes or goes above it
		s.sel[1] = math.clamp(s.sel[1], 1, n)
		if s.top[1] > s.sel[1] then s.top[1] = s.sel[1] end
	end
end

local function rows_of(s: any): ({ Row }, string)
	local rows: { Row } = {}
	if s.level == 1 then
		for _, e in root_of(s) do
			if e.kind == "group" then
				table.insert(rows, { text = e.group, right = tostring(#s.by_group[e.group]) })
			elseif e.kind == "register" then
				table.insert(rows, { text = if s.tracker then "Remove Tracker & Register" else "Register with Sunshine",
					right = money(s.reg.fee + (if s.tracker then PRICES.tracker else 0)) })
			elseif e.kind == "tracker" then
				table.insert(rows, { text = "Remove Tracker", right = money(PRICES.tracker) })
			elseif e.kind == "factory" then
				local spent = book_get(s.book_key).spent
				table.insert(rows, { text = "Back to Factory Look",
					right = if spent > 0 then "+" .. money(spent) else "FREE" })
			elseif e.kind == "repair" then table.insert(rows, { text = "Repair Vehicle", right = money(repair_price(s)) })
			else table.insert(rows, { text = "Leave Rafi's" }) end
		end
		return rows, s.title
	elseif s.level == 4 then
		-- where Marv keeps it: your lots, nearest first
		for _, l in s.reg.lots do
			table.insert(rows, { text = l.name, right = if l.slot then string.upper(l.space) else string.upper(l.why or "full") })
		end
		return rows, "Register  >  Keep it at"
	elseif s.level == 2 then
		for _, slot in s.by_group[s.group] do
			local cur = slot.on
			table.insert(rows, { text = slot.name, right = if cur == 0 then "Stock" else part_name(cur) })
		end
		return rows, s.group
	end
	local slot: Slot = s.slot
	if not slot.no_stock then table.insert(rows, { text = "Stock", right = "FREE", tick = slot.original == 0 }) end
	for i, p in slot.parts do
		table.insert(rows, { text = part_name(p),
			right = if slot.original == p then "OWNED" elseif won_t_fit[p] then "WON'T FIT" else money(price_of(s, slot, i)),
			tick = slot.original == p })
	end
	return rows, s.group .. "  >  " .. slot.name
end

local function item_at(s: any, row: number): number
	if s.slot.no_stock then return s.slot.parts[row] or 0 end
	if row <= 1 then return 0 end
	return s.slot.parts[row - 1] or 0
end

local function enter_level(s: any, level: number)
	s.level = level
	if level == 3 then
		-- start on the part that's on now
		local cur = s.slot.on
		local p1 = s.slot.parts[1]
		say(string.format("%s (%08X): came in with %08X, now %08X; the game files its first part %08X under %08X",
			s.slot.name, s.slot.hash, s.slot.original, cur, p1 or 0, if p1 then G.slot_of_part(p1) else 0))
		local off = if s.slot.no_stock then 0 else 1
		local row = 1
		for i, p in s.slot.parts do if p == cur then row = i + off end end
		s.shown = false -- nothing previewed in this slot yet
		s.sel[3], s.top[3] = row, math.max(1, row - math.floor(ROWS_SHOWN / 2))
		s.preview_item, s.preview_t = nil, 0
	end
end

local function move(s: any, dir: number, n: number)
	local i = s.sel[s.level] + dir
	if i < 1 then i = n elseif i > n then i = 1 end
	s.sel[s.level] = i
	if i < s.top[s.level] then s.top[s.level] = i end
	if i >= s.top[s.level] + ROWS_SHOWN then s.top[s.level] = i - ROWS_SHOWN + 1 end
	if s.level == 3 then s.preview_t = if is_kit(s.slot) then 0.45 else PREVIEW_DELAY_S end
end

local function pressed(pad: string, vk: number): boolean
	return vise.input.pad_just_pressed(pad) or vise.input.just_pressed(vk)
end

local function held(pad: string, vk: number): boolean
	return vise.input.pad_is_down(pad) or vise.input.is_key_down(vk)
end

-- Leaving: black, the shop closes (the car goes back to the door), and the screen comes back.
local function leave()
	if not shop then return end
	if shop.door then
		shop.leaving = true
		local car, door = shop.car, shop.door
		fade_then(function() close("left") end, TRIP_HOLD_S, function()
			if G.exists(car) then put_car(car, door, false) end
		end)
	else
		close("left")
	end
end

local function tick_shop(dt: number)
	local s = shop
	if not G.exists(s.car) or G.current_vehicle() ~= s.car then
		close("left the car")
		return
	end
	block_controls()
	if s.leaving then return end
	s.check_t -= dt
	if s.check_t <= 0 then
		s.check_t = INFO_EVERY_S
		check_car(s)
	end
	pcall(G.N, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", s.car, true)
	run_sweeps(s.car, s.touched, dt)

	-- camera: right stick turns and tilts, triggers zoom (keyboard: arrows turn, PageUp/PageDown zoom)
	local rx, ry = vise.input.pad_axis("RX"), vise.input.pad_axis("RY")
	if vise.input.is_key_down(0x25) then rx = -1 elseif vise.input.is_key_down(0x27) then rx = 1 end
	s.yaw -= rx * ROTATE_DEG_S * dt
	s.pitch = math.clamp(s.pitch - ry * PITCH_DEG_S * dt, PITCH_MIN, PITCH_MAX)
	-- the triggers zoom, and the game still takes them as throttle and brake (player control off doesn't stop that): the
	-- car is held still while one is pressed, and left to sit on its own weight otherwise
	local lt, rt = vise.input.pad_axis("LT"), vise.input.pad_axis("RT")
	local pinned = lt > 0.05 or rt > 0.05
	if pinned ~= (s.pinned or false) then
		s.pinned = pinned
		pcall(G.N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", s.car, pinned)
	end
	if s.base_t then
		s.base_t -= dt
		if s.base_t <= 0 then s.base_t = nil; s.base = snapshot(s.car) end
	end
	local zoom = rt - lt
	if vise.input.is_key_down(0x21) then zoom = 1 elseif vise.input.is_key_down(0x22) then zoom = -1 end
	s.dist = math.clamp(s.dist - zoom * ZOOM_M_S * dt, s.min_d, s.max_d)
	cam_place(s, false)

	-- menu: d-pad (or keyboard up/down) moves, held repeats; A / Enter picks; B / Backspace goes back
	local rows = rows_of(s)
	local n = #rows
	local dir = 0
	if pressed("DPAD_UP", 0x26) then dir = -1 elseif pressed("DPAD_DOWN", 0x28) then dir = 1 end
	if dir ~= 0 then
		s.rep_dir, s.rep_t = dir, REPEAT_FIRST_S
		move(s, dir, n)
	elseif s.rep_dir ~= 0 then
		local still = if s.rep_dir < 0 then held("DPAD_UP", 0x26) else held("DPAD_DOWN", 0x28)
		if not still then
			s.rep_dir = 0
		else
			s.rep_t -= dt
			if s.rep_t <= 0 then
				s.rep_t = REPEAT_S
				move(s, s.rep_dir, n)
			end
		end
	end

	if s.level == 3 and s.preview_t > 0 then
		s.preview_t -= dt
		if s.preview_t <= 0 then
			local item = item_at(s, s.sel[3])
			s.touched[s.slot.hash] = s.slot
			if is_kit(s.slot) then
				if s.kit_dirty then undo_kit(s) end
				s.slot.on = s.slot.original -- undo_kit put it back
				s.kit_dirty = item ~= s.slot.original
			end
			set_part(s.car, s.slot, item)
			s.shown = true
			-- a part from the model's looks may be another kit's: see whether it went on
			if s.slot.extra and item ~= 0 then s.fit_check = { item = item, t = 0.8 } else s.fit_check = nil end
		end
	end
	if s.fit_check then
		local fc = s.fit_check
		fc.t -= dt
		if fc.t <= 0 then
			s.fit_check = nil
			local on = false
			for _, x in G.parts_on(s.car) or {} do if x == fc.item then on = true; break end end
			if not on then
				won_t_fit[fc.item] = true
				say(string.format("won't fit: %s (%08X)", part_name(fc.item), fc.item))
				if item_at(s, s.sel[3]) == fc.item then note("Rafi: that one won't go on this vehicle.") end
			end
		end
	end

	-- a moment after Back to Factory Look: what the game lists now becomes what the car "came in with"
	if s.factory_t then
		s.factory_t -= dt
		if s.factory_t <= 0 then
			s.factory_t = nil
			local after = {}
			local n_after, kept_old, new = 0, 0, 0
			for _, x in G.parts_on(s.car) or {} do
				after[x] = true; n_after += 1
				if s.factory_before[x] then kept_old += 1 else new += 1 end
			end
			local gone = 0
			for x in s.factory_before do
				if not after[x] then gone += 1; table.insert(s.factory_gone, x) end
			end
			say(string.format("factory look: %d parts before, %d after (%d new, %d still listed, %d gone)",
				s.factory_n, n_after, new, kept_old, gone))
			s.groups, s.by_group = build_slots(s.car)
			s.touched = {}
			s.base, s.kit_dirty = after, false
			G.remove_trackers(s.car) -- a model's base preset can carry one
			check_car(s)
			s.sel[1] = math.min(s.sel[1], #root_of(s))
		end
	end

	if s.dev and s.level == 3 and pressed("X", 0x4E) then
		pcall(probe_name, item_at(s, s.sel[3]))
	end

	if pressed("A", 0x0D) then
		local entry = if s.level == 1 then root_of(s)[s.sel[1]] else nil
		local extra = if entry and entry.kind ~= "group" then entry.kind else nil
		if s.level == 4 then
			local l = s.reg.lots[s.sel[4]]
			local total = s.reg.fee + (if s.tracker then PRICES.tracker else 0)
			if not (l and l.slot) then
				note(string.format("Marv: %s %s.", if l then l.name else "that lot",
					if l and l.why and l.why ~= "full" then "only " .. l.why else "is full"))
			elseif G.bank() < total then
				note("Not enough money in the bank: " .. money(total) .. ".")
			else
				local cut, paid, pwhy = false, true, nil
				if s.tracker then
					paid, pwhy = G.pay(PRICES.tracker)
					if paid then
						G.remove_trackers(s.car)
						s.tracker, s.clean, cut = false, true, true
						say("tracker removed for " .. money(PRICES.tracker) .. " (with registration)")
					end
				end
				local r = if paid then reg_register(s.car, l.id, cut) else { ok = false, why = pwhy or "Not enough money in the bank." }
				if r.ok then
					local papers = garage(s.car) or {}
					s.keeps, s.reg = true, nil
					s.book_key = book_key(papers)
					s.level, s.sel[1], s.top[1] = 1, 1, 1
					note(string.format("Marv: on the books, kept at %s, %s. %s%s", tostring(r.lot), tostring(r.space),
						money(r.fee or 0), if cut then " (tracker out: " .. money(PRICES.tracker) .. ")" else ""))
					say(string.format("registered here at %s, %s, for %s", tostring(r.lot), tostring(r.space), money(r.fee or 0)))
				else
					note(if cut then "Rafi: tracker's out, but Marv says: " .. tostring(r.why) else tostring(r.why))
					say("registration here failed: " .. tostring(r.why))
					s.reg = reg_offer(s.car)
					s.level = 1
				end
				check_car(s)
				s.sel[1] = math.clamp(s.sel[1], 1, #root_of(s))
			end
		elseif extra == "register" then
			s.reg = reg_offer(s.car) or s.reg -- spaces may have changed since the car came in
			if not s.reg.ok then
				note(s.reg.why or "Marv can't take this one.")
			else
				local first = 1
				for i, l in s.reg.lots do if l.slot then first = i; break end end
				s.sel[4], s.top[4] = first, math.max(1, first - ROWS_SHOWN + 1)
				s.level = 4
			end
		elseif extra == "tracker" then
			local paid, why = G.pay(PRICES.tracker)
			if not paid then
				note(why or "Not enough money in the bank.")
			else
				G.remove_trackers(s.car)
				s.tracker, s.clean = false, true
				note("Rafi: tracker's out. Nobody's following this one. " .. money(PRICES.tracker))
				say("tracker removed for " .. money(PRICES.tracker))
				check_car(s)
			end
		elseif extra == "repair" then
			check_car(s)
			if not s.damaged then
				note("Rafi: nothing to fix on this one.")
			else
				local price = repair_price(s)
				local paid, why = G.pay(price)
				if not paid then
					note(why or "Not enough money in the bank.")
				else
					G.repair(s.car)
					s.damaged = false
					note("Rafi: good as new. " .. money(price))
					say("repaired for " .. money(price))
					s.check_t = 1.5 -- the game takes a moment to report the new health
					check_car(s)
				end
			end
		elseif extra == "leave" then
			leave()
		elseif extra == "factory" then
			if not s.keeps then
				note("Register this car with Sunshine to keep parts.")
			elseif not s.factory_t then
				-- put back unbought previews first, then the factory preset
				for _, slot in s.touched do set_part(s.car, slot, slot.original) end
				local before, count = {}, 0
				for _, x in G.parts_on(s.car) or {} do before[x] = true; count += 1 end
				s.factory_before, s.factory_n = before, count
				s.factory_gone = s.factory_gone or {}
				local ok, err = pcall(G.N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", s.car, s.factory)
				if ok then
					s.factory_t = 1.5
					s.bought += 1
					-- everything spent on this car back: a fresh start for a car the parts made a mess of
					local b = book_get(s.book_key)
					if b.spent > 0 then
						G.refund(b.spent)
						say(string.format("factory look: refunded %s for %d purchase(s)", money(b.spent), #b.log))
						note("Rafi: back to how it left the factory. " .. money(b.spent) .. " back.")
					else
						note("Rafi: back to how it left the factory.")
					end
					book_put(s.book_key, { spent = 0, log = {} })
					say(string.format("factory look: preset %08X applied", s.factory))
				else
					note("Rafi: couldn't do that one.")
					say("factory look failed: " .. tostring(err))
				end
			end
		elseif s.level == 1 and entry and entry.kind == "group" then
			s.group = entry.group
			s.sel[2], s.top[2] = 1, 1
			enter_level(s, 2)
		elseif s.level == 2 then
			s.slot = s.by_group[s.group][s.sel[2]]
			enter_level(s, 3)
		else
			local item = item_at(s, s.sel[3])
			local slot: Slot = s.slot
			local price = 0
			if item ~= 0 then
				local idx = table.find(slot.parts, item) or 1
				price = price_of(s, slot, idx)
			end
			local paid, why = true, nil
			if item ~= slot.original and s.keeps and price > 0 and not won_t_fit[item] then paid, why = G.pay(price) end
			if won_t_fit[item] then
				paid = true
				note("Rafi: that one won't go on this vehicle.")
			elseif item == slot.original then
				note("Already on.")
			elseif not s.keeps then
				note("Register this car with Sunshine to keep parts.")
			elseif not paid then
				note(why or "Not enough money in the bank.")
			else
				if price > 0 then book_add(s, slot.name .. ": " .. part_name(item), price) end
				set_part(s.car, slot, item)
				slot.original = item
				s.bought += 1
				s.kit_dirty = false
				s.base_t = 1.5 -- what's on the car a moment from now is the new "came in with"
				note(if item == 0 then "Back to stock." else part_name(item) .. " fitted.")
				say(string.format("bought %s: %s", slot.name, if item == 0 then "stock" else part_name(item)))
			end
		end
	elseif pressed("B", 0x08) then
		if s.level == 3 then
			local slot: Slot = s.slot
			s.touched[slot.hash] = slot
			if slot.no_stock and s.shown and slot.on ~= slot.original then
				note("Not kept: it shows until the car's put away.")
			end
			set_part(s.car, slot, slot.original)
			if is_kit(slot) and s.kit_dirty then undo_kit(s) end
			s.preview_t = 0
			s.level = 2
		elseif s.level == 2 or s.level == 4 then
			s.level = 1
		end
		-- on the first page B does nothing: Leave Rafi's is the only way out (backing out too far drove you out)
	end

	-- what the HUD draws this frame
	local list, crumb = rows_of(s)
	view = { title = "RAFI'S GARAGE", crumb = string.upper(crumb), rows = list, sel = s.sel[s.level],
		top = s.top[s.level], keeps = s.keeps, level = s.level,
		warn = if s.level == 3 and s.slot.no_stock then "No going back to stock here once changed: pick one you like."
			else nil }
end

-- The bay ---------------------------------------------------------------------------------------------------------
local function tick_bay(dt: number)
	info_t += dt
	local v = G.current_vehicle()
	if info_t >= INFO_EVERY_S then
		info_t = 0
		info = garage(nil)
	end
	if not (v and info and info.open) then view = nil; return end
	local x, y, z = G.pos(v)
	if G.dist(x, y, z, info.x, info.y, info.z) > info.radius then view = nil; return end
	local ok, speed = pcall(G.N, "ENTITY::GET_ENTITY_SPEED", "h->f32", v)
	if not ok or type(speed) ~= "number" or speed > STOP_SPEED then view = nil; return end
	view = { prompt = true }
	if pressed("DPAD_RIGHT", 0x47) and fade.alpha == 0 then
		start_scan(v)
		local len = G.dims(G.model(v))
		local kind = G.model_type(G.model(v))
		local fits = kind == nil and (len == nil or len <= (info.inside_max or 8))
		if info.inside and not fits then
			say(string.format("worked on at the door: %s, %.1f m", tostring(kind or "land"), len or 0))
		end
		if info.inside and fits then
			local car = v
			-- out of the back door facing away from it (turned half round: headings are radians)
			local inside, door = info.inside, { info.x, info.y, info.z, (info.heading + math.pi) % (2 * math.pi) }
			fade_then(function()
				put_car(car, inside, true) -- held while the roof loads
			end, TRIP_HOLD_S, function()
				put_car(car, inside, false) -- on its mark again, now there's a floor under it
				open(car)
				if shop then shop.door = door end
			end)
		else
			local car = v
			fade_then(function() end, 0.1, function() open(car) end) -- a blink while the kit is read
		end
	end
end

vise.on_tick(function(dt: number)
	flush_log()
	if not vise.native.available() then return end
	tick_scan()
	tick_fade(dt)
	local jok, jerr = pcall(tick_jam, dt)
	if not jok then say("jammer failed: " .. tostring(jerr)) end
	if toast then
		toast.t -= dt
		if toast.t <= 0 then toast = nil end
	end
	if shop then
		local ok, err = pcall(tick_shop, dt)
		if not ok then
			say("shop failed: " .. tostring(err))
			pcall(close, "error")
		end
	else
		local ok, err = pcall(tick_bay, dt)
		if not ok then say("bay failed: " .. tostring(err)) end
	end
end)

-- Drawing ---------------------------------------------------------------------------------------------------------
-- The font: Windows' own Bahnschrift, copied next to the scripts by tools/install.ps1 (not shipped with the mod);
-- without it, the overlay's default font.
local fonts: any = nil
local function font_set(h: number): any
	if fonts and fonts.h == h then return fonts end
	local function load(px: number): number?
		local ok, f = pcall(vise.ui.load_font, "fonts/rg_bahnschrift.ttf", math.clamp(math.floor(px), 8, 128))
		return if ok then f else nil
	end
	fonts = { h = h, title = load(h * 0.046), row = load(h * 0.021), small = load(h * 0.017) }
	return fonts
end

local ACCENT = { 0.96, 0.65, 0.14 } -- Sunshine's orange

local function text(x: number, y: number, s: string, r: number, g: number, b: number, a: number, f: number?)
	vise.ui.draw_text(x, y, s, r, g, b, a, f)
end

local function text_right(xr: number, y: number, s: string, r: number, g: number, b: number, a: number, f: number?)
	local w = vise.ui.measure_text(s, f)
	vise.ui.draw_text(xr - w, y, s, r, g, b, a, f)
end

local function fit(s: string, max_w: number, f: number?): string
	if vise.ui.measure_text(s, f) <= max_w then return s end
	while #s > 1 and vise.ui.measure_text(s .. "...", f) > max_w do s = string.sub(s, 1, #s - 1) end
	return s .. "..."
end

vise.ui.on_hud(function()
	local W, H = vise.ui.viewport_size()
	if not W or W <= 0 then return end
	local F = font_set(H)
	local v = view

	if toast then
		local a = math.min(1, toast.t / 0.4)
		local tw, th = vise.ui.measure_text(toast.text, F.row)
		local x, y = (W - tw) / 2, H * 0.08
		vise.ui.draw_rect(x - H * 0.015, y - H * 0.008, tw + H * 0.03, th + H * 0.016, 0, 0, 0, 0.75 * a, 4)
		text(x, y, toast.text, 1, 1, 1, a, F.row)
	end

	if not v then return end
	if v.prompt then
		local s = "Rafi's Garage    [D-pad right]"
		local tw, th = vise.ui.measure_text(s, F.row)
		local x, y = (W - tw) / 2, H * 0.86
		vise.ui.draw_rect(x - H * 0.02, y - H * 0.01, tw + H * 0.04, th + H * 0.02, 0, 0, 0, 0.7, 4)
		vise.ui.draw_rect(x - H * 0.02, y - H * 0.01, H * 0.006, th + H * 0.02, ACCENT[1], ACCENT[2], ACCENT[3], 1, 0)
		text(x, y, s, 1, 1, 1, 1, F.row)
		return
	end

	-- the panel, top left like the game's own shops
	local x, y, w = W * 0.04, H * 0.09, math.max(W * 0.24, H * 0.42)
	local pad = H * 0.012
	local head_h, crumb_h, row_h = H * 0.075, H * 0.038, H * 0.034

	vise.ui.draw_rect(x, y, w, head_h, ACCENT[1], ACCENT[2], ACCENT[3], 0.95, 0)
	local _, th = vise.ui.measure_text(v.title, F.title)
	text(x + pad * 1.4, y + (head_h - th) / 2, v.title, 0.06, 0.06, 0.06, 1, F.title)
	y += head_h

	vise.ui.draw_rect(x, y, w, crumb_h, 0, 0, 0, 0.9, 0)
	local count = string.format("%d / %d", v.sel, #v.rows)
	local _, ch = vise.ui.measure_text(count, F.small)
	local cw = vise.ui.measure_text(count, F.small)
	text(x + pad, y + (crumb_h - ch) / 2, fit(v.crumb, w - cw - pad * 3, F.small), ACCENT[1], ACCENT[2], ACCENT[3], 1, F.small)
	text_right(x + w - pad, y + (crumb_h - ch) / 2, count, 0.8, 0.8, 0.8, 1, F.small)
	y += crumb_h

	local last = math.min(#v.rows, v.top + ROWS_SHOWN - 1)
	for i = v.top, last do
		local row = v.rows[i]
		local sel = i == v.sel
		if sel then vise.ui.draw_rect(x, y, w, row_h, 0.95, 0.95, 0.95, 0.95, 0)
		else vise.ui.draw_rect(x, y, w, row_h, 0, 0, 0, 0.72, 0) end
		local c = if sel then 0.05 else 0.95
		local _, rh = vise.ui.measure_text(row.text, F.row)
		local ty = y + (row_h - rh) / 2
		local left = x + pad
		if row.tick then
			-- the part on the car now: a small check, as the game's shops mark what's fitted
			local cx, cy, s = left + H * 0.002, y + row_h / 2, H * 0.006
			vise.ui.draw_line(cx, cy, cx + s * 0.8, cy + s, ACCENT[1], ACCENT[2], ACCENT[3], 1, 2.5)
			vise.ui.draw_line(cx + s * 0.8, cy + s, cx + s * 2.2, cy - s, ACCENT[1], ACCENT[2], ACCENT[3], 1, 2.5)
		end
		left += H * 0.022
		local right = row.right or ""
		local rw = if right ~= "" then vise.ui.measure_text(right, F.small) else 0
		text(left, ty, fit(row.text, w - (left - x) - rw - pad * 3, F.row), c, c, c, 1, F.row)
		if right ~= "" then
			local _, sh = vise.ui.measure_text(right, F.small)
			text_right(x + w - pad, y + (row_h - sh) / 2, fit(right, w * 0.45, F.small), c, c, c, 0.85, F.small)
		end
		y += row_h
	end
	if #v.rows > ROWS_SHOWN then
		-- more above / below
		vise.ui.draw_rect(x, y, w, H * 0.006, 0, 0, 0, 0.72, 0)
		local frac = (v.top - 1) / math.max(1, #v.rows - ROWS_SHOWN)
		vise.ui.draw_rect(x + (w - w * 0.2) * frac, y, w * 0.2, H * 0.006, ACCENT[1], ACCENT[2], ACCENT[3], 1, 0)
		y += H * 0.006
	end

	-- the line under the list: whether this car keeps what it gets
	y += H * 0.008
	local foot = v.warn or (if v.keeps then "Registered: Rafi's work stays on this car."
		else "Not registered: look all you like, Sunshine cars keep parts.")
	local _, fh = vise.ui.measure_text(foot, F.small)
	vise.ui.draw_rect(x, y, w, fh + pad * 1.2, 0, 0, 0, 0.72, 0)
	text(x + pad, y + pad * 0.6, fit(foot, w - pad * 2, F.small), 0.85, 0.85, 0.85, 1, F.small)

	-- the controls, bottom right
	local keys = "A  Select     B  Back     Right stick  Turn     LT / RT  Zoom"
	local kw, kh = vise.ui.measure_text(keys, F.small)
	local kx, ky = W - kw - W * 0.03, H * 0.93
	vise.ui.draw_rect(kx - pad, ky - pad * 0.6, kw + pad * 2, kh + pad * 1.2, 0, 0, 0, 0.6, 4)
	text(kx, ky, keys, 1, 1, 1, 0.9, F.small)
end)

-- the trip's black, over everything
vise.ui.on_hud(function()
	if fade.alpha <= 0 then return end
	local W, H = vise.ui.viewport_size()
	if not W or W <= 0 then return end
	vise.ui.draw_rect(0, 0, W, H, 0, 0, 0, fade.alpha, 0)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(close, "script " .. reason)
end)

vise.log("[real-garages] Rafi's Garage loaded")
