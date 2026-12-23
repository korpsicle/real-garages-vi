# phone-kit

Sunshine's phone app runs on a changed copy of [phone-kit](https://github.com/dazacode/phone-kit) 0.3.0 by **dazacode**,
used under its MIT licence (it is offered as MIT or Apache-2.0; both texts and its own notices are here, unchanged).
phone-kit's author isn't involved in this copy: report problems with it to Real Garages VI, not to phone-kit.

If you want to make your own phone app, use phone-kit itself.

| Here | From phone-kit |
|---|---|
| `phone/host/` (`rgvi-phone-host.exe`) | `host/` |
| `plugin/rgvi_phone.c` (`rgvi-phone.asi`) | `plugin/src/phone_kit.c` |
| `mod/scripts/real_garages_phone.luau` | `phone_kit_runtime.luau` |
| `mod/scripts/real_garages_phone/sdk/` | `phone_kit/sdk/` |

What we changed: every name, folder, event and log is our own, so both can be installed; text fields, file access, money and
clock calls are gone; buttons are read in one place, so one press is one step; and the phone recovers when the handset leaves
the hand with the app open.

Reading buttons through the game's own menu actions, by allowing, reading and blocking them again in one tick, follows
[phone-kit pull request 7](https://github.com/dazacode/phone-kit/pull/7) by **Swoy**.
