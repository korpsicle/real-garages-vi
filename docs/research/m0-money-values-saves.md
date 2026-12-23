# M0: money, vehicle values, which save (desk research 2026-12-17)

## Spending money
- **VISE 0.9.7+: `VISE::_BANK_DEBIT` / `_BANK_CREDIT` (`i64->i64`), first choice since 0.15.1** (VISE's cookbook and `core/src/cash.cpp`
  at v0.9.8). They go through BuckMe's own transactions. `_ADD_CASH` on the bank writes the balance past the game's
  books, and VISE says the game then refuses BuckMe transactions (ATMs, purchases charged to it) until the next load.
  - Debit: all or nothing. The amount = taken, 0 = not enough, -1 = nothing taken: the inventory is loading, or the last debit
    isn't booked yet (2 s at most). So two payments in one frame fail on the second: one bill (Rafi's tracker + registration).
  - Credit: returns what fitted under the cap, -1 = not now. The balance reads old right after either.
- **VISE `VISE::_ADD_CASH` (bucket, delta) -> balance**: books cash or bank through the game's inventory code from
  Luau; negative delta spends; -1 when the inventory isn't there (e.g. during a load). VISE also updates the HUD's
  copy of the totals. Build 1.0.2.1 only; check `vise.native.resolve("VISE::_ADD_CASH")`. First choice until 0.15.1, now for an older VISE only.
  (VISE luau-cookbook, "Data in the Player's Saves" section's neighbour.)
- Vice Life's wallet plugin (`Mishkile/vice-life` `wallet\`, **MIT**, unlike the rest of Vice Life): charges with the
  game's own remove-by-guid transaction, journal written before money moves. Fallback / reference.
- Kerosene `src/wallet.cpp` (MIT): writes the quantity in memory; HUD lags until a real purchase. Not vanilla: avoid.
- Game facts (Kerosene research/cash): pocket cash is capped at $20,000 per character; big purchases go to BuckMe
  (bank). A $0 wallet has no cash item. So fees should charge the bank, as the game does for big purchases.

## Vehicle values
- The game has **no vehicle prices** (Vice Living: "the game's catalogue has none"); Vice Living prices each model
  pseudo-randomly within a band per category. Not good enough for us.
- The game's own registration fee must come from somewhere (script or data): not found yet. Cheapest next step: the
  user notes fee / car pairs at the game's own registration. Else: our own value table (category bands refined by
  hand, from performance stats in the vehicle metadata Kerosene extracts), with `data/pricing/overrides.json`.

## Which save, and unsaved progress
- **VISE `vise.gameui.save_get(name)` / `save_set(name, gen, payload)`**: up to 4096 bytes under our own name inside
  every story save the player makes (autosaves too); a generation counter goes up on every story save load, and a
  stale generation can't overwrite the loaded save's data. "The game ignores and keeps blobs it does not know."
- This gives per-save state that reverts with the save on a quit without saving, for free.
- Design: the save blob holds a small ledger (playthrough id, revision, LLC, lots owned, vehicle ids and states). Big
  data (each vehicle's full look) lives in the mod's own files keyed by playthrough id + vehicle id; the blob decides
  what's real.
- Uninstall: the blob stays in the save, unread. Must still pass the uninstall test.

## Phone texts
- `VISE::_ADD_TEXT_MESSAGE`: only the game's own message hashes (words replaceable with `_SET_TEXT_LABEL`), written
  into the save **for good, no native removes it**. Breaks zero footprint: not used. The lawyer stays in our app.

## In game (2026-12-17 14:00-14:13, an end-of-game save)
- `VISE::_ADD_CASH` on the bank: 779,670 -> 779,570 -> 779,670, HUD followed. **No BuckMe notice** like the game's own
  purchases show: find the game's purchase notification, else a notice in that style.
- Save blob, rollback: note written (gen 1), loaded without saving (gen 2): no note. The next autosave logged
  "Real Garages VI removed from SARC0015": the save on disk matched the loaded state. Works.
- Save blob, on disk: write note + manual save to slot 2 (`SARC0001`): the container's manifest became
  `Real Garages VI, Save Game Data, Save Game Header`, `blobs` 2 -> 3, and `v1\0` is our 42-byte payload; the game's
  data and header moved to `1` and `2`. The game finds atoms by manifest name, so order doesn't matter, but tools that
  copy atoms by index (an early save tool of ours assumed 0 = data) must read the manifest. The payload is stored as is:
  the real ledger should be compact and versioned.

## Uninstall test, level A: our mod removed, VISE kept (2026-12-17 14:16-14:20)
- Our script and app removed, game restarted. It loaded slot 2 (`SARC0001`, holding our blob) by itself at start:
  VISE "0 of ours" (no script asked for the name). Game normal.
- Saved into another slot (slot 1): that save has no blob. Our data doesn't spread to other saves.
- Loaded slot 2, saved slot 2: data and header rewritten (14:20), **our blob kept untouched** (the same 42-byte atom
  from 14:13, still in the manifest). Reinstalling finds its data. **Pass.**
- Level B (VISE removed too, so nothing knows the blob) not run yet.

## Uninstall test, level B: VISE removed too (2026-12-17 14:23-14:26)
- `xinput1_4.dll` renamed (no VISE, so no Kerosene, radio, phone-kit; vise.log untouched all session). Loaded
  the test save (`SARC0001`, with our blob), saved over it: data and header rewritten (14:26), our blob kept
  untouched (same 42-byte atom from 14:13, still in the manifest). The plain game carries unknown atoms. **Pass.**
- Note: the load menu shows saves by name and date, not by container number; `SARC0001` was the test save shown as "#1".

## Uninstall test for 0.15.1 (2026-12-22): Marv in the phone, payments through BuckMe
- Saved by hand and by autosave with Marv in Messages and Contacts; all of the mod's files out, VISE 0.9.8 kept. No Marv, no app, no
  markers, the rest normal (user). Saved over it without the mod: our blob byte for byte the same (hash). **Pass.**
- What stays: BuckMe's history lists our payments as unknown transactions. Real spending, so expected.
