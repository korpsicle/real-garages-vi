# Tracker jammer: how the game jams a tracker at Randy's (2026-12-20)

Game build 1.0.2.1 (`game_scarlett_master.exe`, image base 0x140000000). Found with the dev tracer
(tools/tracer, 0.10.0-0.10.2: theft-record diff, hardware write breakpoint, jam log), capstone disassembly and a
Ghidra 12.2 project of the exe. Shipped in 0.11.0 as `plugin/rgvi_jammer.cpp`.

## What didn't work from Luau (0.11.0 experiments 1-3)

| Tried | Result |
| --- | --- |
| `SUPPRESS_CRIME_THIS_FRAME` 0x43A9ECA1 every frame in range | nothing; called in |
| player config flags 133 and 808 | nothing |
| `HUD::_SET_MISSION_HUD_TRACKER_SUPPRESSED` every 0.25 s | nothing: works only while a mission tracker is active (manager 0x149E24DE0, +0x1BC == 1, +0x1B8 == 0) |
| taking the tracker off and putting it back | left the game's tracker stuck |

## The mechanism (observed)

- The tracker is engine code, not a script. The tracker HUD (fn 0x14038A330) reads, for an advanced tracker
  (item 0xBCD8A25F), the car's theft record: an ECS component got through fn 0x144FC0920(entity + 0x9C).
  The same component holds the stolen/wanted flags at +0xE0.
- **Byte +0x168, bit 0x40 = jammed.** With it set, the HUD shows icon 0xBC6038A1 (flat grey) and the meter does not
  fill; otherwise the meter fills from the timer at +0x140.
- Fn 0x14301D550 recomputes the byte about twice a second (write at 0x14301D85A). The bit is
  `inArea | entityBit`:
  - `inArea` = fn 0x145289370(&carPos, **0x4D**): "is this point in a map zone of type 77". Fn 0x145289490 makes
    the bit in an 87-wide zone-type mask (type < 0x57).
  - `entityBit` = fn 0x144E24610(ecs, 0xF), bit 15 of a bitset at fn 0x144E24640(ecs) + 0x78C.
- Live log at Randy's (jam.log, three drives in and out): bit 0x40 went to 1 on each entry and 0 on each exit, while
  the entity bit stayed 0. **The jam at Randy's is the type-77 zone.**
- Forcing 0x40 from the tracer made the icon flicker grey/red: the game rewrites the byte at its next pass.
- At Rafi's with the plugin (2026-12-20): bit 0x40 set by the game itself on arrival, cleared on leaving, set again
  on coming back; no call-in while jammed (tested by the user).

## Why a plugin

- Script areas (`MISC::_CREATE_SCRIPT_AREA` and friends) are a different system: their handle is the name hash,
  their settings carry type ids up to ~200, and none of the 881 presets the game has loaded (tracer 0.10.2 dump)
  holds a type-77 setting. `PLAYER::_GET_CURRENT_PLAYER_SCRIPT_AREA_OF_TYPE` never reported type 77 at Randy's
  (it saw type 7 0x823D6945 and type 6 switching 0x3EF9C21D / 0x3F0A45AC there, neither matching the jam times).
- The type-77 zones look like they come with the map. No native found makes one.
- So `rgvi-jammer.asi` hooks fn 0x145289370 (RVA 0x05289370) through VISE's hook API (ABI 1.6), with the first 28
  bytes as the build check. It calls the game first and only adds "yes" for type 0x4D inside the zone the script
  sends. Other callers of the function (types 3, 5, 9, 0x0D, 0x12, ...) are untouched.

## Script <-> plugin (VISE event bus)

| Event | Way | Payload |
| --- | --- | --- |
| `rgvi.jammer` | script -> plugin | `{on=true, x, y, z, r, ix?, iy?, iz?}` (renewed every 1 s; dropped after 5 s), `{on=false}` |
| `rgvi.jammer.hello` | script -> plugin | none; answered with `rgvi.jammer.ready` |
| `rgvi.jammer.ready` | plugin -> script | `{version}` |
| `rgvi.jammer.state` | plugin -> script | `{jammed}`: the game asked about a car in the zone in the last 1.5 s |

The script keeps the range rules (on at 100 m from the bay or the inside, off past 125 m) and the toasts; the plugin
zone is 125 m around both points.

## Trackers, standard and advanced

`G.TRACKERS` lists five tracker items (0x8BC8BE8D, 0x3A402C7E, 0xBCD8A25F, 0x6CFDDD3E, 0x2147F71C) plus the tracker
slot 0x8C570222. Only 0xBCD8A25F is known to be the advanced one (the tracker HUD names it); the app counts any
other as standard (yellow icon in game). Either stops registration with Marv until Rafi takes it out.

## Open

- Whether the type-77 jam also delays police calls by other means (unseen; not needed).
- Which of the other four items are the standard tracker the game fits, and what 0x3A402C7E ("integrated tracker")
  is exactly.
