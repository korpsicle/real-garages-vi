# M0: a kept car at a lot (2026-12-17, VISE 0.6.0, an end-of-game save)

Test script: an early one-slot experiment (one kept car, model only), not kept in the public repo.

## Result: works (airstrip, full cycle, no duplicates, no errors)
Keep -> drive onto the slot ("parked at the lot", the car itself) -> drive off ("taken out") -> take another car ->
the game clears the old one ("back at the lot") -> come back: one copy on the slot.

## What the game does, and the rules that follow
- **The game has its own "last car" system.** The player's last car keeps a map marker, and if something deletes it the
  game puts it back (~10-15 s later, where it was). Deleting a car that's out and showing a copy at the lot fights
  this and makes two cars. So **we never delete a car that's out**: while it's the last car, the game owns it.
- Once the player uses another car, ours stops being the last car and the game clears it in time. **That's when it's
  back at the lot.** Driving it onto the slot and getting out parks it as it is.
- A car the game recreated has a new handle: we find it again as `PLAYER::GET_PLAYERS_LAST_VEHICLE` of our model.
- Taken out of the lot = released (`SET_ENTITY_AS_NO_LONGER_NEEDED`): an ordinary game car, the game's rules apply.
- Before spawning, look for our model already on the slot and take it over: after a crash, a reload or a lost
  handle there may be one we don't know about. Never spawn on top of it.

## Cars the game keeps can't be deleted (look test, 2026-12-17)
- The car you drove onto the slot is the game's, not ours. `SET_ENTITY_AS_MISSION_ENTITY` + `DELETE_ENTITY` /
  `DELETE_VEHICLE` (pointer to the handle) return fine and the car stays, even when it's no longer the last car.
  Only cars we created delete. So the lot leaves a game car alone until the game clears it, then shows its own copy.
- `PED::RESET_PED_LAST_VEHICLE(player)` runs without an error but the car stays the last car (marker and all).
- **`DELETE_ENTITY` with `h->` (the handle itself, not a pointer) faults inside the game**; VISE caught it, but the
  game hung on the next phone open. Always `buf->`.
- `DOES_ENTITY_EXIST` lags a frame after a delete: check a second later.

## Game calls (VISE 0.6.0 names)
- `VISE::_CREATE_VEHICLE` (u64 model, v3, f32 heading in radians) gives no handle; find the car with
  `VEHICLE::GET_CLOSEST_VEHICLE` (v3, radius, u64 model, **flags 70**; flags 0 doesn't find it).
- `PED::GET_VEHICLE_PED_IS_USING` (`PED::GET_VEHICLE_PED_IS_IN` isn't in VISE's name table).
- Model hashes are u64, returned as `"0x..."` strings. Check every native with `vise.native.resolve` at load.

## The car's look: works (2026-12-17)
- Read: `_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE` on all 196 mod slots (lib/real_garages_slots.luau, from
  Kerosene's data), keep the filled ones. A Kerosene-painted green car: 14 parts (paint x3, wheels, tyres, calipers,
  cargo, interior props, wear).
- Restore: per slot, remove what shouldn't be there, add what should. **A new car isn't ready on its first frame**:
  one pass gave 8-14 of 14; re-applying every 0.25 s took all 14 after 2 tries (0.3 s).
- Checked: the copy and the original differ in 0 of 196 slots, same `_GET_CURRENT_VEHICLE_ITEM`, and they look the
  same in game (Kerosene's custom paint included). No kit or preset step was needed for this car (it may be for
  police or variant cars: Kerosene applies the kit's preset first).
- **Dirt isn't a part**: a spawned car gets a random dirt level and there's no getter in this build. The "Wear" slot
  is something else. Open: give copies a fixed dirt level, or find where dirt is kept.
- `GET_VEHICLE_MODEL_VALUE` (low 32 bits of the model hash) returned 0: not a price source.

## A fully modded car: works (Euroform Zorrusso, ~30 shop picks, 2026-12-17)
- The 196 known slots aren't enough: shop-only and model-only slots exist. Read the car's own list with
  `_GET_MOD_SLOTS_FOR_VEHICLE` (h, buf): the first cell gets a pointer to a script array: **u32 count at +0x08**,
  capacity at +0x0C, u32 hashes from +0x28 (+0x10 is not the count). This Zorrusso lists 384 slots, 196 filled.
  `_GET_MOD_ITEMS_ON_VEHICLE` has the same layout: 198 parts fitted.
- An empty slot reads as the slot's own hash from `_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE`: treat it as empty.
- Restore with the ordinary `_ADD_MOD_ITEM_TO_VEHICLE`/`_REMOVE_...` over the copy's list plus the saved slots, again
  every 0.25 s: 196 of 196 took after 2 tries. Compare: 0 of 384 slots differ; parts 198 vs 199 (the copy keeps one
  extra Livery Control item that remove doesn't take off). Side by side in game they look the same.
- Kerosene saved and restored the same car 1:1 (384 slots by the ordinary add, 2 loose parts by its internal add).
- A mod shop repair swaps the car for a new one of the same model: follow it.
- **Size:** 196 parts is ~1 KB per car even packed (5 bytes a part). The 4 KB save blob can't hold looks: they go in
  the mod's own files, keyed by save; the blob holds only what must roll back with the save (who owns what, where).

## Not possible yet
- Plate text: the game has no plate text setter or getter (plates are mod items; the text isn't found). `SSR ####`
  plates and vanity plates need research. Identity meanwhile: the handle we hold, else the last car of our model.

## Next
- The car's look: paint and parts (mod items: read a slot with 0x5F92584040AFFA8B, fit 0xF8D9720AB9633C40, remove
  0xBAF45734DD937C4E; Kerosene's Saved Vehicles does this in C++).
- Several cars, several slots; a car destroyed while out (insurance).
