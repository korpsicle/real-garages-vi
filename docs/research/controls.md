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

## The HUD (read from the executable, 2026-12-23)

- `INPUT_REVEAL_HUD` (0xCF8A4ECA) is D-pad down, which brings up the HUD with the money: blocking it stops that (tried in game).
- **`0xE51744387071BD00` is not a HUD switch**, though VISE's `natives-verified` says so. It sets the byte at `0x149E24F68`, whose
  only readers (`0x1405321D0`, `0x1459365C0`) skip some work while it's set, which fits the profile's name,
  `PLAYER::_SET_IDENTITY_DISCOVERY_BLOCKED`. Rafi's Garage set it on leaving until 2026-12-23; a restart of the game clears it.
- `0x21A883569B05C95E` / `0xB34477990F300C57`, "HUD contexts" in the same file, go with `0xBAD6704308D2C74C` to a document viewer
  (`0x143084940`: a heading and a list of paragraphs). Not HUD contexts.
- `GRAPHICS::_SET_PHOTO_MODE_ACTIVE_THIS_FRAME` stamps the frame number; the one reader found (`0x142D36C50`) feeds what looks like a
  loading check. No sign that it hides anything.
- `MAP::_SET_SHOW_MINIMAP_OVERRIDE` writes `+0x488` of the minimap manager. No reader found, and false doesn't hide the minimap (tried in game).
- Earlier games' hide-HUD natives (HIDE_HUD_AND_RADAR_THIS_FRAME, DISPLAY_HUD, DISPLAY_RADAR) aren't in this build by those hashes.
- What the game's own mod shop calls as the car is pulled in, when its HUD goes off (traced 2026-12-23): `PAD::_ADD_CONTROL_REQUEST`
  with the preset `shopmenu` (0xED4ABC4C) on the layer `_GET_GAMEPLAY_PRESET_LAYER(0x0F1B373C)` gives (0x1B02),
  `MISC::_ANNOUNCE_ACTIVITY_START(true, vehiclemod, 0)` (0x7A5E4819), `SCRIPT::_INVOKE_SCRIPT_STATE_REQUEST` and `_INTERRUPT_REQUEST`
  with 0xED949521 and 0x22AA3641 (each has a `_REVOKE_`), and goal context 0x78626ED2 off, 0x70C1DA96 on. Tried in game
  with `tools/tracer/rgvi_hudlab.luau`: `shopmenu` and the activity do nothing visible; the state requests (without the interrupt
  ones) freeze the player, in the car too, until revoked. None was seen to hide the HUD. Not tried: the goal contexts, the interrupt requests.
- Second trace, every call kept, in and out of the shop (2026-12-23). On going in and undone on leaving:
  `MISC::_SET_SCRIPT_GLOBAL_FLAG(17, true)` then `(17, false)`: the bits at `0x14A922EB0`, read by `0x140410080`, which gathers conditions
  about the player. Once parked: `CAMERA::_CAM_SET_SCRIPTED_SCENE_MODE(true)`, `_CAM_SET_VIEW_MODE_LOCKED(true)`,
  `VEHICLE::_SET_VEHICLE_OVERRIDE_CONTROL_INPUTS(car, true)` (the engine answers the throttle, the car stays put?), then false, with six
  `_CLEAR_NAMED_VEHICLE_CONTROL_INPUT`. Also the control request `vehiclemodshop` (0xB0B22500), the app `shop_menu` (0x4CE02008).
  0x22AA3641 is `shopmenuscene`: it holds the player, and Rafi's Garage uses it.
- Tried in game after that trace: **`_SET_VEHICLE_OVERRIDE_CONTROL_INPUTS(car, true)` is the shops' revving**: the engine revs, the wheels turn, the
  car stays as if on its handbrake, and the doors still open. Flag 17 and the scripted scene mode do nothing visible (flag 17 feeds other
  condition checks). The `vehiclemodshop` controls leave only reverse.
- Tried after that: the interrupt request 0x22AA3641 alone gives a fixed camera watching the car, the one the shop uses as the car drives in.
  With the state request, or with the override and the `vehiclemodshop` controls too, everything is locked and nothing revs. The override with
  the `vehiclemodshop` controls revs on the left trigger only and the doors open. **None of these calls hides the HUD.**
- Once the car is parked the shop also adds the control request 0x7685CCAB (kept until leaving) and calls
  `PLAYER::_CLEAR_PLAYER_CHARACTER_STATE_REQUEST(player id, 3, shopmenuscene)`, again now and then; `D590D033` is `headlightsstate`.
- With the 0x7685CCAB controls only the camera answers. The override with the doors locked revs, but the player can still get out.
- Third trace (2026-12-23), going into the engine page and out twice. **The shop lets you rev only there**: opening it takes the
  `vehiclemodshop` control request off, resets the trigger effect and opens the bonnet (door 4); closing it puts them back. So
  `vehiclemodshop` is what blocks the throttle on the other pages. All the while, each frame: `SET_INPUT_EXCLUSIVE` for the camera stick
  (`INPUT_LOOK_LR`, `INPUT_LOOK_UD`) and `_ADD_CONTROL_REQUEST_THIS_FRAME(shopmenu, _GET_GAMEPLAY_PRESET_LAYER(0x0F1B373C))`.
  As the car parks, the player gets config flags 0x32F, 0x222 and 0x455, cleared on leaving. No call for the throttle itself.
- Tried after the third trace: the override with the three flags revs, but the player can still get out. The parked controls with `shopmenu`
  merged in give the camera only, with or without the hold, the flags and locked doors.
- **Revving with the player held, solved:** keep `shopmenuscene` on and feed the trigger to the car each frame:
  `VEHICLE::_SET_VEHICLE_CONTROL_INPUT_FLOAT(car, 0xEA0151DC, 0..1, 0)` (signature `h,u64,f32,i32->`; the name is from VISE's
  `docs/re-deep/vehicles-driving-traffic`). It revs, and there's no getting out or opening a door.
  The car's own handbrake input (0x281E61A5) has to be held at 1 the same way, or the car drives off: `SET_VEHICLE_HANDBRAKE` isn't enough
  (Rafi's, 2026-12-23). Rafi's Garage also takes the inputs over (`_SET_VEHICLE_OVERRIDE_CONTROL_INPUTS`), as the game's shop does, and
  lets them go on leaving the page, and on the next load if the script went down.

## BuckMe's pictures (2026-12-23)
No script call names them (traced: the balance on D-pad down, and the BuckMe app). They're single UI pictures in the game's own packs, found by
hashing names (`vise.mm3_64`) against the pack's index: BuckMe is "payment" there. `payment_icon_logo`, `payment_icon_cash`,
`payment_icon_card`, `payment_icon_transfer`, `payment_bg`, `payment_light_bg`, `app_icon_payment`, `app_icon_payment_small`. Drawn from the
player's own game with `vise.gameui.texture_set(key)` (VISE 0.8.0 or later) and `GRAPHICS::_DRAW_SPRITE_WITH_UV`: nothing to ship.

## The game's font on larp (2026-12-25)

VISE copies the game's font as the game opens `scaleform_fontlib.rpf` at start-up. Where that works its log says "the font file was read when the game opened its archive at start-up"; on larp-more-better 0.8.1 it says
"opened since VISE started: 0" and "the game has no archive scaleform_fontlib.rpf open", with VISE 0.9.8 and 0.9.10 alike, and the drawing kit stays on its own Roboto. Why VISE sees no archive open there wasn't
traced. To fix in VISE or larp, not here. (`ui_kit: the game's look is not ready` in vise.log = Roboto.)

## The money font (2026-12-23)
The blocky digits of the game's money are **`gta_art_deco_currency_condensed_bold`**, in `gfxfontlib_efigs.gfx` (read from the running game's memory). It's
the file VISE's `game_atlas()` reads, but VISE draws only four faces from it (`faces[]` in its `core/src/kit_atlas.cpp`): `gta_art_deco_regular`,
`_bold`, `_condensed_bold`, `_condensed_heavy`. A script has no other way to that file. Also in it: `pricedown`, `robin_pro_*`,
`bookman_oldstyle_bold`, `gta_art_deco_gamer_condensed_bold`, `gta_subtract`. The digits aren't among the UI pictures, and no script call shows
the money alone: `INPUT_REVEAL_HUD` brings the whole HUD.

## The clock and the fitness app (2026-12-23)
`CLOCK::SET_CLOCK_TIME` (0x143CDE5E0) changes the hour, never the date, and its last argument only sends a "skip time" event (we pass false). A jump to a
later hour is still seen as time gone by: the fitness app answered 23:00 with "gains lost". Going back and then
forward again to the real time is fine: tried an hour short of losing gains (18:12, shown as 12:00 and 01:00 twice), no alert; an hour more brought it. The sky's own time (0x148617FC0) has a getter
(`_GET_SKY_TIME_OF_DAY`) but no setter: the sky update writes it (0x1454FFCD0, the only place).

## Roof lights (2026-12-23)
Underglow comes on by itself with the headlights at night. Roof lights (a small bar on a Comet (1988)) don't, and none of the 13 unnamed light groups
nor the named light switches light them: they're the car's **auxiliary lights**, group 0x3A6B40DB, which isn't in VISE's list. Found in the code
(2026-12-23), not all of it tried:
- Switch: `VEHICLE::_SET_VEHICLE_CONTROL_INPUT_INT(car, 0x9CB9FA3D, v, 0)` (`h,u64,i32,i32->`; the input is `auxiliarylightsstate`): v 0x18 on, 0x17 off,
  0x19 lets go. Input to group: 0x1405650A0; range: 0x143822890; setter: 0x14381A820. Queued, so read it back on a later tick.
  Straight to the group: `_SET_LIGHTS_STATE(car, 0x3A6B40DB, on, 0, 0)`. Is it on: `_GET_LIGHTS_STATE(car, 0x3A6B40DB)`. Has the car any:
  `_HAS_NAMED_VEHICLE_CONTROL_INPUT(car, 0x3A6B40DB)` (it looks through light groups, whatever its name).
- Underglow is the same: input `underglowlightsstate` 0xA666D768 (0 off, 1 on), group 0x7A890C87.
- The game's vehicle menu calls `_SET_VEHICLE_ACTION_STATE(car, index, option, slot)` (0x128FB78EEF05D67F), traced as 10, 2: a row of the menu's own
  list, which changes with what the car has, and the option picked in it. slot 1 picks; 2 and 3 put the row on a shortcut (0x1438197D0, 0x1405D87B0). No use to us.
- `_GET_VEHICLE_ACTIONS` reads the calling script's data with no check (0x143826CF0): don't call it from VISE.

## Holding the player, and the vehicle menu's stats panel (2026-12-23, decompiled)

- **`PLAYER::SET_PLAYER_CONTROL(player, kind, name)` only adds a hold** (0x144507D60 -> 0x141A33B30, `i32,i32,i32->`). Kept per script thread and name. Kind 0 frozen, 1 can't
  be hurt, 2 no collision, 3 invisible, 6 the police ignore you, 7 everyone does. `PLAYER::_CLEAR_PLAYER_CHARACTER_STATE_REQUEST` (0x1444FD680 -> 0x1419D0A70,
  `i32,i32,i32->`) takes off the one with the same kind, name and thread; the effect ends when the last of its kind is gone.
  Rafi's passed 1 for "control back on" up to 0.17.2: that left "frozen" on and added "can't be hurt", and **the stats panel was gone from
  the vehicle menu until a load**. With the holds taken off it stays (user, in game). Which of the two hid it wasn't tried.
- **The stats panel** is part of the UI app `hud_quick_select` (0x2C790E9C), filled by a game script through data object 0xAAE9639C (trace `roofbar-1`). As it opens
  the script calls `VEHICLE::_GET_RESULT_OF_VEHICLE_QUERY_ASYNC` four times: (0,0), (1,0), (0,1), (1,1), the first number the rating set, the second "stock". The game's mod shop makes the
  same calls. No native found that shows the panel, and no condition in the exe that hides it.
- **The query** (0xD4FDD90280068F62, 0x144A85B50 -> 0x144AACF80, `h,i32,b,b,u64,i32->u64`): rating set (0 road, 1 off-road), stock (the model's stored numbers, no simulation), boost counted. It returns an
  object of the calling script's that's filled later, so **never from Luau**. The set-up (0x14582FBD0) puts a job on a ring; 0x140D95330 (`void()`, its only caller of these) takes one off, steps it once with
  0x140D95960 and puts it back until it returns 1; 0x1457143C0 copies the six numbers out.
- **The job** (0x8C bytes, set up by 0x14582FD40(job, vehicle, set, stock, boost)): +0 the vehicle's pool handle (checked again each step; a deleted vehicle returns 0 for ever), +4 set, +8 overall, +0xC speed,
  +0x10 handling, +0x14 acceleration (the quarter mile), +0x18 braking, +0x1C armor 0 to 1, +0x20 raw top speed in m/s (0 = nothing was measured, though it says done), +0x58 flags (1 stock, 2 boost, 4 done).
  Overall = .21 speed + .38 handling + .40 acceleration + .01 braking, in points. It writes only to the job (read in the code; two of the callees only scanned for writes).
- **On the shop's panel** (user's screenshot, 2026-12-24, a Cheetah: 7.8, 7.1, 7.1, 2.9, 3.0, road 727, off-road 198): Speed, Acceleration and Asphalt Handling are the road set's points / 100, Off-Road Handling the off-road
  set's handling / 100, Strength armor x 10; the ratings are the two overalls. 727 comes out of the formula. The marker on each bar is taken to be the stock vehicle.
- **How ours does it** (`plugin/rgvi_perf.cpp`): its own four jobs, set up on the script's tick, stepped in a hook on 0x140D95330 right after the game's own. It works (in game, 2026-12-25): the
  same Cheetah read road 708, off-road 283, and the game's panel had 727 (+19) and 198 (-85) with a wheel kit on. The game rounds a change by itself, not as the difference of the rounded numbers.
- `VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED` (`h->f32`, m/s) works from Luau; whether it follows fitted parts is untested.

## Putting the phone away (2026-12-23; tried, not used)

- **`MOBILE::_DESTROY_MOBILE_PHONE_FOR_PED(ped, false, false)`** (`h,b,b->`, 0x144C12E30 -> 0x144C1A2F0): what the game's phone script calls when B is pressed on the home
  screen (trace `buckme-1` 43, seq 345-347), and the phone opened again after. It plays the put-away animation. (true, false) ends the phone task at once: the game's mod shop does
  that as it takes over. **From our script it isn't enough** (in game): the character puts the phone away, but the
  phone's script doesn't know and takes it out again; once its screen was still there after 4 s. That script leaves on a message: `TEMP_EXIT_SCREEN` (0xDE4D21CB) on channel 0xC44A10D7,
  queued by the UI through 0x141B96760(manager, channel, record). The 24-byte record's other fields aren't known, and sending it takes a plugin. Dropped: Sunshine
  stays open instead (user).
- `_SET_MOBILE_PHONE_STATE_FOR_PED` (`h,i32->`) with -1 does the same on the player. `_SET_MOBILE_PHONE_TASK_STATE_FOR_PED` and `_SET_PLAYER_MOBILE_PHONE_MODE` don't put it
  away. `_IS_PED_MOBILE_PHONE_ACTIVE` read 0 with the phone out: no use as a test.
