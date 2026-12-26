# Every part: slot, kit, vehicles, name, price, effects (build 1.0.2.1, 2026-12-24)

`tools/gen_partlookup.py` writes a line for each of the 52,783 parts in the game files, and a second file with every kit and part
group. How parts are fitted and taken off is in mod-parts.md. Read from the exe and the files; **in game only where it says so**.

## What there is

| Parts | |
| --- | --- |
| In the files | 52,783, in 367 kits and 1,339 groups; 812 are in no kit |
| The game's shop can list | 15,532 |
| ... with a name in the game's own text | 15,028 |
| ... with no name anywhere | 459: Livery Layer 2 (356), rear tires (65), window tint (12) and a few more |
| Never listed by the shop | 37,251: crash damage, props, cargo, paint pieces, what traffic wears |
| With a price | 17,691 |

## Where each thing is
- **A part** is a `0x0CAEF606` record in `vehicle_metadata.rpf`: its slot, item key (`0x73B59518`), linked parts (`elements`),
  effects (`0x61E1E572`) and shop flags (`0x5F648F4F`). In memory (catalog entry +0x10): slot +0xC, item key +0x10, linked +0x20, effects +0x30, flags +0x40.
- **The name** goes through the item key: `catalog_sp.rpf` has, per key, a text label under `0x1E32A1BB`. 34,368 parts have no key, so no name or price.
  A script could ask `VEHICLE::_GET_ITEM_CATEGORY(part)` (0x144A83C50; it gives the item key, whatever its name says), then
  `ITEMDATABASE::_ITEMDATABASE_LOCALIZATION_GET_VALUE(key, 0x1E32A1BB, 0, 0)` (0x143E8E220). Not tried in game.
  The part's own hash as a label doesn't work.
- **The price** is in `catalog_price_sp.rpf`, per item key: cost `0xC96FEC6B` in currency `0x7C407083`. Transmission 600 / 1,500 / 3,700, Nitrous Boost 5,000. Taken to be
  dollars and the buying price: not compared with a shop yet. A second table (`0x6778ED8B`) has another amount for 4,739 parts; what for isn't known.
- **The kit** (`0x78814510`) has its own parts (`0x381BAF1B`), groups (`0xAB8E6E7D`) and sets of groups (`0xAEB6536D` -> `0x02EBC22C`).

## Why a part doesn't show, or won't fit
- **Not listed:** the search behind `_GET_MOD_ITEMS_FOR_SLOT` (0x143817A10 -> 0x1432ECB40) wants a shop flag at every level: the set, the group and the part. A kit's own parts need only
  theirs. No flags at one of them = never listed, whatever filter is passed. 1,000 of the 1,339 groups have none.
- `_GET_MOD_KIT_ITEMS` (0x144AB00A0) gives group hashes, not parts.
- **Won't fit:** adding a part (0x143D1E490 -> 0x143D1E560) checks no kit. It does nothing, silently, if the part is unknown, already on or already queued, or the queue is full. **A
  bundle fits the parts it brings and not itself**, so looking for its own hash afterwards reads as a refusal. The step after (0x143D435D0 -> 0x143812EC0) fails when the part's
  byte +0x72 is 0; what sets it, and the rest of that function, wasn't read.
- `_GET_VEHICLE_CHILD_MOD_ITEMS(part, out)` (0x144A86220) and `_GET_MOD_ITEM_LINKED_ITEMS(part, out)` (0x144A843D0) give what a part brings. Not tried.

## Builds
Slot `9BBFB64C` holds 4,151 whole builds: nine styles (Muscle, Racing, Street Racing, Off-Road, Lowrider, Donk, Hot Rod, Luxury, Retro), most in Standard, Advanced and Elite,
one of each per vehicle that has them. Kerosene's list has names for few of them, which is why Rafi's menu numbered them "Preset Look <n>". Each repaints the car and changes its suspension (user, 2026-12-19).

## Effects
- Some effects (`0xB8A87455`) point into a table of modifiers in `data.rpf`: a field, and two numbers taken to be "add" and "add this fraction". The fields have no known names.

  | Part | Changes |
  | --- | --- |
  | Engine Stage 1 / 2 / 3 / 4 | `81B322E1` +40 / 80 / 120 / 160; `17C18A65` and `3DD36F76` 5 / 10 / 15 / 20%; `B52D7A76` 4 / 8 / 12 / 16% |
  | Transmission 1 / 2 / 3 | `70AC2122` -25 / 50 / 75%; `2247B8D5` -15 / 30 / 45%; levels 2 and 3 add 2 / 4% to `B52D7A76` |

- `81B322E1` is something of the engine's that all of these add to; that it's power is a guess. By the files alone (nothing timed in game):

  | Slot | Adds to `81B322E1` |
  | --- | --- |
  | Air Intakes (211 parts) | +20 (140 of them: trumpets, custom intakes, Full Intake Upgrade), +15 (66: exposed, covered and pan filters), +2 (5 small filters) |
  | Induction | +10, 15 or 35% |
  | Performance Exhaust, Air Filter, 8 exhausts | +15 |
  | Intake Manifold | +20 |

- **Tire Grip** (`40665BB5`): 31 of its 32 parts set field `48E2ED21` to a tire type, a hash in the modifier's `0x3ACBCE85`: 14 types, Grips 1 to 3 the same one, and so on. No type has a known name, and none
  turns up in the converted files besides the modifier table itself, nor as text in `common.rpf` or `data.rpf`. What a type does on and off the road isn't known. The 32nd is one van's own.
- **What a kit takes and no shop lists** (2026-12-25, `tools/gen_kitparts.py`): 12,987 parts on 216 pages. 6,883 are one vehicle's own, the rest shared (1,421 liveries, 332 center caps, 369 caliper stickers). Most shared ones are in no factory look; whether all of those show is
  not known. Three steps each of Pistons, Camshafts, Valves, Cylinder Head, Cooling, Fuel System, Ignition, Exhaust Manifold and Intake Manifold are in every car's kit.
- **Slot FB1F80FF ("Engine Tune") is grip** (2026-12-25): nearly every part changes `EEC0C4FA` with `7CE64D35`, and `EFDCB96A` with `1608DD0E`. The first pair is grip on asphalt, the second off the road: in game `6367F6D8` (+0.1 and x -0.25) took a Cheetah's
  handling from 663 to 709 on the road and from 389 to 293 off it. Not known: the other fields (`864AAADD`, down on road setups and up on off-road ones, may be ride height).
- **A build's record has no linked parts and no modifiers**: what it brings has to be read off the vehicle after fitting it.
- `81B322E1` multiplies the torque curve (0x14519D240) and `70AC2122` is the gear-change time: the shop's performance test (0x140D95960) reads both. The game simulates the car over several frames. Six numbers come out: overall (.21, .38, .40 and .01 of the next four), top
  speed, one taken to be cornering, the quarter mile, braking, and armor. Its native wants a script callback, so a script can't ask.

## The list in memory
- Parts at 0x14AB83EB8, kits at 0x14A922F20: count +0x14, u32 offsets +0x18 from the base in 0x14AB83EC0, sorted +0x20. An entry's hash is at +0x20, valid when +0x19 is 1. Entries are added and
  removed as files load, so a walk needs fresh pointers each time. The files are easier, and complete.
- `data.rpf` has a second list of 32,801 parts, 8,656 of them only there. Which copy the game uses for the shared ones isn't known. The lookup reads `vehicle_metadata.rpf`.

## Only the game can tell
The two name calls from a script; one shop price against the table; +0x19, +0x70 and +0x72 of a part that won't fit.
