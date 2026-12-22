# Mod parts and kits (build 1.0.2.1, 2026-12-19 to 12-21)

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

## Fitting and removing
- A part applies a moment after the call, so read it back later.
- **Removing a part never redraws the car** (Kerosene's shop has the same limit). So paint, colourway, tint, wheels and
  kits have no Stock row.
- **Race Prep is a kit:** it brings tyres, rim size, camber and suspension with it, and taking it off leaves them. The
  undo removes what came since a snapshot and refits only what the kit knocked off. Refitting every part (156 on a
  Patriot) on each preview crashed the game.
- The factory look is the first preset of the model's own kit (`_APPLY_VEHICLE_PRESET_BY_HASH`).
- Presets are keyed by model **name**: this game's model hashes are 64-bit.

## What parts do
- Engine tune parts only changed the engine's sound in a test drive, not top speed. The handling changes came from the
  Race Prep kits.

## Where the car is worked on
- The game's own shop interiors don't work: the shop's script takes the car into its bay and opens the game's own mod
  screen. Rafi uses a car park roof.
