# Custom license plate text (build 1.0.2.1)

Read in Ghidra on 2026-12-25; tried in game the same day with `rgvi-loadout` 2.7.0: 8 characters show on cars and motorcycles, read back right, and last over plate styles, a preset, a save and load, and a repair in the game's mod shop. Without a plate on the vehicle the text is kept, not drawn. "Checked" = read twice, the second time against the report of the first. Addresses are absolute (RVA = address - 0x140000000).

**Short answer:** no native takes a text. A plugin can write it where the game keeps it, then do what the game's own reset does.

## Where it lives
- **Mod component +0x508:** 8 characters, no terminator (checked). First byte 0 = none: the game makes a random one and stores it here.
- **+0x510 bit 0** means "build it again", not "custom" (checked; VISE's `vehicle-paints-cosmetics` 3.2 has this wrong). `0x141293F30` and `0x1452E5220` build the plate and clear it.
- **The plate's own data (pd):** +0x80 eight glyph numbers, +0x88 the font, +0x90 the text to use (a 16-byte string: inline under 15 characters, byte +0xF = 0x80 | length), +0xA0 and +0xA8 the packed values that are drawn.

| Function | What | First bytes |
| --- | --- | --- |
| `0x143D45840(modComp)` | the game's reset, the model to copy (checked). It takes no text: don't call it | |
| `0x144EC8C40(ecs id)` | component c16; its owner is at +8 | 89 C8 25 00 00 3E 00 3D 00 00 04 00 75 3A 81 E1 FF FF 01 00 0F AF 0D 89 53 CF 05 |
| `0x14037D880(owner)` | pd, or null | 48 83 E1 F0 48 8B 41 28 48 85 C0 74 12 8B 88 54 |
| `0x14047EB00(dst, src)` | string assign | 56 48 83 EC 20 48 89 CE 48 39 D1 74 65 44 0F B6 |
| `0x1414F3860(pd, u32 seed)` | makes the drawn values from +0x90 | 56 57 53 48 81 EC 90 00 00 00 48 C7 44 24 28 04 |
| `0x143D3B2B0(owner, pd)` | hands them to the model (checked) | 48 83 E1 F0 48 8B 41 28 48 85 C0 74 15 49 89 D0 |
| `0x1412941F0(pd)` | the text as shown | 48 8B 81 88 00 00 00 48 8D 91 80 00 00 00 48 89 |

`0x144EC8C40` and the mod component's `0x144E68150` start with the same 23 bytes (checked): compare 27.

## Characters
Lowercase becomes uppercase, spaces are fine. **Only A-Z, 0-9 and space:** a symbol goes through a division that a font may not allow for. Pad to 8 with spaces, or random characters follow. A font's pattern may take fewer than 8; the rest is dropped.

## What changes it
- A **Plate Text part** (trait `EE1C7E33`) wins and overwrites +0x508 when the plate is built (checked): take it off first.
- Streaming in: drawn again from +0x508. A preset only through its Plate Text part. A repair: nothing found, not traced. A vehicle made anew: random.
- No plate on the vehicle: pd is null, nothing is drawn, and +0x508 waits.

## The game's save, and who reads it
- Stored vehicle states hold the text at +0x60. `rgvi-loadout` 2.3.0 already keeps Sunshine's vehicles out of `_ADD_VEHICLE_TO_STORED_STATES`. Not known: `0x142940D90`, which also captures the two vehicles nearest some 30 pairs of spots (garages?). Text that got in would be 8 plain characters in a field every vehicle has.
- The police's vehicle description holds the plate, but its compares (`0x14037D590`, `0x14037D680`) don't use it. No uniqueness check found. Missions' scripts not looked at.

## Plan for the plugin
Our vehicles only, on the script tick, bytes checked: clean the text; take a Plate Text part off and wait; write +0x508; get c16, owner and pd (null: set +0x510 bit 0 and stop); assign to pd+0x90, make, hand over; set bit 0; a moment later read it back. Again after every spawn, preset or plate change.

**Only the game can say:** 8 characters on each plate style; front and rear, near and far; motorcycles with and without a plate; driving away and back; repair; preset; a game garage, then a load without the mod; a wanted level.

**Ruled out:** a native that takes text; VISE's two calls (`0x1438A34C0`, then `0x143D3B2B0`: the drawn values don't change); the reset, then changing the text.
