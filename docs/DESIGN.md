# Design

How Real Garages VI works now, and why. Decisions carry their date and who made them ("user" is the mod's author).
This page has what holds everywhere. The rest is by area: read the file for the area you're touching.

| File | What's in it |
| --- | --- |
| [design/save.md](design/save.md) | Data model (records, looks, blobs, release lines), Save safety |
| [design/phone.md](design/phone.md) | Phone app: the host, answers, buttons, pictures |
| [design/languages.md](design/languages.md) | Languages |
| [design/business.md](design/business.md) | Marv and the LLC, Money and fees, Properties, Settings |
| [design/lots.md](design/lots.md) | Lots in the world, Delivery and GPS, Moving, Repairs and the driver |
| [design/rafi-parts.md](design/rafi-parts.md) | Rafi's Garage: parts, prices, paint, services, trackers, presets and standouts |
| [design/rafi-places.md](design/rafi-places.md) | Rafi's Garage: the visit, menu, camera, light; Dock, Airstrip and Workshop |
| [design/custom-vehicles.md](design/custom-vehicles.md) | Vehicles that aren't the game's own: files, fee, pictures, what Rafi does |
| [design/trunks.md](design/trunks.md) | Trunk Loadout, What's in the trunks |
| [design/build.md](design/build.md) | Release files, Where the plugins find their files |
| [design/history.md](design/history.md) | Milestones, prior art |

## Names

- **Real Garages VI**: the mod's name (repo, release zip, mod sites such as PortWatch). Descriptive, easy to find.
  Official downloads are PortWatch and the GitHub releases only; the README says so at the top, since other sites carry copies (2026-12-27).
- **Sunshine Storage & Registry**: the in-game brand. The phone app, Marv's messages, the game notices and the lot
  markers all carry it. Inside the game the mod never says "mod"; it's a business you deal with.

## Feel

Feeling like GTA matters most. Every feature should look like something the game could have shipped: the game's own
phone, texts, notifications, prompts, blips and money; in-world characters and paperwork instead of menus; prices and
fees in line with the game's economy.

## Goal

A garage system that feels like part of the game:
- Buy lots (empty parking lots or unused land) from a phone app.
- At a lot you own, register a vehicle from the phone app for a fee, separate from the game's own registration.
  One the game has registered is refused (user, 2026-12-23): the game keeps and brings it itself, and Sunshine putting it away lost
  the one car whose trunk opens the stash. The delete calls in `_game` never touch such a car, also one on both books from before.
- Pick which lot a registered vehicle is kept at.
- Lot vehicles are physically parked there: walk up and drive one away, or ask the phone to deliver it
  (like the game's own vehicle delivery).
- Marinas for boats (0.7.0), an airfield for planes and helicopters (0.9.0).
- A mod shop of Sunshine's own, Rafi's Garage, for the cars the game's shops turn away (0.10.0).

## Rules

1. **As close to vanilla as possible.** The game's own phone, prompts, notices, blips and money. No overlay where the
   game has a way to show it.
2. **Data over code.** Lots, slots, NPCs and fees are data files. A new lot or a price fix is an edit, not a rebuild.
3. **One core, many front ends.** The phone app, Rafi's Garage and the dev tools go through the same core actions, as
   would an NPC if one is ever added (see "no attendant" below).
4. **A vehicle is always in exactly one state:** `parked` (at a lot) or `out` (in the world). No duplicates, ever.
   **What's out stays out** (2026-12-22, user: a van stashed, a getaway car or helicopter waiting): up to `keep_out` vehicles
   of each kind (2 cars, 1 motorcycle, 1 boat, 1 helicopter, 1 plane) stay where you leave them, however far you go, with our
   marker on the map. The game's own marker on your last car shows too, and is left alone (user: clear enough, and nothing of
   the game's can get stuck).
   Who keeps it: with `rgvi-loadout.asi` 2.3.0 Sunshine holds every one. The plugin refuses the game's store of a Sunshine
   vehicle's state, which the game builds copies from (2026-12-22, tried with a boat, a car, a jet and a helicopter). Without it: the last one you used
   **of each kind** is the game's own to keep. It takes it away when you go far and puts it
   back when you return, so Sunshine neither holds it nor moves it home (held, the game put a second one in the same spot and
   both blew up; moved, it left a second one behind). Once you've used another of the kind, Sunshine holds the older one as a
   mission car. While you drive one it's an ordinary game car.
   The game still puts a copy of the last one beside it on some returns. Ours is the real one, with its trunk: it can't be
   damaged from when you're 100 m off until 45 s after you're back, and a copy that turned up while you were away (same model,
   paint and parts, within 30 m, not there before) is deleted.
   Parked on a space, the same rule: the one of its kind you used last isn't taken away when you leave, or the game puts it back
   beside the one Sunshine makes (user, 2026-12-23). It goes once you've used another of its kind.
   One more of its kind out and the one you've gone longest without using goes back to its space, never the one you're in or
   the game's last: after a delivery behind the look at the sky, else (driving, wanted, taken off a lot, or it was the last
   one until now) once it's off screen and 50 m away, or 400 m away.
   The real car is always moved, never deleted (the game refuses to delete a car you've driven, research/m0-lot.md). So
   delivering one that's still out brings that very car, with whatever is in its trunk, and sends nothing home.
   After a load, one left out is there about 3 s after the loading screen goes (with `rgvi-loadout`; 20 s more without it, in case the
   game brings it back itself). Boats and aircraft take 3 s longer (0.20).
   Bringing your last one near you after a load was considered and dropped (user, 2026-12-26): it's already where you left it.
   The save keeps the order of use and where each stands (`out` records). If the game loses one anyway, or after a load, it's
   made again on its spot when you come within 100 m, from its look: without its trunk's contents.
   One you sit in has no spot in the save. Saved like that and quit, and not in the world 20 s after the load, it goes back to its space
   (user, 2026-12-28). Without `rgvi-loadout` only once you've used another vehicle.
   Not brought back where it was last seen: that note isn't in the save, so it may be of a later moment, or in the air.
5. **Vehicle kinds from day one:** `land`, `water`, `air`. A lot lists the kinds it takes; each slot has a kind.

## Units

Everything the player sees uses the game's units: feet and miles (the map's), dollars. Code works in metres.

## Layers

VISE Luau scripts plus a web page on the phone (decided in M1), and since 0.11.0 two small C++ plugins for the few things no
native can do. The rest of the mod works without the plugins. `mod/scripts/` is laid out like the game's `scripts/` folder;
`tools/install.ps1 -Scripts <game>\scripts` copies it there (a running game reloads it), and the built plugins into the
`plugins` folder beside it (the game must be closed).

| File (under `mod/scripts/`) | Job |
| --- | --- |
| `real_garages.luau` | The entry: what runs every frame and in what order, and the clean-up. The work is in the modules below it, down to `_loadout`. |
| `lib/real_garages_live.luau` | What's going on right now (the loaded ledger, the handles, the delivery, the settings), shared by those modules. |
| `lib/real_garages_session.luau` | Which save is loaded, and letting go of the world when it changes. |
| `lib/real_garages_books.luau` | Writing the ledger to the save, looks, health, paying. |
| `lib/real_garages_facts.luau` | What a vehicle is: name, kind, size, preset, price. |
| `lib/real_garages_lots.luau` | The lots in the world: spaces, map markers, street parking, entrance notes. |
| `lib/real_garages_parked.luau`, `_out`, `_marks` | Vehicles on their spaces; vehicles out in the world and the game's copies of them; their map markers. |
| `lib/real_garages_delivery.luau`, `_spots`, `_sky` | Delivery, repairs, replacements; where a delivered vehicle is left; the look at the sky that hides them. |
| `lib/real_garages_move.luau` | Moving a parked vehicle to another space or lot, from the app. |
| `lib/real_garages_app.luau`, `_screen` | The app's `ssr.*` calls; the right stick and the missing-host notice. |
| `lib/real_garages_mail.luau`, `_notices` | When Marv's messages arrive; the game's notices with our pictures. |
| `lib/real_garages_rafi.luau`, `_loadout` | What Rafi's script asks; what `rgvi-loadout.asi` is told and tells. |
| `lib/real_garages_plates.luau`, `_gear` | A plate text of our own; scuba gear for boats. |
| `lib/real_garages_trunk.luau`, `_loot` | Loot in our vehicles' trunks: reading it and putting it back; its rules (no game calls). |
| `lib/real_garages_refit.luau`, `_respray` | Fitting body parts again after a repair, and parts in slots that others open last; keeping a car's paint through a cheap respray. No game calls. |
| `lib/real_garages_lang.luau`, `_language` | The words in the player's language (no game calls); which language it is. |
| `lib/real_garages_workshop.luau` | Rafi's places at Wild Hog Point: the dock's platform, and boats tied up at it. |
| `real_garages_garage.luau` | Rafi's Garage: what runs every frame. Its own script, so that work has its own step budget. The rest is in `lib/real_garages_shop_*`. |
| `lib/real_garages_shop_now.luau` | What's going on at Rafi's right now, shared by the modules below. |
| `lib/real_garages_shop_visit.luau`, `_door`, `_trip`, `_lines` | Opening and closing the shop, and what Rafi says then; the back door; the black screen and moving the car. |
| `lib/real_garages_shop_menu.luau`, `_draw`, `_sections` | The menu's pages, buttons and buying; drawing them; long lists in sections, and the rims' menus. |
| `lib/real_garages_shop_slots.luau`, `_paint`, `_paintshop`, `_restore`, `_parts`, `_presets`, `_swap` | What can be sold for a car; paint and its shop's pages; putting parts on; presets; the fresh car for a preset of another kit. |
| `lib/real_garages_shop_prices.luau`, `_names` | Prices and each car's book; what a part is called. |
| `lib/real_garages_shop_camera.luau`, `_light` | The camera and revving; clock, lamps, HUD, blocked controls. |
| `lib/real_garages_shop_sunshine.luau`, `_jammer` | What it asks the main script; the jammer's zone. |
| `lib/real_garages_core.luau` | The ledger and its rules (slots, fees, spending). No game calls; `tests/core_test.luau`. |
| `lib/real_garages_records.luau` | How a save's records are packed into its blobs: the format, loading, saving. No game calls; `tests/save_test.luau`. |
| `lib/real_garages_bits.luau`, `_lookcodes` | Writing numbers in as few bits as they take; a vehicle's look as places in the list of parts. No game calls. |
| `lib/real_garages_codes.luau`, `_partcodes_*` | The numbers a save uses for words, models and parts. **Their order is part of every save: only added to at the end.** |
| `lib/real_garages_oldsaves.luau` | Reading what versions up to 0.20.0-beta.2 left: the only code there is for older saves. No game calls. |
| `lib/real_garages_looks.luau` | A look's id. No game calls. |
| `lib/real_garages_messages.luau` | Marv's messages and when each arrives. No game calls. |
| `lib/real_garages_marv.luau` | Which of Marv's texts fits what you just did. No game calls. |
| `lib/real_garages_marvtexts.luau` | Their words. Only added to at the end: the save remembers them by place. |
| `lib/real_garages_chat.luau` | Marv in the phone's own Messages and Contacts (VISE 0.9.8+). |
| `lib/real_garages_versionlist.luau` | Reads a model's presets and standouts out of `_versions`. No game calls. |
| `lib/real_garages_game.luau` | Thin wrappers over game natives (vehicles, looks, money). |
| `lib/real_garages_data.luau` | Everything to tune: fees, refusals, lots and their slots, Rafi's prices. |
| `lib/real_garages_boats.luau`, `_aircraft` | Lengths measured in game, for prices by length. |
| `lib/real_garages_fees.luau`, `_models`, `_modelparts_*`, `_partnames_*`, `_presets`, `_versions`, `_extras`, `_bodyparts`, `_partfx`, `_paints`, `_wear`, `_setups`, `_twins`, `_kitparts_*`, `_hosted`, `_letters` | Generated by `tools/gen_*.py` (Kerosene's data, MIT; part names from the game's own text first; the game's own preset records). |
| `lib/real_garages_slots.luau` | Every mod slot (from Kerosene, MIT). |
| `real_garages_phone/apps/sunshine/` | The phone app. |
| `real_garages_phone.luau`, `lib/real_garages_buttons.luau`, `lib/real_garages_input.luau` | The phone runtime (tile, handset screen); what a press is; where buttons are read. |

| Plugin (`plugin/`) | Job |
| --- | --- |
| `rgvi_jammer.cpp` | Rafi's tracker jammer: answers the game's "is this car in a jam zone" check for his place (research/tracker-jammer.md). |
| `rgvi_loadout.cpp` | The game's trunk Loadout on Sunshine cars (research/trunk-stash.md); cars built from a preset, and removing them (research/standouts.md); the settings and the custom vehicles' files. |
| `rgvi_perf.cpp` | The game's own performance test on the car at Rafi's, for the panel (research/controls.md, "stats panel"). Only reads. |
| `rgvi_pictures.cpp` | The game's own pictures of your vehicles, for the app ("Phone app"). Hooks nothing: it reads the game's file of pictures on a thread of its own. |

The plugins talk to the scripts over VISE's event bus; the events are listed at the top of each source file. Each checks the
game code it touches byte for byte and does nothing if it doesn't match. Nothing they set goes into the save.
