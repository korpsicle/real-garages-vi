# Real Garages VI

Expanded garages for GTA VI, run in game by **Sunshine Storage & Registry**.

> **Official downloads:** [PortWatch](https://portwatch-vi.xyz/mods/#real-garages-vi) and this project's own
> [GitHub releases](https://github.com/korpsicle/real-garages-vi/releases), which PortWatch follows. Those are the only two this project maintains.
> Copies on any other site weren't put there by us: they may be out of date or changed, and we can't vouch for them.

![Real Garages VI: lots, marinas, an airfield and Rafi's Garage](docs/images/hero-features.jpg)

Form a company with a lawyer, buy property from a phone app, register your cars, boats and aircraft there, and they
stay parked for real: walk up and drive one away, or have it brought to you, fixed up, by Rafi. He also modifies them: cars in town, and
cars, boats, planes and helicopters at Wild Hog Point.

- **Start for free:** a parking space in Key Lento and one free registration, before you've formed a company or have BuckMe.
- **Marv Tolliver**, attorney at law, sets up your LLC and keeps you posted. He texts you about
  what you register, in the Sunshine app and, with VISE 0.9.8 or later, in the phone's own Messages. Nothing goes in your save's messages.
  Too chatty? The app's Settings turn him down, or off.
- **Registration fees match the game's own**, per model. Work vehicles the state won't register go through
  off the books, at three times the price.
- **Your vehicles stay as you left them:** paint, parts and body damage, on their space, through saves and reloads.
- **Repair on the spot:** near a damaged vehicle of yours, Repair fixes it where it stands, and a wrecked one is replaced,
  paint, parts and all. A wrecked plane or helicopter can be rebuilt on its space from anywhere.
- **Leave them anywhere:** your last two cars, and your last motorcycle, boat, helicopter and plane all stay where you left them,
  each marked on the map: stash a van, take a car to the job, have a helicopter waiting. Take out one more of a kind and the
  one you haven't used the longest goes back to its space.
- **Delivery to a parking space or road near you** (or open water, for a boat), repaired on the way: $20 plus $30 a mile, plus
  repairs. Or hire Rafi, driver and mechanic, for five free runs a day.
- **An app made for big collections:** pictures of your lots and vehicles, and everything sorted by lot, name, type or newest.
- **Move a vehicle to another space or lot** from its page in the app: free on the same lot, else the price of a delivery or one of Rafi's free runs.
- **Sell a property** from its page in the app for 80% of its purchase value, once its spaces are empty.
- **Spending:** what you've spent on fees, deliveries and repairs, in total and per car.
- **In English, French, Spanish and Simplified Chinese:** the app, Marv and Rafi speak the game's language, or the one you pick in the app's Settings.

![Lots](docs/images/header-lots.jpg)

**Ten lots** to buy, from a one-space yard behind a Pay 'n' Spray in Key Lento to the 22-bay paddock at Gellhorn
Raceway and a truck yard for buses and semis, marked on the pause map. Register a car at one of your lots and it gets a space
of its own; it's there whenever you come back. Spaces have sizes: trucks and ambulances need a large one (Gellhorn Raceway, Kalaga
Backwoods Camp or Dino Golf), and buses, semis and anything bigger go to Caladium Farm.

**Your loadout in every trunk:** each Sunshine car's trunk has the game's own gear crate and Loadout, as a car
registered the game's way does: swap guns and clothes there, with the lean-in-and-grab. **Motorcycles** have
the full Loadout too, at the back and without a crate: change clothes there, not only guns. Box trucks, armored trucks and SUVs the game gives no trunk get one too, if they have a
working rear door. **Loot stays in the trunk:** bags you
leave there are kept in your save, and a parked car with loot in it is marked on the map.

![Marinas](docs/images/header-marinas.jpg)

**Marinas for your boats:** two cheap slips at the far end of Peacock Bay's Pier 2, and the Admiral's Berth at
Manatee Harbor on Penmarch Isle, big enough for the largest ship in the game. The state doesn't register boats,
so Marv documents them at $500 a foot. For $1,500 more, 19 kinds of boat carry scuba gear, ready to dive. Your boat waits at anchor in its slip, and Rafi brings it round by water
when you call.

![Airfield](docs/images/header-airfield.jpg)

**An airfield for your aircraft:** Southpoint Airfield in Mariana County, an old government strip nobody visits,
with a stand for a plane up to 72 ft and a helipad for anything with rotors. Marv files aircraft by size, and
armed ones by what they carry: a fighter jet is $2,000,000, and he has opinions about it. Aircraft aren't
delivered: you fly them in and out.

![Rafi's Garage](docs/images/header-rafis-garage.jpg)

**Rafi's Garage:** Rafi works out of Euroform Automotive's back door and can part almost anything, including the
cars the game's own mod shops turn away. It's marked on the map from the start. Stop at the door, press D-pad
right (G on a keyboard), and he takes the car up to the roof of the car park nearby to work on it in good light.
Orbit and zoom the camera, preview any part on any car, and buy parts for a car that's registered (with Sunshine
or the game). Parts are priced by slot and the car's class, never over $10,000 each (armor aside). Rafi keeps a book per car,
and **Back to Factory Look** (in Rafi's Services) gives back everything spent on it, for when a paint or a preset look has made a mess.
Also: a paint shop with two-tone, wheels and a Livery Studio, how worn the car looks, a chart of what a part does to its performance, repairs, tracker
removal, custom plates, loose cargo for pickup beds and trunks, and the parts the game's shop lists leave out (a Mule's truck beds).
On most cars the doors, front fenders, hood, trunk, bumpers and grille come off too, and go back on for free.

**Settings** are in `real-garages-vi.ini`, in VISE's `plugins` folder, for players who don't mind the balance. As shipped,
everything is normal; change one and restart the game:
- `armored_vehicles`: Rafi also sells body armor in four levels ($110,000 to $150,000), and bulletproof tires and
  bulletproof glass ($150,000 each). Motorcycles only take the tires. No shop in the game sells these, and they're strong.
- `everything_free`: lots, registration, deliveries, repairs and everything at Rafi's cost nothing.
- `price_multiplier`: every price times this number, from 0 to 10, in whole dollars: `0.5` is half price, `2` is double. A settings file from before 0.21.0 doesn't have it: add the line `price_multiplier=0.5` at the end.

The settings need `rgvi-loadout.asi`, and hold for every save. If the file goes missing the mod makes a new one, all normal.

**Presets** are the game's own factory versions of each model, standouts first (the Valiant Tempesta, the Enforcer
Coquette, the Peppermint Stanier...): preview any of them, buy one and the car takes its name. Police and other
builds on a model's second kit can't go on a car that already exists, so for those Rafi swaps in a fresh car
built the way the game builds them, on the same papers, in a few seconds.

![Rafi's Workshop at Wild Hog Point, at night](docs/images/release-0.23-workshop.jpg)

**Rafi at Wild Hog Point:** out here Rafi works on boats and aircraft too. Three places, each on the map:
- **Rafi's Workshop**, for cars, bikes, trucks and buses: everything his garage in town does, for **20% less**, beside a shelter full of tools.
- **Rafi's Dock**, for boats: tie up at the floating platform for paint, liveries, interiors, presets and more. Scuba gear is under Loose Cargo.
- **Rafi's Airstrip**, for planes and helicopters: land and stop at the marker. Presets with guns come on a fresh aircraft, on the same papers, and
  on an unarmed one cost the difference up to the armed registration price.

Prefer Wild Hog Point untouched? The Sunshine app's Settings take the platform and the shelter away; Rafi still works there.

| ![A speedboat at Rafi's Dock](docs/images/release-0.23-dock.jpg) | ![An armed Buzzard at Rafi's Airstrip](docs/images/release-0.23-airstrip.jpg) |
| --- | --- |
| Rafi's Dock | Rafi's Airstrip |

<table>
  <tr>
    <td><img src="docs/images/app-marv-letter.jpg" alt="Marv Tolliver's letter in the Sunshine app" width="160"></td>
    <td><img src="docs/images/app-home.jpg" alt="Home: what's out and your lots, side by side" width="160"></td>
    <td><img src="docs/images/app-vehicles.jpg" alt="All Vehicles: every registered vehicle, sorted by lot" width="160"></td>
    <td><img src="docs/images/app-vehicle.jpg" alt="A vehicle's page: status, lot, condition, delivery" width="160"></td>
    <td><img src="docs/images/app-marv-rafi.jpg" alt="Marv's message offering Rafi, driver and mechanic" width="160"></td>
  </tr>
  <tr>
    <td align="center">Marv's letter</td>
    <td align="center">Home</td>
    <td align="center">All Vehicles</td>
    <td align="center">One vehicle</td>
    <td align="center">Marv offers Rafi</td>
  </tr>
</table>

![The pause map with Sunshine lot markers](docs/images/gallery-map.jpg)

Version 0.34.0. See [the changelog](#changes) and [docs/DESIGN.md](docs/DESIGN.md) for how it works.

## Requirements

- GTA VI **1.0.2.1** on PC. Other builds aren't supported (the game call the mod uses for money is checked for
  this build only).
- [VISE](https://github.com/letilav0/VISE), the scripting runtime. **Get the latest version**, 1.2.1 or later, above all on a native runner:
  see [Which VISE version](#which-vise-version).
- Microsoft Edge WebView2, which draws the Sunshine app. It's part of Windows 11, and almost always there on Windows 10.

You don't need phone-kit any more. If you have it for other phone apps, keep it: they work side by side.

### Which VISE version

| You play on | VISE |
| --- | --- |
| A native runner (Darner Native, larp-more-better, Tequila's native renderer...) | **1.2.1 or later.** Sunshine keeps its records in your story saves, and older versions can't reach the saves on every native runner: Sunshine then stays closed |
| Any other runner | **1.2.1 or later** is best. The mod loads from 0.7.0 on (older ones refuse its plugins), but Marv is only in the phone's Messages from 0.9.8 on |

What we've tried ourselves:

| Runner | VISE | Sunshine |
| --- | --- | --- |
| Darner Native v2026.12.27.01 | 1.2.1 | Works. This is what we test on |
| larp-more-better 0.9.1 | 1.2.0 | Works (last tried with 0.24.0) |
| larp-more-better 0.8.1 | 1.2.0 | Works (last tried with 0.23.1) |
| Tequila 0.8.1, native renderer | 1.2.0 | Stays closed: VISE 1.2.0 can't reach the saves there. VISE 1.2.1 says it can; we haven't tried it yet |

Others may work too: this is only what we've tried. The files here are for Windows; for Linux, see below.

### Linux (PengVIn)

There's an [unofficial port for PengVIn](https://git.gtahub.st/pengvin-community/pengvin-community-mods/src/branch/main/real-garages-vi), made by **[@gw1337x](https://github.com/gw1337x)** and kept up to date with **[@ARLeviss](https://github.com/ARLeviss)**. They rebuilt the
plugins for Linux and redrew the whole Sunshine app without a browser, and they've followed release after release. All credit for Real Garages VI on Linux is theirs.
**We're teaming up with them** to make Linux an official part of the mod.

- Get it from PengVIn's mod catalog. Its page says which version it's at; new features arrive there a little later.
- Something wrong on Linux? Please report it [to the port](https://git.gtahub.st/pengvin-community/pengvin-community-mods/issues), not here.
- A save made with 0.30.0 or later can't open Sunshine in a port older than 0.30.0. Back up your saves if you use both.

## Install

**Updating from before 0.30.0? Back up your saves first.** Once you've saved with 0.30.0, autosaves included, older versions can't open Sunshine in that save.

1. Download `real-garages-vi-<version>.zip` from [PortWatch](https://portwatch-vi.xyz/mods/#real-garages-vi) or the
   [GitHub releases](https://github.com/korpsicle/real-garages-vi/releases), nowhere else.
2. Copy what's in its `scripts` folder into VISE's `scripts` folder, keeping the folders, and replace any files it
   asks about. VISE's `scripts` and `plugins` folders are beside its `vise.log`, in your runner's folder (on Darner Native, its `native` folder).
3. Copy everything in its `plugins` folder into VISE's `plugins` folder (updating? keep your own `real-garages-vi.ini` if you
   changed it):
   - `rgvi-phone.asi` and the `rgvi-phone` folder put the Sunshine app on the phone. Without them there's no app.
   - `rgvi-loadout.asi` puts the game's Loadout in your Sunshine cars' trunks, and builds Rafi's fresh cars for police and
     other second-kit presets. Without it Rafi can't build those and gives your money back, and the game may put a copy
     beside a vehicle you left.
   - `rgvi-jammer.asi` is Rafi's tracker jammer.
   - `rgvi-perf.asi` shows at Rafi's what a part does to the vehicle's performance. Without it there's no performance panel.
   - `rgvi-pictures.asi` puts the game's own pictures of your vehicles in the app. Without it you see icons.
4. Updating from 0.16.0 or older? Step 2 also switches off the old Sunshine app in phone-kit's folder: say yes to replacing
   its `app.json`. Your other phone-kit apps aren't touched.
5. Start the game. Open the phone: Sunshine is on the home screen. Read Marv's letter to begin.

From a copy of this repo instead: `powershell -File tools/install.ps1 -Scripts <game>\scripts`.

## Uninstall

Delete these from the `scripts` folder:

- `real_garages.luau`, `real_garages_garage.luau` and `real_garages_phone.luau`
- `lib\real_garages_*.luau`
- the `real_garages_phone` folder, and `phone_kit\apps\sunshine` (only that folder: the rest of `phone_kit` is phone-kit's)
- `rgvi-jammer.asi`, `rgvi-loadout.asi`, `rgvi-perf.asi`, `rgvi-pictures.asi`, `rgvi-phone.asi`, the `rgvi-phone` folder and `real-garages-vi.ini` from the `plugins` folder
- `.data\real_garages.json` and `.data\real_garages_garage.json` (paint, parts and Rafi's book from before 0.20: your saves
  have their own since), only if you won't reinstall

Two harmless leftovers you can delete too: `real_garages_phone.log`, beside `vise.log`, and the phone app's browser data in
`%LOCALAPPDATA%\real-garages-vi`.

The mod never writes to the game's own data. Your story saves keep a small record of your company, lots and cars
that the game ignores; reinstall, load a save made with the mod, and everything is back as you left it. Without the mod:

- **A new save made without the mod doesn't have that record:** in it, Sunshine starts from nothing after you reinstall. One
  saved over keeps the record it had, but nothing you did since. Keep a save from before you removed the mod.
- **Registered vehicles are on file only with Sunshine.** They aren't on the spaces and can't be delivered.
- **Money already spent stays spent**, as with any purchase in the game. BuckMe's history shows those payments as
  unknown transactions.
- Nothing else changes: no messages, contacts or map markers are left behind.

## Known limits

- **Marv is always last in the phone's Messages and Contacts**, not sorted in with the rest, and his conversation shows as
  unread after you load a save until you open it. VISE can't do either yet.
- **Only the game's own loot is kept in a Sunshine vehicle's trunk.** A bag with something from another mod in it isn't saved.
- **The game's own loot icon can be off.** After a preset at Rafi's that puts you in a new car, it can stay floating where the old
  car was until you load a save. After a load it doesn't show on a car until you take a bag out and put it back. The loot is there either way.
- **Some trucks have no trunk or Loadout,** such as pickups with an open bed: without a rear door that opens, there's
  nothing for the game to use.
- **The minimap and compass stay on screen in Rafi's shop.** We haven't found a way to hide them there.
- **"VISE can't reach your story saves", and Sunshine stays closed.** Update VISE to 1.2.1 or later: older ones don't know every native
  runner. If that doesn't help, check that Story Save Blobs is on in VISE's settings (pause menu, Compatibility), then start the game
  again. Still closed? Please report it with `vise.log` and the name and version of your runner. Before 0.30.0 the app
  asked you to load a story save instead.
- **Rafi won't take you in, and says he can't show his menu.** Update VISE. If that doesn't help, add `frame_gen_compat = off` under
  `[vise]` in `vise.ini` and restart the game; frame generation is then off.
- **No Sunshine app on the phone,** but Marv's notices show: `rgvi-phone.asi` or the `rgvi-phone` folder isn't in VISE's
  `plugins` folder (see Install), or your VISE is older than 0.7.0. A notice about a minute after a save
  loads says whether to update VISE or reinstall the mod. Check that `rgvi-phone-host.exe` is in the `rgvi-phone` folder too:
  launchers only list the `.asi` files. Up to 0.30.1 it's also missing when `vise.ini` has `enable_plugin_watch = true`, as VIper's mod manager sets it:
  change it to `false` and restart the game. If it's all there, please report it with `vise.log` and `real_garages_phone.log`.
  If the notice says another phone mod may be in the way: one that loads before VISE, from your launcher's own `mods` folder, can block the app. LARP Phone (`larp_phone_web.dll`) is known to.
  Take it out of that folder and restart the game.
- **The phone freezing with the app open** is fixed in 0.17.0 as far as we've seen. If it still happens, close and reopen the
  phone, or reload the save, and please report it with `vise.log` and `real_garages_phone.log`.
- **Tried with a keyboard and a standard XInput controller.** The app takes its buttons from the game, so others should work; if one
  doesn't, please report it with `vise.log`, which says how each button reached the app.
- **Engine damage isn't kept on a parked car,** only body damage: setting a car's engine health makes the game set
  it on fire. Engine damage still counts toward the repair bill.
- **Spending isn't in the bank's history.** The game's history is part of your save, so Sunshine keeps its own
  books in the app instead.
- **A car you've left in the world can linger** until the game clears it, after it's back on its space.
- **A car you drove to its space yourself may stay in the world when you leave,** as may the last one you used. Sunshine picks it up again
  when you're back. Nothing is lost or doubled.
- **Gang hangout cars** near the 10th Avenue Lot are the game's own and keep turning up; its spaces are set back
  from them.
- **Size limits:** Peacock Bay's slips take boats up to 62 ft (the big yachts, the pontoon and the barge are turned
  away), and Southpoint's stand takes planes up to 72 ft (the two airliners are). On land, a Dump or a crane only fits Caladium Farm's two biggest spaces.
- **Rafi's Garage, some slots can't go back to stock:** paints, colourways, tints, wheels and kits
  have no Stock row, because taking those parts off never shows on the car. Pick one you like, or use Back to
  Factory Look (which refunds what you spent on that car).
- **Rafi's book** is in each save, like everything else: go back to an older save and it's as it was then. A car only the game registered is booked by model (two of the same model share a book).
- **Some of Rafi's extra parts won't fit:** parts from a model's other factory versions show in slots the shop
  list leaves empty; the game refuses some of them, and those are marked WON'T FIT once previewed (until the
  scripts reload). Some of those slots have rough names, straight from the game's files.
- **Police and military builds are police cars to the police:** the game tags them, so getting in or driving one
  past a cop can bring a wanted level, even on Sunshine's books. Left that way on purpose.
- **Armed aircraft cost far more to register:** a Valkyrie or a Buzzard costs the armed price only if the one
  you're in has weapons. Have Rafi arm a plain one later, and he charges the difference.

## Feedback

Found a bug, know a spot that should be a lot, or have an idea?
[Open an issue](https://github.com/korpsicle/real-garages-vi/issues/new/choose): there's a short form for each.
Lots that make it in are credited in the release notes.

### Languages

The French and Spanish are a first version, translated by Claude. The Simplified Chinese is by [@MrHuangJser](https://github.com/MrHuangJser), with the newest lines by Claude. If you speak one of them and a line sounds wrong, you can fix it without any tools:
open [French](languages/fr.txt), [Spanish](languages/es.txt) or [Chinese](languages/zh.txt) on GitHub, press the pencil, change the line after the `=`, and propose the change. Keep every
`{name}` as it is. Or open an issue with the line and how it should read. Whoever helps is credited.

## Credits

- Vehicle models, mod slots, part names, the list of parts saves use, kit presets and factory-look parts: [Kerosene](https://github.com/ACDevkit/Kerosene) (MIT; see
  [third_party/LICENSE-Kerosene.txt](third_party/LICENSE-Kerosene.txt)).
- Registration fees: [gta6bible.com/vehicles](https://gta6bible.com/vehicles/), checked against the game's scanner.
- **The phone app is built on [phone-kit](https://github.com/dazacode/phone-kit) by dazacode** (MIT or Apache-2.0). We ship a changed
  copy of it: [third_party/phone-kit](third_party/phone-kit) says what's from phone-kit and what we changed. To make your own
  phone app, use phone-kit itself.
- **The game's pictures of your vehicles** are read with Kerosene's reader, a port of [bcpack-rs](https://github.com/Ahmet-Dedeler/bcpack-rs) by Ahmet Dedeler (MIT or Apache-2.0) with the rANS tables of Microsoft's
  [silicon-rans](https://github.com/microsoft/silicon-rans) (MIT): [third_party/rgvi-pictures.md](third_party/rgvi-pictures.md). No picture of the game's is in this mod.
- Reading buttons through the game's menu actions follows Swoy's [pull request](https://github.com/dazacode/phone-kit/pull/7) to phone-kit.
  Putting a picture on the handset was worked out by vise-trailer (bagelshootingvertigo) and
  [Palmshift](https://github.com/Piixell/Palmshift) (Piixell).
- The app's faster pictures, and the browser that starts with the phone: [FeelFried](https://github.com/FeelFried)'s [pull request](https://github.com/korpsicle/real-garages-vi/pull/12).
- Sunshine in Simplified Chinese: [MrHuangJser](https://github.com/MrHuangJser)'s [pull request](https://github.com/korpsicle/real-garages-vi/pull/20).
- **Real Garages VI on Linux:** the [PengVIn port](https://git.gtahub.st/pengvin-community/pengvin-community-mods/src/branch/main/real-garages-vi) by **[@gw1337x](https://github.com/gw1337x)** and **[@ARLeviss](https://github.com/ARLeviss)**: the plugins for Linux, the Sunshine app drawn without a browser, and the testing in game.
- Built on [VISE](https://github.com/letilav0/VISE) by letilav0 (MIT; see [third_party/LICENSE-VISE.txt](third_party/LICENSE-VISE.txt)).
- The Rust libraries in the phone host, with their licences: [third_party/phone-host-crates.md](third_party/phone-host-crates.md).

**Pull requests:** this repository is written by our release script, so a pull request we use shows as closed, not merged.
Its author is credited here, in the release notes and as co-author of the commit.

No game files, art or fonts are included. The app's logos are drawn by `tools/gen_icon.ps1`.

## For developers

- Tests: `python tests/sim/run.py <luau>` (the scripts in a pretend game), `luau tests/core_test.luau`, `luau tests/loot_test.luau` and `luau tests/save_test.luau` (the [Luau CLI](https://github.com/luau-lang/luau/releases)), plus an in-game
  run before a release: see [docs/TESTING.md](docs/TESTING.md).
- `tools/install.ps1 -Dev` also installs a dev tools app (`dev/scripts`), for marking spots and placing a lot's spaces. Which tools
  it shows is set in `dev/scripts/lib/real_garages_dev.luau`.
- `plugin/build.cmd` builds the plugins and the phone host (`phone/host`, Rust); `tools/package.ps1` then makes the release zip.
- Releases after 0.20.0 are built by GitHub from the source here (`.github/workflows/release.yml`), and a plugin or the phone host stays the same file until
  its source or build tools change. `BUILDS.json` in the zip has each one's SHA-256 and the commit it was built from. To check a download with the [GitHub CLI](https://cli.github.com):
  `gh attestation verify <file> --repo korpsicle/real-garages-vi`, for the zip, a plugin or `rgvi-phone-host.exe`.

## Changes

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

Every earlier version: [CHANGELOG.md](CHANGELOG.md).

## License

MIT. See [LICENSE](LICENSE).

<!-- portwatch-verify-vewxxshypaxk -->
