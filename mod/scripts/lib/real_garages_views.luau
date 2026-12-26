--!strict
-- Rafi's Garage: where the camera goes for each kind of part, as the game's mod shops move it while you browse. No game calls
-- here (the offline tests load it). A view is a place on the car and the side it's seen from:
--   x, y, z: the place, 0 to 1 across the car's box: left to right, back to front, bottom to top
--   yaw: the side it's seen from, in degrees: 0 in front, 90 the car's left, 180 behind. pitch: how far from above
--   dist: metres from the place. bone: a wheel to look at instead of the place, on a car that has it
--   inside: seen from the driver's eyes instead, when there's a driver (the rest is for when there isn't)
-- Inside: yaw from straight ahead, to the driver's own side (door) when more than 0; pitch below 0 is down; ahead, up: metres from
-- the eyes; middle: between the seats. For a driver on the left; Views.look turns it round for one on the right.
export type Inside = { yaw: number, pitch: number, ahead: number?, up: number?, middle: boolean? }
export type View = { x: number, y: number, z: number, yaw: number, pitch: number, dist: number, bone: string?, inside: Inside? }

local Views = {}

Views.VIEWS = {
	front = { x = 0.5, y = 0.95, z = 0.4, yaw = 28, pitch = 8, dist = 3.2 },
	rear = { x = 0.5, y = 0.05, z = 0.4, yaw = 152, pitch = 8, dist = 3.2 },
	bonnet = { x = 0.5, y = 0.8, z = 0.65, yaw = 25, pitch = 26, dist = 3.4 },
	boot = { x = 0.5, y = 0.08, z = 0.7, yaw = 150, pitch = 20, dist = 3.4 },
	exhaust = { x = 0.5, y = 0.02, z = 0.2, yaw = 158, pitch = 4, dist = 2.4 },
	plate = { x = 0.5, y = 0.0, z = 0.4, yaw = 176, pitch = 6, dist = 2.0 },
	headlights = { x = 0.3, y = 0.95, z = 0.5, yaw = 32, pitch = 8, dist = 2.4 },
	side = { x = 0.0, y = 0.5, z = 0.35, yaw = 80, pitch = 8, dist = 3.8 },
	roof = { x = 0.5, y = 0.5, z = 1.0, yaw = 40, pitch = 24, dist = 3.8 },
	windscreen = { x = 0.5, y = 0.65, z = 0.8, yaw = 18, pitch = 18, dist = 3.0 },
	windows = { x = 0.0, y = 0.5, z = 0.75, yaw = 75, pitch = 10, dist = 3.0 },
	interior = { x = 0.3, y = 0.5, z = 0.7, yaw = 84, pitch = 14, dist = 2.3, inside = { yaw = -12, pitch = -18 } },
	steering = { x = 0.3, y = 0.5, z = 0.7, yaw = 84, pitch = 14, dist = 2.3, inside = { yaw = 0, pitch = -28 } },
	console = { x = 0.3, y = 0.5, z = 0.7, yaw = 84, pitch = 14, dist = 2.3, inside = { yaw = -42, pitch = -35 } },
	door_inside = { x = 0.3, y = 0.5, z = 0.7, yaw = 84, pitch = 14, dist = 2.3, inside = { yaw = 70, pitch = -30 } },
	seats = { x = 0.3, y = 0.5, z = 0.7, yaw = 84, pitch = 14, dist = 2.3, inside = { yaw = 180, pitch = -14, ahead = 0.45, up = -0.2, middle = true } },
	wheel_front = { x = 0.0, y = 0.82, z = 0.2, yaw = 68, pitch = 6, dist = 2.3, bone = "wheel_lf" },
	wheel_rear = { x = 0.0, y = 0.18, z = 0.2, yaw = 112, pitch = 6, dist = 2.3, bone = "wheel_lr" },
} :: { [string]: View }

-- Words in a slot's name, the first that's there decides (so "rear bumper" comes before "bumper"). false: the whole car.
local WORDS: { { any } } = {
	{ "wheels wear", "wheel_front" }, { "tires wear", "wheel_front" },
	{ "engine bay", false }, -- the engine's page has its own camera
	{ "factory paint", false }, { "bike ", false },
	{ "aero cover", "wheel_front" }, { "rim light", "wheel_front" },
	{ "handling", "wheel_front" }, { "brake", "wheel_front" }, { "caliper", "wheel_front" }, { "suspension", "wheel_front" },
	-- a motorcycle's, and what trucks take
	{ "skid plate", "front" }, { "sump guard", "side" }, { "front mudguard", "wheel_front" }, { "rear mudguard", "wheel_rear" }, { "fork", "wheel_front" },
	{ "handlebar", "windscreen" }, { "handguard", "windscreen" }, { "windshield", "windscreen" }, { "mirror", "windscreen" }, { "sprocket", "wheel_rear" },
	{ "sissy bar", "boot" }, { "rear extras", "boot" }, { "rear fairing", "rear" }, { "front fairing", "front" }, { "wheelie bar", "rear" }, { "drag chute", "rear" },
	{ "spare wheel", "boot" }, { "bed cage", "boot" }, { "side steps", "side" }, { "nerf bars", "side" }, { "truck nuts", "rear" }, { "tow charm", "rear" },
	{ "stitching", "seats" },
	{ "interior", "interior" }, { "door prop", "door_inside" }, { "seat", "seats" }, { "upholstery", "seats" }, { "roll cage", "seats" },
	{ "steering", "steering" }, { "shifter", "console" }, { "radio", "console" }, { "speaker", "seats" },
	{ "performance exhaust", false }, { "exhaust", "exhaust" },
	{ "rear bumper", "rear" }, { "diffuser", "rear" }, { "towing", "rear" }, { "tail light", "rear" }, { "outboard", "rear" },
	{ "truck back", "rear" }, { "rear window", "boot" }, { "rear windscreen", "boot" }, { "window tint (rear)", "windows" },
	{ "truck bed", "boot" }, { "bed light", "boot" }, { "cargo", "boot" }, { "trunk", "boot" }, { "spoiler", "boot" }, { "wing", "boot" },
	{ "headlight", "headlights" }, { "bumper", "front" }, { "canard", "front" }, { "splitter", "front" }, { "grill", "front" },
	{ "bull bar", "front" }, { "badge", "front" }, { "aerial", "roof" }, { "aero", "front" },
	{ "hood", "bonnet" }, { "bonnet", "bonnet" }, { "snorkel", "bonnet" },
	{ "plate", "plate" }, { "plaque", "boot" },
	{ "light bar", "roof" }, { "siren sound", false }, { "siren", "roof" }, { "searchlight", "roof" }, { "roof", "roof" },
	{ "windscreen", "windscreen" }, { "sun strip", "windscreen" }, { "window banner", "windscreen" },
	{ "window", "windows" },
	{ "skirt", "side" }, { "fender", "side" }, { "door", "side" }, { "feeler", "side" }, { "boat name", "side" },
	{ "boat number", "side" }, { "taxi number", "side" }, { "bus route", "front" },
}

-- The view for a slot, or nil for the whole car (paint, liveries, anything unknown: the camera stays where it is).
function Views.of(group: string, name: string): View?
	local low = string.lower(name)
	if group == "Wheels & Tires" then
		return Views.VIEWS[if string.find(low, "rear", 1, true) then "wheel_rear" else "wheel_front"]
	end
	for _, w in WORDS do
		if string.find(low, w[1], 1, true) then return if w[2] then Views.VIEWS[w[2]] else nil end
	end
	return if group == "Plates" then Views.VIEWS.plate else nil
end

-- A view's place in the world, from the car's middle. mn and mx: the model's box. heading in radians.
function Views.place(v: View, mn: { number }, mx: { number }, heading: number): (number, number, number)
	local side = mn[1] + (mx[1] - mn[1]) * v.x
	local ahead = mn[2] + (mx[2] - mn[2]) * v.y
	local up = mn[3] + (mx[3] - mn[3]) * v.z
	local c, s = math.cos(heading), math.sin(heading)
	return side * c - ahead * s, side * s + ahead * c, up
end

-- Where the camera is for a view from inside, from the car's middle, and which way it looks (heading and yaw in radians).
-- eye: the driver's eyes, to the car's right, ahead and up. yaw: as in Inside, in degrees.
function Views.look(v: Inside, eye: { number }, yaw: number, heading: number): (number, number, number, number)
	local side, ahead = if v.middle then 0 else eye[1], eye[2] + (v.ahead or 0)
	local c, s = math.cos(heading), math.sin(heading)
	return side * c - ahead * s, side * s + ahead * c, eye[3] + (v.up or 0), heading + math.rad(yaw)
end

-- The way a view from inside starts out looking, for a driver on this side of the car (right of the middle: over 0).
function Views.first_look(v: Inside, side: number): number
	return if side > 0.05 then -v.yaw else v.yaw
end

-- The same angle as `to`, counted from `from` the short way round (degrees).
function Views.short_way(from: number, to: number): number
	return from + (to - from + 180) % 360 - 180
end

-- The hour Rafi's shop shows, from the real hour: noon, or night for the lights; nil: the real time as it is. Never later than
-- the real time: the game's fitness app takes a jump forward for hours gone by, and the player loses their gains (2026-12-23).
function Views.shop_hour(real: number, night: boolean): number?
	if night then
		return if real >= 21 or real < 1 then nil else 1
	end
	return if real >= 12 then 12 else nil
end

return Views
