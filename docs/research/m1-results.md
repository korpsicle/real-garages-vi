# M1 in game (2026-12-17)

All on the 1.0.2.1 build, VISE 0.6.0, phone-kit 0.3.0, at the Vice Noveltease lot (2 spaces).

## Passed
- Forming the LLC ($25,000) and buying the lot ($40,000), both charged from the bank.
- Registering at the lot for the game's own fee: Zorrusso $87,400 (the scanner's price), Willard $7,200 (estimate).
- Parking by leaving the car on a free space; the slot is chosen by where you leave it.
- Leaving and coming back with two cars: a car we created is removed when you leave and comes back with its look
  (Willard 141 of 141 parts, Zorrusso 196 of 196); a car you've driven stays on its slot (the game won't delete it).
- Taking a car out by getting in; Sunshine collecting it after you've switched vehicles and gone a quarter mile.
- Save rollback: a registration cancelled after saving was back after loading that save without saving (the ledger
  is the save blob; "records loaded: ... 2 vehicle(s)").

## Learned
- **The game never clears a car a script created**, even far away and after the player has used other vehicles
  (it stayed "out" across a teleport to Capri). Waiting for the game, as M0 did with a game-spawned car, never ends.
- **The game refuses to delete a car the player has driven** (population type 8 afterwards; the delete is silently
  ignored, as with M0's last-car rule). So a car left out is collected by moving the real car onto its slot
  (`SET_ENTITY_COORDS_NO_OFFSET`, heading), frozen until the player is within 120 m, then put on its wheels.
- **A script reload loses every handle.** Out cars' last positions are kept in vise.storage so a reload finds them
  again (`GET_CLOSEST_VEHICLE` at the spot, 10 m); a save load clears them (the world is rebuilt).
- **Empty Luau tables reach the page as `{}`**, not `[]`.
- Registration fees: mods don't change the game's fee (stock and modded Zorrusso both $87,400). gta6bible.com's list
  agrees with every fee scanned; the plain Montagne ($2,650) isn't on it.

## Open
- The game's own scanner and shops still call Sunshine cars unregistered (the game's registration list lives in the
  save; we don't write it).
- Cars that stay on their slot (driven ones) are permanent world entities: fine for a few, watch it as lots grow.
- Offline tests (`tests/core_test.luau`) written but not yet run here.
