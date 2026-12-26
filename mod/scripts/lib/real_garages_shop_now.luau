-- Real Garages VI: what's going on at Rafi's right now, shared by his script's modules (require gives each the same table),
-- his log, and the line shown at the bottom of the screen. A value only one module uses stays in that module.

local Now = {}

Now.TAG = "[rafi] "

-- VISE drops log lines past 16 in one tick: lines wait here and go out a few a tick (on_tick flushes them)
local log_queue: { string } = {}
function Now.say(s: string) table.insert(log_queue, Now.TAG .. s) end
function Now.flush_log()
	for _ = 1, math.min(#log_queue, 8) do vise.log(table.remove(log_queue, 1) :: string) end
end

Now.INFO_EVERY_S = 0.5 -- how often the bay and the car's papers are asked for while driving around

export type Row = { text: string, right: string?, tick: boolean?, dim: boolean?, standout: boolean?, swatch: { number }?, panel: any, open: any, list: any, only: any, crumb: string?, rest: boolean?, all_back: any, wear: any, level: number?, old_paint: boolean?, service: string? }

Now.shop = nil :: any -- open: { car, model, groups, slots, level, ... }
Now.toast = nil :: { text: string, t: number }?
Now.view = nil :: any -- what the HUD draws, built on the tick (natives can't run in the HUD callback)

function Now.note(text: string)
	Now.toast = { text = text, t = 3.0 }
end

Now.swap = nil :: any -- the fresh-car swap under way (real_garages_shop_swap)

-- Can the menu be drawn at all? By the game itself (paint_ready: real_garages_shop_draw), or else by VISE's overlay, which VISE leaves off
-- to keep frame generation (0.9.8, with no ViceHook plugin such as Kerosene) while vise.ui.available() still says yes. The
-- shop then opened with no menu and the player was stuck in it (2026-12-23). For the overlay: has the HUD callback run lately.
Now.NO_DRAW_S = 2
Now.since_draw = math.huge
Now.paint_ready = function() return false end :: () -> boolean
Now.paint_starting = function() return false end :: () -> boolean -- not had a frame to start in yet
Now.near_bay = false -- the painter gets ready (the font takes a few seconds)

return Now
