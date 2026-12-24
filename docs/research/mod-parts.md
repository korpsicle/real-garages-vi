# Mod parts and kits (build 1.0.2.1, 2026-12-19 to 12-22)

What Rafi's Garage learned about fitting parts from a script. Presets and second kits are in standouts.md, the game's own
shop in mod-shop-door.md.

## Listing a slot's parts
- `VEHICLE::_GET_MOD_ITEMS_FOR_SLOT(car, slot, filter, out)`: the filter is a list of bit numbers (0-47) that makes an
  **include** mask. An empty one lists nothing; a null one faults, and enough of those crash the game. Pass all 48.
- It only returns parts that have a shop category. Uncategorised ones (a Mule's truck beds) never come back.
  `_GET_MOD_KIT_ITEMS` (39 parts on the Mule) and `_GET_VEHICLE_MODEL_SLOT_ITEMS` (keyed by kit hash or name joaat)
  didn't fill the gap either.
- What works: each model's factory-look parts from Kerosene's data (`real_garages_modelparts_*`), sorted by slot when
  the shop opens and used only for slots the game leaves empty. The Mule went from 36 slots to 64. The game refuses some
  of them, which shows only once they're tried.
- The current-part reader answers with the slot's own hash for "unknown", not for "empty". What the car came with is
  `_GET_MOD_ITEMS_ON_VEHICLE` matched against the slot's list.

## What a kit takes, from the game files (2026-12-22)
`vehicle_metadata.rpf` read with vicerpf; `tools/gen_extras.py` has the record types.
- A mod kit (`0x78814510`) lists its own parts (`0x381BAF1B`) and the **part groups** it takes (`0xAB8E6E7D`). A group
  (`0x63368D27`) carries the shop flags (`0x5F648F4F`) that `_GET_MOD_ITEMS_FOR_SLOT`'s filter is matched against. All
  zero = the shop never lists it, though the kit takes it. That is what "uncategorised" means above.
- **One listed part hid the rest of a slot.** Rafi used the model's own parts only for slots the game left empty. The
  Shifter's kit takes 72 liveries and the shop lists one ("Mystery Paint Job"), so 71 never showed. In all 623 liveries on
  109 models, and some bumpers, hoods and second livery layers. About 480 others are crash damage panels, left out.
- Most of those liveries are what traffic wears: `0xFC1C7000` records (83 for the Shifter) pair one with paint. They have
  no English name; the menu numbers them.
- **Nothing new in Kerosene:** 0.14.5's parts per model are identical to our import (from 0.11.1). It only renamed 45
  "Engine Tune N" parts, which are suspension, brake, engine and armour parts, and named two armour slots.
- **Engine and transmission upgrades are generic.** Ten engine groups of Stage 1-4 share the same four modifiers
  (`91D932A4`, `9CB5D57D`, `41A5E917`, `988FDC2E`) and differ only in a third record, taken to be the sound; group
  `D5472421` (`13910C13 21D5A89C EAB2BA57 390A5705`) has the modifiers alone, yet Stage 4
  with Transmission Level 3 (and a nitrous boost) did change a Stockade's sound (user, 2026-12-22): which one did is open. One transmission group: `FB581211 31CA7EF5
  20D4DD0A`. Of 327 models 145 have both in the shop, 11 only one, 171 neither (mostly boats, aircraft, trailers).
- Armour, sold at Rafi's since 2026-12-22 (tires and glass are bulletproof in game, user, on a Shifter; body: see below):
  body `CDFB47AB DB37E224 F9951EE2 06F8B9A9` (slot 76694229), tyres `814A5969` (C496B855), glass
  `B8F23806` (slot `windows` = BF7DCC43). Kerosene fits them on any car.

- **Body armour runs weakest to strongest** (metadata, 2026-12-22). A part (`0x0CAEF606`) lists effects in `0x61E1E572`: for
  body armour three records of type `0xC65DF69E` holding five multipliers, and one shared by all four levels (`D7EB52C6`:
  veh_body_metal, veh_chassis, veh_engine at 10000). Smaller at every level, so taken to be the damage let through:

  | Level | Part | First record | Second | Third |
  | --- | --- | --- | --- | --- |
  | 1 | `CDFB47AB` | .7 .8 .7 .8 .8 | .5 .5 .5 .2 .5 | .75 .5 .5 .75 .5 |
  | 2 | `DB37E224` | .5 .6 .6 .6 .6 | same as 1 | .5 .4 .4 .5 .4 |
  | 3 | `F9951EE2` | .3 .4 .4 .4 .4 | .2 .1 .1 .1 .2 | .25 .3 .3 .25 .3 |
  | 4 | `06F8B9A9` | 0 .2 .2 .2 .2 | same as 3 | .1 .2 .2 .1 .2 |

  Which record is which part of the car, and which column which kind of damage, isn't known. Tires: 0 0 .25 .25 .75. Glass:
  0 0 .25 .25 .3. In game (user, 2026-12-22): one shot from an LMG
  made a stock Shifter smoke, while one with level 4 took a great many before its engine was hurt.

## Fitting and removing
- **The fit native has no kit check** (read from the game, 2026-12-22): `_ADD_MOD_ITEM_TO_VEHICLE` (`0x144A7E390` ->
  `0x144ABE000`) calls the add by hash `0x143D1E490`, which looks the part up and hands it to `0x143D1E560`: the slot's part
  off, the new one on. Kerosene's notes say it refuses other kits' parts; more likely the slot reader answers "empty" for
  them. `_GET_MOD_ITEMS_ON_VEHICLE` should list them, so that is what we check. Remove: `0x144AA5360` -> `0x143D1E200`.
- A part applies a moment after the call, so read it back later.
- **Removing a part never redraws the car** (Kerosene's shop has the same limit). So paint, colourway, tint, wheels and
  kits have no Stock row.
- **Race Prep is a kit:** it brings tyres, rim size, camber and suspension with it, and taking it off leaves them. The
  undo removes what came since a snapshot and refits only what the kit knocked off. Refitting every part (156 on a
  Patriot) on each preview crashed the game.
- The factory look is the first preset of the model's own kit (`_APPLY_VEHICLE_PRESET_BY_HASH`).
- Presets are keyed by model **name**: this game's model hashes are 64-bit.

## What parts do
- **Generic engine Stage 4 + Transmission Level 3 on a Stockade** (`tools/speedlab`, 2026-12-22, two runs each way,
  different places): 0-30 mph 6.54 / 6.35 -> 5.92 / 5.60 s, 200 m 15.39 / 15.27 -> 14.43 / 14.36 s, peak 51 / 47 -> 54 /
  51 mph. Both pairs agree: about 11% off 0-30, 6% off 200 m. Which of the two parts does it isn't measured.
  A Stockade made new after a game restart took all 115 saved parts, these two included: the fit call does take them.
- **The shop's own Stage 4 + Level 3 on a Shifter** (same day, one run each; Street Racing Setup, supercharger, air filter
  and nitrous parts fitted in both): 0-30 mph 2.23 -> 1.84 s, 0-60 7.30 -> 4.60 s, 200 m 9.89 -> 8.72 s, peak 73 -> 85 mph.
  The generic stages carry the same modifier records.
- Engine tune parts only changed the engine's sound in a test drive, not top speed. The handling changes came from the
  Race Prep kits.

## Where the car is worked on
- The game's own shop interiors don't work: the shop's script takes the car into its bay and opens the game's own mod
  screen. Rafi uses a car park roof.

## Parts that fell off, and why a repair leaves them off (2026-12-23, decompiled; in game only where it says so)

- In game: after `VEHICLE::SET_VEHICLE_FIXED` the dents are gone, but a hood, fender, spoiler or bumper that had come off stays off (user). A car made anew has it.
- `SET_VEHICLE_FIXED` (0x144A93300 -> 0x144A9D780 -> 0x141D1B1C0 -> 0x145B65960) queues four jobs; the first (0x145DB04C0) does ask for every broken piece back. Why they stay
  off isn't proven. Two guesses: the fitted parts aren't rebuilt because the car's list hasn't changed, or a later job (0x143D520B0) takes the pieces off again.
- **No other repair found.** `_SET_CLEAR_VEHICLE_DAMAGE` is the same function. `_REPAIR_VEHICLE_PART` and the `_SET_VEHICLE_PART_*DAMAGE*` natives change damage numbers; nothing shows
  them bringing a piece back. The game's own mod shop swaps the car for a new one of the same model (m0-lot.md).
- `VEHICLE::GET_VEHICLE_NUM_OF_BROKEN_OFF_PARTS` (0x144A97CD0, `h->i32`): pieces the model has minus pieces still there (inferred). Not tried: it may not read 0 on a whole,
  modified car.
- Refitting a part that's still on the car's list does nothing (0x143D1E560 checks first). Removing it, waiting until `_GET_MOD_ITEMS_ON_VEHICLE` drops it and adding it does reach
  the rebuild (0x143D435D0); whether that brings a broken piece back is untested.
- **In game (2026-12-23, `rgvi_repair_lab`):** the repair works a moment after the call, not in the same frame. On a stock Ganado it brought every piece back (the broken-off count went
  5 to 0, 6 to 0), also with our healths set in the same frame. On a Comet (1988) with a bought front bumper the count went 2 to 0 as well, but the bumper stayed off, though still on
  the car's list. So the count is right for the model's own pieces and says nothing about bought parts, and a whole car reads 0, modified or not.
- **The game's own shop** (user, same day): it put back a bought front bumper on a Jugular the game owns, but not the one on the Comet, a Sunshine car. Not proven why. A lead: rgvi-loadout
  refuses to let the game store Sunshine's vehicles (it logged such a refusal around then), and a shop that swaps the car by storing and remaking it would need that.
- **What works: taking the body parts off and fitting the same ones again** (user, in game, same day, the Comet above): bumper back, same car. Only the parts in the slot group "Body" isn't
  enough (there just the spoiler and windows): the bumper is among parts named "Bodywork <n>", "Body Kit ..." and so on, so they're picked by name (`tools/gen_bodyparts.py`).
  Which one holds the bumper isn't known. Taking 14 off dropped a 15th that hung on one of them, and refitting the 14 left the list one short (185 to 184): compare the whole list after.
