-- Real Garages VI: what the parts at Rafi's do to the vehicle's performance: the panel the game's own mod shops have.
--
-- The numbers are the game's: rgvi-perf.asi has the game's own test run on the car as it stands, parts being looked at
-- included. Nothing here knows what a part does, so presets, Race Prep and tyres work the same as an intake. It measures
-- again and again while the menu is open, since a part goes on a moment after it's asked for. "base" is the car with
-- only what's its own on it; what's being looked at is compared with that. Without the plugin there's no panel.

local G = require("real_garages_game")
local Now = require("real_garages_shop_now")
local Parts = require("real_garages_shop_parts")

local Perf = {}

local EVERY_S = 0.35 -- between one measurement and the next
local SETTLE_S = 0.5 -- a change of parts isn't measured before this
local BASE_S = 1.5 -- nothing looked at for this long: what's measured is the car's own (what was tried comes off a moment late)
local ANSWER_S = 5.0 -- no answer by then: ask again

type Six = { number } -- overall, speed, handling, acceleration, braking (points), armor (0 to 1)
type Result = { now: Six, off: Six, stock: Six?, stock_off: Six? }

local on, greeted = false, false
local last_id = 0
local waiting: { id: number, t: number, shop: any, key: string, own: boolean }? = nil

local function six(t: any): Six?
	if type(t) ~= "table" or #t ~= 6 then return nil end
	for _, v in t do if type(v) ~= "number" then return nil end end
	return t
end

vise.events.on("rgvi.perf.ready", function(p: any)
	on = type(p) == "table" and p.on == true
	Now.say("performance: rgvi-perf " .. tostring(type(p) == "table" and p.version or "?") .. (if on then " is in" else " is off"))
end)

local function line_of(r: Result): string
	local a, b = r.now, r.off
	return string.format("road %.0f (speed %.0f, handling %.0f, acceleration %.0f, braking %.0f), off-road %.0f (handling %.0f), armor %.2f",
		a[1], a[2], a[3], a[4], a[5], b[1], b[3], a[6])
end

vise.events.on("rgvi.perf.done", function(p: any)
	local w = waiting
	if not w or type(p) ~= "table" or p.id ~= w.id then return end
	waiting = nil
	local s = Now.shop
	if not s or s ~= w.shop or not s.perf then return end
	local perf = s.perf
	if not p.ok then
		perf.fails += 1
		if perf.fails == 3 then Now.say("performance: this vehicle can't be measured") end
		return
	end
	local a, b = six(p.now), six(p.off)
	if not a or not b or perf.key ~= w.key then return end -- the parts changed meanwhile: this isn't what's on now
	perf.fails = 0
	local r: Result = { now = a, off = b, stock = six(p.stock), stock_off = six(p.stock_off) }
	if perf.said ~= w.key then
		perf.said = w.key
		Now.say(string.format("performance, %s: %s", if w.key == "" then "as it is" else "looking at " .. w.key, line_of(r)))
	end
	perf.shown = r
	if w.key == "" and (perf.base == nil or w.own) then perf.base = r end
end)

-- What's on the car that isn't its own: "" for nothing.
local function key_of(s: any): string
	local build = if s.pv then s.pv.p.hash else s.shown_preset
	local key = if build then string.format("build %08X", build) elseif s.kit_dirty then "a kit" else ""
	for _, slot in s.touched do
		if slot.on ~= slot.original then key ..= string.format(" %08X=%08X", slot.hash, slot.on) end
	end
	return key
end

function Perf.tick(s: any, dt: number)
	if not greeted then
		greeted = true
		vise.events.emit("rgvi.perf.hello", nil)
	end
	if not on then return end
	local perf = s.perf
	if not perf then
		perf = { key = "", age = 0, t = 0, fails = 0 }
		s.perf = perf
	end
	local key = key_of(s)
	if key ~= perf.key then
		perf.key, perf.age, perf.shown = key, 0, nil
	end
	perf.age += dt
	perf.t += dt
	if waiting then
		waiting.t += dt
		if waiting.t < ANSWER_S and waiting.shop == s then return end
		waiting = nil
	end
	-- not while the game is putting a build on, or a repair has the parts off
	if s.preset_settle or s.pv or Parts.settling() or perf.age < SETTLE_S or perf.fails >= 10 or G.refit.busy(s.car) then return end
	if perf.t < EVERY_S then return end
	perf.t = 0
	last_id += 1
	-- the car's own numbers only when it has its own parts and no others: a tyre's grip left behind was once taken for the car's
	local own = false
	if key == "" and perf.age >= BASE_S and not s.base_t and s.base then
		local extra, gone = Parts.strays(s.car, s.base)
		own = #extra + #gone == 0
	end
	waiting = { id = last_id, t = 0, shop = s, key = key, own = own }
	vise.events.emit("rgvi.perf.ask", { id = last_id,
		car = (string.gsub(s.car, ".", function(ch) return string.format("%02x", string.byte(ch)) end)) })
end

-- the change is rounded by itself, as the game does it: 7.8 to 7.8 can still be 0.1 better (a Cheetah's wheel kit)
local function tenth(points: number): number return math.floor(points / 10 + 0.5) / 10 end
local function whole(points: number): number return math.floor(points + 0.5) end

export type Bar = { name: string, value: number, change: number, stock: number? }
export type Panel = { car: string, class: string?, title: string, bars: { Bar }, road: number, road_change: number, off: number, off_change: number }

-- What the panel shows, or nil: no plugin, or nothing measured yet. While a new part is being measured it shows the car as
-- it is, with no change against it.
function Perf.panel(s: any): Panel?
	local perf = s.perf
	if not on or not perf or not perf.base then return nil end
	local base: Result = perf.base
	local r: Result = perf.shown or base
	local bars: { Bar } = {}
	-- as the game has it: 10 on a bar is 1000 points; acceleration and speed are the road's
	local function bar(name: string, now: Six, was: Six, stock: Six?, i: number, scale: number)
		local v = tenth(now[i] * scale)
		table.insert(bars, { name = name, value = v, change = tenth((now[i] - was[i]) * scale), stock = if stock then tenth(stock[i] * scale) else nil })
	end
	bar("SPEED", r.now, base.now, r.stock, 2, 1)
	bar("ACCELERATION", r.now, base.now, r.stock, 4, 1)
	bar("ASPHALT HANDLING", r.now, base.now, r.stock, 3, 1)
	bar("OFF-ROAD HANDLING", r.off, base.off, r.stock_off, 3, 1)
	bar("STRENGTH", r.now, base.now, r.stock, 6, 1000)
	return { car = s.car, class = s.class, title = s.title, bars = bars, road = whole(r.now[1]), road_change = whole(r.now[1]) - whole(base.now[1]),
		off = whole(r.off[1]), off_change = whole(r.off[1]) - whole(base.off[1]) }
end

return Perf
