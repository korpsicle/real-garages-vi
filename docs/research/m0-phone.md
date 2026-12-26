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

## The phone's own Messages and Contacts, in memory only (read in VISE v0.9.8's source, 2026-12-22; not tried in game)
- `VISE::_SMS_SEND` (contact, text, 0 = incoming, stock hash 0) keeps a thread in VISE's memory and adds it to the list Messages
  shows. With hash 0 nothing is saved, and VISE leaves its save writer unhooked. A thread takes its name and picture from
  `vise.gameui.phone.contact_add`. That contact is in memory too. Proved 2026-12-22: saved with
  Marv in both lists, mod removed, VISE kept: neither list has him, and the game's own rows work.
- Limits: 255 bytes a text, 64 stored a thread (then refused), the newest 16 shown.
- `VISE::_PHONE_NOTIFY` with flag 1 is the bubble; without it VISE puts a Messages badge on it. Not shown while the phone is
  open. Up opens the thread of the same contact id (0.9.8).
- `VISE::_SMS_POLL_REPLY` (contact, -2): 1 once the player opened the thread. An incoming text always marks it unread.
- Custom rows always go last in both lists (seen in game, 2026-12-22; `append_phone_messenger_row` and
  `update_phone_contacts` in VISE's `game_ui.cpp`). The game's Contacts script picks by position in its own list, so they
  can't be sorted in from a script.
- `phone.app_dot` (the tile's unread dot) works only for the script that added the tile: us, since 0.17.0. Not used yet.

## When VISE refuses the tile (read in VISE 0.9.10's source, 2026-12-24)
- `app_add` answers `not_supported` for our tile in two cases: one of VISE's 14 phone functions doesn't have the expected bytes at startup (another mod
  changed it first, or another game build), or our icon is loaded and the picture override isn't ready. Asking again later doesn't help.
- The 14 are the same from 0.7.0 to 0.9.10, so updating VISE shouldn't help the first case.
- In `vise.log`: `game ui surfaces` says `phone=ready (verified 14 of 14)` and `pictures=... override=ready` when all is well. Also look at `matched target image`,
  `loaded plugin`, and whether phone-kit's own tile was refused too.
- phone-kit's `app.json: missing field label` is harmless: it's our file that switches 0.16.0's app off (DESIGN.md, "Phone app").
