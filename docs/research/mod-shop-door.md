# The mod shop door (2026-12-19)

Question: can a car the game won't let into a mod shop (the '92 Patriot, `patriot3`) be forced into the game's own
shop, so it can be modified there? Answer: **no practical way found.** The refusal is per model and is decided inside
the shop's script. Direction taken: Sunshine's own mod shop (Rafi).

## What "refused" means
Any car the game can register (a stolen Blista) drives in and can be modified. Models the game never registers
(Patriot (1992), military, emergency; boats and aircraft have no shop) are turned away at the entrance: the door
stays shut. A plain Patriot found in the world is refused the same way, so it isn't about Sunshine or its parts.

## How it was traced
Dev tracer 0.7.0 (`tools/tracer`): VISE's native call trace (every game native, last args and result) plus entry
hooks with argument dumps on chosen natives, and two in-memory answer switches driven by files in `traces\`:
`fake-item.txt` ("FROM TO" hex, `_GET_CURRENT_VEHICLE_ITEM`) and `force-unlock.on` (`UNLOCK_IS_UNLOCKED` 0x35FBEA7B).
Same shop entrance (script area / shop 0x4F540DF1, door hash 0xB882BE8C) with a Blista and with the Patriot.

## The door routine (both cars)
1. `_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE(car, 0x8C570222)` (the tracker slot)
2. `_DOES_VEHICLE_HAVE_ANY_TAG(car, tags)` (no for both)
3. `DECOR_EXIST_ON(car, 0x34482059)` (no for both)
4. `_GET_MOD_ITEMS_ON_VEHICLE(car, out)`
5. Blista: no part lookups -> `_IS_BREAKABLE_VEHICLE_LOCK_ATTACHED`, `IS_VEHICLE_ATTACHED_TO_TRAILER`,
   `_CLEAR_DOOR_FLAGS_REQUEST`, `_SET_DOOR_OPEN_RATIO(door, 1.0)`, drive-in anim scene.
   Patriot: `_GET_ITEM_CATEGORY` of the first part in the list (and with a category, `ITEMDATABASE_FILLOUT_ITEM_INFO`
   and `_ITEMDATABASE_DOES_ITEM_HAVE_TAG(category, 0xD09BB871)`), then `IS_DOOR_CLOSED` -> locked.

Only the Patriot also asks `UNLOCK_IS_UNLOCKED(0x35FBEA7B)` (valid, not unlocked) near the door. The shop's data
file reads (`_PARSEDDATA_*` on 0x4F540DF1) are identical for both cars: no vehicle list there.

## Ruled out (each tested in game)
| Tried | Result |
| --- | --- |
| Remove the Camo Desert part (737343C2, the part the shop looked at) | door shut |
| Remove the integrated tracker (3A402C7E, tracker slot) | door shut |
| `_GET_CURRENT_VEHICLE_ITEM` answers the Blista's 1456E9C9 instead of D62C3613 (51 answers faked) | door shut |
| `UNLOCK_IS_UNLOCKED(0x35FBEA7B)` answers unlocked (9 answers) | door shut |

Not tried: faking `GET_ENTITY_MODEL` (used everywhere, Sunshine included; risky) and reading the shop script itself.

## Useful leftovers
- `_GET_CURRENT_VEHICLE_ITEM` returns the car's kit: Patriot (1992) D62C3613 (Kerosene's `K|patriot3|D62C3613`).
- The game prices catalog items through `_ITEMDATABASE_GET_ACQUIRE_COSTS_COUNT` / `_GET_ACQUIRE_COST_BY_INDEX` /
  `_GET_ITEM_PRICE_MODIFIERS` (seen on item 6C7D23B8 before the Blista's door): a candidate price source for parts.
- Traces kept in the game folder (`traces-door\`), not in the repo.
- Under VISE 0.8.0 the tracer's create-queue watch is off (VISE no longer hooks it); the native watch no longer
  depends on it.
