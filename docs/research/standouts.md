# Standouts, police versions and mission-only looks (research, 2026-12-21)

**Answer (solved 2026-12-21):** a build on another mod kit than the model's own (police cars, the Valiant Tempesta,
Enforcer Coquette, Alpha Bison...) can't be put on a car that already exists. Rafi has **the game build a new car from
the preset**, the way the game spawns those cars in the world: its vehicle create with the request's preset flag set.
The car comes out whole (body, lights, livery). Confirmed in game on the Valiant Tempesta, Enforcer Coquette, Alpha
Bison, Patriot, Police Riot, Stanier G2 and Stockade builds. The method is in "The preset create" below; the notes
after it are the road there, kept for the record.

## The preset create (rgvi-loadout 1.5.0+)

- The game's vehicle create (fn `0x144ABE250`, VISE's `hooks.vehicle_create`; signature `(request 0xC0, callbacks[12],
  int* status) -> id`; status 5 = taken, 1 = busy) takes a 0xC0-byte request: the script's 0x60-byte block plus room
  for parts.
- With the byte at **+0x46** set, the first field (+0x00) is read as a **preset hash**, not a model. The game finds the
  preset, its kit and the kit's model (fn `0x144AB91F0`), and runs a preset step on the new car (fn `0x1410F83F0`).
  That's how world scripts spawn preset cars (native.zscript `f_d151`; the world script's `f_14d628`).
- The rest of the request is filled the way VISE fills it: region -1, flags +0x3A/+0x45 = 1, placement radius 3,
  9 inline mod slots, source index -1.
- The plugin event is `rgvi.create.preset {"preset","x","y","z","h"}`, answered with `rgvi.create.done {"result"}`.
  Rafi then finds the car at the spot, marks it yours (not stolen, no keys, no hotwiring, owned by the player), gives
  it a second to settle, takes off any tracker the build fits, moves the books over and seats you. About 4 s of black.
- **Which builds need it:** a preset whose kit isn't the model's first kit (`tools/gen_versions.py`, from the game's
  vehicleinfo preset records), and **any** preset on a car currently built on another kit. Rafi reads the car's kit
  from the game: the preset it was last built with sits at **+0x2E4 of the car's mod component** (fn `0x143815BE0`
  compares and sets it; plugin event `rgvi.car.preset`). So a Police Riot spawned by another mod is recognised too, and
  Back to Factory Look on it builds a fresh factory car instead of stripping its body. Nothing here names a model:
  new cars and kits from a game update sort themselves once the version tables are regenerated.

## Removing those cars

- Cars from the preset create ignore every delete native (`DELETE_ENTITY`, `DELETE_VEHICLE`, after
  `SET_ENTITY_AS_MISSION_ENTITY`): no error, the car stays.
- The removal behind `DELETE_VEHICLE` (fn `0x144AB70F0` -> `0x141D291E0`) looks up the entity's **script-owner
  extension** (extension list at entity +0x10) and removes the car only when that owner is the running script
  (fn `0x140A54D90`, the thread's +0x378). Cars from the create **have no owner extension at all**, so it silently does
  nothing, whoever asks.
- rgvi-loadout 1.9.0+ (`rgvi.delete`) reads the same check and, for a car with **no** owner extension only, runs the two
  steps the routine runs once its check passes (fn `0x140B82DB0`, then `0x1409EA7E0`). A car some script does own is
  left alone (removing it under that script could crash later). Every old car went this way in game.

## What didn't work (kept so nobody tries again)

Building the police version on the existing or a fresh stock car, part by part: the body never drew.
- Applying the second kit's preset to a car with parts: the game swaps part by part (fn `0x143D1E560`, one part per
  slot) and drops the plain kit's body; Back to Factory Look doesn't bring it back.
- Keeping the body part through the build (re-adding it the frame it drops out), adding the police body part on top,
  merging the stock body part's links into the build's, a clone of the stock body part with the police extras,
  stripping every part so the apply does a whole build (fn `0x1438160A0`), preloading the parts: either lights with no
  body, or body with no lights. Changing a part's records in memory doesn't change what is drawn.
- Spawning the catalog item's key as a model: not a spawnable model.

## Side effects worth knowing

- Police and military builds carry the game's law-enforcement tag (`79FBB0C5`, tested by
  `_IS_LAW_ENFORCEMENT_VEHICLE`): the police treat getting in or driving past them as a car theft. Left as the game
  has it (user's call: realistic). rgvi-loadout can switch a tag off (`rgvi.untag`) if that changes.
- Sunshine's deliveries rebuild a car from its saved parts; an Enforcer Coquette delivered from a lot came back whole.
- Builds fit a tracker (the Valiant came with one): Rafi takes it off unless the car came in with its own.

Question (user): some cars in the game can't be made at Rafi's: the 281 "standout" variants (Annis Drifter Elegy,
Albany Narcos Cavalcade...), the Valiant Tempesta (police car, working lights and livery), and a wide-body Comet seen
only in a race mission. Why, and can Sunshine make them?

## The road there

### What the files on disk say (no game run yet)

- **Standouts are catalog items, not parts.** The 281 come from the saved gta6bible list (`data-search` contains
  "standout"). Their names are in Kerosene's `vehicle_parts.txt` P lines (catalog English names): Drifter Elegy
  B3F46357, Chameleon Elegy 53AAEDF4, Narcos Cavalcade 148E3B60, Valiant Tempesta 1F500350 (Valiant Ammunition 1976FDED
  is a gun-shop item: P lines are all catalog names, not only car parts). No model's part list
  (`vehicle_model_parts.txt`) holds any of them. What a standout item points at (a preset, a kit, a recipe) is in
  `catalog_sp.zmt`, which needs vicerpf to read (not built: see "Open").
- **Versions = a model's own preset, often on a second mod kit.** Kerosene (research/vehicles/NOTES.md): a police
  Lowline is `lowline` with preset 25A217E7 applied (`_APPLY_VEHICLE_PRESET_BY_HASH`), which switches the kit to
  5542604E and fits lightbar, sirens, rims, livery. 37 models have a second (or third) kit: police Buffalo, Blast,
  Stanier, Lowline, Rhode, Verus, Montagne, taxis, Cutter Predator, Mr Tasty, an unnamed Tempesta kit BADBDC96...
- **A kit only changes on a freshly spawned car.** Kerosene, in game: the apply native on a 17 s old Stockade did
  nothing (kit stayed). So nothing that mods an existing car can reach another kit's parts.

### Why Rafi can't make them

1. `tools/gen_presets.py` keeps only each model's **first** kit (`if model in own: continue`); the other kits and
   their presets are dropped.
2. Even that list is used only for Back to Factory Look. Rafi's "Preset Looks" are the parts the game lists in slot
   9BBFB64C, not the model's preset table.
3. Rafi works on a car that already exists, so a preset on another kit would be refused anyway.
4. Sunshine's saved look is a list of parts with **no kit**. A registered police/standout car on a second kit most
   likely comes back from a lot on the plain kit with its special parts refused (`apply_look` would log
   "N of M parts took"). Untested: no such car in the logs yet.

### Valiant Tempesta, specifically

Kerosene lists "Valiant Tempesta (Police)" as preset AA5C6802 on the Tempesta's **own** kit (Rafi's presets file has
it too). The Tempesta's police kit BADBDC96 (preset 691E2C3B) gave a car with no body; with the body parts put back
it was a plain black Tempesta with no lights or siren (Kerosene 0.10.0, kBodyless). So the in-game Valiant with working
lights is built some other way: AA5C6802, extra parts on top, or something the catalog item adds. Needs a capture.

### Wide-body Comet (race mission)

Unknown whether it's a mission-only preset of comet7/cometretro, extra parts, or another kit. Needs a capture.

### Natives that should answer it in game (names from the VISE natives DB)

- `_GET_CURRENT_VEHICLE_ITEM` 0xDE8970004F3DF5DE: the car's catalog item. On a standout this may be the standout item
  (compare with the P-line hashes above).
- `_GET_POSSIBLE_PRESETS_FOR_VEHICLE` 0xC16C62D9131B10A7 (veh, out managed array): the presets of the car's
  **current** kit, so it shows which kit the car is on (Kerosene read it from a plugin).
- `_GET_VEHICLE_PRESET_MAKE_ITEM` 0xB5F440FBEDEBC47E, `_IS_VEHICLE_PRESET_ITEM_FOR_KEY` 0x68495DFA15517D68,
  `_GET_SHOP_VEHICLE_PRESETS` 0xF8E8A410C61F68B1, `_GET_POSSIBLE_PRESETS_FOR_VEHICLE_ITEM` 0x5E7295BC62A9C0D7: preset <->
  item links, signatures unknown.
- Existing: `_GET_MOD_ITEMS_ON_VEHICLE` + slot reader (G.read_look) for the full part list.

### Proposed next steps

1. Field Tools "Read this car" lab: sitting in a standout / the Valiant / the race Comet, log model, current vehicle
   item, current kit's presets, full look. Match against the K lines (which kit) and the P lines (which standout).
2. "Rebuild it" lab: spawn a new car of that model, apply the matching preset at creation (new car: the kit change
   takes), then the captured look; log how many parts took.
3. If 2 works: looks store a kit/preset next to the parts (Sunshine spawns its own cars, so it can apply it before the
   parts); gen_presets keeps every kit. Rafi offering versions would mean swapping the car for a fresh one: design
   question.

### Open

- vicerpf (0x000NULL/vicerpf v0.9.6, MIT) for reading catalog_sp.zmt and vehicleinfo: built and used since (the
  version tables come from it: `tools/gen_versions.py`).

### In game, 2026-12-21: a second kit's preset breaks a car that already exists

- Previewing Valiant Tempesta (1F500350, police kit BADBDC96) at Rafi's on a registered Tempesta: the check logged
  "none of its 3 own parts show", yet the car came out with police-kit slots (Siren Sound, Cargo) and **no body**. A
  plain-kit preset after it (Gold Rush, Raul's: "3 of 3 own parts show") and Back to Factory Look (CED3537A) didn't
  bring the body back. So the game DID move the existing car onto the police kit (unlike Kerosene's 17 s Stockade
  test), and nothing moves it back. Same as Kerosene's bodyless police Tempesta/Stockade: the police kit has none of
  the plain kit's body parts.
- The look Sunshine kept (look seq 145, 150 parts) still lists the body part 5CB36189: a fresh car made from it is on
  the model's own kit and should be whole.
- Fix: Rafi never previews or sells a preset on another kit (row says NEW CAR ONLY). Those four standouts (Valiant
  Tempesta, Enforcer Coquette, Alpha Bison, Cold Case L35P) need Sunshine to make a fresh car with the preset applied
  before anything else (as tick_spawn already does for a car whose version is on another kit).
