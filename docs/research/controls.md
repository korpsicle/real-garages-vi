# The game's controls (build 1.0.2.1)

Read from the executable, 2026-12-22 (image base 0x140000000), for reading buttons through the game's own actions.

- `PAD::IS_CONTROL_PRESSED` (`0x140B1AFB0`), `DISABLE_CONTROL_ACTION` (`0x144BED290`), `ENABLE_CONTROL_ACTION` (`0x144BECC40`):
  the first argument, the control group, changes nothing, except 2 with one action the game keeps at `+0x3078`, for which
  disable and enable also set a global flag.
- `DISABLE_CONTROL_ACTION`'s third argument also calls `0x1414F3780` with the action (blocking the ones related to it, going by
  the native's name in earlier games; not followed further).
- An action reads as not held when it isn't live: `0x14501BC50` returns an empty value unless bit 2 of `+0x158` is set. The
  lookup (`0x14501BDD0`) takes a current-layer byte. So a menu action may answer only while the game has a menu or the phone up.
- A blocked action reads as not held, and no native reads a blocked one: allow it, read it, block it again.
- Tried in game (2026-12-22): on foot with the phone out, and in a car in Rafi's shop, `INPUT_GAME_MENU_CANCEL` follows the
  player's bindings, with player control on or off. **Not while other controls are blocked with the third argument true:** then
  allowing and reading it finds nothing. With false it answers. Of the 70 or so actions Rafi's shop blocks, it is the only one
  that Back sets off there (the script-pad and frontend ones stay silent).
