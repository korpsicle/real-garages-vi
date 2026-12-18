# Design

## Names
- **Real Garages VI**: the mod's name (repo, release zip, mod sites such as PortWatch). Descriptive, easy to find.
- **Sunshine Storage & Registry**: the in-game brand. The phone app, Marv's messages, the game notices and the lot
  markers all carry it. Inside the game the mod never says "mod"; it's a business you deal with.

## Feel
Feeling like GTA matters most. Every feature should look like something the game could have shipped: the game's own
phone, texts, notifications, prompts, blips and money; in-world characters and paperwork instead of menus; prices and
fees in line with the game's economy.

## Units
Everything the player sees uses the game's units: feet and miles (the map's), dollars. Code works in metres.

## Save safety: zero footprint
Uninstalling the mod must leave every save exactly as playable as if the mod had never been there.

- **Mod state lives in the mod's own files and in one VISE save blob** (`vise.gameui.save_set`, ours alone, ignored
  and kept by the game; see research/m0-money-values-saves.md). The blob is the small ledger and reverts with the save;
  the big data (vehicle looks, message history) is in our files, keyed by playthrough. Nothing in the game's own data.
- **Everything the mod puts into the game is temporary and re-created each session:** the app tile, Marv's
  messages, map markers, parked vehicles. On load the mod adds them again from its own files; if the
  mod is gone, nothing is there to break.
- **Allowed changes to the save are only vanilla ones**: cash spent on fees, a vehicle the player drives off with and
  keeps the game's way. A plain save without the mod would hold the same kinds of values.
- **Nothing is written into the game's own lists** (phone message threads, contacts, the game's garage, personal
  vehicle) unless a test proves it never reaches the save, or the mod removes it before every save.
- **Uninstall test**, required before any feature ships, and repeated for every new kind of thing the mod adds:
  1. Back up a save. Install, play the feature, save in game (manual and autosave).
  2. Remove the mod. Load that save: phone (messages, contacts, apps), map, garage, wardrobe, mission flow.
  3. Compare the save files before and after for anything the mod alone could have put there.
- **The mod never touches save files directly.**
- **Money is final, like the game's own purchases.** Check everything first, charge last, refund at once if the last
  step fails. A quit without saving puts back both the money (the game) and our ledger (the save blob).
- **Uninstalling (decided 2026-12-17):** (1) now: say plainly that registered vehicles live in the mod; their records
  stay in the mod's files, and reinstalling brings them back as they were. (2) later: a "close the business" flow in
  the app that hands the vehicles out one by one so the player can put them in the game's own garages. (3) maybe,
  someday: hand them to the game's own garage system (needs research, touches the game's data).

- **Unsaved progress must match the game.** If the player pays a fee and quits without saving, the cash comes back
  in their save, so the mod's record of that purchase must roll back too. The mod keeps committed state (matches the
  last game save) apart from pending state (since then), and promotes pending only when the game saves. Vice Life
  has exactly this gap (its ownership is per game folder and survives a quit without saving): we must not.

Research (M0): do VISE phone messages, contacts and app tiles reach the game's save? Do spawned vehicles get picked up
by the game's own vehicle saving (e.g. one left near the player at save time)?

## Phone app: phone-kit
The app is a [phone-kit](https://github.com/dazacode/phone-kit) app (MIT OR Apache-2.0, 0.3.0, VISE 0.5.2+, WebView2):
a web page (HTML/CSS/JS) drawn on the handset's own screen, with a tile on the iFruit home screen, d-pad focus
navigation and shadcn-vi components. Shipped as `scripts/phone_kit/apps/sunshine/` (`app.json`, `index.html`, icon).
- The page asks the game through `phone.call(...)`; our own Luau script answers (`phone_kit.call` /
  `phone_kit.reply`) and pushes updates (`phone_kit.to_page`). So the core's front door is Luau on VISE.
- Built-ins: `money.get` (cash, bank), `notify(text)`, `clock`. `money.move` only moves cash to bank, so fees still
  need a spend path (Kerosene's MIT wallet code, or Vice Life's wallet plugin as a separate install).
- Budgets shared with other mods: 8 added tiles in all, 16 VISE pictures, WebView2 ~300-500 MB while an app is open.
- Testable without the game: `phone-kit-host.exe --render <app> --demo --pad "down,a"` writes frames to disk.
- **No phone texts in VISE 0.5.2** (phone-kit's design notes: "writing phone texts or reminders" not possible). The
  lawyer's messages therefore live **inside our app** (an inbox screen, the mod's own files), announced with the game's
  notice. This is also the zero-footprint answer. Real texts only if a later VISE adds them and they pass the uninstall
  test.

## Onboarding: forming the LLC
1. **First contact.** After loading a save with the mod installed (and once the phone is available in the story), a
   game notice says a lawyer is trying to reach you, and the Sunshine app opens on his message (the app's inbox, see
   Phone app): a short, in-character welcome. Leonida's vehicle laws are a nightmare, a company
   with its own lots and registry would solve that, and they can set it up. This is how players learn the app belongs
   to the mod.
2. **The fee.** Forming *Sunshine Storage & Registry LLC* costs a one-time lawyer fee, paid with the game's cash
   (from the app or in reply to the lawyer). Until then the app shows only the pitch and the fee.
3. **Established.** A confirmation text ("paperwork's filed, you're in business"), and the app unlocks: lot listings,
   then registration and the fleet once a lot is owned.
4. **Once only per save.** The LLC is part of that save's state, like everything else the mod records.

Open: the lawyer as a contact (VISE `phone.contact` needs `phone_contacts=ready`) or messages only; the fee
amount; whether forming the LLC waits for a story point beyond "the phone works".

## Goal
A garage system that feels like part of the game:
- Buy lots (empty parking lots or unused land) from a phone app.
- At a lot you own, register a vehicle from the phone app for a fee, separate from the game's own registration.
- Pick which lot a registered vehicle is kept at.
- Lot vehicles are physically parked there: walk up and drive one away, or ask the phone to deliver it
  (like the game's own vehicle delivery).
- Later: more lots and marinas, planes and helicopters (hangars, helipads).

## Rules
1. **As close to vanilla as possible.** The game's own phone, prompts, notices, blips and money. No overlay where the
   game has a way to show it.
2. **Data over code.** Lots, slots, NPCs and fees are data files. A new lot or a price fix is an edit, not a rebuild.
3. **One core, many front ends.** The phone app and the Field Tools call the same core actions, as would an NPC if
   one is ever added (see "no attendant" below).
4. **A vehicle is always in exactly one state:** `parked` (at a lot), `out` (in the world), `delivering`,
   `destroyed`. No duplicates, ever. A car that's `out` belongs to the game (its "last car" system): we never delete it.
   It's back at the lot once the player used another car and it's gone, or when driven onto its slot
   (research/m0-lot.md). The game never clears a car a script created, so Sunshine collects an out car itself, like
   the game's own personal vehicles: once you've used another vehicle, it isn't your last car, you're over 400 m
   (a quarter mile) away and it's off screen, the real car is moved back onto its slot (frozen until you're near and
   the ground is loaded). Not deleted: the game refuses to delete a car you've driven.
5. **Vehicle kinds from day one:** `land`, `water`, `air`. A lot lists the kinds it takes; each slot has a kind.

## Layers
Platform (decided in M1): VISE Luau scripts plus a phone-kit app, no compiled plugin. `mod/scripts/` is laid out like
the game's `scripts/` folder; `tools/install.ps1 -Scripts <game>\scripts` copies it there (a running game reloads it).

| File (under `mod/scripts/`) | Job |
| --- | --- |
| `real_garages.luau` | The entry: the save ledger's sync, the app's `ssr.*` calls, the lot world (spawn, park, take out). |
| `lib/real_garages_core.luau` | The ledger and its rules (encode/decode, slots, fees). No game calls; `tests/core_test.luau`. |
| `lib/real_garages_looks.luau` | Looks: pack, id, the append-only store. No game calls; tested with the core. |
| `lib/real_garages_game.luau` | Thin wrappers over game natives (vehicles, looks, money). |
| `lib/real_garages_data.luau` | Everything to tune: fees per model and per category, refusals, lots and their slots. |
| `lib/real_garages_models.luau` | Every vehicle model's key, name and category (`tools/gen_models.py`, from Kerosene, MIT). |
| `lib/real_garages_slots.luau` | Every mod slot (from Kerosene, MIT). |
| `phone_kit/apps/sunshine/` | The phone app. |

## Data model
Lots are in `lib/real_garages_data.luau` (VISE Luau has no file reading, so data is a Luau table; editing it is still
an edit, not a build): id, name, price, kinds, radius (how close you must be to register there), slots as
`{ x, y, z, heading }` (radians). The app's field tools place slots in game and log the lines to paste.

Per save (the ledger, `lib/real_garages_core.luau`, in the save blob): LLC, owned lots, and each vehicle's id, model,
lot, slot, state (`p`/`o`) and look id. About 50 bytes a vehicle: 60 fit in the 4 KB blob.
Looks (in `vise.storage`, 64 KiB, append-only): base64 of the fitted part hashes, keyed by a hash of that text. A
fully modded car is about 1 KB. When the store passes 48 KB, the oldest looks the current ledger doesn't use go.

## Fees
**Registration matches the game's own fee, 1:1** (decided 2026-12-17): what the game's scanner quotes for that model.
Mods don't change it (a stock and a fully modded Zorrusso both scan at $87,400). The game has no price we can read
yet, so a fee comes from, in order: `fees` in `lib/real_garages_data.luau` (confirmed in game by us: Zorrusso $87,400,
Cavalcade XL $28,250, XLS $16,000, Animus $8,650); `lib/real_garages_fees.luau`, 125 models matched on a saved copy of
gta6bible.com/vehicles (players' in-game readings; `tools/gen_fees.py`; it agrees with all four of ours); else an
estimate for the category (`category_fees`, the median of the known fees), shown as "estimated" in the app and logged
with the model name so it can be added.
Boats (0.7.0): the state doesn't register them, so Marv documents them at **$500 a foot**, rounded to $50 (min
$2,500), from each model's length as the game gives it (`GET_MODEL_DIMENSIONS`, measured into
`lib/real_garages_boats.luau`; a boat missing there is measured when registered). A lot lists the kinds it takes
(`kinds = { "land" }` or `{ "water" }`); marinas take boats only, and `max_len_m` caps a slip's boat. Boats are found
with `GET_CLOSEST_VEHICLE` flags 12294 (70 and 0 never return a boat), put on the water's surface
(`GET_WATER_HEIGHT_NO_WAVES`) and anchored in their slips (`SET_BOAT_ANCHOR`), the anchor up when you take one out.
Delivery waits 4 s (`delivery.eta_s`), then searches rings from 35 m out for a road point with a curb
(`IS_POINT_ON_ROAD`). Dirt and gravel tracks aren't road to the game, so when no ring has one, the rings are searched
again with `PATH::_IS_POINT_NEAR_ROAD` for ground flat for a whole car, dry, clear for 7 m, lined up with the track.
Set GPS (`HUD::_SET_NEW_WAYPOINT_AT_COORD`) goes to a parked vehicle's space, an out one's position or where it was
last seen; a lot with an `entrance` (a long pier) or a marina is reached from its entrance or marker, since GPS routes
by road and finds no way out to a slip. A lot's `entrance_note` is a notice at that entrance, once a session.

Delivery by water: open water near you, at least 1.5 m deep (no ground or pier above that), nothing within the boat's
length, searched 30-220 m out.
Aircraft, trailers and trains are refused until hangars exist.
Research, later and carefully (a wrong call can fault the game): the scanner probably reads the vehicle item's cost
from the game's item database (`ITEMDATABASE::_ITEMDATABASE_GET_ITEM_SHOP_COST` and the acquire-cost natives; their
arguments are only guessed so far). That would give every model's real fee.
Starter prices: LLC $25,000, Vice Noveltease $40,000 (2 spaces).

## Milestones
- **M0 research:** ~~phone app~~ (done, docs/research/m0-phone.md), whether phone texts/contacts/tiles reach the save (uninstall test), a spawned car that survives leaving and coming back, an attendant
  with a prompt (later dropped), taking money, a vehicle value source, which save is loaded.
- **M1 (done 2026-12-17, passed in game):** the ledger in the save blob, looks in the mod's storage, one lot with 2 slots,
  the LLC fee, buying the lot, registering at the lot, cars parked for real, taking them out and parking them again.
  The phone app is already the way in (the lawyer's letter, Lots, Register, My cars), so M2 shrinks to the texts.
- **App redesign (2026-12-17):** native-style screens after the phone's own apps (Messages, Contacts, BuckMe, the
  property app, My Vehicles): list to detail with B for back, a confirm sheet for money, the right stick scrolls.
- **M2 (done 2026-12-17, passed in game):** Marv Tolliver's messages, in the app (real phone texts are written into
  the save for good). They arrive on events (intro, LLC, first lot, first car, full lot, five cars, new listing) after
  a delay, as card notices with Marv's monogram; `msg` records in the ledger roll back with the save
  (`real_garages_messages.luau` holds the words).
- **M3 (done 2026-12-17, passed in game):** phone delivery. The real car is moved when there is one, else made new
  with its look; it's left at a road's curb 35-110 m away (behind you first), facing with traffic, with the game's
  personal-vehicle map marker (`BLIP_STYLE_PERSONAL_VEHICLE`, which draws) until you get in. Roads are found with
  `PATH::IS_POINT_ON_ROAD`: the node natives write to aligned out-pointers Luau can't give. First try landed mid-lane
  under a bus; the curb rule fixed it.
- **M3.5 (v0.5.0, passed in game 2026-12-17):** paid delivery, repairs and the driver. Without a driver, a delivery is Marv's sketchy
  guy: $20 + $30 a mile (from the car to you), cash. Every delivery comes repaired; you pay for the repair: damage
  (the worse of engine and body health) x 5% of the car's registration fee. Health is kept in the ledger (for
  the repair bill) but NOT put back on a car shown again: on 1.0.2.1 setting engine/body health on a freshly made
  car wrecked it at once (66/58 read back 100/100, then it burned out), and the wreck handling then made a chain of
  52 burnt copies before it was stopped. A wreck on a space is now fully damaged on the books and not replaced that
  session. Then, set a few seconds after the car appears: body health works (58% read back 54% a moment later);
  engine health below 1.0 wrecks a car we made, and 660 on the old 0-1000 scale is capped at full. So a parked
  car comes back with its body damage (weaker, no dents) but a healthy engine; the engine damage only counts
  toward the repair bill. A wreck counts as fully damaged. Once you own land, Marv offers Rafi, driver & mechanic, for $25,000
  (one time): 5 free deliveries (repairs included) per in-game day, counted when the clock passes midnight. The
  offer's text also covers what the mod already does: cars at crime scenes are never impounded.
- **M4 (v0.6.0, passed in game 2026-12-17):** more lots and their map markers.
  - Lots: Chip's Back Lot (Key Lento, 1 space, behind a working Pay 'n' Spray), 10th Avenue Lot (La Perle, 3 spaces,
    the cheapest per space, across from a gang house: flavour only), Ocean Beach Parking, Level 2 (6 spaces, $300,000,
    a parking garage by the street racers).
  - Markers: the game's garage/property styles are short-range (radar and nearby destinations only), so lots use
    styles of our own parented to `BLIP_STYLE_SAFEHOUSE`, which the pause map shows (unfilterable), with the Sunshine
    logo and the lot's name. Parented to the garage style they stay short-range.
  - Street parking: the game's parked-car generators are off over your lots' spaces (not in the save).
  - Cars in the way: game cars of population type 6 or 8 (8 includes a gang hangout's) on a space, or turning up on
    top of one of ours, are cleared once off screen and not right beside you, or 120 m off. A hangout's own car spots
    are best avoided: the 10th Avenue spaces were moved behind them.
  - Off the books: a vehicle with no known price in Emergency & Military, Police & Service or Industrial & Utility
    (the game won't register it) costs 3x its category's fee; other unknown prices are estimates; scanned prices
    (Emerus, Tempesta) override the site's list.
  - Never a car made on top of you; wrecks on a space aren't replaced that session.
  - Deleting a copy we made often fails after you've driven off, with DELETE_ENTITY and DELETE_VEHICLE alike (no
    crash); such a copy is handed back to the game and reused when you're back. Untried: `_DELETE_ENTITY_DEFERRED`.
- **Pushed back (2026-12-17): no attendant.** A lot attendant is out of character for a company that buys old lots
  and stays under the radar; everything goes through Marv on the phone, and Rafi does the fixing. Registration
  stays in the app. If an NPC is ever added, it's **Rafi at the lots**, interactable (repairs, a word or two). Notes
  kept for that: `VISE::_CREATE_PED`, spawned near and removed far like the parked cars, invincible;
  `vise.gameui.prompt` / `group` for the game's own button prompt; the game's subtitle bar for his lines; no custom
  voice, but generic greetings from the ped's own voice bank play (docs/re-deep/ambient-speech in VISE);
  `GET_PLAYER_INTERACTION_TARGET_ENTITY` and the game's greet as an experiment. Risks: shootouts and missions
  scaring him off (calm-ped natives to check), prompts belong to the script thread and need rebuilding after a
  reload. Anything he does stays a script function the app can call too.
- **M5:** boats (done in 0.7.0: Peacock Bay, Pier 2; 0.8.0: Manatee Harbor) and aircraft.

## Open questions
- Rafi at the lots (if ever): which ped model, so no story character appears twice.

## Prior art to study
- Kerosene (`research/vehicles/NOTES.md`, Saved Vehicles, `src/trackers.cpp`, `research/cash/NOTES.md`).
- Persistent Cars (affifuddin-hazam/persistent-cars): keeping cars parked across loads.
- Vice Restoration (HailLucifer666/Vice-Restoration): garages, insurance, road-aligned delivery.
- Vice Living (pictoe/vice-living): six phone-kit apps; garages = ~140 house garages no mission uses, park by driving
  up to the door, cars kept with paint and parts, Bring It Here. Its own code has no licence (only its Kerosene parts
  are MIT): study only, never copy. Overlaps our idea; ours differs in lots with cars physically parked, the
  registration desk and the LLC.
- Vice Life (Mishkile/vice-life, GPL-3.0, no phone code): buying places through the game's own prompts, notices and
  map marks; its wallet plugin moves real cash and bank money through the game's own inventory transactions, with a
  journal written before money moves. GPL-3.0: study it, or depend on its wallet as a separate plugin; copying its
  code makes our mod GPL-3.0 too.
- VISE `docs/game-ui-framework.md`, `docs/re-deep/phone-3d-apps-1.0.2.1.md`.
