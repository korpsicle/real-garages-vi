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

- **Mod state lives in the story save, in VISE's save blobs** (`vise.gameui.save_set`, ours alone, ignored and kept by the game;
  see research/m0-money-values-saves.md), so it goes back with the save. Nothing in the game's own data, and nothing about a playthrough in files of ours.
- **The mod never touches save files directly.**
- **Money is final, like the game's own purchases.** Check everything first, charge last, refund at once if the last
  step fails. A quit without saving puts back both the money (the game) and our ledger (the save blob).
- **Uninstalling (decided 2026-12-17):** (1) now: say plainly that registered vehicles live in the mod; their records
  stay in the save, unread, and reinstalling brings them back as they were. (2) later: a "close the business" flow in
  the app that hands the vehicles out one by one so the player can put them in the game's own garages. (3) maybe,
  someday: hand them to the game's own garage system (needs research, touches the game's data).

- **Unsaved progress must match the game.** If the player pays a fee and quits without saving, the cash comes back
  in their save, so the mod's record of that purchase must roll back too. The mod keeps committed state (matches the
  last game save) apart from pending state (since then), and promotes pending only when the game saves. Vice Life
  has exactly this gap (its ownership is per game folder and survives a quit without saving): we must not.

Settled in M0 (research/m0-money-values-saves.md): the game's own phone texts stay in the save for good, so Marv never
uses them (his conversation in Messages is VISE's, in memory). The save blob reverts with the save and is kept, unread, when the mod or VISE is gone.

## Phone app: our own phone host
The app is a web page (HTML/CSS/JS) drawn on the handset's own screen, with a tile on the iFruit home screen and d-pad focus
navigation. It ran on [phone-kit](https://github.com/dazacode/phone-kit) until 0.16.0. Since then we carry a renamed copy of
phone-kit 0.3.0 (MIT OR Apache-2.0, `third_party/phone-kit`), with our freeze fix (dazacode/phone-kit#2) in.
- **Why our own** (user, 2026-12-22): phone-kit has had no commit since 2026-12-14 and no answer on its pull requests, we
  couldn't fix the freeze or the input, and players had two mods to install. Renamed, because several mods share phone-kit's
  files and the last one installed wins. Rejected: VISE's `phone_app` (drawn over the screen, not on the phone, and needs the
  overlay on); drawing it all in Luau or in a plugin (works, as Palmshift and PumpDump do, but means rewriting the app).
- **The parts,** kept apart so either end can be replaced if VISE learns to draw on the phone:
  `phone/host` (Rust, WebView2: page to JPEG frames) -> `plugin/rgvi_phone.c` (starts it, carries the messages) ->
  `real_garages_phone.luau` (the tile, the handset's screen, the buttons). The page's side is `real_garages_phone/sdk/phone.js`.
- **Beside phone-kit:** nothing is shared. Events are `rgvi_phone.*`, the browser profile is
  `%LOCALAPPDATA%\real-garages-vi\WebView2`, the log `real_garages_phone.log`, pages come from `https://app.rgvi-phone/`.
- The page asks the game through `phone.call(...)`; our own Luau script answers (`rgvi_phone.call` /
  `rgvi_phone.reply`) and pushes updates (`rgvi_phone.to_page`). The one built-in is `notify(text)`.
- **No answer from the host** 45 s into a save: one notice. VISE is out of date (`vise.version()`, `Data.vise_abi_minor`; an old VISE
  refuses the plugins, GitHub issue 5, 2026-12-23), or else files are missing: reinstall the mod.
- **One press, one message** (GitHub issue 4). In phone-kit the plugin sends keys and the script sends pad buttons, so where
  something plays a pad from the keyboard, a press arrives twice: rows skipped, Buy confirming itself. Reproduced in game
  with phone-kit and VISE's `vise-mnk` on, no controller plugged in (2026-12-22). Here only the script reads buttons: `lib/real_garages_buttons` takes a button as held while the
  keyboard or the pad holds it, and only a change from neither to held is a press. Arrows repeat; A and B don't.
- **Any compatibility layer** (user, 2026-12-22). Each button is read from the game's own menu actions first, as VISE's menus
  do: whatever brings a pad or keyboard into the game ends there, with the player's own bindings, so the app never needs to
  know the layer. Then VISE's pad, then fixed keys (arrows, Enter, Backspace, Esc) in case neither answers. The log says once
  which source each button came through. The actions are blocked while the app is open and no native reads a blocked one, so
  each is allowed, read and blocked again in one go (from phone-kit's PR #7, by Swoy). Tried on one layer so far. The game's own
  on-screen hint for Back showed R whatever was bound; it isn't ours.
  Rafi's menu reads up, down, A and B the same way, through the same file. Not its camera keys, nor G at his door.
- **A new game starts empty** (2026-12-23). It loads no save, so the ledger of the story before stayed loaded and went into the new one's saves. The game has a random id per story,
  kept in its saves (research/m0-money-values-saves.md): `rgvi-loadout` 2.5.0 reads it (`rgvi.story.ask`, `rgvi.story`), the ledger keeps it (`story`, folded to 8 hex digits), and another
  id four answers in a row (about 8 s, world loaded) means a new game (`Session.check_story`). A ledger without an id takes the current one. Nothing else is touched: the older
  story's saves have their own records. Without the plugin there's no check.
- **The starter deal** (user, 2026-12-23), so a new player can keep a car in chapter 1, with no BuckMe yet: Marv's first text gives one free space (`house`, `starter = true`
  in the data: never listed or sold, one land vehicle) and one free registration (`gift` in the ledger). Any other registration costs what it always did, so it waits for BuckMe. The LLC
  isn't needed for that space, and is for everything else: lots, the driver, listings. Marv pitches it once the free registration is used and BuckMe holds the fee; the app
  offers it on the home screen all along. A company from before 0.20 gets the space with a text of its own, without the free registration.
  - No text of his arrives in a mission, a cutscene, a conversation or while you're on the phone, or within 10 s of one (`G.free_roam`, `Mail.tick_free`): the story opens with a character who has no phone.
  - The Ganado is refused until there's an LLC: it's the player's story car in chapter 1, and the game doesn't mark it as registered.
- **Payments go the game's way** (user, 2026-12-23): $1 to $999 in cash, or with BuckMe when your pocket is short; $1,000 and up only with BuckMe (`Core.in_cash`, `G.pay`).
  Never split. A refund goes back where it was paid from: Rafi's book keeps how much of a car's total was cash. The app's sheet says which one pays.
- **The bank balance at Rafi's has BuckMe's own icon** (2026-12-23), drawn from the player's game files, not a copy or a look-alike of ours.
  It goes away for 6 s when money moves: the game shows its own display in that corner then (0.20, user).
  The digits are in the game's bold menu font: its own money font is out of a script's reach (docs/research/controls.md).
- **Rafi's camera goes to the part you're browsing** (2026-12-23): a side of the car per kind of part (`lib/real_garages_views`, by words in the
  slot's name), placed by the model's own box and wheel bones, so it fits any vehicle. Backing out of a part goes back to the three-quarter
  view. Paint, liveries and anything unknown leave the camera alone. The right stick takes over at any time.
- **It's night while you browse Lights at Rafi's** (2026-12-23), with the headlights and roof lights on, and the hazards on Turn Signal Tint, so tints and
  colours show; the rest of the shop stays at noon. **The clock is never set later than the real time**: the game's fitness app took the jump from noon
  to 23:00 for hours gone by ("gains lost"). So night is 01:00, and a visit before noon keeps its own light,
  with lamps round the car before 8:00 (drawn by the game, off on Lights). The clock is stopped the whole visit and the real time comes back on leaving (or on the
  next load, if the script went down). The driver's free runs don't count days while Rafi has the car.
- **B held for 0.9 s leaves Rafi's from any page** (2026-12-23), as in the game's shops; a tap is one page back, and nothing on the first page.
- **You can rev at Rafi's on the engine's pages** (2026-12-23), as in the game's mod shops: the bonnet opens, the camera goes to the
  engine and the right trigger revs. Elsewhere the triggers zoom. The player stays held by the game's own request, which also cuts the
  throttle, so the script passes the trigger on to the car itself (docs/research/controls.md).
- **Rafi's menu is drawn by the game** (2026-12-23), as script sprites through VISE's `ui_kit_draw`, in the game's font and button icons.
  VISE's overlay, which drew it before, is off when VISE protects frame generation, and the shop then opened with no menu and no way out. The
  overlay is the fallback for a VISE without the kit; with neither, Rafi keeps his door shut and says so. The game draws 400
  script sprites a frame and each letter is one: 8 rows, and nothing but black during a trip. It looks like the game's mod shops
  (sizes from screenshots, `LOOK` in the script): dark left side, grey parent over a white title, the fading white highlight, the bank
  balance with its badge, button hints. The player is held by the game's own script state request, revoked on leaving. Not copied (user): their tabs, tiles and sub-variants on the d-pad; ours stays plain lists.
- While an app is open the script claims the phone's home screen with VISE's `overlay_set`, so other phone mods can tell.
- **0.16.0's app folder in phone-kit's** would give a second, dead Sunshine tile. The zip carries an `app.json` for it without a
  label, which phone-kit skips (user's idea, 2026-12-23; tried on phone-kit 0.3.0's host): updating switches the old app off,
  nothing is deleted, other apps stay. If that file wasn't copied, the mod hears phone-kit's app list and tells the player.
- Left out of phone-kit's: text fields and typing, raw mode, file access, moving money, the clock.
- Budgets shared with other mods: 32 added tiles (8 before VISE 0.6.0), 16 VISE pictures. Memory measured with phone-kit's
  host (2026-12-22): about 80 MB in use, 200 MB reserved, from the first time an app is opened until the game ends.
- Testable without the game: `rgvi-phone-host.exe --vise <folder>` takes the script's JSON lines on stdin
  (`{"t":"open","app":"sunshine"}`, `pad`, `reply`); `--render <app> --demo --pad "down,a"` writes frames to disk.
- **Marv writes about what you do** (0.16.0, user's idea and approved texts, 2026-12-22). Something you register, the most
  particular text first: a named standout, the model, a police or military vehicle, one that's damaged, its model year (76 models state
  one), its type. Standouts and odd vehicles always get one while he has a new one; ordinary cars the first time, then one in
  four. He doesn't repeat himself until he has run out. Also Rafi's first rebuild, tracker, factory look, armor, a wreck brought back, $75,000 on
  one car, a registration canceled, and company milestones, once each. 40 s after the fact, 40 s apart, never in Rafi's bay.
  **He only says what the script knows:** never a livery, cargo or body type (a Boxville can be a mail truck, a Mule a
  flatbed, and liveries are only numbered). Not knowing, and not caring, is the joke.
- **Marv's texts** live in our app's inbox and, since 0.15.1 with VISE 0.9.8+, in the phone's own Messages: a bubble when
  one comes in, Up opens his conversation, and he has a row in Contacts. VISE keeps all of it in memory, so it isn't in the
  save and is rebuilt from the ledger after each load. `VISE::_ADD_TEXT_MESSAGE` stays banned: what it writes, the save
  keeps for good. Opening the conversation marks everything read in the app too. Links to a screen exist only in the app.
  With an older VISE: the app's inbox and the game's card notice, as before.

## Onboarding: forming the LLC
1. **First contact** (reworked 2026-12-23: the starter deal, under decisions). Once you're free to roam, Marv texts: a free space at a house in Key Lento, and your
   first registration on him. Before that the app says somebody will be in touch.
2. **The fee.** Forming *Sunshine Storage & Registry LLC* costs a one-time lawyer fee, paid with BuckMe from the app. Marv pitches it once the free registration is used
   and BuckMe holds the fee; his letter is in the app all along.
3. **Established.** A confirmation text ("paperwork's filed, you're in business"), and the app unlocks: lot listings,
   then registration and the fleet at the lots you buy.
4. **Once only per save.** The LLC is part of that save's state, like everything else the mod records.

Decided: Marv is messages only, no calls (he's in Contacts since 0.15.1: the objection was the save, and VISE's contacts
aren't in it), the fee is $25,000, and his first message comes about 10 s into
free roam.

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
   The save keeps the order of use and where each stands (`out` records). If the game loses one anyway, or after a load, it's
   made again on its spot when you come within 100 m, from its look: without its trunk's contents.
5. **Vehicle kinds from day one:** `land`, `water`, `air`. A lot lists the kinds it takes; each slot has a kind.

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
| `lib/real_garages_delivery.luau`, `_sky` | Delivery, repairs, replacements; the look at the sky that hides them. |
| `lib/real_garages_app.luau`, `_screen` | The app's `ssr.*` calls; the right stick and the missing-host notice. |
| `lib/real_garages_mail.luau`, `_notices` | When Marv's messages arrive; the game's notices with our pictures. |
| `lib/real_garages_rafi.luau`, `_loadout` | What Rafi's script asks; what `rgvi-loadout.asi` is told and tells. |
| `real_garages_garage.luau` | Rafi's Garage: what runs every frame. Its own script, so that work has its own step budget. The rest is in `lib/real_garages_shop_*`. |
| `lib/real_garages_shop_now.luau` | What's going on at Rafi's right now, shared by the modules below. |
| `lib/real_garages_shop_visit.luau`, `_door`, `_trip` | Opening and closing the shop; the back door; the black screen and moving the car. |
| `lib/real_garages_shop_menu.luau`, `_draw` | The menu's pages, buttons and buying; drawing them. |
| `lib/real_garages_shop_slots.luau`, `_parts`, `_presets`, `_swap` | What can be sold for a car; putting parts on; presets; the fresh car for a preset of another kit. |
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
| `lib/real_garages_fees.luau`, `_models`, `_modelparts_*`, `_partnames_*`, `_presets`, `_versions`, `_extras`, `_bodyparts` | Generated by `tools/gen_*.py` (Kerosene's data, MIT; the game's own preset records). |
| `lib/real_garages_slots.luau` | Every mod slot (from Kerosene, MIT). |
| `real_garages_phone/apps/sunshine/` | The phone app. |
| `real_garages_phone.luau`, `lib/real_garages_buttons.luau`, `lib/real_garages_input.luau` | The phone runtime (tile, handset screen); what a press is; where buttons are read. |

| Plugin (`plugin/`) | Job |
| --- | --- |
| `rgvi_jammer.cpp` | Rafi's tracker jammer: answers the game's "is this car in a jam zone" check for his place (research/tracker-jammer.md). |
| `rgvi_loadout.cpp` | The game's trunk Loadout on Sunshine cars (research/trunk-stash.md); cars built from a preset, and removing them (research/standouts.md). |

The plugins talk to the scripts over VISE's event bus; the events are listed at the top of each source file. Each checks the
game code it touches byte for byte and does nothing if it doesn't match. Nothing they set goes into the save.

## Data model
Lots are in `lib/real_garages_data.luau` (VISE Luau has no file reading, so data is a Luau table; editing it is still
an edit, not a build): id, name, price, kinds, radius (how close you must be to register there), slots as
`{ x, y, z, heading }` (radians). The dev tools app (`dev/scripts`, 2026-12-22, before that in
Sunshine's About page) marks spots and places slots in game and logs the lines to paste. It has its own tile, shows only the
tools switched on in `real_garages_dev.luau`, and sits outside `mod/`, so a release can't include it.

**Every save has all of its own records (2026-12-23, user: no master file), packed as small as they go (2026-12-24, user: one final format, one conversion).**
VISE keeps named blobs of 4096 bytes in each story save, 16 names for all mods together. So everything goes in one blob for as long as it fits:

| Blob | What | Room |
|---|---|---|
| `Real Garages VI` | LLC, lots, vehicles, their looks, Rafi's receipts, Marv's messages, spending | about 37 vehicles with everything; 936 bytes at worst without the vehicles |
| `Real Garages VI 2`, `3`... | looks only, when the first is full | 40 or more looks each |

All 18 spaces of today, each at its longest, take two names; 150 vehicles at their longest fit, and 200 take nine names at most. The next name is asked for before it's needed (one first asked
for late can be refused until the next load). `tests/save_test.luau` measures all of this. The format is at the top of `_records`:

- The first blob is a mark, a check, and numbered parts (company, vehicles, looks, mail, spending, receipts for other cars), each written in bits.
- **What a part says never changes. Something new gets a new part, with the next number.** A version that doesn't know a part writes it back as it was. A number of 128 or more means the save makes no
  sense without it: an older version then says so and leaves the save alone. So no later version needs code for the ones between.
- Words, models and vehicle parts are written as their place in a list (`_codes`, `_partcodes_*`). Those lists are only added to, at the end. What isn't in them is saved in full.

**Looks.** Parts that go on the same vehicles stand side by side in the list of 39,450 (`tools/gen_partcodes.py`), and a look is the set of its parts' places, the middle one first, then each half the same way
(binary interpolative coding). Real builds of about 140 parts take 85 bytes on average and 155 at most; four bytes a part would be 565. A look goes by its id, a hash of its parts: what comes back is right, or it isn't used.
A look that can't be used right now (its blob wasn't read, or a newer version wrote it) stays in the save as it is, and the car made without it never replaces it. If a look is gone for good,
the car is made with the preset it was last given, for free, and without a tracker. Back to Factory Look still pays back the parts.

**The game can save between two of our writes.** The first blob is written in one go, so it's always whole. Looks go in the others before the first one names them, and leave only once it doesn't.
A blob VISE couldn't read (`not_read`) is never written over: if it's the first, Sunshine stays closed until the next load.

**No names left** (other mods have all 16): Sunshine is closed and says why. When only a further one can't be had, what fits still saves. Sunshine writes first and charges after, so a change
that doesn't fit costs nothing. Rafi's book and the car's new look are written after the payment, so he
asks first whether the biggest look there is would still fit (`Records.room`, 460 bytes), and doesn't take the money otherwise.
When every blob is full the oldest payments in the Spending list go first, then Marv's oldest texts; totals, vehicles and receipts never do.

**Saves from older versions** (0.2 to 0.20.0-beta.2): the ledger was text in the same blob, looks were in one file for all playthroughs and Rafi's receipts in another (`scripts\.data`). Loading such a save brings
everything over, a few looks a frame because VISE limits a script's steps; it's in the new format from the next save the player makes. The old files are only read, and stay, so other old saves can still be loaded.
What was bought at Rafi's was listed there too; only the totals come over, as nothing ever showed the list. **Going back to an older version:** it says the records can't be read, and leaves them alone.
The formats tried on `refactor` on 2026-12-23 were never released or installed, and aren't read.

**Many saves** (checked against VISE's `save_blob.cpp`, with a model of its rules in `tests/save_test.luau`): every slot holds a whole copy, so loading any, saving over any, and copying or swapping save
folders with the game closed all give back what that slot was saved with. The game keeps blobs it doesn't know: a slot saved over with the mod off still has the Sunshine records it had before. Another
playthrough's are known by the story's id and cleared; an older ledger without that id isn't.

What's left outside the saves (`vise.storage`) isn't records: where out vehicles were last seen, for a script reload (one playthrough's, thrown away for another), whether Rafi's was open, and the dev tools' marks.

`said` remembers which of Marv's texts have been sent. The words are never in the save. A text keeps only what it names (a model's name or a standout's preset hash, a lot's id), so it still reads right when
the vehicle is gone. The newest 8 are kept.

**Rafi's receipts** (what was spent on a car, and how much of it in cash) are kept by Sunshine's car id and model (`ss:22:mule`; `game:<model>` for a car only the game registered). His script asks the main one for them
(`real_garages.receipt`, `receipt_set`), which holds the save. They go when the vehicle is taken off the books. Up to 0.20.0-beta.2 one file of his script had every playthrough's (`1a2b3c4d:ss:22:mule`): a save's own come over at its first visit.
Up to 0.14.0 the key had no playthrough id, so one save's car could show another's spending (2026-12-22). Such an entry
doesn't say whose it is and is worth a refund, so it's carried over only when something in its log is on the car, and stays
unused otherwise.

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
Aircraft (0.9.0): priced by length too, helicopters $1,000 a foot and planes $750 (min $10,000), times three for military
ones. **Armed ones cost what they carry**, by model and not by loadout ("a Valkyrie is a Valkyrie", 2026-12-19): fighter
jet $2,000,000, attack helicopter $1,000,000, anything else the game says is armed $500,000. The game says what is a
helicopter, plane or boat (`IS_THIS_MODEL_A_*`), since some sit in other categories. A space can have its own kinds and
length limit (`slot_info`). Aircraft are never delivered; one airfield is enough.
Trailers and trains are refused.
Research, later and carefully (a wrong call can fault the game): the scanner probably reads the vehicle item's cost
from the game's item database (`ITEMDATABASE::_ITEMDATABASE_GET_ITEM_SHOP_COST` and the acquire-cost natives; their
arguments are only guessed so far). That would give every model's real fee.

| Property | Spaces | Price |
| --- | --- | --- |
| Vice Noveltease | 2 | $40,000 |
| Chip's Back Lot | 1 | $30,000 |
| 10th Avenue Lot | 3 | $30,000 |
| Ocean Beach Parking, Level 2 | 6 | $300,000 |
| Peacock Bay, Pier 2 | 2 slips, up to 62 ft | $20,000 |
| Manatee Harbor Marina, Pier 3 | 1 slip, any length | $100,000 |
| Southpoint Airfield | 1 stand up to 72 ft, 1 helipad | $350,000 |

## Settings (2026-12-22)
`plugins/real-garages-vi.ini`, two settings, both `no` by default. A file and not a page in the app: they're for players who
don't mind the balance, and everyone else needn't see them (user). VISE scripts can't read files, so `rgvi-loadout.asi` (2.2.0)
reads it, sends both with `rgvi.loadout.ready`, and makes the file when it's missing. Anything but yes, true, on or 1 is off,
and so is everything without the plugin. The release includes the file; it's in the repo as `plugin/real-garages-vi.ini`, and
the plugin holds the same text. Read when the game or the scripts start.
- **`everything_free`:** every price Sunshine, Marv or Rafi asks is 0. One function per script decides (`cost` in
  `_live`, `s.free` in Rafi's), so prices shown and charged can't differ. Free things aren't booked, so nothing free
  is ever refunded; what was paid before still is. Rafi's free runs aren't used up.
- **`armored_vehicles`:** see Rafi's Garage.

## Rafi's Garage (0.10.0)
**Why:** the game's shops refuse some models inside their own script, and no way in was found
(research/mod-shop-door.md). So Sunshine has its own shop, at Euroform Automotive's back door, for any car.

- **The visit:** stop at the door, D-pad right (G), or since 0.13.0 drive up to the roller door, which opens for you. The
  car goes to a car park roof nearby (the game's own shop script grabs a car inside its interior); one over 10 m (8 before 2026-12-22, which left ambulances at the door), a boat or
  an aircraft is worked on where it stands. It comes back facing out of the door; one of 7.2 m or more (Police Riot,
  Stockade, ambulances and up) is lined up along the alley instead, as it couldn't turn there (user, 2026-12-22).
- **Any car can preview, only a registered one** (Sunshine's or the game's) **keeps what's bought.**
- **Prices:** the slot's base price x the car's class, a little more down the list, never over $10,000 a part. The game's
  own part prices can't be read. **Back to Factory Look** is free and refunds everything in the car's book.
- **More than the game's shop lists** (2026-12-22): parts the car's own kit takes but the shop leaves out (871 liveries, most
  of them traffic's; not crash damage panels), and the game's generic engine and transmission upgrades on land vehicles
  whose shop has none. They change the sound too. No gearbox on electrics, nothing on pedal bikes.
- **Armor** (2026-12-22): a group of its own with Body Armor (four levels), Bulletproof Tires and Bulletproof Glass, the
  game's own parts that no shop lists (research/mod-parts.md). Only with `armored_vehicles=yes` (Settings, above): the
  tires and glass can't be shot out and level 4 takes a great many bullets, which is out of balance and nothing the game sells (user). Flat prices, no class and no $10,000 cap: body
  $110,000 / $125,000 / $140,000 / $150,000 (all over BuckMe silver's $100,000 limit, user 2026-12-23), tires and glass $150,000 each. Cars and trucks get all three, motorcycles only
  tires, boats and aircraft none. They're ordinary parts, so they save with the look, and stay on a vehicle when the setting
  goes back to no. Back to Factory Look takes them off itself, before the preset: no kit owns them, so the preset might leave them
  on after the refund.
- **Slots with no Stock row** (paint, colourway, tint, wheels, kits): taking such a part off never redraws the car
  (research/mod-parts.md).
- **Repair** ($300 x class) shows only on a damaged car.
- **Register with Sunshine** (0.11.0) at the top of the menu, choosing a lot with a free space: register where you mod.

### Trackers (0.11.0)
Marv won't register a car that still has a tracker. Rafi takes it out for $1,500, and near his place it's jammed, as at
Randy's. No native makes a jam zone, hence the first plugin. A kit or preset never leaves a tracker on a car that came in
without one, and a saved look never includes one.

### Presets and standouts (0.13.0)
- The Presets page lists every factory version the game has for the model, the named ones (**standouts**) first with a pink
  stripe; the app marks standout cars the same way. $4,000, a standout $6,000, times the car's class, same cap.
- A preset takes bought armor off. Its price stays on the book, so Back to Factory Look pays it back; the Presets page says so.
  Carrying armor over was turned down: too much code, above all for fresh-car builds (user, 2026-12-22).
- What a visit leaves out of the car's look (parts only tried, what Back to Factory Look took off, trackers) is `Core.visit_parts`.
  A preset or factory look bought puts its own parts back in the look, also ones left out before it (2026-12-23: a preset
  bought after the factory look came back from a load without the parts the two share).
- **The car takes the name of the last preset bought**; parts fitted after keep it, Back to Factory Look clears it
  (decided 2026-12-21).
- **A build on another mod kit** (police versions, Valiant Tempesta, Enforcer Coquette, Alpha Bison...) can't go on a car
  that exists: its body disappears. The game builds a **fresh car** from the preset instead, through `rgvi-loadout`, and the
  papers move over; about 4 s of black. The same goes for any preset, or the factory look, on a car already on another kit. If
  a step fails before the papers move, the old car comes back and the money is refunded.
  Whoever rides with you moves over too, each to their own seat, and the old car only goes once nobody is left in it; someone
  who won't sit is set down beside the car (2026-12-23: only the player was moved, and the partner fell to their death).
- Rafi won't swap a car that's on the state's books: the game keeps that one.
- **Police and military builds keep the game's law tag**, so getting in one can bring a wanted level. Left that way on
  purpose (2026-12-21): it's realistic.
- Sunshine makes such a car the same way when it has to make it again (after a load, on its space, a delivery): from the preset, then the
  saved parts on top (2026-12-23: the preset put on a plain Tempesta left a Valiant without a body). Without the plugin, the plain way.
- Which builds need a fresh car comes from the game's data, not a list of models, so a game update sorts itself once the
  version tables are generated again.

## Trunk Loadout (0.12.0)
Every Sunshine car's trunk has the game's own gear crate and Loadout; motorcycles get gun swaps only, as the game's own do.
The real thing rather than a screen of ours, and without making the car the game's "registered" one: a real registration
writes the save, and the mod is there to go past the game's short list (decided 2026-12-18). The plugin sets three bits on
the live car, renewed every 2 s, never in the save.

Vehicles the game gives no trunk (0.14.0): the plugin lends the model a van's, SUV's or sports car's trunk layout if
it has a trunk door, and allows Loadout on big Sunshine vehicles. Box trucks and emergency vehicles without a storage size
get 10 spaces, set before any appears; a size the game did set is never replaced (user, 2026-12-22). The change is per model
and in memory only, so street ones have a trunk too while the game runs. Without a working rear door there's no trunk: a
known limit.

Trunk contents aren't kept: Sunshine saves a vehicle's look and health, and makes the vehicle anew after a load, so its
storage starts empty (seen in game on a Patriot, 2026-12-22).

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
  personal-vehicle map marker (`BLIP_STYLE_PERSONAL_VEHICLE`, which draws) until you get in (since 2026-12-22 a marker of
  our own, on every vehicle that's out: the app's drawing of its kind, `tools/gen_markers.py`). Roads are found with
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
  toward the repair bill. A wreck counts as fully damaged.
  The game's repair leaves a fitted part that came off (a bought bumper) off, so after a repair the car's body parts are taken off and
  fitted again (`lib/real_garages_refit.luau`, 2026-12-23): near you behind the look at the sky, on a delivery of the same car, and at
  Rafi's. Only what's on the car then goes back on: a part taken off at Rafi's stays off. The look isn't saved until it's done.
  Near you the app offers something else than delivery (2026-12-22, user; as Scooter Bros does): within `near_m` (150 m) of a
  vehicle that's out, or at its lot, a damaged one gets Repair and a wrecked one Replace, for the repair alone or one of
  Rafi's free runs; an undamaged one gets nothing. The view tilts up at the sky while it happens: our own camera, copied from
  the game's view each frame, not the game's shot (which natives it uses isn't known). A wreck is always replaced by a new
  one with its look, also on a delivery: no repair brings back a burnt-out shell. The old one goes under the ground first,
  since the game may refuse to delete a car you've driven. A car wrecked in water is delivered instead. Aircraft can be
  repaired and replaced, still not delivered; a wrecked one further off gets Rebuild, for the repair alone: back on its
  space (2026-12-22: a jet blew up on the runway, and only going to the wreck, which has no marker, brought it back). If you reach a vehicle before its delivery does, you're paid back.
  Once you own land, Marv offers Rafi, driver & mechanic, for $25,000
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
- **M5 (done):** boats (0.7.0 Peacock Bay, Pier 2; 0.8.0 Manatee Harbor) and aircraft (0.9.0 Southpoint Airfield).
- **0.10.0:** Rafi's Garage. **0.11.0:** trackers, the jammer, registering at Rafi's. **0.12.0:** the trunk Loadout.
  **0.13.0** (2026-12-21): presets and standouts, fresh-car builds, the roller door and radio at Rafi's; cars Rafi or a
  delivery brings you are yours to the game (no keys, no hotwiring, not stolen).

## Open questions
- Rafi at the lots (if ever): which ped model, so no story character appears twice.
- Boats and aircraft at Rafi's: he takes them at the door, but there are no boat builds yet.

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
