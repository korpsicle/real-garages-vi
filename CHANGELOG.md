# Changes

What a player would notice, newest first.

- **0.35.0:** custom vehicles: register the ones other people made, and keep them like any other. Copy the `plugins` folder too: `rgvi-loadout.asi` changed. You can go back to any version from 0.30.0 on.
  - **Custom vehicles.** A vehicle that isn't the game's own can be registered with Marv for $500 and gets a space, deliveries and a page in the app. Rafi repairs it, takes its tracker out and registers it, but doesn't sell parts for it yet.
  - **For vehicle makers:** one small file gives a vehicle its name, category, picture and fee, and can turn its trunk's Loadout off or hide what's in the trunk, for race cars and the like. How: [custom-vehicles/README.md](https://github.com/korpsicle/real-garages-vi/blob/main/custom-vehicles/README.md).
  - If a custom vehicle's own mod is gone, the save still loads and its space stays empty. Deliveries and moves are refused without a charge until the mod is back.
  - Fixed: Chinese in Rafi's menu turned into sliced, jumping characters after a few pages.
- **0.34.0:** Rafi's menu overhauled, so it's far easier to browse, a Livery Studio with about 5 million combinations, and about 100 new pages of parts. From 0.30.3, copying the `scripts` folder is enough. You can go back to any version from 0.30.0 on.
  - **Livery Studio,** on the paint shop's first page: pick a design, then go through its styles, colors and finishes on the vehicle. About 5 million combinations; the game's own shops have 600,000 at the very most. Every wrap is there too, by finish and color.
  - **Rear rims of their own**, for a different look front and back, with rim stickers and lettering on the tires' tread.
  - **Stickers, signs and door logos**: on the body, bumpers, tailgate, mudflaps and doors, wherever the vehicle takes them. They come off again too.
  - **Things on the seats**, logos on the headrests, more lights, police lights in the grille and bumpers, exhaust sounds and pops, and what was left of the small stuff: flags, radars, horns, badges off.
  - **Door handles and badges in their own material**, under Body: plastic, chrome, gold, carbon and more, apart from the rest of the trim. Two-Tone and Accent can go on them too.
  - **Colors for soft tops, vinyl roofs and boat canopies**, and the fourth and fifth paint of boats, aircraft and trucks.
  - **Wheels & Tires in sections:** Rims, Tires, Size & Stance and Brakes, with the rims split up as the game's shops do it and tires by brand and style. Wheel sizes can go back to stock.
  - **Performance from weakest to strongest**, with the game's builds by name. Wheel Kits and Full Kits are on top and marked, as they replace other parts; a full kit costs about what a wheel kit does.
  - **Colors have their names**, many with a square of the color: tints, stitching, interiors, seats, trim, ropes, tire sides, light bulbs and 1,100 liveries.
  - **Materials in one place:** what each panel is made of is in the paint shop, with Trim, which is a lot cheaper. Fender pages say which side they change.
  - **Clearer Body and Armor pages:** scrapyard parts have that name and cost $100, armor says how much less damage the body takes, and what did nothing is gone.
  - **The radio stays as it was** through a visit to Rafi's: same station, same song, and off stays off.
  - **Sunshine in Simplified Chinese**, by [@MrHuangJser](https://github.com/MrHuangJser): the app, Marv, Rafi and his garage follow the game's language, or pick it in the app's Settings.
  - Fixed: a roof, spoiler or other panel in carbon or another material came back painted after a load, a delivery or a repair.
- **0.30.3:** a fix for players who installed VISE with VIper's mod manager. (There was no 0.30.2.) Copy the `plugins` folder too: three plugins are new.
  - **The Sunshine app shows up with VIper.** VIper turns on a VISE setting (`enable_plugin_watch`) that kept the mod from finding its phone app, your `real-garages-vi.ini` and the folder for vehicle pictures.
  - Updating the mod while the game runs, as VIper can do, no longer risks a crash or a frozen Sunshine app.
  - The marker on Jason's Place no longer floats on the screen while you're in the house.
- **0.30.1:** Sunshine in French and Spanish. From 0.30.0, copying the `scripts` folder is enough.
  - **French and Spanish.** The app, Marv's texts, Rafi and his garage follow the game's language. The app's Settings has a Language choice if you want another one than the game's.
- **0.30.0:** back up your saves first: once you've saved with it, that save can't go back to 0.2x.
  - **The app is made for big collections.** Home shows what's out and your lots side by side; All Vehicles sorts the rest by lot, name, type or newest.
  - **Pictures of your vehicles** in the app: the game's own, one for each model. Copy the `plugins` folder too: `rgvi-pictures.asi` is new.
  - **Move a vehicle to another space or lot** from its page in the app: free on the same lot, else the price of a delivery or one of Rafi's free runs. Parking it somewhere else never changes its lot.
  - When VISE can't reach your story saves, the app says so and what to do, instead of asking you to load a save.
  - **Dino Golf,** a new lot: an abandoned mini golf course in Frogswater with eleven parking spaces, and a helipad on the old driving range, $160,000.
  - **Caladium Farm,** a new lot in Leonard County for whatever fits nowhere else: eight spaces for buses, semis, the tank and the like, two of them big enough for a Dump or a crane, $180,000.
  - **Spaces have sizes now:** standard, large, oversize or giant. Trucks, ambulances and the like need a large space (Gellhorn, Kalaga or Dino Golf), anything bigger goes to Caladium Farm. What you've already parked keeps its space.
  - **See a lot before you buy it:** every lot has its picture in the app.
  - **Take it apart at Rafi's:** doors, front fenders, hood, trunk, bumpers and grille come off for $50 each, on most cars. Putting them back is free.
  - **Ratted out:** dented hoods, bumpers, trunks and fenders, and mismatched scrapyard doors and fenders, $100 each. Work machines get rust and wear.
  - **Widebody kits:** the Elegy (1990) and the Comet (1988) get theirs on a page of its own under Body. Nine pickups and classics get fenders of their own.
  - **Two-Tone on more panels:** doors, front fenders, trunk, side skirts and the whole body shell, in a second or third paint, or in carbon fiber.
- **0.25.1:** two fixes; update before you give up any vehicles. You can go back to any version from 0.20.0 on, but the older ones still have both bugs.
  - Fixed: with a big collection, giving up vehicles could cost others their saved paint and parts, for good.
  - Fixed: pressing Back quickly in the Sunshine app could leave it blank.
- **0.25.0:** suit up and ride. Copy the `plugins` folder too. You can go back to any version from 0.20.0 on.
  - **The full Loadout on motorcycles.** Change clothes at the back of your Sunshine motorcycle, not only guns.
  - **Every standout has its name at Rafi's.** 85 more, from the Bloodless Jugular to the Holdout Sungrazer, were listed as plain presets. They're at the top of the Presets page now, at a standout's price, and Sunshine knows one when you bring it in.
  - **Characters' own cars have their names too,** below the standouts and at a plain preset's price.
  - **Deliveries come to better places.** Sunshine picks the spot the way the game's own delivery app does: a parking space near you first, the side of the road after that.
- **0.24.0:** what's in the trunk stays in the trunk. Copy the `plugins` folder too. You can go back to any version from 0.20.0 on; older ones don't put loot back, but it's kept in your save.
  - **Loot stays in your trunk.** Bags of cash, jewelry and the rest that you leave in a Sunshine vehicle are still in it after you load the game, and when you come back to its lot. A parked one with loot in it is marked on the map. Blow the vehicle up and the loot is gone.
  - Fixed: a replaced wreck could stay behind, hidden under the ground.
  - Fixed: when a car went back to its space, its marker could stay on the map where it had been, until the next load.
  - Fixed: getting into your own car, on a lot or after a delivery, could be reported as a car theft. Police vehicles still draw the police.
  - Known: the game's own loot icon can stay floating after a preset at Rafi's, until you load a save. Your loot is in the new car.
- **0.23.1:** a fix for the Sunshine app on native ports. Copy the `plugins` folder too: the phone host is new. You can go back to any version from 0.20.0 on.
  - Fixed: on some native ports the Sunshine app could show a page you had already left, or a list that jumped back to the top, as you pressed buttons.
  - Tried on larp-more-better 0.8.1 and 0.9.1 and on Darner Native v2026.12.27.01, with VISE 1.2.0. On Tequila's native renderer Sunshine stays closed until a later VISE release can reach the saves there.
- **0.23.0:** Rafi works on boats, planes and helicopters at Wild Hog Point, and on cars for less. Only the `scripts` folder changed since 0.22.0. You can go back to any version from 0.20.0 on.
  - **Rafi's Dock and Rafi's Airstrip at Wild Hog Point:** bring your boat to the one, your plane or helicopter to the other, and Rafi works on it there: paint, liveries, interiors, presets and more. His garage in town stays.
  - **Rafi's Workshop**, by the same airstrip, does cars, bikes, trucks and buses for 20% less than in town, out in the open: a shelter full of tools, with work lights for the night.
  - The dock has a floating platform to tie up at. Rather have it all as it was? Turn off what's built out there in the Sunshine app's Settings.
  - **Presets with guns** come on a fresh aircraft, at the full price from the start: on an unarmed one that's the difference up to the armed price, paid back with Back to Factory Look.
  - A passenger Valkyrie registers at the price for its size, no longer $1,000,000.
  - Scuba gear at Rafi's Dock: it's under Loose Cargo by name, at Sunshine's price, and Rafi asks before other work takes yours off.
  - Rafi has something to say when you pull in, in town and out there.
  - Your helicopter is on its pad from as far off as your other vehicles, not only once you're right beside it.
  - Fixed: a vehicle you were sitting in when you saved and quit could be out for good, nowhere to be found. Now it's back on its space shortly after you load.
  - Fixed: a helicopter with only a searchlight was registered at the price of an armed one.
  - Fixed: a tracker that came with a jet's preset stayed on, and Rafi couldn't take it out.
- **0.22.0:** scuba gear for your boat, and a faster Sunshine app. Copy the `plugins` folder too: the phone host is new. You can go back to 0.21.0 or 0.20.0 whenever you like.
  - **The app answers at once:** pictures reach the phone as the page changes, and the app is ready when you take the phone out. By FeelFried.
  - Opening Sunshine no longer takes a second or two every now and then.
  - If the hidden browser behind the app stops, Sunshine closes and opens again, instead of staying dead until you restart the game.
  - **Scuba gear for your boat:** add it for $1,500 as you register one of 19 kinds of boat, or later on the boat's page. It's on deck, ready to dive, and stays with the boat.
  - Vehicles on your lots are really put away when you leave. The game could keep them there, which cost performance on a full lot.
- **0.21.0:** Rafi explains himself, and the app has settings. Copy the `plugins` folder too: all the plugins are new, now built by GitHub. You can go back to 0.20.0 whenever you like.
  - When another phone mod keeps Sunshine off the phone, a notice says so, and the mod no longer tries again every few seconds.
  - **Ride height you can read** at Rafi's: "Raise 3.1 in" or "Lower 1.2 in" instead of "Suspension 24", from the lowest to the highest, at one price. Suspension is now called Ride Height and sits beside the front and rear
    ones: it's the same thing for all four wheels.
  - **Settings in the Sunshine app:** choose how much Marv texts you: everything, only what matters (deliveries, money and new lots), or nothing. You keep every offer either way. Each save has its own setting.
  - **Set your own prices:** `price_multiplier` in `real-garages-vi.ini` makes everything cheaper or dearer.
  - **Air suspension** at Rafi's: Ride Height says which heights come with it, from 2.0 in lower. The car drops when it stands still and rises to drive, and the vehicle menu can keep it raised.
  - **Wheel, tire and brake parts say what they are** at Rafi's: wheel size, width and spacing in inches, rim size in percent, camber in degrees, tire grip by kind (Sport, Drag, Rally & Sand), treads and sidewalls by the tire they come from.
    Each runs in order at one price, without the doubles, and a line under the list says what a page does, or that it's only looks.
  - **Performance at Rafi's only has parts that change something.** Brakes, Drivetrain, Pistons, Camshafts, Cylinder Head, Valves, Exhaust Manifold, Fuel System, Ignition and Cooling are gone: in the game's own files those parts do nothing.
    If you bought some, they stay on the car and Back to Factory Look still pays them back.
  - Rafi's pages are in order: by name, and 2 before 10. Tow Charm says it's at the front, Towing at the rear.
- **0.20.0:** The first full release since 0.17.2, with everything from the betas below. Copy the `plugins` folder too: `rgvi-perf.asi` is new since 0.17.2, and `rgvi-loadout.asi` changed.
  Back up your saves first: once you save with it, versions before 0.20.0 can't open Sunshine in that save.
  - **Gellhorn Raceway Paddock,** a new lot: 22 bays in one long row by the track, $550,000. benfairbrother14's idea: thank you!
  - **Old Monarch Warehouse,** a new lot: five spaces outside an empty building on Sweetbay Road in Capri, said to be haunted, $75,000. Also benfairbrother14's idea.
  - **Kalaga Backwoods Camp,** a new lot: four spots on dirt in Mount Kalaga National Park, for trucks and off-roaders, $60,000.
  - **One more lot** that Marv only tells you about once you've finished the story.
  - **Loose Cargo** at Rafi's, under Body: load a pickup's bed or a trunk with junk, up to 178 different loads, or empty it for free. Some presets leave a load you couldn't get rid of before.
  - Fixed at Rafi's: Race Prep and Preset Looks cost what they should again (beta.4 charged a rim color's price). A quick double press no longer pays twice for a preset that comes as a fresh car, takes off
    the panel you just paid for, or buys the next service in the list. A tracker he was paid to remove no longer comes back as you leave.
  - Rafi finishes one job before the next: a repair, wear, Back to Factory Look, his pages and leaving wait until what you bought is on. Rushing him could lose body parts or some of a preset's parts, leave a
    preset you only looked at on the car, or leave the old part on after picking Stock.
  - Rafi only takes your money for a part once he's seen it go on. Buying quickly, you could pay for one that doesn't fit. Back to Factory Look on a build that needs a fresh car pays you back once
    that car is there; if it couldn't be made, you kept both the parts and the money.
  - Fixed: paint and parts bought outside Rafi's could be missing after a load if you saved soon after. They're now in your save a second or two after you buy them, from any shop of the game's or another mod's, also when you had only looked at the same part at Rafi's before.
  - Fixed: vehicles sent back to a lot from far away hung in the air above their space. A delivery you asked for waited for a lot's vehicles to appear first. If you save while a paid delivery or repair is under way and load
    that save, you get your money back; before, both were lost. A new text from Marv showed up twice in his
    conversation in Messages.
  - Fixed: a carbon hood or other carbon paint from a preset was gone after a load or a delivery (since beta.4). Cars that lost it get it back when you buy the preset again.
  - Fixed: the notice under Rafi's list could lose its last letters beside the performance chart.
- **0.20.0-beta.4:** A big one for Rafi's Garage. Copy the `plugins` folder too: `rgvi-perf.asi` is new.
  - **Rafi's Services**, the first row of his menu: removing a tracker, repairs, restoring and Back to Factory Look on one page.
  - **Wear, both ways:** set how worn the paintwork, body panels, engine, exhaust, wheels, tires and interior look, from Like New to Worn Out, one at a time or the whole car, on every place the vehicle has. Restore Everything
    fixes whatever is worn. $50 to $200 a place, about what the game's shops take, for any class of car.
  - **The cheap respray is only a disguise:** your own paint comes back when you load a save, or right away with Rafi's Restore Paint. The game forgets it after a load.
  - **A paint shop** by what you're painting: Whole Car, Body, Two-Tone, Accent, Wheels, and Livery & Stickers. The game's 250 named colors in families from light to dark, with swatches; a finish
    for each paint; a shift color when the finish shows one; and you pick which panels are in the second and third paint.
  - **Wheel colors** are in the paint shop: color, finish, color layout and brake calipers.
  - **A performance chart** with the game's own numbers: speed, acceleration, handling on and off road, and strength, and what the part, preset or Race Prep you're looking at changes.
  - **The camera goes inside the car** for the interior, steering wheel, seats and other parts in there. Look around with the right stick.
  - **Part names from the game's own text:** 3,979 parts that only had a number now have a name, most of them whole builds (Muscle, Off-Road, Lowrider...), and 56 have a better one. 27,277 parts are named in all.
  - **Every part that fits:** Rafi sells everything your vehicle can take, not only what the game's shops have: pistons, camshafts, roll cages, seats, interior props, hundreds of center caps and stickers, and a lot more. Left and right skip 10 rows on a long page.
  - **Pages that make sense:** the last nameless pages have names (Mirrors, Side Steps, Front Mudguard, Forks...). "Engine Tune" is now Handling Setup, with Road, Off-Road, All-Round and Loose setups. Livery Layer 2 says when it needs another livery first.
  - **Take things off:** No Mirrors on cars and motorcycles, and No Plate Holder on motorcycles: bracket, plate and rear turn signals gone, for a clean tail.
  - **Custom plates:** your own text on the license plate, up to 8 letters and digits, for $500. On vehicles registered with Sunshine, not on those registered the game's own way.
  - **The car settles** after every change, so you see how new tires, a ride height or a preset makes it sit.
  - A part a preset brought shows on its own page, also when the game's shop never lists it. You can rev on the Exhaust Flames page, and the camera goes to the wheels and under the hood on the wear pages.
  - Fixed at Rafi's: tires, paints and Race Prep you only looked at stayed on the car. Browsing finishes could lock a car's paint until it lost its color. Paint bought there could be gone after a load. Buying two
    things quickly undid the first. A panel taken out of a second paint goes back to what it had, black plastic included. Parts wrongly marked WON'T FIT. Long notices lost their last letters.
  - Fixed: a car built from a preset could come back with a different part in its engine bay after a load.
  - Fixed: the game could freeze and close right after loading a save. Sunshine could stop working (no lots, vehicles or deliveries) after you asked for a delivery. A paint you only
    looked at in the game's own shop could be saved as your car's.
- **0.20.0-beta.3:** Every save now keeps all of its own records: vehicles with their paint and parts, lots, Marv's messages and Rafi's book. Before, paint and parts were in one
  file for all your playthroughs, and with several of them and many cars some builds could get lost. Your saves come over by themselves when you load them.
  Once you've saved with this version, older ones can't read that save's records: keep a copy of your saves if you may want to go back.
  Fixed: a partner in the car fell when Rafi built a preset on a fresh car. If other mods leave no room in your save, Sunshine says so, and Rafi doesn't take your money.
- **0.20.0-beta.2:** A beta, for finding bugs, and the first one published (beta.1 was only for our own testing). The scripts are reorganized inside.
  New: players without an LLC start with a free parking space in Key Lento and one free registration; the LLC comes later. Payments go the game's way:
  under $1,000 in cash (BuckMe if your pocket is short), from $1,000 with BuckMe. Body armor costs $110,000 to $150,000. The phone and the app stay up
  through a repair or a vehicle going home. Vehicles are back within seconds of loading a save. Marv's texts wait until you're out of missions, cutscenes and
  phone calls. Vehicles already registered with the game are refused, and never deleted.
  Fixed: a repair puts back a bumper or other part from Rafi's that had come off. Starting a new game carried your lots and vehicles over from the last
  one (needs the new `rgvi-loadout.asi`). A second copy of a parked car you'd just used. Parts lost after Back to Factory Look and then a preset; Rafi's
  fresh police builds losing their body after a load, or asking for a key cloner. The stats panel missing from the vehicle menu after Rafi's. A rare freeze on a black screen
  on the way into Rafi's. The Duster charged as an armed plane.
- **0.17.2:** A vehicle that was delivered, sent home or put back is no longer left frozen in place until you get in, and boats are anchored
  again (since 0.15.1). If the app can't start, Sunshine now says why: VISE is out of date, or files are missing.
- **0.17.1:** Rafi's menu always shows. With VISE 0.9.0 or later, frame generation on and no plugin like Kerosene, his shop could open with no
  menu and no way out. The game itself now draws the menu, in its own font and button icons. The shop also works more like the
  game's: the camera goes to the part you're browsing, the hood opens and you can rev on engine and transmission parts (and on exhausts), the trunk opens for cargo, and
  holding B leaves from any page. Browsing lights turns it to night with your lights on, roof lights included. Visits no longer
  move the clock ahead, which could cost you gains in the fitness app, and a visit after midnight no longer brings back the
  driver's free runs.
- **0.17.0:** one download. phone-kit is no longer needed: the mod brings its own phone app host, and the two work side by side if
  you use phone-kit for something else. One press on a keyboard is one step, where some setups got two (rows skipped, a
  purchase confirming itself). The phone recovers when Jason loses it in a crash with the app open. The app and Rafi's menu
  follow the keys you've bound in the game, R for Back included. Updating switches off the old Sunshine app in phone-kit's
  folder. Copy the `plugins` folder too: `rgvi-phone.asi` and the `rgvi-phone` folder are new.
- **0.16.0:** Marv has opinions. He writes about what you register, with 110 new texts: police cars, tanks, work trucks, farm
  machines, boats, aircraft, cars by their year, and many of the game's named one-of-a-kind vehicles. He hears about it when
  Rafi rebuilds a car or takes a tracker out, and he notices when the company grows. Odd vehicles always get a text, ordinary
  ones now and then.
- **0.15.1:** Marv texts you for real. With VISE 0.9.8 or later his messages pop up like any other text, Up opens the
  conversation, and he's in your phone's Messages and Contacts. None of it is written to your save. With an older VISE he
  keeps to the Sunshine app. Payments and refunds now go through BuckMe's own transactions (VISE 0.9.7 or later), which
  keeps ATMs and other BuckMe purchases working after you pay Sunshine. At Rafi's, Remove Tracker & Register is one payment.
- **0.15.0:** leave them anywhere. Your last two cars, and your last motorcycle, boat, helicopter and plane, stay where you
  leave them, trunk and all, each with its own marker, and through saves (the trunk's contents don't survive a load, see
  Known limits). The game no longer builds a second copy of a Sunshine vehicle on top of the real one. Repair or Replace a
  vehicle you're near, on the spot; Rebuild a wrecked plane or helicopter from anywhere. Armor at Rafi's and free
  everything are there for those who want them, both off, in `real-garages-vi.ini`. Rafi's book is kept per playthrough.
  Helicopters no longer pile up on their pad, notices in Rafi's menu show in full, and the Presets page warns that a preset
  takes armor off. Both plugins ship again; only `rgvi-loadout.asi` changed, and it's what stops the copies.
- **0.14.0:** more at Rafi's, and more trunks. Rafi lists the liveries and parts a model takes but the game's shops
  leave out (72 liveries on the Shifter), and engine and transmission upgrades for land vehicles that never had any
  (Stockade, Mule); some nameless slots have names now (Frame Color, Turn Signal Tint). Vehicles the game gives no
  trunk get one with Loadout, if they have a working rear door: Stockade, Mule, Patriot, ambulances, police Riot,
  Taco Van and others; the Boxville gets Loadout. Rafi takes vehicles up to 33 ft to the roof (was 26), and long ones
  come back lined up along the alley. Corrected here: things stored in a Sunshine vehicle's trunk were never saved
  (see Known limits). Both plugins ship again; only `rgvi-loadout.asi` changed.
- **0.13.0:** presets and standouts at Rafi's. A Presets page lists each model's factory versions, standouts
  first with a pink stripe (the Sunshine app marks standout cars the same way); buy one and the car takes its name,
  Back to Factory Look clears it. Police and other builds on a model's second kit (the Valiant Tempesta, Enforcer
  Coquette, Alpha Bison, police Riots, Patriots, Staniers...) come as a fresh car the game builds from the preset,
  whole, with working lights; the old car goes and the papers move over. Back to Factory Look on a car built that
  way (one spawned by another mod too) also comes as a fresh factory car, instead of losing its body. Rafi's back
  roller door opens for you like a Pay 'n' Spray's; the radio works in the shop; Rafi's cars and Sunshine's
  deliveries are yours to the game (no keys, no hotwiring, not reported stolen); a build's tracker comes off. The
  save is smaller (the Spending list keeps lots by id). The plugin `rgvi-loadout.asi` does the building.
- **0.12.0:** the game's own trunk Loadout in Sunshine cars. Every Sunshine car's trunk gets the gear crate and
  "Loadout": swap guns and clothes there, with the lean-in-and-grab animation, as at a car registered the game's
  way. Motorcycles get gun swaps at the back, no crate. Each car has its own trunk storage, and nothing goes into
  your save: it's a small plugin, `rgvi-loadout.asi`, that sets on Sunshine cars the same marks the game sets on
  its own registered car (the game has no script call for them). Boats and aircraft have no trunk.
- **0.11.0:** stolen cars and trackers. Marv won't register a car that still has a tracker; the Sunshine app shows
  it in bold, with the tracker's icon (red for an advanced tracker, yellow for a standard one). Rafi takes it out
  for $1,500 (Remove Tracker, under Rafi's Services). Near Rafi's Garage, a tracker is jammed
  as at Randy's: the icon goes grey and it can't call it in until you pull away. The jammer is a small plugin,
  `rgvi-jammer.asi`, that answers the game's own jam check for Rafi's (the game has no script call for it). You can
  also register a car at Rafi's (Register with Sunshine, at the top of his menu): pick one of your lots with a free
  space and start modding straight away; with a tracker it's one job, Remove Tracker & Register. Also:
  Repair shows only when the car is damaged; Back stops at Rafi's first page (Exit Rafi's Garage leaves); a car's
  saved look never includes a tracker.
- **0.10.3:** fixes cars coming out in random colors (and with the game's random parts, a tracker included) after
  you play another save. Every save shares one store of your cars' paint and parts, and when that store filled up,
  Sunshine dropped the oldest looks that the save you had loaded didn't use, even if another save's cars still needed
  them. Now each save remembers its own looks, and those are dropped last. Saves from before 0.10.3 are covered from
  the first time you load them. A look that was already dropped can't be brought back by the mod.
- **0.10.2:** fixes a crash near marinas (and possibly elsewhere): Sunshine ran the game's boat and aircraft vehicle
  searches at every space it checked, and the game's search can crash on a vehicle that's half made or half gone.
  They now run only at slips, open water and the airfield, and a search that fails is not used again that session.
  Also a crash while browsing kits like Race Prep at Rafi's Garage (each preview refitted every part on the car).
  The uninstall list now includes Rafi's Garage.
- **0.10.1:** Rafi's Garage is marked on the pause map from the start, and Marv tells you about it once you own a
  lot.
- **0.10.0:** Rafi's Garage, a mod shop for any car, at Euroform Automotive's back door: orbit camera, previews
  on any car, purchases for registered ones, prices by slot and class (at most $10,000 a part), a per-car book with
  refunds on Back to Factory Look, repairs, preset looks, kit undo for Race Prep, and parts the shop lists leave
  out. Trackers come off any car Rafi works on.
- **0.9.0:** aircraft. Southpoint Airfield (Mariana County, $350,000): a plane stand up to 72 ft and a helipad.
  Aircraft are priced by length (helicopters $1,000 a foot, planes $750), military ones at three times that;
  armed aircraft by what they carry (fighter jet $2,000,000, attack helicopter $1,000,000, armed helicopter
  $500,000), with a word from Marv the first time. A vehicle counts as a helicopter, plane or boat by what the game
  says it is, so the Cargobob and Police Maverick are aircraft. Spending keeps the last 12 payments (the totals
  are all kept).
- **0.8.0:** a second marina, the Admiral's Berth at Manatee Harbor (one slip, $100,000, fits any boat); Set GPS on
  vehicles and properties, and property pages for lots for sale; delivery in about 4 seconds, and on dirt and
  gravel tracks; a notice at the gate of a long pier; shorter in-game notices that fit; boat icons in the Vehicles
  list; a long boat counts as tied up further from its slip; Sunshine says so when phone-kit's plugin is missing.
- **0.7.0:** a marina, Peacock Bay, Pier 2 (two slips, $20,000), with boats priced by length ($500 a foot) and
  delivered by water; the app loads again with 13 or more vehicles; a vehicle that comes out wrong on its space
  (under another one) isn't billed as wrecked; a car the game registered itself is never taken over; smoother
  frames with many cars.
- **0.6.1:** Ocean Beach spaces 1 and 2 moved off a pillar; issue forms for bugs, lot suggestions and ideas.
- **0.6.0:** four lots with pause-map markers; off-the-books registration for work vehicles; parked game cars kept
  off your spaces; wrecks and damage handled; Spending page; right-stick scrolling.
- **0.5.0:** paid delivery with repairs; Rafi, driver and mechanic.
- **0.2.0 to 0.4.0:** the first lot and parked cars, Marv's messages, delivery to a road near you.
