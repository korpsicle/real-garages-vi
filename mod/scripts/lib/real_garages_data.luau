-- Real Garages VI: everything a player or a modder might want to tune. Editing this file reloads the mod in game.
-- Money is in dollars, positions in the game's metres (the app shows feet and miles), headings in radians (what
-- ENTITY::GET_ENTITY_HEADING returns on 1.0.2.1).

return {
	version = "0.20.0-beta.4", -- keep in step with the repo's VERSION file and the app's footer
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
			plate_text = 500, -- Custom Plate: a text of your own, the same on any vehicle
			preset = 4000, standout = 6000, -- a whole preset build, and a named one (a standout), times the class
			-- Armor (only with armored_vehicles=yes): flat, no class and no cap. The game's shops don't sell it, and it's strong
			-- (user, 2026-12-22). body: levels 1 to 4.
			armor = { body = { 110000, 125000, 140000, 150000 }, tires = 150000, glass = 150000 },
			-- how worn a place looks, better or worse, and the paint under a cheap respray: flat, about what the game's shops take
			-- (user, 2026-12-25: bodywork $200, engine with exhaust $50, wheels $100, interior $100)
			wear = { ["Paintwork"] = 200, ["Body Panels"] = 200, ["Engine"] = 50, ["Exhaust"] = 50, ["Wheels"] = 100, ["Tires"] = 100, ["Interior"] = 100,
				["Restore Paint"] = 200 },
			slots = {
				{ "factory rims", 500 }, -- how the color goes on a rim, not a rim
				{ "race prep", 6000 }, { "handling", 2500 }, { "skid plate", 900 }, { "engine", 2500 }, { "turbo", 3000 }, { "transmission", 2000 },
				{ "suspension", 1500 }, { "brake caliper", 400 }, { "brake", 1500 }, { "exhaust tip colo", 350 }, { "exhaust", 1000 },
				{ "material", 400 }, { "colo", 350 }, { "tint", 250 }, { "underglow", 400 }, { "bulb", 300 },
				{ "livery", 1500 }, { "wrap", 1500 }, { "paint", 800 }, { "plate", 150 },
				{ "rim", 2000 }, { "wheel", 2000 }, { "tire", 800 }, { "tyre", 800 },
				{ "bumper", 1800 }, { "splitter", 1500 }, { "skirt", 1500 }, { "diffuser", 1500 },
				{ "spoiler", 2000 }, { "wing", 2000 }, { "hood", 1800 }, { "canard", 900 }, { "scoop", 1200 },
				{ "roof", 1000 }, { "cage", 2500 }, { "mirror", 500 }, { "trim", 500 }, { "seat", 800 },
				{ "upholster", 800 }, { "shifter", 300 }, { "steering", 600 }, { "light", 600 },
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
	fee_unknown = 15000, -- a model missing from the models list
	-- A vehicle with no known price in one of these categories is one the game itself won't register: it goes on
	-- the books Marv's way, for off_books_x times its category's fee. An unknown price in any other category is
	-- just an estimate (the site's price list is incomplete: the Emerus wasn't on it).
	off_books_x = 3,
	off_books = { ["Emergency & Military"] = true, ["Police & Service"] = true, ["Industrial & Utility"] = true },

	-- Boats: the state doesn't register them, so Marv documents them his way, priced by length like a marina does:
	-- per_foot dollars a foot (lengths in real_garages_boats.luau), rounded to $50, never under min_fee. unknown: a
	-- boat whose length the game won't give. A price in `fees` above wins.
	boats = { per_foot = 500, min_fee = 2500, unknown = 15000 },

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
		-- By model, not loadout: a Valkyrie comes with missiles or miniguns (a dozen-odd versions, like trim presets),
		-- and a Valkyrie is a Valkyrie (the user, 2026-12-19). The Buzzard isn't listed: plain ones exist, so the
		-- game's armed check decides (armed: `unlisted`). Crake and Police Maverick carry nothing (checked in game).
		models = {
			lazer = "fighter", -- P-996 LAZER
			valkyrie = "attack", -- Valkyrie
		},
		unlisted = "gunship", -- armed (the game says so) but not in the list above
		-- Never armed, whatever the game says: it counts the Duster's crop sprayer (user, 2026-12-23). The 300-H is its twin.
		never = { duster = true, duster2 = true },
	},

	refused = {
		["Trailers & Trains"] = "Sunshine doesn't register trailers or trains.",
	},

	-- Lots. A slot is { x, y, z, heading }. Keep slots at least 3.5 m apart: a parked car is found by its slot.
	-- radius: how close to the lot's first slot you have to be to register a car there.
	-- area (optional): the neighbourhood the app shows under the name, as the game's map names it.
	-- blurb (optional): one line for the listing.
	-- kinds: what it takes: { "land" } for a lot, { "water" } for a marina (slips: z is the water's surface; boats
	-- are placed on the water there), { "heli" } for a helipad, { "plane", "heli" } for a hangar.
	-- max_len_m (optional): the longest boat or aircraft its spaces take.
	-- space_names (optional): what each space is called in the app, in slot order (else Space 1, 2, ...).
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
				{ -203.68, 2036.53, 2.34, 1.59 },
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
			kinds = { "land" },
			radius = 60,
			slots = {
				-- clear of where the game keeps Jason's own car; from the car the user parked there, 2026-12-23
				{ -2344.71, -5544.48, 2.30, 4.51 },
			},
		},
	},
}
