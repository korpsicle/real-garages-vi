# Testing Real Garages VI

Two kinds of test: the offline tests check the rules (records, prices, the save's size), and the in-game run
checks everything that needs the game (cars in the world, the phone, saves). Run both before a release.

## Offline tests

Needs the Luau command-line tools (`luau.exe`, `luau-analyze.exe`) from
[github.com/luau-lang/luau/releases](https://github.com/luau-lang/luau/releases). From the repo root:

```
luau tests/core_test.luau
luau tests/save_test.luau
python tests/swap_test.py <luau>
python tests/sim/run.py <path to luau>
python tests/host_test.py <rgvi-phone-host.exe> --debug <its debug build>
python tests/sim/run.py <path to luau> --against <commit>
python tests/sim/run.py <path to luau> --update-from <commit>
python tests/release_line.py <luau> --base <commit>
luau-analyze mod/scripts/lib/real_garages_core.luau mod/scripts/lib/real_garages_messages.luau mod/scripts/lib/real_garages_looks.luau mod/scripts/lib/real_garages_buttons.luau
```

The first two must end `N passed, 0 failed`. `sim/run.py` plays the scripts in a pretend game (`tests/sim/world.luau`: vehicles,
shops, saves and a player who does a bit of everything) and must end `no errors`; with `--against` it plays another
version too, and a refactor must end `the same, call for call`. It says nothing about how the real game reacts.
`host_test.py` runs the real phone host and kills its browser at bad moments (for changes to `phone/host`; needs Pillow and psutil). The
last must report no type errors (style warnings in the tests are
fine). What the first two cover:

- **The ledger** (the mod's records in each story save): every record saves and loads back exactly; foreign data
  is refused; unknown or bad records are skipped, never fatal; older saves still read.
- **The save's size.** Each blob has 4096 bytes. `save_test` prints how many vehicles one holds, and the worst case the mod can reach (every space of every lot taken by a damaged car with the biggest build,
  every message, a full Spending list). Past the limit the Spending list gives way, oldest first; the totals stay.
- **The save's format:** every number, word and look comes back exactly; damaged, unread and missing blobs; parts from a newer version kept or refused; the lists of words, models and parts still
  in the order saves were written with.
- **Many saves:** 36 made-up players load, save over, copy and swap slots and folders, restart, and run out of names; every load must be what that slot was saved with, also when the game saved halfway through our writes.
- **Updating:** a ledger of every format since 0.2, saved by the game after any one of our writes, is whole. `--update-from` plays on an old release's scripts, updates, and wants every vehicle,
  look and receipt back, also with the old shared files gone afterwards. After changing how records are kept, run it from several releases, the oldest too.
- **Going back:** `release_line.py` has a save from this version read by that commit's own code, saved there, and read here again: all of it must be the same (DESIGN.md, "Release lines").
- **Prices:** registration fees (the scanner's own, the site's list, estimates, off the books at 3x for work
  vehicles only, boats and aircraft by length), delivery ($20 + $30 a mile), repairs (damage x 5% of the fee), Rafi's free runs.
- **Spending:** totals by kind and by car, refunds, the list keeping the newest 12, a cancelled car.
- **The phone's buttons:** one press each, from the keyboard, a pad or both.
- **Car looks** pack and unpack; **Marv's messages** arrive when they should.

Also, after installing: the game must log `[real-garages] v<version> loaded; all game calls found` in
`vise.log`, with no `real_garages` errors. VISE's validator misses some Luau syntax errors; the log doesn't.

## In-game run

Use a test save (with money), never the real one, and back up the saves first. After each step glance at the app and at `vise.log`.

- **Every release:** the short run, then every step of what changed since the last one, and the uninstall step (32) if the mod adds a new kind of thing.
- **After a change:** the steps of its area.
- **The short run:** 1 to 6 (load, register, park, take out, damage, deliver), 9 and 10 (the phone, a save), 14, 15 and 17 (Rafi: the visit, a tracker, a preset), 16 (the Loadout), 30 (Marv), 46 (after a load), 112 (loot).

The numbers never change. The next new step is **149**.

| Area | Steps |
| --- | --- |
| [Loading, saves, more than one playthrough](testing/saves.md) | 1, 10, 22, 42, 46, 50, 54, 55, 56 |
| [Lots, registering, parking](testing/lots.md) | 2, 3, 8, 11, 13, 41, 43, 79, 80, 81, 82, 102, 103, 111, 112, 116, 117, 118, 119, 124, 129, 144, 145, 146, 148 |
| [Vehicles left in the world](testing/left-out.md) | 4, 26, 28, 39, 45, 107, 108 |
| [Delivery, GPS, damage and repairs](testing/delivery.md) | 5, 6, 7, 12, 24, 27, 51, 58, 59, 85, 115 |
| [Phone app and buttons](testing/phone.md) | 9, 33, 91, 101, 110, 123, 125, 127, 128 |
| [Marv, the LLC, the starter deal](testing/marv.md) | 30, 31, 49, 99 |
| [Money and settings](testing/money.md) | 23, 29, 47, 48, 98 |
| [Languages](testing/languages.md) | 126, 147 |
| [Rafi's Garage: the visit, menu, camera, light](testing/rafi-places.md) | 14, 20, 25, 34, 35, 36, 37, 44, 52, 64, 83, 84, 90, 132, 134, 135, 136 |
| [Rafi's Garage: parts, presets, trackers, armor](testing/rafi-parts.md) | 15, 17, 18, 21, 40, 53, 57, 60, 61, 62, 63, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 86, 87, 88, 89, 92, 93, 94, 95, 96, 97, 100, 104, 105, 106, 109, 113, 120, 121, 122, 130, 131, 133, 137, 138, 139, 140, 141, 142, 143 |
| [Trunks and Loadout](testing/trunks.md) | 16, 19, 114 |
| [After a refactor; before a release](testing/release.md) | 32, 38 |

Anything that fails: note the step, what you saw, and the time, so the log can be matched to it.
