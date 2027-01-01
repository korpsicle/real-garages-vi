-- Real Garages VI: everything a player or a modder might want to tune. Editing this file reloads the mod in game.
-- Money is in dollars, positions in the game's metres (the app shows feet and miles), headings in radians (what
-- ENTITY::GET_ENTITY_HEADING returns on 1.0.2.1).

-- Who told us of the paddock and the warehouse (GitHub issue 8), in Marv's texts and the paddock's listing.
-- The name they go by in the game; the README credits benfairbrother14.
local TIPSTER = "Ben"

return {
	version = "0.35.0", -- keep in step with the repo's VERSION file and the app's footer
	-- The VISE our plugins need: VISE_ABI_MINOR in the SDK they're built with (..\VISE\sdk\include\vise.h), and the first VISE
	-- release that has it. An older VISE refuses all three. Change both, and the README, when building with a newer SDK.
	vise_abi_minor = 8,
	vise_min = "0.7.0",

	-- The one-time lawyer's fee to form Sunshine Storage & Registry LLC.
	llc_fee = 25000,

	-- How many of your vehicles stay out in the world where you leave them, marked on the map, by kind: cars, bikes, boats,
	-- helicopters, planes. One more of a kind, and the one you've gone longest without using goes back to its space.
	-- At least 1 each: the game holds on to the last one you used of each kind, and puts a copy back if it's moved away.
	keep_out = { car = 2, bike = 1, water = 1, heli = 1, plane = 1 },

	-- Phone delivery: a registered vehicle brought to a road near you, repaired on the way.
	delivery = {
		eta_s = 4, -- seconds from the request until Sunshine looks for a spot (was 15; Scooter Bros is about as quick)
		base_fee = 20, per_mile = 30, -- dollars: Marv's guy, from wherever the car is to you
		repair_pct = 0.05, -- a wrecked car's repair costs this share of its registration fee; less damage, less
		min_m = 35, max_m = 110, -- how far from you it's left (metres), searched from near to far
		near_m = 150, -- out and this close: repaired (or replaced, if wrecked) where it stands instead of delivered
		at_lot_m = 120, -- a parked car isn't delivered when you're this close to its lot
		-- the map marker's style (JOAAT32): BLIP_STYLE_PERSONAL_VEHICLE, the game's own for your car (draws on 1.0.2.1)
		blip_style = 0xD5287ECC,
	},

	-- Map markers for the lots (blip styles, JOAAT32 of their names in the game's UI styles): yours, and ones for sale
	-- once the LLC is formed. nil hides that kind. BLIP_STYLE_GARAGE / BLIP_STYLE_PROPERTY; fallbacks known to draw:
	-- 0x1857A152 (blip_style_objective) and 1.
	blips = { owned = 0x138641C4, for_sale = 0xC601B611,
		-- the parent of our own lot styles (icon, colours, name): BLIP_STYLE_SAFEHOUSE 0xFA79D23F shows on the pause map
		-- (always, no filter). BLIP_STYLE_GARAGE 0x138641C4 would be filterable, but tried 2026-12-17 it stays
		-- short-range: radar and nearby destinations only, never the pause map.
		parent = 0xFA79D23F },

	-- The personal driver & mechanic Marv offers once you own a lot: free runs (delivery and repairs) each in-game day.
	driver = { name = "Rafi", price = 25000, free_per_day = 5 },

	-- Rafi's Garage (2026-12-19): Rafi works out of Euroform Automotive's back door and can part anything. Stop at the
	-- door in any car to look at parts on it; only a registered car (Sunshine's or the game's) keeps them. Prices below.
	-- The car is taken inside the shop (lit, dry) while you work, and put back at the door after. The dev tools' Put
	-- Rafi's bay here moves the door for testing (kept in the mod's storage) without editing this file.
	-- Inside the game's own shop didn't work (its script takes the car into its bay and opens the game's mod screen), so
	-- the car goes to the roof of the car park nearby; one longer than inside_max metres (a truck, a bus), a boat or an
	-- aircraft is worked on where it stands at the door instead.
	--   bay: the door { x, y, z, heading }; radius: metres from it that count; inside: where the car is worked on
	garage = { name = "Rafi's Garage", bay = { -1157.54, -89.45, 1.10, 3.17 }, radius = 6,
		inside = { -1080.22, -337.98, 28.68, 5.02 }, inside_max = 10.0,
		-- one this long (metres) or longer comes back lined up along the alley instead of facing out of the door, where it
		-- couldn't turn (spot marked in game by the user, 2026-12-22)
		long_exit = { -1159.68, -85.78, 2.15, 1.574 }, long_min = 7.2,
		-- Euroform's back door: a real roller door (the map's prop_am_door_roller_02a_4m5x4mxm5, 4.5 m wide), straight
		-- ahead of the bay. It rolls up as you come, and driving up to it takes you in (0.13.0, no button).
		door = { x = -1157.79, y = -93.91, z = 0.95, model = "prop_am_door_roller_02a_4m5x4mxm5" },
		-- Rafi's own price list (2026-12-19; the game's part prices aren't readable). A part costs its slot's base
		-- (the first `slots` entry whose word is in the slot's name, else `default`), times the car's class, plus
		-- `step` for each place further down the slot's list (fancier parts sit lower), and never more than `cap`.
		-- Going back to stock is free. Back to Factory Look is free and gives back everything spent on that car.
		prices = {
			cap = 10000, default = 750, step = 0.08, step_max = 1.6, repair = 300,
			tracker = 1500, -- Remove Tracker: out for good (near Rafi's it's only jammed)
			remove = 50, -- a panel taken off: doors, fenders, hood... (user, 2026-12-29: very cheap); putting it back is free
			scrap = 100, -- a dented panel, or one from a scrapyard
			plate_text = 500, -- Custom Plate: a text of your own, the same on any vehicle
			preset = 4000, standout = 6000, -- a whole preset build, and a named one (a standout), times the class
			-- Armor (only with armored_vehicles=yes): flat, no class and no cap. The game's shops don't sell it, and it's strong
			-- (user, 2026-12-22). body: levels 1 to 4.
			armor = { body = { 110000, 125000, 140000, 150000 }, tires = 150000, glass = 150000 },
			-- how worn a place looks, better or worse, and the paint under a cheap respray: flat, about what the game's shops take
			-- (user, 2026-12-25: bodywork $200, engine with exhaust $50, wheels $100, interior $100)
			wear = { ["Paintwork"] = 200, ["Body Panels"] = 200, ["Engine"] = 50, ["Exhaust"] = 50, ["Wheels"] = 100, ["Tires"] = 100, ["Interior"] = 100,
				["Restore Paint"] = 200 },
			-- pages with a price of their own, by their whole name: the words below would take a bumper's sticker for a bumper
			pages = {
				["Soft Top Fabric"] = 400, ["Vinyl Roof Fabric"] = 400, ["Canopy Fabric"] = 400, ["Roof Fabric Color"] = 350, ["Rims (Rear)"] = 1000, ["Rim Stickers"] = 100, ["Spoke Stickers"] = 100, ["Wheel Rim Stickers"] = 100, ["Tire Side Paint"] = 200, ["Missing Wheels"] = 100, ["Body Stickers"] = 200,
				["Rear Bumper Stickers"] = 100, ["Front Bumper Stickers"] = 100, ["Door Logos"] = 300, ["Graffiti"] = 200, ["Tailgate Stickers"] = 100, ["Mudflap Stickers"] = 100,
				["Truck Back Stickers 2"] = 200, ["Bullet Holes"] = 100, ["Livery Layer 2"] = 500, ["Small Stickers"] = 100, ["Sticker Pack 2"] = 200, ["Loose Seat Items"] = 100, ["Truck Bed Load"] = 100,
				["Livery (Front Bumper)"] = 200, ["Livery (Rear Bumper)"] = 200, ["Livery (Roof)"] = 200, ["Badge Delete"] = 50, ["Headrest Logos 1"] = 100, ["Headrest Logos 2"] = 100, ["Seat Back Stickers 1"] = 100, ["Seat Back Stickers 2"] = 100, ["Belt Print"] = 100, ["Signs"] = 200, ["Flag"] = 100, ["Horn"] = 200,
				["Siren Lights (Grille)"] = 600, ["Siren Lights (Front Bumper)"] = 600, ["Siren Lights (Rear Bumper)"] = 600, ["Siren Lights (Skirts)"] = 600,
			} :: { [string]: number },
			slots = {
				{ "wheel kits", 6000 }, -- (first: Prices.slot_base takes it for every kit)
				{ "body kit", 6000 },
				{ "factory rims", 500 }, -- how the color goes on a rim, not a rim
				{ "loose cargo", 100 }, -- junk, any load
				{ "handling", 2500 }, { "skid plate", 900 }, { "engine", 2500 }, { "turbo", 3000 }, { "transmission", 2000 },
				{ "ride height (", 750 }, { "ride height", 1500 }, -- one end, all four wheels
				{ "suspension", 1500 }, { "brake caliper", 400 }, { "brake", 1500 }, { "exhaust tip colo", 350 }, { "exhaust", 1000 },
				{ "material", 400 }, { "colo", 350 }, { "tint", 250 }, { "underglow", 400 }, { "bulb", 300 },
				{ "livery", 1500 }, { "wrap", 1500 }, { "paint", 800 }, { "plate", 150 },
				{ "trim", 500 }, { "rim", 2000 }, { "wheel", 2000 }, { "tire", 800 }, { "tyre", 800 },
				{ "bumper", 1800 }, { "splitter", 1500 }, { "skirt", 1500 }, { "diffuser", 1500 },
				{ "spoiler", 2000 }, { "wing", 2000 }, { "hood", 1800 }, { "canard", 900 }, { "scoop", 1200 },
				{ "roof", 1000 }, { "cage", 2500 }, { "mirror", 500 }, { "seat", 800 },
				{ "upholster", 800 }, { "shifter", 300 }, { "steering", 600 }, { "light", 600 }, { "fender", 900 },
			},
			-- the game's vehicle categories (real_garages_models), else 1
			class = {
				["Super"] = 2.0, ["Sports"] = 1.6, ["Sports Classics"] = 1.5, ["Muscle"] = 1.2,
				["Coupes & Sedans"] = 1.0, ["SUVs & Pickups"] = 1.1, ["Vans & Buses"] = 0.9,
				["Industrial & Utility"] = 1.0, ["Motorcycles & Bicycles"] = 0.6, ["Emergency & Military"] = 1.4,
				["Boats"] = 1.3, ["Planes"] = 2.0, ["Helicopters"] = 2.0,
			},
		} },

	-- Registration fees match the game's own (what its scanner quotes), 1:1. Mods don't change it: a stock and a
	-- fully modded Zorrusso both scan at $87,400 (2026-12-17). The game has no price we can read yet, so a fee comes
	-- from, in order:
	--   fees here: confirmed in game by us (by model name, or model key "0x..."); these win
	--   real_garages_fees.luau: every model matched on gta6bible.com/vehicles (tools/gen_fees.py), 125 of them
	--   category_fees: for a model with no known price; times off_books_x in the off_books categories
	-- Jason's own car in chapter 1: the game doesn't mark it as registered, so before the LLC the model is refused.
	story_cars = { ganado = true },
	fees = {
		zorrusso = 87400, -- scanned 2026-12-17, stock and modded
		cavalcade3 = 28250, -- Cavalcade XL
		xls = 16000,
		animus = 8650,
		montagne = 2650, -- scanned in game; the site has no plain Montagne (its Montagne XL is $3,400)
		emerus = 59900, -- the game's price; the site's list doesn't have it
		tempesta = 38750, -- scanned in game (the site says $38,749)
		furia = 66250, -- scanned in game, matches the site
	},
	-- Rafi's places at Wild Hog Point (user, 2026-12-27): the same shop for what can't come to town, more places, not a move. Each has its own
	-- name and map marker.
	--   spots: where you stop { x, y, z, heading }, how near counts (to the vehicle's middle), water: you float there, takes: only these kinds (heli, plane, boat, land),
	--     quiet: no new traffic while you're this near (a dirt track runs through it), rate: what he charges there, of his prices in town (user,
	--     2026-12-28: 20% less at home; the Dock and the Airstrip are the only place for theirs, so those are at the normal price)
	--   platform, shed: the game's own pieces, for show: name, x, y, the height of its bottom, turn in degrees (the platform placed in game by the
	--     user, the workshop's shelter and tools tried out with them: spikes/workshop/deco.luau); shed_middle: what you have to be near for those
	workshop = { middle = { -6935.5, 3305.0, 0.8 },
		spots = {
			{ name = "Rafi's Dock", at = { -6923.63, 3295.66, 0.55, 2.41 }, radius = 12, water = true, takes = { "boat", "land" } }, -- land: what floats and isn't a boat to the game
			{ name = "Rafi's Airstrip", at = { -7191.88, 3463.82, 6.41, 0.754 }, radius = 15, takes = { "plane", "heli" }, quiet = 200 },
			{ name = "Rafi's Workshop", at = { -7371.70, 3169.52, 4.94, 0.857 }, radius = 7, takes = { "land" }, rate = 0.8 }, -- beside the shelter
		},
		platform = {
			{ "prefab_am_pontoon_01", -6938.6870, 3301.4265, -1.2250, -131.211 },
			{ "prefab_am_pontoon_01", -6932.3818, 3308.6260, -1.2250, 48.789 },
			{ "prop_am_dock_mooring_02a", -6929.4937, 3293.4285, 0.8409, 48.789 },
			{ "prop_am_crane_dock_03a", -6935.0034, 3297.9612, 0.8408, 48.789 },
			{ "prop_am_generator_01a", -6936.3364, 3304.2849, 0.7413, -79.814 },
			{ "prop_am_tank_fuel_06a", -6926.0933, 3306.9031, 0.8422, -41.211 },
			{ "prop_am_marina_gaspump_01a", -6922.8887, 3300.8157, 0.8695, 48.789 },
			{ "prop_am_dock_mooring_06a", -6925.1987, 3298.5730, 0.8550, -131.211 },
		},
		shed_middle = { -7371.7, 3169.5, 4.9 },
		shed = {
			{ "prefab_miltary_style_shelter_001a", -7374.75, 3164.51, 5.10, 139.1 },
			{ "prop_am_tool_bench_01a", -7380.30, 3163.87, 5.34, 139.1 },
			{ "prop_am_shelf_tyres_02a", -7382.77, 3165.75, 5.26, 139.1 },
			{ "prop_am_tool_topchest_01b", -7378.14, 3161.94, 5.31, 139.1 },
			{ "prop_am_scrap_car_bumper_01e", -7379.42, 3161.53, 5.35, 49.1 },
			{ "prop_am_scrap_car_bonnet_01b", -7380.78, 3162.71, 5.37, 49.1 },
			{ "prop_am_scrap_car_door_01a", -7381.78, 3163.84, 5.33, 139.1 },
			{ "prop_am_scrap_car_engine_i6_01a", -7383.21, 3164.94, 5.28, 49.1 },
			{ "prop_am_chair_camping_01a", -7379.83, 3165.33, 5.30, 139.1 },
			{ "prop_am_engine_hoist_02a", -7380.42, 3167.55, 5.24, 119.1 },
			{ "prop_am_car_creeper_01a", -7377.62, 3165.13, 5.27, 84.1 },
			{ "prop_am_car_jack_02a", -7378.18, 3166.93, 5.26, 149.1 },
			{ "prop_am_compressor_01a", -7377.00, 3163.40, 5.25, 49.1 },
			{ "prop_am_oil_drain_tank_01a", -7375.73, 3164.41, 5.18, 109.1 },
			{ "prop_am_tank_welder_oxy_01a", -7382.03, 3167.36, 5.22, 49.1 },
			{ "prop_am_worklight_02a", -7373.70, 3164.77, 5.02, 182.1 },
			{ "prop_am_worklight_02a", -7380.73, 3170.86, 5.16, 95.1 },
			{ "prop_am_worklight_02a", -7366.16, 3171.34, 4.68, 280.1 },
			{ "prop_am_tool_generator_01a", -7373.81, 3163.42, 5.02, 49.1 },
			{ "prop_am_lighttower_02b", -7372.88, 3161.29, 4.90, 49.1 },
			{ "prop_am_rub_tyre_pile_03a", -7375.26, 3159.91, 5.06, 49.1 },
			{ "prop_am_barrel_pile_05a", -7374.60, 3162.51, 5.07, 64.1 },
		},
	},
	-- The median of the known fees in each category (2026-12-17); the last three are guesses.
	category_fees = {
		["Super"] = 66250,
		["Sports"] = 28300,
		["Sports Classics"] = 14600,
		["Muscle"] = 9900,
		["Coupes & Sedans"] = 7200,
		["SUVs & Pickups"] = 8150,
		["Off-Road"] = 4750,
		["Vans & Buses"] = 6750,
		["Motorcycles & Bicycles"] = 5400,
		["Industrial & Utility"] = 8000,
		["Police & Service"] = 15000,
		["Emergency & Military"] = 30000,
	},
	fee_unknown = 500, -- a custom vehicle, one that isn't the game's own: a nominal fee (user, 2026-12-31). Its maker's file can say another
	-- A vehicle with no known price in one of these categories is one the game itself won't register: it goes on
	-- the books Marv's way, for off_books_x times its category's fee. An unknown price in any other category is
	-- just an estimate (the site's price list is incomplete: the Emerus wasn't on it).
	off_books_x = 3,
	off_books = { ["Emergency & Military"] = true, ["Police & Service"] = true, ["Industrial & Utility"] = true },

	-- Boats: the state doesn't register them, so Marv documents them his way, priced by length like a marina does:
	-- per_foot dollars a foot (lengths in real_garages_boats.luau), rounded to $50, never under min_fee. unknown: a
	-- boat whose length the game won't give. A price in `fees` above wins.
	boats = { per_foot = 500, min_fee = 2500, unknown = 15000 },

	-- Scuba gear, offered as a boat is registered: the part that puts usable gear on deck, for each boat that has one, one without a
	-- lockbox to rob where there's a choice (docs/research/boat-gear.md). others: parts that bring it too, so it isn't sold twice;
	-- not the ones whose gear the files flag as C0213A93's is: that one isn't always there.
	scuba = {
		price = 1500,
		near_m = 60, -- how close you must be to a boat of yours to have it put on
		parts = {
			bombora = 0x16D76531,
			calder = 0xEE44D1E3,
			clarion = 0x2E12E63E,
			dibnah = 0x5D07DE0C,
			dinghy = 0x2249F1DB,
			fortune = 0x4C62F0A8,
			hemming = 0x6ED42DF3,
			lurepredator = 0xF6FC814A,
			marquis = 0x8D77E025,
			nepa = 0x125B2DAB,
			rhode = 0x7B9F883B,
			seaenchantress = 0xE226E309, -- not C0213A93: its usable gear isn't always there (in game, 2026-12-27)
			shasa = 0x998FBFE4,
			skivvy = 0xBD1A39B0,
			speeder700gt = 0x92E9EF26,
			squalo = 0x663A971A,
			tao = 0xD5FB47D8,
			torlan = 0xDA58C4A8,
			yakuruna = 0x4B907B2D,
		} :: { [string]: number },
		others = {
			[0x3970AD1B] = true, [0x8BF46C7B] = true, [0xEB7DC93A] = true,
			[0x07AE7C46] = true, [0x6D08E7FC] = true, [0x27C16F4A] = true, [0xAFEAB9F3] = true,
			[0x151A7914] = true,
		} :: { [number]: boolean },
	},

	-- Delivery by water: a boat is brought to open water near you, at least depth_m deep, with nothing within its
	-- own length; searched from min_m out to max_m.
	water_delivery = { min_m = 30, max_m = 220, depth_m = 1.5 },

	-- Aircraft: Sunshine documents them its own way like boats, priced by length (nose to tail, as the game gives
	-- it: real_garages_aircraft.luau, else measured when registered), per_foot dollars a foot, rounded to $50, never
	-- under min_fee. Kept at helipads (lots with kinds { "heli" }) and hangars ({ "plane", "heli" }). Never delivered.
	aircraft = {
		["Helicopters"] = { per_foot = 1000, min_fee = 10000, unknown = 40000 },
		["Planes"] = { per_foot = 750, min_fee = 10000, unknown = 40000 },
	},

	-- Armed aircraft: not by size. Marv charges what it's worth, by what it's armed with: a flat fee per class, over
	-- every other price. models: which aircraft are which class (by model name). The game also says whether the
	-- aircraft you're registering has weapons (VEHICLE::DOES_VEHICLE_HAVE_WEAPONS): an armed one missing here is
	-- charged as `unlisted`. Marv writes the first time you register each class (real_garages_messages).
	armed = {
		classes = {
			fighter = { label = "Fighter jet", fee = 2000000 }, -- cannon and missiles
			attack = { label = "Attack helicopter", fee = 1000000 }, -- rockets or missiles
			gunship = { label = "Armed helicopter", fee = 500000 }, -- mounted guns only
		},
		-- By model, whatever it carries. Crake and Police Maverick carry nothing (checked in game).
		models = {
			lazer = "fighter", -- P-996 LAZER
		},
		-- Only when the game says this one is armed: passenger Valkyries exist and go by size (user, 2026-12-27; before, any was $1,000,000)
		if_armed = { valkyrie = "attack" },
		-- The slots guns sit in: Turret, and one without a name. Not sold as loose parts on an aircraft, nor is a searchlight: only
		-- whole builds bring them.
		slots = { [0xF77D2A3E] = true, [0x9A9019BC] = true },
		light = 0xA3F3538A, -- a searchlight, which the game counts as a weapon (2026-12-27): alone it doesn't make an aircraft armed
		-- Presets with a part in one of those slots, from the game's files (checked against the game on all 23 of the Buzzard's).
		builds = {
			-- Buzzard
			[0x063B3046] = true, [0xD7E55393] = true, [0xE9B1F72C] = true, [0x6D4AFE64] = true, [0x4010A3F0] = true,
			[0x109AC505] = true, [0x2395EAFB] = true, [0xFB5578D8] = true, [0xE1681937] = true, [0xA9D7B3AF] = true,
			[0x3533F849] = true, [0x6A516283] = true, [0x58913F03] = true, [0xEDACB07B] = true, [0xA462D816] = true,
			-- Valkyrie
			[0x84F55045] = true, [0x249FA678] = true, [0x12D602E5] = true, [0xFCCBDBF7] = true, [0xBEFF265B] = true,
			[0xBED86654] = true, [0x539E3B95] = true,
			-- Sea Sparrow
			[0xEF78C8C6] = true,
		},
		-- Aircraft presets with a searchlight and no guns, from the same files. No extra charge, but once on it doesn't come off either.
		lit = {
			[0x640B6A8B] = true, [0xE51CBAFC] = true, [0x8F3F8F43] = true, [0x5630C72C] = true, -- Buzzard
			[0x47CBC251] = true, [0xC75912B4] = true, [0xB5459413] = true, [0x5EF8F509] = true, -- Cargobob
			[0xFE2FBD2C] = true, [0x6C9538C4] = true, [0x91367D67] = true, [0x5582EBC7] = true, -- Police Maverick
			[0x63E99EB6] = true, [0x0DB71D5F] = true, [0x34980C21] = true, [0x7501AC20] = true, -- Volatus
			[0x780CCCC7] = true, -- Maverick
			[0x330E8248] = true, -- DZY 200
		},
		unlisted = "gunship", -- armed (the game says so) but not in the list above
		-- Never armed, whatever the game says: it counts the Duster's crop sprayer (user, 2026-12-23). The 300-H is its twin.
		never = { duster = true, duster2 = true },
	},

	refused = {
		["Trailers & Trains"] = "Sunshine doesn't register trailers or trains.",
		custom = "Marv: whoever built this one doesn't want it registered.", -- (register=no in a custom vehicle's file)
	},

	-- Land vehicles by size (user, 2026-12-29: a crane went on a space for one car): up to this long, wide and tall in metres, by the game's
	-- own dimensions, is standard, then large, then oversize; anything bigger is a giant (the Dump and the CR5013 crane). models: the ones placed by hand, by model name.
	-- Every space was measured in game with real_garages_roomlab. Gellhorn's doors are about 4 m high.
	vehicle_sizes = {
		{ 7.1, 3.0, 2.5 },
		{ 8.6, 3.6, 4.0 },
		{ 13.5, 4.6, 4.8 },
		models = { mule = 2, forklift = 1, telehandler = 3 },
	},

	-- Lots. A slot is { x, y, z, heading }. Keep slots at least 3.5 m apart: a parked car is found by its slot.
	-- radius: how close to the lot's first slot (or its marker) you have to be to register a car there.
	-- area (optional): the neighbourhood the app shows under the name, as the game's map names it.
	-- blurb (optional): one line for the listing.
	-- kinds: what it takes: { "land" } for a lot, { "water" } for a marina (slips: z is the water's surface; boats
	-- are placed on the water there), { "heli" } for a helipad, { "plane", "heli" } for a hangar.
	-- max_len_m (optional): the longest boat or aircraft its spaces take.
	-- space_names (optional): what each space is called in the app, in slot order (else Space 1, 2, ...).
	-- size (optional, land vehicles): the biggest its spaces take, 1 standard (the default), 2 large, 3 oversize; a space's own in slot_info.
	-- marker (optional): { x, y, z } where the lot is: its map marker, distances, and the middle of `radius`
	-- (else the marker is the middle of its spaces and the radius counts from its first space).
	-- starter: Marv gives it with his first text (real_garages_messages); it's never listed or sold.
	lots = {
		{
			id = "noveltease",
			name = "Vice Noveltease",
			area = "Decor District, Vice City", -- NE 17th Street
			blurb = "Foreclosed storefront. Two spaces out front, no questions asked.",
			price = 40000,
			kinds = { "land" },
			radius = 60,
			slots = {
				-- the front of the foreclosed Vice Noveltease, marked in game 2026-12-17
				{ -203.78, 2027.44, 2.29, 0.01 },
				{ -205.18, 2036.50, 2.34, 1.59 }, -- 1.5 m ahead of the mark: its tail was in the wall (2026-12-29)
			},
		},
		{
			id = "chips",
			name = "Chip's Back Lot",
			area = "Key Lento",
			blurb = "The yard behind Chip's Body Shop, between the spare parts. Chip rents it cheap and doesn't ask.",
			price = 30000,
			kinds = { "land" },
			radius = 60,
			slots = {
				-- behind Chip's Body Shop (a working Pay 'n' Spray), by the spare parts; marked in game 2026-12-17
				{ -2503.64, -6046.41, 4.41, 4.22 },
			},
		},
		{
			id = "tenth",
			name = "10th Avenue Lot",
			area = "La Perle, Vice City", -- NW 10th Ave
			blurb = "Abandoned lot, room for three behind the neighbours' rides, cheap for a reason: the house across "
				.. "the street belongs to a gang. Lock your doors, and mind the trash on the way out.",
			price = 30000, -- $10,000 a space: the cheapest per space, for the neighbours
			kinds = { "land" },
			radius = 60,
			slots = {
				-- moved behind the gang hangout's three cars (marked in game 2026-12-17): the first spaces were where the
				-- hangout parks its own, so its cars turned up on top of ours. A tight way out, past the trash.
				{ -751.09, 1663.31, 4.36, 0.94 }, -- moved again, where the Bandito sat best
				{ -763.24, 1665.22, 5.00, 0.27 },
				{ -755.34, 1675.09, 4.95, 2.13 },
			},
		},
		{
			id = "oceanbeach",
			name = "Ocean Beach Parking, Level 2",
			area = "Ocean Beach, Vice City", -- 7777 Ocean Beach, a parking garage
			blurb = "A whole row on the second floor, next to where the Ocean Beach street racers meet. Gated, "
				.. "covered, and the best-looking cars in Vice City parked next to yours.",
			price = 300000, -- $50,000 a space: the premium one
			kinds = { "land" },
			radius = 60,
			slots = {
				-- the second floor, marked in game 2026-12-17, then squared up: two side by side, facing the same way,
				-- and four nose to tail in a straight row, evenly spaced, facing along it
				{ 1417.27, 1353.97, 6.79, 3.26 }, -- moved off the pillar (2026-12-17)
				{ 1413.59, 1353.85, 6.79, 3.26 },
				{ 1424.09, 1349.97, 6.80, 1.68 },
				{ 1433.20, 1350.94, 6.80, 1.68 },
				{ 1442.32, 1351.90, 6.79, 1.68 },
				{ 1451.43, 1352.87, 6.79, 1.68 },
			},
		},
		{
			id = "peacock2",
			name = "Peacock Bay, Pier 2",
			area = "Peacock Bay",
			blurb = "Slips 33 and 34, the last two at the very end of a very long pier. Nobody wants the walk, so "
				.. "nobody asks who's renting them.",
			price = 20000, -- $10,000 a slip: cheap for the walk
			kinds = { "water" },
			radius = 60,
			max_len_m = 19, -- stern to stern, 21 m apart: up to 62 ft
			-- where the marina is: its map marker, and the middle of where you can register (marked on the pier
			-- by the slips, 2026-12-18)
			marker = { -928.72, -2478.26, 2.54 },
			-- the pier's gate, where you walk on (marked in game 2026-12-18): where the app's Set GPS sends you
			entrance = { -1076.94, -2230.56, 2.57, 3.61 },
			entrance_note = "Slips 33-34: far end of the pier.", -- the notice at the gate, 40 characters at most
			space_names = { "Slip 33", "Slip 34" },
			slots = {
				-- marked from a boat in each slip 2026-12-18; z is the water (0.30 m there)
				{ -932.07, -2488.49, 0.30, 2.11 }, -- Slip 33
				{ -914.42, -2476.68, 0.30, 5.26 }, -- Slip 34
			},
		},
		{
			id = "manatee3",
			name = "Manatee Harbor Marina, Pier 3",
			area = "Penmarch Isle",
			blurb = "Slip 1, alone at the end of Pier 3, with deep water and room for anything that floats. The "
				.. "harbormaster calls it the Admiral's Berth and charges like it.",
			price = 100000, -- one slip, but it takes the biggest boat in the game
			kinds = { "water" },
			radius = 60,
			-- no max_len_m: 90 m of open water along the slip (checked 2026-12-18), the 61 m Flatdeck fits
			marker = { 834.00, 1757.35, 0.84 }, -- marked at the slip 2026-12-18
			space_names = { "Slip 1" },
			slots = {
				-- the mark moved 6 m off the pier (which runs 4 m to its left): a 16 m wide hull clears the pier by 2 m
				{ 828.36, 1755.30, 0.30, 3.49 }, -- Slip 1
			},
		},
		{
			id = "southpoint",
			name = "Southpoint Airfield",
			area = "Mariana County",
			blurb = "An old government strip, fenced off and left to the weeds. Whatever they tested out here, "
				.. "nobody comes sniffing around anymore, and nobody asks what's parked on the apron or the pad.",
			price = 350000, -- a plane stand and a helipad: the only Sunshine property a plane can use
			kinds = { "plane", "heli" },
			radius = 100, -- an airfield: register anywhere near the stand
			space_names = { "Stand 1", "Helipad" },
			spaces_text = "1 Aircraft Stand (up to 72 ft) · 1 Helipad",
			slot_info = {
				-- the Nimbus (21.6 m) fits, and that's the limit (tried in game 2026-12-19); the jets don't
				{ kinds = { "plane", "heli" }, max_len_m = 22 },
				-- helicopters only; marked with a Cargobob, the biggest, so no limit
				{ kinds = { "heli" } },
			},
			slots = {
				-- marked in game 2026-12-19
				{ -2789.46, -4263.93, 3.02, 3.73 }, -- Stand 1
				{ -2776.73, -4209.84, 3.41, 3.14 }, -- Helipad
			},
		},
		{
			id = "house",
			name = "Jason's Place",
			area = "Key Lento",
			blurb = "The spot beside the house. It isn't on any lease, and Marv would know.",
			price = 0,
			starter = true,
			hide_inside_m = 60, -- no marker while you're indoors this close to it: it floats on the screen all the time you're in the house (user, 2026-12-30)
			kinds = { "land" },
			radius = 60,
			slots = {
				-- clear of where the game keeps Jason's own car; from the car the user parked there, 2026-12-23
				{ -2344.71, -5544.48, 2.30, 4.51 },
			},
		},
		{
			id = "gellhorn",
			name = "Gellhorn Raceway Paddock",
			area = "Port Gellhorn",
			blurb = "The whole paddock, twenty-two bays in one long row, right by the track. Marv heard about it from " .. TIPSTER
				.. ". The raceway needed cash, and nobody asked why.",
			-- told: Marv's own words for a new listing, in place of the usual ones; one bubble (240 characters)
			told = "Got a tip from " .. TIPSTER .. ": {lot} is for sale, all twenty-two bays. The raceway needs cash. I didn't ask why, and neither did "
				.. TIPSTER .. ". That's manners. Details are in the app.",
			price = 550000, -- $25,000 a space (user, 2026-12-25)
			kinds = { "land" },
			size = 2,
			-- standard: these bays have less room (measured 2026-12-29)
			slot_info = {
				{}, { size = 1 }, { size = 1 }, { size = 1 }, {}, {}, {}, {}, {}, { size = 1 }, {},
				{}, {}, {}, {}, {}, {}, {}, {}, {}, {}, { size = 1 },
			},
			-- the row is 241 m long: register anywhere along it, counted from its middle
			radius = 135,
			marker = { -6763.46, 2235.68, 18.61 },
			slots = {
				-- marked in game from a parked car 2026-12-25 (idea: GitHub issue 8), then squared up: one straight row on an even 8.04 m
				-- step, square to it; the steps without a space have stairs and the like. No mark moved more than 0.8 m.
				{ -6686.32, 2328.46, 18.61, 0.88 },
				{ -6691.46, 2322.28, 18.61, 0.88 },
				{ -6696.60, 2316.09, 18.61, 0.88 },
				{ -6701.75, 2309.91, 18.61, 0.88 },
				{ -6712.03, 2297.54, 18.61, 0.88 },
				{ -6717.17, 2291.35, 18.61, 0.88 },
				{ -6727.46, 2278.98, 18.61, 0.88 },
				{ -6732.60, 2272.80, 18.61, 0.88 },
				{ -6742.89, 2260.43, 18.61, 0.88 },
				{ -6748.03, 2254.24, 18.61, 0.88 },
				{ -6753.17, 2248.05, 18.61, 0.88 },
				{ -6773.74, 2223.31, 18.61, 0.88 },
				{ -6778.89, 2217.13, 18.61, 0.88 },
				{ -6784.03, 2210.94, 18.61, 0.88 },
				{ -6794.31, 2198.57, 18.61, 0.88 },
				{ -6799.46, 2192.39, 18.61, 0.88 },
				{ -6809.74, 2180.02, 18.61, 0.88 },
				{ -6814.89, 2173.83, 18.61, 0.88 },
				{ -6825.17, 2161.46, 18.61, 0.88 },
				{ -6830.31, 2155.27, 18.61, 0.88 },
				{ -6835.46, 2149.09, 18.61, 0.88 },
				{ -6840.60, 2142.90, 18.61, 0.88 },
			},
		},		{
			id = "capri",
			name = "Old Monarch Warehouse", -- the worn sign on it: "Monarch Fiber ..."
			area = "Sweetbay Road, Capri",
			blurb = "Five spaces outside the old Monarch Fiber building, which nobody will rent. People say it's haunted, and that you hear things at night. "
				.. "Marv says haunted is cheap, and ghosts don't drive.",
			told = "Another one from " .. TIPSTER .. ": {lot}. Five spaces, and nobody will rent the building because they say it's haunted. "
				.. "Haunted is cheap, and ghosts don't drive. Details are in the app.",
			price = 75000, -- $15,000 a space
			kinds = { "land" },
			radius = 60,
			slots = {
				-- marked in game from a parked car 2026-12-26 (idea: GitHub issue 8), then squared up: side by side, all as far forward as the
				-- fifth, since a sign and poles stand behind the second; all 0.6 m further 2026-12-29, a Sandking still hit them
				{ -6651.84, 478.07, 10.57, 4.59 },
				{ -6651.42, 481.54, 10.62, 4.59 },
				{ -6650.99, 485.01, 10.66, 4.59 },
				{ -6650.56, 488.49, 10.72, 4.59 },
				{ -6650.13, 491.96, 10.79, 4.59 },
			},
		},
		{
			id = "kalaga",
			name = "Kalaga Backwoods Camp",
			area = "Mount Kalaga National Park, Lummox County",
			blurb = "Four spots up in the hills, all dirt and some of it rough. Made for trucks, hunters and off-roaders. "
				.. "Leave the sports car in the city, Marv isn't paying for the tow.",
			price = 60000, -- $15,000 a space
			kinds = { "land" },
			size = 2, -- it's sold as the place for trucks
			radius = 60,
			slots = {
				-- marked in game from a parked truck 2026-12-26; left as marked: rough ground, each on its own spot
				{ -2819.49, 7394.70, 70.82, 5.32 },
				{ -2813.60, 7403.83, 71.36, 0.84 },
				{ -2792.28, 7395.05, 69.61, 5.49 },
				{ -2788.13, 7361.76, 69.49, 4.53 },
			},
		},
		{
			id = "easttower",
			name = "Pegassi Residences East Tower",
			area = "Tequesta Retreat, Vice City",
			blurb = "Three spots in the middle of the valet circle, right at the front door. The bricks might be for walking, but nobody's ever "
				.. "seen anyone do it. Park like you own the building.",
			price = 300000, -- $100,000 a space (user, 2026-12-26)
			kinds = { "land" },
			after_story = true, -- hidden everywhere until the story is over (Live.lot_open)
			radius = 60,
			slots = {
				-- marked in game from a parked car 2026-12-26, in the user's order; left as marked, along the circle
				{ -74.29, -954.41, 9.74, 1.86 },
				{ -64.74, -953.18, 9.72, 1.49 },
				{ -54.12, -956.66, 9.73, 1.06 },
			},
		},
		{
			id = "dinogolf",
			name = "Dino Golf",
			area = "Frogswater",
			blurb = "Eighteen holes and a herd of dinosaurs nobody got quite right, closed since the owner was indicted for investment fraud. "
				.. "Eleven spaces, and the old driving range makes a fine helipad. Marv says skip the evenings.",
			told = "{lot}. Mini golf with dinosaurs, till the feds came for the owner. Investment fraud. Eleven spaces, and you can land a "
				.. "helicopter on the old driving range. It's cheap, and the dinosaurs stay.",
			price = 160000, -- $10,000 a space, $50,000 the helipad: far out and run down (user, 2026-12-29)
			kinds = { "land", "heli" },
			size = 2,
			-- the helipad is 94 m from the middle of the car spaces: register at either
			radius = 110,
			marker = { -4493.00, 3817.00, 20.60 },
			space_names = { "Space 1", "Space 2", "Space 3", "Space 4", "Space 5", "Space 6", "Space 7", "Space 8", "Space 9", "Space 10",
				"Space 11", "Helipad" },
			spaces_text = "11 Parking Spaces · 1 Helipad",
			slot_info = {
				{ kinds = { "land" } }, { kinds = { "land" } }, { kinds = { "land" } }, { kinds = { "land" } }, { kinds = { "land" } },
				{ kinds = { "land" } }, { kinds = { "land" }, size = 1 }, { kinds = { "land" } }, { kinds = { "land" } }, { kinds = { "land" } },
				{ kinds = { "land" } },
				-- marked with a Cargobob, the biggest, so no limit
				{ kinds = { "heli" } },
			},
			slots = {
				-- marked in game from parked vehicles 2026-12-29, then squared up: the angled row on an even 5.46 m step (no mark moved
				-- more than 1 m), the row of three on 6.48 m; the two by the garage only turned the same way. Then moved for
				-- large vehicles, by what roomlab measured: that row 1 m ahead and 0.75 m left, the eighth 0.5 m ahead, the row of three 1.5 m ahead
				{ -4509.73, 3825.22, 20.36, 2.35 },
				{ -4504.27, 3825.00, 20.39, 2.35 },
				{ -4498.82, 3824.78, 20.57, 2.35 },
				{ -4493.36, 3824.55, 20.58, 2.35 },
				{ -4487.91, 3824.33, 20.62, 2.35 },
				{ -4482.45, 3824.11, 20.89, 2.35 },
				{ -4470.92, 3817.68, 20.95, 1.92 }, -- under something: the ground search from above finds that, 3.5 m up
				{ -4475.98, 3809.30, 20.99, 1.92 },
				{ -4493.68, 3809.53, 20.64, 0.02 },
				{ -4500.16, 3809.39, 20.63, 0.02 },
				{ -4506.64, 3809.25, 20.33, 0.02 },
				{ -4404.92, 3849.53, 20.43, 2.91 }, -- Helipad
			},
		},
		{
			id = "caladium",
			name = "Caladium Farm",
			area = "Leonard County",
			blurb = "A truck lot on a private road off SR-120, out in the caladium fields. The trucks all say Southern Charm, nobody can say what the pumps are for, "
				.. "and the office is a shack on wheels. Eight spaces for whatever fits nowhere else: buses, semis, even a dump truck. "
				.. "Marv says be polite to the neighbors.",
			told = "{lot}. A truck lot out in the caladium fields, for whatever fits nowhere else. Buses, semis, a dump truck. "
				.. "Nobody knows what the pumps are for. The neighbors ride motorcycles and keep odd hours. Wave, keep walking.",
			price = 180000, -- $22,500 a space: far out, but nothing else takes these
			size = 3,
			-- 59 m from the marker to the last space: register anywhere in the yard
			radius = 70,
			marker = { -1018.00, 3645.00, 39.50 }, -- clear of the spaces
			slot_info = { { size = 4 }, { size = 4 }, {}, {}, {}, {}, {}, {} },
			slots = {
				-- marked in game from parked vehicles 2026-12-29, then moved by a map of the yard from above (roomlab's MAP): the first two, for the
				-- giants, into the middle between what's on both sides (6.6 m and 3.2 m to the driver's left) and 8.5 m back, on the
				-- line of the water tanks (user), the row of three 1 m ahead, its
				-- last 2.3 m to the right and the middle one 0.5 m to the left, off the pumps, the seventh 1.5 m off the tank's wall
				{ -1032.75, 3640.00, 39.58, 3.15 },
				{ -1064.00, 3640.00, 39.52, 3.16 },
				{ -1070.30, 3662.74, 39.56, 3.14 },
				{ -1057.10, 3662.75, 39.49, 3.14 },
				{ -1051.50, 3662.36, 39.59, 3.14 },
				{ -1020.11, 3659.93, 39.50, 2.20 },
				{ -1006.00, 3643.38, 39.57, 6.19 },
				{ -987.59, 3594.62, 39.30, 1.56 },
			},
		},

	},
}
