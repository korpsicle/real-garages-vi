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
- **It's kept per kind** (in game, 2026-12-22; the icons are car, bike, helicopter, plane, boat). Held as a mission car by a
  script, the vehicle stays when the player goes far, and the game puts its copy back all the same on return: a Comet left
  while the player flew a jet was a wreck with a second one in the same place (log: "with 1 more like it there"; Sunshine had
  made none). A LAZER moved home left a second one on the runway. So: release the last one of each kind, hold the others.
- **Loot doesn't keep a car for good** (in game, 2026-12-22): two stolen cars, one with a bag in its trunk, were both gone after
  a spree of car thefts ending miles away (when each went isn't known). Our Comet, also with a bag, was still there with it:
  the same car throughout. It outlived a teleport to a far waypoint while it was the last car and not held; Sunshine held it
  from the first theft on, which came after the teleport.
- **An anchored boat, probably the same** (in game, 2026-12-22): a Torlan let go as the last boat, but anchored by Sunshine once it
  stood still, was a wreck on return with a second Torlan by it. A LAZER and a Comet let go the same way (no anchor) came
  through. Not the anchor: without it a second Torlan
  turned up 9 m from ours as the player came near (type 8, same as ours; ours was still the one GET_PLAYERS_LAST_VEHICLE gave).
  So the game makes its copy even while the real one stands there. Deleted (DELETE_ENTITY took), it made one more on the
  same visit; that one deleted too.
- **Don't search for a boat that's being made** (2026-12-22): `GET_CLOSEST_VEHICLE` with the boat flags a frame after
  `VISE::_CREATE_VEHICLE` faulted at 0x144AAD563 (read of 8), twice: once the screen stayed black, once the game crashed. Both
  times createwatch 1.0.0 was in, which slowed the create; without it the same steps had worked all evening.
- **Nor right after the player is moved far** (2026-12-23): on Rafi's trip to the roof, within 2 s of the move, the same search (flags 12294) faulted again (read of 0x650) and the
  game stayed on a black screen. Most likely a boat still streaming in; which one isn't known. After a jump, boats and aircraft are now left alone for 3 s, and all through a visit.
- **Never call `CLEAR_LAST_DRIVEN_VEHICLE`** (0x142B2A3E0): the name is wrong. The pool it empties (0x14A922EC8) is the game's
  script instances: `SCRIPT::_IS_INSTANCE_VALID`, `ITEMDATABASE::_GET_INSTANCE_ITEMS`, `MISC::_SET_INSTANCE_STATE` and
  `SCRIPT::_TRY_BEGIN_SCRIPT_INSTANCE_FOR_GUID` all work on it. Called once in game (2026-12-22): both "last vehicle" calls
  still gave the Torlan and three more copies came. What it broke in that session isn't known.
- **What makes the copy: a game script** (in game, 2026-12-22, VISE's tracer on the store, bake and create natives). One
  `_ADD_VEHICLE_TO_STORED_STATES` (0x144ABDC30: 16-byte handle, flag; returns the state's number, 0 when it can't) around when
  the Torlan was used, then one `_CREATE_VEHICLE_FROM_SETUP_ASYNC` about every 30 s near it (20:03:37, 20:04:08, 20:04:38).
  Sunshine logged two copies on that visit and the player saw one more left standing. So deleting copies can't end it. No
  store or bake call came with the creates, and the create queue's submit (0x144ABE250), hooked earlier, never saw them.
- **The stored state** (0x14594B040 makes it, 0x141C729D0 fills it; static reading): parts, paint, wheels or doors, damage. No
  trunk contents seen in it, though a few of its helpers weren't read. Untried: what a copy has in its trunk.
- **The fix** (in game, 2026-12-22: a Torlan, a Comet, a LAZER and a Valkyrie, no copy of any; the Comet kept its bag): `rgvi-loadout` 2.3.0 hooks
  0x144ABDC30 and answers 0 for Sunshine's vehicles, as the function does itself for a missing vehicle or a full list. The
  game's script takes the 0 and at times asks again 30 s later. A street car got its number as usual (A2167F5C); the script went
  back to asking for the Comet once the player was in that again, and the street car was gone on return, as expected. Left as
  the very last one, a street car was there on return.
- The Comet, left at a contested place where the police turned up while the player was away, stood a little way off on return.
  The log has no move by Sunshine and the game used the same handle for it before and after: the same car. What moved it isn't known.
- **A state stored before the car was ours** (2026-12-23: an Animus and a Rebel off the street, registered on a lot, parked, left by
  teleport; a second one 2.2 m from ours on return, same parts, type 8). The log shows no store asked for between registering
  and returning, so it was stored while still a street car. `_BAKE_VEHICLE_SETUP_FROM_STORED_STATE` (0x144A7F180 -> 0x144ABCCC0,
  state number in, setup number or 0 out; 0 for an unknown number). The states: count at 0x14A4B9C2C, pointers at 0x14A4B9C30, each
  number at +0x10. `_CREATE_VEHICLE_FROM_SETUP_ASYNC` is 0x144A80260 -> 0x144AB82C0 (a token comes back; what a refusal should
  look like isn't known, so it's left alone). A `rgvi-loadout` 2.4.0, since taken back,
  answered 0 to the bake for such a state. **Tried: not the cause.** For a
  Granger the plugin found and blocked such a state, the game never asked to build from it, and the twin came all the same. The two
  handles were consecutive: the game put its own back at the moment Sunshine made one, on arriving. What did it: Sunshine had deleted
  the last car the player used ("if something deletes it the game puts it back", above). Now it's left standing: one truck on every return
  (user, same day).
- `_SET_VEHICLE_TRACKED_FOR_PLAYER` (0x144A9C040) only sets two flags on the vehicle; what reads them isn't known.
- **Its marker** (static reading, 2026-12-22): `MAP::GET_BLIP_FROM_ENTITY` (`h,u32->i32`, impl 0x1444D1690) looks up a blip on
  an entity by style. `HUD::SET_BLIP_SCALE` (impl 0x1444F7DB0), `BLIP_ADD_MODIFIER` (0x1444F8BA0) and `_CLEAR_BLIP`
  (0x1444F7BF0) take any blip; `REMOVE_BLIP` (0x145E53300) and `_BLIP_SET_STYLE` (0x145AAC6F0) go through the calling
  script's own resources. So the game's
  marker could be shrunk under ours; written and dropped untried (user, 2026-12-22: both showing is fine, and a bug could
  leave one stuck shrunk). Not tried either: see the calls above.
- **`DELETE_ENTITY` with `h->` (the handle itself, not a pointer) faults inside the game**; VISE caught it, but the
  game hung on the next phone open. Always `buf->`.
- `DOES_ENTITY_EXIST` lags a frame after a delete: check a second later.

## Game calls (VISE 0.6.0 names)
- `VISE::_CREATE_VEHICLE` (u64 model, v3, f32 heading in radians) gives no handle: look for the vehicle at the spot ("Finding vehicles").
- `PED::GET_VEHICLE_PED_IS_USING` (`PED::GET_VEHICLE_PED_IS_IN` isn't in VISE's name table).
- Model hashes are u64, returned as `"0x..."` strings. Check every native with `vise.native.resolve` at load.

## Finding vehicles (static reading and a crash log, 2026-12-24)
**Never call `VEHICLE::GET_CLOSEST_VEHICLE`** (0x144A824C0, search 0x144AB3780, filter 0x144AAD3A0).
- For each vehicle in reach the filter fetches its seat component (0x144EB3780) and reads it (`mov rcx,[r14+8]`, 0x144AAD563) without checking for null. A vehicle
  still streaming in has none, so it faults. `IS_VEHICLE_SEAT_FREE` and `GET_PED_IN_VEHICLE_SEAT` fetch the same component and do check.
- The native takes the lock every game call shares (0x140004B40, given back by 0x144D9DAB0) around the search. VISE catches the fault, so the script goes on, but most likely
  the lock is never given back: no frame after it, and the game closes itself about 20 s later (0x1429E0880, its own "stop here").
- Seen with every flag set: boats and aircraft (2026-12-20, twice on 2026-12-22, 2026-12-23), and 70 and 0, cars, a second after a load (2026-12-24). VISE's version made no difference (0.9.8, 0.9.10).

**Use `ENTITY::_GET_ENTITIES_NEAR_POINT`** (0x143C096B0, 0x141331700): `"v3,f32,i32,i32->i32"`, point, radius, item set, type (1 peds, 2 vehicles, 3 objects). It asks the same index of
nearby things and only lists them: nothing in its path reads the seats. It stops at 256.
- `ITEMSETS::CREATE_ITEMSET` (`b->i32`), `GET_ITEMSET_SIZE` (`i32->i32`), `GET_INDEXED_ITEM_IN_ITEMSET` (`i32,i32->i32`: index, set), `MISC::_GET_VEHICLE_FROM_INDEXED_ITEM`
  (`i32->h`), `DESTROY_ITEMSET` (`i32->`). VISE's cookbook uses it to find a vehicle it made.
- It gives every kind, the one you're in and ones being driven too; the old search left some of those out, so `lib/real_garages_game` does.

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
  *(No longer so, 2026-12-24: as places in a fixed list of all parts a build is 85 bytes on average, and looks are in the save. DESIGN.md, "Data model".)*

## Not possible yet
- Plate text: the game has no plate text setter or getter (plates are mod items; the text isn't found). `SSR ####`
  plates and vanity plates need research. Identity meanwhile: the handle we hold, else the last car of our model.

## Next
- The car's look: paint and parts (mod items: read a slot with 0x5F92584040AFFA8B, fit 0xF8D9720AB9633C40, remove
  0xBAF45734DD937C4E; Kerosene's Saved Vehicles does this in C++).
- Several cars, several slots; a car destroyed while out (insurance).
