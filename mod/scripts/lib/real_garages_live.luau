-- Real Garages VI: what's going on right now, shared by the main script's modules. require gives each of them this same
-- table. A value only one module uses stays in that module; one that's written from several places lives here.
-- (Rafi's Garage is a script of its own and doesn't see it: it asks through real_garages_rafi.)

local Data = require("real_garages_data")
local Core = require("real_garages_core")
local BitsLib = require("real_garages_bits")
local LookCodes = require("real_garages_lookcodes")
local Old = require("real_garages_oldsaves")
local RecordsLib = require("real_garages_records")

local Live = {}

Live.BLOB = "Real Garages VI"
Live.VERSION = Data.version

-- The loaded save's records and its vehicles' looks. Nothing is shared between saves (2026-12-23).
Live.records = RecordsLib.new({ Core = Core, Bits = BitsLib, Codes = require("real_garages_codes"), Looks = require("real_garages_looks"), Old = Old,
	codec = LookCodes.new(BitsLib, require("real_garages_partcodes_0"), require("real_garages_partcodes_1")),
	old_look = function(id: string) return Old.look(vise.storage, id) end },
	function(name: string) return vise.gameui.save_get(Live.BLOB .. name) end,
	function(name: string, gen: number, text: string) return vise.gameui.save_set(Live.BLOB .. name, gen, text) end)
Live.LOTS = {}
for _, l in Data.lots do Live.LOTS[l.id] = l end

-- The ledger of the loaded save, and its load generation (nil: no story save, or not readable).
Live.gen = nil :: number?
Live.state = nil :: Core.State?
Live.closed = "Load a story save to open Sunshine."

-- What we know about each registered car in this session (handles reset on every load and script reload).
export type Run = { copy: string?, theirs: boolean, verify: { h: string, t: number }?, car: string?, other: boolean,
	look_t: number, stopped: boolean, collect_wait: number, frozen: boolean?, blocked: string?, wreck: string?, wreck_logged: boolean?, heal: any?, guard_t: number?,
	from_rafi: boolean?, -- just left Rafi's: the paint it has is bought
	made: string?, -- the copy this mod created (only that one may get the vehicle delete)
	built: string?, -- a car the game built from a preset (rgvi-loadout): if our deletes don't take, the plugin's does
	born: number?, -- when that copy was made (clock): one wrecked right away came out wrong, it wasn't damaged
	held: boolean?, -- out and left standing: a mission car, so the game keeps it
	fresh: boolean?, -- delivered and not picked up yet
	blip: { id: number, ui: boolean, x: number, y: number }?,
	gone_t: number?, -- how long an out car hasn't been found in the world
	far: boolean?, -- it's been out of STAND_NEAR_M since its spot was written down
	anchored: boolean?, pos_t: number?,
	back_t: number?, -- how long you've been back beside it (tick_copies looks for the game's copy); nil: not looking
	beside: { [string]: boolean }?, -- others of its model that stood there before you left: not copies
	search_t: number?, -- until the next look for a car that's out and not in the world
	beside_t: number?, -- since that was last looked at
	copies: number?, -- how many copies were cleared on this visit
	found: boolean?, -- found standing after a script reload: the run before may still hold it
	last_said: boolean?, -- logged that the game keeps it (once per time you leave it)
	seen: boolean?, -- out, and found or made since the load
	kept: boolean?, -- parked, you left, and it's the one you used last: left in the world
	near_t: number?, -- how long you've been near a helicopter's spot (may_make)
	keep_health: boolean?, -- made again from the books: it reads as whole, the books know better
	out_wreck: string?, -- the car as a wreck while out (logged and booked once)
	dead: string?, dead_own: boolean? } -- a wreck a delivery replaces: never taken for the car again

-- Wrecks replaced by a delivery, cleared once you can't see them go: handle -> true if this mod made it
Live.wrecks = {} :: { [string]: boolean }
Live.R = {} :: { [number]: Run }
-- Rafi's Garage (real_garages_garage.luau, its own script): the car in the bay, whose look isn't read meanwhile
Live.garage_hold = nil :: string?
Live.job = nil :: any -- one spawn at a time: { id, phase, t, model, x, y, z, h, deliver? }
-- One phone delivery at a time: { id, t, eta, phase = "wait" | "spawn", ring, rings, tries, paid, track? }
-- (track: the proper-road search came up empty, so the rings are searched again beside dirt and gravel tracks)
Live.delivery = nil :: any
Live.painting = {} :: { any }
Live.notes = {} :: { string }
Live.queued = {} :: { any } -- the app's calls that wait for an answer, oldest first (App.answer)

function Live.say(s: string)
	table.insert(Live.notes, 1, s)
	if #Live.notes > 6 then table.remove(Live.notes) end
	vise.log("[real-garages] " .. s)
end

-- The player's settings, from plugins\real-garages-vi.ini: rgvi-loadout.asi reads it (scripts can't read files) and sends
-- them when either of us starts. Both are off without the plugin or the file. free (everything_free): nothing Sunshine,
-- Marv or Rafi does costs anything. armor (armored_vehicles): Rafi sells armour, which no game shop does.
Live.options = { free = false, armor = false }

-- The story being played, as rgvi-loadout last answered (Core.story_id), and how many answers there have been
Live.story = nil :: string?
Live.story_n = 0

-- What something costs with the settings as they are.
function Live.cost(n: number): number
	return if Live.options.free then 0 else n
end

-- The vehicle of each kind you used last (real_garages_facts, is_last), and whether the plugin keeps the game from storing ours
Live.last_id = {} :: { [string]: number }
Live.keeps = false

function Live.run(id: number): Run
	local r = Live.R[id]
	if not r then
		r = { theirs = false, other = false, look_t = 0, stopped = false, collect_wait = 0 }
		Live.R[id] = r
	end
	return r
end

Live.last_hour = nil :: number? -- the in-game hour last seen (tick_day)
Live.lot_blips = {} :: { [string]: { id: number, kind: string, ui: boolean? } } -- map markers on the lots
Live.lot_blip_t = 0.0

-- The look at the sky (real_garages_sky): nil when there's none
Live.sky = nil :: { cam: number?, phase: string, t: number, go: (() -> boolean)? }?

-- tick_copies: vehicles that can't be damaged for now, and the game's copies on their way out
Live.guarded = {} :: { [string]: number } -- handle -> registered vehicle
Live.copies = {} :: { [string]: number } -- being cleared: handle -> when it was asked to go

-- Where each out car was last seen (vise.storage, not the save): after a script reload or a game load the handle is
-- gone, and a car a script created stays in the world, so it's looked for there before anything else.
-- A note from this script to itself after a reload, for one playthrough (its id is with it); another's is thrown away.
local noted = vise.storage.get("out_pos")
Live.out_pos = if type(noted) == "table" and type(noted.at) == "table" then noted.at else {} :: any
Live.out_pos_book = if type(noted) == "table" then noted.book else nil

Live.clock = 0 -- seconds played with a save loaded
Live.next_msg_t = 0 -- Marv's next message comes no sooner (on `clock`)
Live.pending = {} :: { [string]: number } -- Marv's messages on their way: when each arrives (on `clock`)

Live.settle_t = nil :: number? -- how long the world has been ready since the load; nil: settled
Live.settle_wait = 0

-- Filled in by real_garages_delivery, which comes after the modules that call them
Live.finish_delivery = (nil :: any) :: (c: Core.Car, r: Run, v: string) -> ()
Live.drop_delivery = (nil :: any) :: (why: string, line: string?) -> ()

return Live
