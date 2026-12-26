-- Rafi's camera inside the car, in a pretend game: whoever was hidden shows again, and nobody else. swap_test.py puts the
-- modules in front of this, as VIEWS and CAMERA.
do
	local function check(ok: boolean, what: string)
		INSIDE_TALLY[if ok then 1 else 2] += 1
		if not ok then print("FAILED: " .. what) end
	end
	local function run(o: any): any
		-- a car facing +y at 100, 200; the driver on the left
		local w: any = { seen = { ME = true, PAL = true, GHOST = false }, calls = {}, store = nil, hidden_unnoted = false }
		local seats = if o.empty then {} else { [-1] = "ME", [0] = "PAL", [1] = "GHOST" }
		local pos: any = { CAR = { 100, 200, 5 }, ME = { 99.6, 199.5, 5.0 }, PAL = { 100.4, 199.5, 5 }, GHOST = { 99.6, 198.8, 5 } }
		local N: any = {
			["ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME"] = function(h) return if h == "ME" and not o.no_head then 7 else -1 end,
			["ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE"] = function() if o.odd_head then return 0, 0, 0 end return 99.6, 199.6, 5.7 end,
			["ENTITY::IS_ENTITY_VISIBLE"] = function(h) return w.seen[h] end,
			["ENTITY::SET_ENTITY_VISIBLE"] = function(h, on)
				if not on and not (w.store and table.find(w.store.hidden or {}, h)) then w.hidden_unnoted = true end
				w.seen[h] = on
			end,
			["CAMERA::GET_FINAL_RENDERED_CAM_NEAR_CLIP"] = function() return 0.2 end,
			["CAMERA::SET_CAM_NEAR_CLIP"] = function(_, n) w.near = n end,
			["CAMERA::SET_CAM_FOV"] = function(_, n) w.fov = n end,
			["CAMERA::SET_CAM_COORD"] = function(_, x, y, z) w.at = { x, y, z } end,
			["CAMERA::SET_CAM_ROT"] = function(_, rx, _, rz) w.rot = { rx, rz } end,
			["VEHICLE::_DOES_VEHICLE_HAVE_DOOR"] = function() return false end,
		}
		local G: any = { N = function(name, _, ...) if N[name] then return N[name](...) end return nil end,
			exists = function(h) return pos[h] ~= nil end, pos = function(h) return table.unpack(pos[h]) end, heading = function() return 0 end,
			ped_in_seat = function(_, seat) return seats[seat] end,
			dist = function(a, b, c, x, y, z) return math.sqrt((a - x) ^ 2 + (b - y) ^ 2 + (c - z) ^ 2) end }
		local Now: any = { say = function() end }
		local vise: any = { joaat = function(s) return #s end, storage = { set = function(_, v) w.store = v end } }
		local mods: any = { real_garages_game = G, real_garages_views = VIEWS, real_garages_shop_now = Now, real_garages_shop_parts = {} }
		w.C = CAMERA(vise, function(name) return mods[name] end)
		w.s = { car = "CAR", cam = 1, class = o.class, lift = 0.5, yaw = 40, pitch = 14, dist = 5, home_dist = 5, cur_d = 5,
			box_min = { -1, -2.2, -0.5 }, box_max = { 1, 2.2, 1 } }
		Now.shop = w.s
		function w.page(name: string?) w.C.page(w.s, if name then { group = "Windows & Interior", name = name } else nil); w.C.cam_place(w.s, false) end
		return w
	end

	local w = run({})
	w.page("Steering Wheel")
	check(w.seen.ME == false and w.seen.PAL == false, "inside: everybody in the car is hidden")
	check(not w.hidden_unnoted, "inside: noted in the store before anybody is hidden")
	check(math.abs(w.at[1] - 99.6) < 0.01 and math.abs(w.at[2] - 199.68) < 0.02 and math.abs(w.at[3] - 5.76) < 0.01, "inside: the camera is at the eyes")
	check(w.near < 0.1 and w.fov == 60, "inside: its own lens")
	w.C.Inside.move(w.s, 0, 500, 500); w.C.cam_place(w.s, false)
	check(math.deg(w.rot[1]) <= 60.01 and w.fov == 25, "inside: tilt and zoom have ends")
	w.page("Seats")
	check(math.abs(w.at[1] - 100) < 0.01 and math.abs(math.deg(w.rot[2]) - 180) < 0.1 and w.fov == 60, "inside: the seats from between them")
	check(w.seen.ME == false and #w.s.hidden == 2, "inside: still hidden on the next page")
	w.page(nil)
	check(w.seen.ME == true and w.seen.PAL == true, "inside: back a page, everybody shows")
	check(w.seen.GHOST == false, "inside: someone another mod hid stays hidden")
	check(w.near == 0.2 and w.fov == 50 and w.store.hidden == nil and w.s.inside == nil, "inside: the lens and the note are put back")
	check(math.abs(w.at[1] - 100) + math.abs(w.at[2] - 200) > 3, "inside: the camera is outside at once")
	w.page("Radio"); w.page("Window Tint (Front)")
	check(w.seen.ME == true and w.s.inside == nil, "inside: a page seen from outside shows them too")
	w.page("Radio"); w.C.page(w.s, { group = "Performance", name = "Engine" })
	check(w.seen.ME == true and w.s.inside == nil, "inside: the engine's page shows them too")
	w.page("Radio"); w.C.Inside.out(w.s); w.C.Inside.out(w.s)
	check(w.seen.ME == true, "inside: leaving from in there shows them")
	w.page("Radio"); w.C.Inside.show(w.store.hidden)
	check(w.seen.ME == true and w.seen.PAL == true, "inside: a script that went down can show them from its note")

	for what, o in { ["no head bone"] = { no_head = true }, ["a head that's somewhere else"] = { odd_head = true } } do
		w = run(o); w.page("Interior")
		check(math.abs(w.at[1] - 99.6) < 0.01 and math.abs(w.at[3] - 5.65) < 0.01, "inside: " .. what)
	end
	for what, o in { ["a motorcycle"] = { class = "Motorcycles & Bicycles" }, ["nobody at the wheel"] = { empty = true } } do
		w = run(o); w.page("Seats")
		check(w.seen.ME == true and w.s.inside == nil and w.s.look ~= nil, "inside: from outside with " .. what)
	end
end
