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

## Parts that only hide something (2026-12-25)
- A part's `elements` are its models: pieces of **the vehicle's own model file**, by number (`0x77F2B89E`, `_0x8DCFF55D`). Its effects hide what they replace: `0x6225734F` by piece number, `0x165ED3CD` by name.
- So a part with no elements only hides. The game names a few: "No Panniers", "Overriders Removal", "Front Mudguard Remove". Without a name: plate position `FE83473C` (a Zombie Bobber preset's; moves the plate off, effect `1AC6CEFB` as all 40 of them have) and plate mount `20D7CFAA` (Avarus).
- **The game's list of a car's parts can name two for one slot** after a preset goes on: first the one it shows, then the one it replaced (Venturas BLVD Elegy, 11 slots, engine bay and interior colors). `_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE` answers with the first. Of 3,879 presets only 4 have two parts for a slot themselves.
- **An element** (`0x77F2B89E`) = what it hangs on (`_0x079BABA7`, a name), a piece number, and the names it replaces (`_0x2B490AB7`). The number is looked up on the vehicle it's on: a Lectro mirror on an SFB 1000 showed the SFB's own piece 75, a mirror, on the handlebar (user).
- Names are joaat: `mirror_l` 5A323121, `mirror_r` 70E8DE62 (+ `_glass`), `plate_r` 567B0A43, `tail_tidy` DCD805B7, `platelight` C2A3B491, `platelight_glass` 51E733C9, `indicator_lr` ED2ACC8F, `indicator_rr` 06B84FD2, `windscreen_r` 40DB2A2F, `taillight_r`, `bumper_r`...
- Mirrors `EAB1EA41` ("Mirror 3", 183 car kits) hides both by name and has no elements; `BCBD9F97` the left, `92514AA7` the right. Same names on motorcycles.
- `EAB1EA41` takes the mirrors off a motorcycle (seen, SFB 1000).
- The plate bracket: an SFB 1000's positions replace plate_r, platelight, tail_tidy and the rear indicators; other motorcycles have a few more names (the list is in `rgvi_loadout.cpp`). `FE83473C` with mount `20D7CFAA` leaves the bracket (user): **no part without a model hides `tail_tidy`**, and those with one bring a low piece number the motorcycle may have. Trucks have parts with piece 9998, which nothing has, only to hide things; none with these names.
- **In memory** (read in the running game, 1.0.2.1): table of parts at `0x14AB83EB8` (count +0x14, sorted u32 offsets +0x18), heap at `0x14AB83EC0`, looked up by `0x143D1E490`. Entry: record +0x10, hash +0x20, links +0x28 (room, count, pointer to pointers), kinds of effect +0x48. Hide-by-name effect record (class RVA 0x63E14A0): hash +0x8, names +0x10 (room), +0x14 (count), +0x18 (pointer).
  So a longer list is two writes. `rgvi-loadout` does it to `91532B00` (Windows, hides `windscreen_r`, in no kit).
- On a motorcycle Plate Style empty = no plate, Plate Mount empty = no frame (user).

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
- **A tire is a kit too** (2026-12-25, a Cheetah): fitting one in Tires (`90C4FF07`) changes Tire Grip (`40665BB5`), and with it the off-road numbers; emptying the slot leaves the grip. So any part's undo compares the whole car. One undo isn't
  enough: after two Race Preps in a row the car stayed 22 road points better than it came in, since parts land after the undo has looked.
- The game's own shop swaps a livery by taking the old part off and putting the new one on, and reads each part's linked items (`_GET_MOD_ITEM_LINKED_ITEMS`) (a trace of it).
- **Locked slots** (read from the game, 2026-12-25; what a Cheetah that turned red had). The game counts locks per slot, on the car's mod component (bits at +0x3D0, more than one lock on a slot in a list at +0x458). 328 of 367 kits lock the six
  paint color slots from the start, and a paint's **finish** unlocks two of them: slot C22B0BD3 has FDB508CB and ACE68306, 1FD596CB has 96853611 and 7F520968, DD9E4400 has 5A3D8325 and 05271C29. A Paint Type (`1B060A0C`) is a bundle of three finishes and
  is never on the car itself. A finish coming off locks its slots again, and what's in a locked slot is taken off.
  - **Adds and removes are queued** (+0x288, +0x290) and done later (0x1412A9930, 0x1451D6B50); an add to a locked slot is dropped without a word (0x14031A5D0). "Is the slot filled" looks at what was on before the queue ran, so two adds
    for one slot in one go are both taken: the second unlock is lost (it never goes below none), both removals lock, and one lock stays for good. No add or remove brings it down, nor does a preset. A newly made car starts right.
  - So: one change at a time per slot, and wait until it's on the car (`Parts.settle`, `Parts.landed`).
  - `_GET_VEHICLE_MOD_FLAG(vehicle, slot)` ("h,u32->b") is true when the slot is locked (VISE's notes say "occupied"). Not tried in game yet.
  - A plugin could unlock: `void 0x140468C20(modComp, u32 slot)`, first bytes 56 57 48 8B 05 8F A9 F8 08 48 85 C0 41 0F 94 C0; modComp as `rgvi_loadout.cpp` gets it. Only with the finish on and both queues empty. Not built.
  - Livery Layer 2 (`46268FEE`) is locked too unless the livery unlocks it (1,675 of 4,168 do): why every one of its parts showed WON'T FIT.
  - Linked items are (type, part) pairs: 0 fit too, 1 remove, 2 lock slot, 3 unlock slot, 5 fit if its slot is free. `_GET_VEHICLE_CHILD_MOD_ITEMS` gives a bundle's parts.
- **How paint works** (part data, then 61 steps on a Cheetah measured from pictures of the game's window, 2026-12-25). Four things decide what a panel looks like:
  - **Which paint it takes: its Material.** Up to five paints. A part in a material slot (Hood, Roof, Front/Rear Bumper, Mirror, Spoiler, Exterior Trim Material) hands its panel to a paint, or gives it a look of its own (carbon, plastic, gold).
    Record `_0x501FF112`: `_0x662D9B79` = the panel, `_0x178CC382` = the paint (7ED76B9F first, 4C440679 second, A16130B6 third, 70DECFAE fourth, 13C5157C fifth). 28 such parts, listed by no shop but those for the first paint, with useless names in the game ("Factory Paint 11" is the front
    bumper in the second paint). On a stock Cheetah everything painted takes the first, so the second to fourth change nothing until a material says so: then hood, bumpers, mirrors and trim did. Roof and spoiler material were locked there, the fifth paint too.
  - **Wheels have paints of their own** (2026-12-25, read from the files): Rim Colorway E3BFB1AC brings three colors (8AC08784, 5DEA4CAC, 838441F1) and their shifts (4FDCEC19, DD63A61F, 37F76518), Rim Paint Type 69916BD7 three finishes (B4E0AA5F, 815F9AAD, DB0D6047).
    Factory Rims 9377C44B isn't a rim: it brings 18 layout parts (357978A1, 8A2D1486, 88084838...) that say which part of the rim takes which color. The 250 named wheel colors have the body colors' names, and the same shade in every one that was compared. 7 finishes are sold, none a flip.
    The rest (32 colorways, 46 types, 16 layouts) are factory looks and can share parts with the sold ones.
  - **Its color**: FDB508CB, 96853611, 5A3D8325 (which VISE calls PAINT3_COLOUR; not "pearlescent"), E2A9482F, CA4430C4. 250 each, the same 250.
  - **Its finish**: C22B0BD3, 1FD596CB, DD9E4400 for the first three. Each paint can have its own: a chrome body with a flip hood works.
  - **Its shift color** (ACE68306, 7F520968, 05271C29; 420 each): what a pearl or flip turns to. Only 16 of 41 finishes read it (`_0x1F6C6730` with key 5851B8EA Premium Metallic, 812113D4 Pearlescent, 2D3673FC the flips); under Gloss it changes nothing
    (measured). It isn't the color it's named after: with a flip, red's shift turned a black car teal.
- **How paint is sold.** A **Factory Paint** (`45080836`) is a bundle of three premixes (6111A819, 0EE0D415, AF7C31EC), one for each of the first three paints; a **premix** is a bundle of the color and its own shift. A **Paint Type** (`1B060A0C`, 18 of 41 sold) is
  a bundle of three finishes. Bundles are never on the car: tell from what they brought. 250 named colors; "Black", "Gray", "Red", "Blue", "Green" are second names that bring a finish too. Flamenco brings another color's third premix (the game's slip).
  Putting on a loose color leaves the old shift: why a pearl at Rafi's looked wrong after a new color. A finish taken off locks its color out, so swap finishes by adding the new one only.
- **Measuring looks**: `PrintWindow` with flag 3 takes the game's window, also when it's in the background, and a script camera made from the gameplay camera's numbers holds the view (the paint lab, `dev/scripts/real_garages_paintlab.luau`, taken out 2026-12-25: in git).
- To try: fitting one of the car's own parts again may redraw a car whose paint or tint page was empty before (`Parts.settle`, `redraw`).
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

## Restoring worn parts, as the game's shop does (2026-12-23, `rgvi_partlog` in the game's own shop)

Some presets come with worn rims, peeling livery or a dirty engine bay. The game's shop has "Restore" entries, and a "Restore Finish" button while looking at paints.
**Restoring swaps ordinary parts:**

| Restore | Part put on | Slot | What went |
| --- | --- | --- | --- |
| Paint | `0BAF33D1` Restore Bodywork | `FDE34AD2` | `DEC53F71` "Style 19"; also `33F70E84` in `5D86BFB4` |
| Engine bay | `F9C270BB` Restore Engine | `2A69584D` | `613DC7F2` "Engine Tune 5" went in the same go |
| | `2C12F116` Restore Engine Bay | `BA158183` | |
| | `1DFB7DD6` Restore Exhaust | `082BEB2B` | |

- **How worn a car is** (2026-12-25, from the files and the log): seven slots, each with a part whose effect holds a level, 0 (like new) to 5: paint `FDE34AD2`, body panels `75939B79`, engine `2A69584D`, exhaust `082BEB2B`, wheels `369585AA`,
  tires `2C29EA96`, interior `542B6530`. Kerosene's "Style <n>" are those parts. Most cars and presets come with level 1. The "Restore ..." parts are the 0s; the body panels' has no name (`008B11DB`). The effects only name looks, no performance.
  **Level 0 is in use** (2026-12-25, counted over the game's 3,879 presets): paint has level 0 on 297, 1 on 2,015, 2 on 701, 3 on 451, 4 on 197, 5 on 20, none on 198; the other six places are alike (0 on 238 to 375), body panels' unnamed 0
  too (265). Not known: how much of a difference 0 and 1 make to the eye.
  The game's shop takes a used car to Like New, 0 (user, 2026-12-25): Paint and Wheels under Cosmetic, Bodywork $200 for all panels, Engine $50 with the exhaust, Wheels $100, Interior $100.
  The other 11 (Restore Hood, Doors, Roof, Trunk, Trim, Grill, Skirts, Wings, bumpers, Engine Bay) sit in slots of their own and give one panel a wear group that's always 0.
- **Which places can wear is up to the kit, not the preset** (from the files, 2026-12-25; `tools/gen_wear.py` -> `real_garages_wear`): all 367 kits take paint and body wear, 318 engine and interior, 316 wheels and tires, 227 exhaust; by model 198
  take all seven, and kits of one model never differ. A car that comes with no wear part in a place still takes one. No shop lists any of them, so `_GET_MOD_ITEMS_FOR_SLOT` says nothing. Not seen in game: whether taking one off a car that had none shows at once.
- **The cheap paint job** (2026-12-25, a Cheetah in the game's own shop): Paint Type `0AFF3F59`, unsold and unnamed, puts a finish of its own on all three paints (C925E032, C2F7B9F7, EF776D46), then a Factory Paint of your choice
  (Atlantic). 18 parts change, all paint; panel materials stay, so a two-tone panel keeps its place and takes the cheap color too. **Restore Paint** put the old look back (user), with new parts in the wear slots besides (`2A69584D`, `369585AA`, `542B6530`...).
  No part on the car says what the old paint was, so the game keeps that elsewhere. It's gone after a load: a Cheetah made anew kept the cheap paint and the shop's Restore Paint did nothing (user, 2026-12-25).
- Those slots aren't in `real_garages_slots`; Rafi has them on a page of their own (`real_garages_shop_restore`). Kerosene's names have 17 "Restore ..." parts, and "Paint Wear <n>" and "Wear <n>"; the "Wear" slot is `75939B79`.
- A repair just before it took off loose props and cargo.
- Not known: whether losing "Engine Tune 5" costs performance, and the game's prices.
