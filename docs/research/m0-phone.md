# M0: phone (2026-12-17, VISE 0.6.0, phone-kit 0.3.0 built from source)

Result: **works in game.** An early Sunshine test app (not kept in the public repo) on the real iFruit handset, an end-of-game save:
- `money.get`: Cash $7,760 · Bank $779,670 (the save's real money).
- Own call `ssr.hello`: page -> our Luau script -> page, answered.
- `notify`: the game's notice appeared on screen.

Notes
- VISE Luau has no `print`: use `vise.log`. A script error at load is reported as "Luau reload rejected";
  VISE reloads a changed script by itself, no restart needed.
- App icons: the home screen puts each icon in a round tile with no mask, so a square icon's corners stick out.
  Draw icons as full circles (transparent corners), a solid or gradient colour edge to edge and a simple white
  symbol, like the game's own. Colours in screenshots are unreliable with HDR on: judge them in game.
- phone-kit logs opens, not calls: add our own `vise.log` lines for calls we want to see.
