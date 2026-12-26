-- Real Garages VI: a license plate text of our own on one of Sunshine's vehicles. No native takes a text: rgvi-loadout.asi puts it
-- where the game keeps it (docs/research/custom-plates.md). Never on another vehicle: the game would save it with its own records.

local G = require("real_garages_game")

local Plates = {}

Plates.MOST = 8
Plates.LETTERS = " ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
Plates.SLOT = 0xA622A940 -- the slot of the game's own texts: a part there wins over ours, so it comes off first
local OFF_S, OFF_MAX_S, READ_S = 0.3, 2.0, 0.7

type Job = { h: string, text: string, step: string, t: number, what: string, off: boolean?, got: ((string) -> ())? }
local jobs: { Job } = {}

local function say(s: string) vise.log("[real-garages] " .. s) end

local function hex(h: string): string
	local out = table.create(#h)
	for i = 1, #h do out[i] = string.format("%02x", string.byte(h, i)) end
	return table.concat(out)
end

-- What a plate can say: capitals, digits and spaces, at most 8. nil when nothing is left.
function Plates.clean(text: string): string?
	local out = {}
	for i = 1, #text do
		local b = string.byte(string.upper(string.sub(text, i, i)))
		if #out < Plates.MOST and (b == 32 or (b >= 48 and b <= 57) or (b >= 65 and b <= 90)) then table.insert(out, string.char(b)) end
	end
	local s = table.concat(out)
	while string.sub(s, -1) == " " do s = string.sub(s, 1, -2) end
	return if #s > 0 then s else nil
end

local function ask(event: string, h: string, text: string?): boolean
	return (pcall(vise.events.emit, event, { car = hex(h), text = text }))
end

-- Puts it on, a moment from now. h must be one of ours.
function Plates.put(h: string, text: string, what: string): boolean
	local clean = Plates.clean(text)
	if not clean then return false end
	Plates.stop(h)
	table.insert(jobs, { h = h, text = clean, step = "off", t = 0, what = what })
	return true
end

-- Whatever hasn't been put on yet stays off.
function Plates.stop(h: string)
	for i = #jobs, 1, -1 do if jobs[i].h == h then table.remove(jobs, i) end end
end

-- What it says now goes in the log, and to `got`.
function Plates.read(h: string, what: string, got: ((string) -> ())?)
	table.insert(jobs, { h = h, text = "", step = "read", t = READ_S, what = what, got = got })
end

-- Three letters and four digits, for a car whose own text is gone.
function Plates.random(): string
	local out = {}
	for i = 1, 7 do out[i] = if i <= 3 then string.char(math.random(65, 90)) else tostring(math.random(0, 9)) end
	return table.concat(out)
end

local asked: { [string]: Job } = {}
local sent: { [string]: boolean } = {} -- (both our scripts hear the answers)

function Plates.tick(dt: number)
	for i = #jobs, 1, -1 do
		local j = jobs[i]
		j.t += dt
		if not G.exists(j.h) then
			table.remove(jobs, i)
		elseif j.step == "off" then
			local part = G.part_in(j.h, Plates.SLOT)
			if part ~= 0 and j.t < OFF_MAX_S then
				if not j.off then pcall(G.N, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", j.h, part) end
				j.off = true
			elseif j.t >= OFF_S then
				sent[hex(j.h)] = true
				ask("rgvi.plate", j.h, j.text)
				j.step, j.t = "read", 0
			end
		elseif j.t >= READ_S then
			asked[hex(j.h)] = j
			ask("rgvi.plate.ask", j.h)
			table.remove(jobs, i)
		end
	end
end

local WHY = { [0] = "no plate on it to draw", [-1] = "rgvi-loadout can't on this game version" }
pcall(vise.events.on, "rgvi.plate.done", function(p: any)
	if type(p) ~= "table" or not sent[tostring(p.car)] then return end
	sent[tostring(p.car)] = nil
	if tonumber(p.result) ~= 1 then
		say("plate not drawn: " .. (WHY[tonumber(p.result) or -1] or tostring(p.result)))
	end
end)
pcall(vise.events.on, "rgvi.plate.text", function(p: any)
	local j = if type(p) == "table" then asked[tostring(p.car)] else nil
	if not j then return end
	asked[tostring(p.car)] = nil
	if j.got then j.got(tostring(p.shown)) end
	say(string.format("%s: the plate says \"%s\", kept \"%s\"%s", j.what, tostring(p.shown), tostring(p.kept),
		if j.text ~= "" then string.format(" (asked for \"%s\")", j.text) else ""))
end)

-- The vehicles with a text of their own have it on: the game makes a new one each time a car is made, or built again at Rafi's.
-- hold: the car at Rafi's, left to him. busy: h's parts are still going on.
local on: { [string]: string } = {}
local keep_t = 0
function Plates.tick_keep(dt: number, cars: { any }, runs: { [number]: any }, hold: string?, busy: (string) -> boolean)
	keep_t += dt
	if keep_t < 1 then return end
	keep_t = 0
	local here = {}
	for _, c in cars do
		local r = if c.plate then runs[c.id] else nil
		for _, h in if r then { r.copy or "", r.car or "" } else {} do
			if h == "" or h == hold or here[h] or not G.exists(h) then continue end
			here[h] = on[h] or ""
			if on[h] ~= c.plate and not busy(h) and not G.game_registered(h) and Plates.put(h, c.plate, "car " .. c.id) then here[h] = c.plate end
		end
	end
	on = here
end

return Plates
