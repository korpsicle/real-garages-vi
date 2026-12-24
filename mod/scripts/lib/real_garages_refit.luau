-- Real Garages VI: brings back body parts that came off. The game's repair only puts back a model's own pieces: a fitted bumper
-- stays off, though still on the car's list. Taking the body parts off that list and fitting the same ones again does bring it back
-- (in game, 2026-12-23, docs/research/mod-parts.md). Takes about 1.5 s; the car's list is wrong meanwhile, so nobody may save its look.
-- No game calls of its own: it's given them (and which parts are body parts), so the offline tests can run it.

export type Game = {
	exists: (string) -> boolean,
	parts_on: (string) -> { number }?,
	add_part: (string, number) -> (),
	drop_part: (string, number) -> (),
	say: (string) -> (),
}
type Job = { all: { number }, body: { number }, step: string, t: number, tries: number }

local Refit = {}

local REPAIR_S = 0.6 -- the repair before it takes effect a moment after the call
local OFF_S, OFF_MAX_S = 0.3, 3.0
local CHECK_S, TRIES = 0.3, 8

function Refit.new(game: Game, BODY: { [number]: boolean })
	local self = {}
	local jobs: { [string]: Job } = {}

	local function missing(h: string, want: { number }): { number }
		local on, out = {}, {}
		for _, x in game.parts_on(h) or {} do on[x] = true end
		for _, x in want do if not on[x] then table.insert(out, x) end end
		return out
	end

	-- After a repair. Does nothing on a car without such parts, or one already being done.
	function self.start(h: string)
		if jobs[h] then return end
		local all, body, seen = {}, {}, {}
		for _, x in game.parts_on(h) or {} do
			if x ~= 0 and not seen[x] then
				seen[x] = true
				table.insert(all, x)
				if BODY[x] then table.insert(body, x) end
			end
		end
		if #body > 0 then jobs[h] = { all = all, body = body, step = "repair", t = 0, tries = 0 } end
	end

	function self.busy(h: string?): boolean return h ~= nil and jobs[h] ~= nil end

	function self.tick(dt: number)
		for h, j in table.clone(jobs) do
			j.t += dt
			if not game.exists(h) then
				jobs[h] = nil
			elseif j.step == "repair" then
				if j.t >= REPAIR_S then
					for _, x in j.body do game.drop_part(h, x) end
					j.step, j.t = "off", 0
				end
			elseif j.step == "off" then
				if j.t >= OFF_S and (#missing(h, j.body) == #j.body or j.t >= OFF_MAX_S) then
					for _, x in j.body do game.add_part(h, x) end
					j.step, j.t = "back", 0
				end
			elseif j.t >= CHECK_S then
				-- the whole list, not just the body: a part that hangs on one of them goes when it does
				local gone = missing(h, j.all)
				if #gone == 0 or j.tries >= TRIES then
					jobs[h] = nil
					local ids = {}
					for i = 1, math.min(#gone, 6) do table.insert(ids, string.format("%08X", gone[i])) end
					game.say(string.format("%d body parts fitted again after a repair%s", #j.body,
						if #gone > 0 then string.format("; %d of the car's parts didn't come back: %s", #gone, table.concat(ids, ", ")) else ""))
				else
					for _, x in gone do game.add_part(h, x) end
					j.t, j.tries = 0, j.tries + 1
				end
			end
		end
	end

	-- The script stops, or the car is let go: everything back on at once.
	function self.flush(only: string?)
		for h, j in table.clone(jobs) do
			if only == nil or h == only then
				jobs[h] = nil
				if j.step ~= "repair" and game.exists(h) then for _, x in missing(h, j.all) do game.add_part(h, x) end end
			end
		end
	end

	return self
end

return Refit
