# Custom vehicles

Vehicles that aren't the game's own: ported or made by someone, in a package of their own. What their makers read, and what we promise them:
[custom-vehicles/README.md](../../custom-vehicles/README.md). A vehicle is custom when its model isn't in `_models` (`Facts.is_custom`), with a file or without.

- **Registering costs $500** (user, 2026-12-31: a nominal fee), whatever its size or category, and it's no estimate; `price` in its file is another
  price, `register=no` a refusal. An armed aircraft costs its class's fee all the same. `price_multiplier` and `everything_free` come on top.
- **The files:** one `.ini` a vehicle in `plugins\real-garages-vi\vehicles\`, a JPG of the same name beside it. A folder of ours, so the name is still known
  when the vehicle's own mod is gone. `rgvi_loadout` reads them (scripts can't) each time the scripts start and sends the lines as they are (`rgvi.vehicles`),
  up to 300 files; UTF-8, UTF-16 and the PC's own letters all work. `lib/real_garages_customs` decides what counts: a bad line or file is skipped, and
  `vise.log` says which and why. The first file of a model counts; the game's own models can't be changed.
- **Car or motorcycle:** its marker and the limit of vehicles out go by its maker's category (`Facts.out_kind`); which one the game keeps as its last goes by the game's own answer
  (`Facts.last_kind`, 2027-01-01): where it says motorcycle, the maker's answer could put a second one on top of the first.
  Its answer isn't steady: on 2026-12-31 a race car got a motorcycle's Loadout, on 2027-01-01 the game said car (`IS_THIS_MODEL_A_BIKE`, `_BICYCLE` and `_QUADBIKE` no, `_CAR` yes) with the same files. Why isn't known.
- **The picture** is copied to the app's `cars/custom_<model>.jpg`, again when the maker's changes, and removed when it's gone.
- **Its trunk** (user, 2026-12-31: on an F1 car the crate and the tarp float in the open): `trunk_loadout=no` gives it no Loadout, `trunk_loot_visible=no` hides
  the crate and the tarp while Loadout and storage stay; both together hide them without a Loadout. Without the lines it's a trunk like any other (`Customs.trunk`).
- **In the save** a custom vehicle is like any other: its model key and parts. Nothing from its file is saved.
- **Its mod is gone:** the save loads, its space stays empty, it's listed under its name. A delivery or a move is refused before anything is charged, with the reason (`Facts.gone`).
- **Rafi repairs it, takes its tracker out and registers it. Nothing else for now** (user, 2026-12-31): what he changes goes into the save, and that isn't tested
  enough on them. An exception to "Rafi sells every part". His script checks the model itself (`Visit.open`, `repairs_only`), so it holds when the main one doesn't answer.
- **Marv doesn't write about one:** a text is kept in the save by the model's name, and that model may be gone tomorrow.
- Trailers can't be registered: Marv takes the vehicle you're sitting in.
