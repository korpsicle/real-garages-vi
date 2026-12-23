# rgvi-tracer (dev only, 0.10.0)

A VISE plugin that drives VISE's native call tracer from two hotkeys, to see which calls the game's own scripts make
during one action. Not part of a release.

- Note: Ctrl is a dive key and F10 opens the mouse-and-keyboard plugin's menu, so these keys clash on that setup.
- **Ctrl+F9**: clear and start tracing the game's calls.
- **Script watch** (always on): every game script thread that starts or ends, with its hash, in the log and `traces\scripts.log` (read from the game's thread table).
- **Ctrl+F10**: stop and write `traces\trace-<n>-summary.tsv` (every distinct call: hits, last arguments) and
  `traces\trace-<n>-events.jsonl` (the most recent calls in order) in the game's folder.

- **`traces\trace.roll`** (0.9.0): while this file exists, one trace after another, each 4 s, with no gap to speak of. For an
  action that lasts longer than the event ring (about 10 s of the game's calls).
- The files `traces\trace.start` and `traces\trace.stop` do what the keys do.

- **`traces\block.txt`** (0.10.0): hashes to leave out, one a line. With it every call of the others is kept, not one a second.
- The native watch below only runs while **`traces\natives.on`** exists as the game starts (0.10.0): it can cost nearly all FPS.

Compare an action's trace with an idle one of the same length: what only the action calls is a candidate.

Build (Visual Studio C++ build tools, from a VS x64 prompt):

```
cl /nologo /std:c++20 /EHsc /O2 /LD /I <VISE>\sdk\include /I <VISE>\core\include tools\tracer\rgvi_tracer.cpp /Fe:rgvi-tracer.asi
```

Put `rgvi-tracer.asi` in the game's VISE `plugins` folder and restart the game; delete it to remove it.

0.7.0 (2026-12-19, the mod shop door, docs/research/mod-shop-door.md): native watch on shop / tag / vehicle item /
item category / unlock natives, logged only between start and stop (`traces\natives.log`), no longer tied to the
create watch. Answer switches, memory only, read twice a second from `traces\`:
- `fake-item.txt` with `FROM TO` (hex): `_GET_CURRENT_VEHICLE_ITEM` answers TO where the game's answer is FROM.
- `force-unlock.on`: `UNLOCK_IS_UNLOCKED(0x35FBEA7B)` answers unlocked.

0.8.0 (2026-12-20, the tracker jammer, docs/research/tracker-jammer.md): native watch also on the script area natives
(create, apply preset, current area of type, area info, event triggers), volume restriction and lock requests, ambient
spawn restrictions, DECOR_SET_INT, _GET_CRIME_SEVERITY and SUPPRESS_CRIME_THIS_FRAME; log cap 20000 calls a trace.
