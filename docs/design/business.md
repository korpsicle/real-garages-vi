# Marv, money and settings

The lawyer, the LLC, fees and prices, the lots' prices, the settings file.

## Marv and the LLC

1. **First contact** (reworked 2026-12-23: the starter deal, below). Once you're free to roam, Marv texts: a free space at a house in Key Lento, and your
   first registration on him. Before that the app says somebody will be in touch.
2. **The fee.** Forming *Sunshine Storage & Registry LLC* costs a one-time lawyer fee, paid with BuckMe from the app. Marv pitches it once the free registration is used
   and BuckMe holds the fee; his letter is in the app all along.
3. **Established.** A confirmation text ("paperwork's filed, you're in business"), and the app unlocks: lot listings,
   then registration and the fleet at the lots you buy.
4. **Once only per save.** The LLC is part of that save's state, like everything else the mod records.

Decided: Marv is messages only, no calls (he's in Contacts since 0.15.1: the objection was the save, and VISE's contacts
aren't in it), the fee is $25,000, and his first message comes about 10 s into
free roam.

- **The starter deal** (user, 2026-12-23), so a new player can keep a car in chapter 1, with no BuckMe yet: Marv's first text gives one free space (`house`, `starter = true`
  in the data: never listed or sold, one land vehicle) and one free registration (`gift` in the ledger). Any other registration costs what it always did, so it waits for BuckMe. The LLC
  isn't needed for that space, and is for everything else: lots, the driver, listings. Marv pitches it once the free registration is used and BuckMe holds the fee; the app
  offers it on the home screen all along. A company from before 0.20 gets the space with a text of its own, without the free registration.
  - No text of his arrives in a mission, a cutscene, a conversation or while you're on the phone, or within 10 s of one (`G.free_roam`, `Mail.tick_free`): the story opens with a character who has no phone.
  - The Ganado is refused until there's an LLC: it's the player's story car in chapter 1, and the game doesn't mark it as registered.

- **Marv writes about what you do** (0.16.0, user's idea and approved texts, 2026-12-22). Something you register, the most
  particular text first: a named standout, the model, a police or military vehicle, one that's damaged, its model year (76 models state
  one), its type. Standouts and odd vehicles always get one while he has a new one; ordinary cars the first time, then one in
  four. He doesn't repeat himself until he has run out. Also Rafi's first rebuild, tracker, factory look, armor, a wreck brought back, $75,000 on
  one car, a registration canceled, and company milestones, once each. 40 s after the fact, 40 s apart, never in Rafi's bay.
  **He only says what the script knows:** never a livery, cargo or body type (a Boxville can be a mail truck, a Mule a
  flatbed, and liveries are only numbered). Not knowing, and not caring, is the joke.
- **How many texts you want** (2026-12-26, asked for on GitHub, three choices by the user): the app's Settings page, kept in the save (part 9, absent for all), so every save has its own.
  All; Only What Matters (the texts marked `matters` in `_messages`: deliveries, money, lots); None. A text that isn't wanted is still filed at its time, so what it gives or unlocks happens
  (`Messages.filed_as`): one that matters waits in the app as read, any other is never shown. His comments about what you do aren't made at all, and he can still make them once all are wanted again.
  With None he isn't in the phone's Messages or Contacts. Sunshine's own notices (a delivery arrived, money back) stay: they answer something you asked for.
- **Marv's texts** live in our app's inbox and, since 0.15.1 with VISE 0.9.8+, in the phone's own Messages: a bubble when
  one comes in, Up opens his conversation, and he has a row in Contacts. VISE keeps all of it in memory, so it isn't in the
  save and is rebuilt from the ledger after each load. `VISE::_ADD_TEXT_MESSAGE` stays banned: what it writes, the save
  keeps for good. Opening the conversation marks everything read in the app too. Links to a screen exist only in the app.
  With an older VISE: the app's inbox and the game's card notice, as before.

## Money and fees

- **Payments go the game's way** (user, 2026-12-23): $1 to $999 in cash, or with BuckMe when your pocket is short; $1,000 and up only with BuckMe (`Core.in_cash`, `G.pay`).
  Never split. A refund goes back where it was paid from: Rafi's book keeps how much of a car's total was cash. The app's sheet says which one pays.
- BuckMe's limits grow with the story: silver $100,000 in chapter 2, gold $500,000 in chapter 3 (user); our dearest lot is $550,000.

**Registration matches the game's own fee, 1:1** (decided 2026-12-17): what the game's scanner quotes for that model. Mods don't change it (a stock and a fully modded Zorrusso both
scan at $87,400). The game has no price we can read yet, so a fee comes from, in order:
1. `fees` in `lib/real_garages_data.luau`, confirmed in game by us: Zorrusso $87,400, Cavalcade XL $28,250, XLS $16,000, Animus $8,650.
2. `lib/real_garages_fees.luau`: 125 models matched on a saved copy of gta6bible.com/vehicles (players' in-game readings; `tools/gen_fees.py`; it agrees with all four of ours).
3. An estimate for the category (`category_fees`, the median of the known fees), shown as "estimated" in the app and logged with the model name so it can be added.

| Kind | Fee |
| --- | --- |
| Work vehicles the game won't register (Emergency & Military, Police & Service, Industrial & Utility, no known price) | Off the books: 3x the category's fee |
| Boats (0.7.0): the state doesn't register them, so Marv documents them | $500 a foot, rounded to $50, at least $2,500 |
| Scuba gear, as a boat is registered or later on its page (0.22.0) | $1,500, on the same bill |
| Helicopters (0.9.0) | $1,000 a foot, at least $10,000 |
| Planes (0.9.0) | $750 a foot, at least $10,000 |
| Military aircraft, unarmed | 3x that |
| Armed aircraft, when the one you're in has guns, a searchlight aside (a LAZER always; a passenger Valkyrie goes by size since 2026-12-27, user) | Fighter jet $2,000,000, Valkyrie $1,000,000, anything else $500,000 |
| A preset with guns on an unarmed aircraft | Its own price plus the difference between the two fees (`Prices.build_price`) |
| Trailers and trains | Refused |

- Lengths are the game's own (`GET_MODEL_DIMENSIONS`, measured into `lib/real_garages_boats.luau` and `_aircraft`); a boat missing there is measured when registered.
- **Scuba gear** (user, 2026-12-27; a player asked): the registration prompt offers it, off until picked, for the 19 boats the game has a part for ([boat-gear.md](../research/boat-gear.md)). It's an ordinary part, so the boat's look
  keeps it and the save's format doesn't change (`lib/real_garages_gear`). On most boats it takes the place of the loose cargo on board, and the prompt says so. It's in the look before the payment, put on the boat after it; not on after 6 s: the registration is undone and all of it paid back (user), so it can be registered without.
  **Add scuba gear** on a registered boat's page does the same later, for who had the boat already: you have to be within 60 m, and only the gear is paid back if it fails.
  At Rafi's Dock it's one of the choices under Loose Cargo (`Slots.scuba`): called Scuba Gear, at Sunshine's $1,500 (a load is $150). A boat has one load, so another one, Empty, a preset or the factory look can take off gear that Sunshine was paid for and Rafi can't refund:
  he says so on the first press and does it on the second (user, 2026-12-28; `gear_warning` in `_shop_menu`).
- The game says what is a helicopter, plane or boat (`IS_THIS_MODEL_A_*`), since some sit in other categories.
- Research, later and carefully (a wrong call can fault the game): the scanner probably reads the vehicle item's cost from the game's item database
  (`ITEMDATABASE::_ITEMDATABASE_GET_ITEM_SHOP_COST` and the acquire-cost natives; their arguments are only guessed so far). That would give every model's real fee.

## Properties

| Property | Spaces | Price |
| --- | --- | --- |
| Vice Noveltease | 2 | $40,000 |
| Chip's Back Lot | 1 | $30,000 |
| 10th Avenue Lot | 3 | $30,000 |
| Ocean Beach Parking, Level 2 | 6 | $300,000 |
| Peacock Bay, Pier 2 | 2 slips, up to 62 ft | $20,000 |
| Manatee Harbor Marina, Pier 3 | 1 slip, any length | $100,000 |
| Southpoint Airfield | 1 stand up to 72 ft, 1 helipad | $350,000 |
| Gellhorn Raceway Paddock | 22 | $550,000 |
| Old Monarch Warehouse | 5 | $75,000 |
| Kalaga Backwoods Camp | 4 | $60,000 |
| Dino Golf | 11, 1 helipad | $160,000 |
| Caladium Farm | 8: 2 giant, 6 oversize | $180,000 |
| One for after the story | 3 | $300,000 |

Lots are priced by how good the place is, not by size ($10,000 to $100,000 a space). Dino Golf (2026-12-29, user) is far out and run down: $10,000 a space, and $50,000 for the helipad, a patch of old driving range. It mixes cars and a helicopter, each space with its own `slot_info`; the airfield is still the only place for a plane.

## Settings (2026-12-22)

`plugins/real-garages-vi.ini`, three settings, all normal by default. A file and not a page in the app: they're for players who
don't mind the balance, and everyone else needn't see them (user). VISE scripts can't read files, so `rgvi-loadout.asi` (2.2.0)
reads it, sends them with `rgvi.loadout.ready`, and makes the file when it's missing. Anything but yes, true, on or 1 is off,
and so is everything without the plugin. The release includes the file; it's in the repo as `plugin/real-garages-vi.ini`, and
the plugin holds the same text. Read when the game or the scripts start.
- **`everything_free`:** every price Sunshine, Marv or Rafi asks is 0. One function per script decides (`cost` in
  `_live`, `s.free` in Rafi's), so prices shown and charged can't differ. Free things aren't booked, so nothing free
  is ever refunded; what was paid before still is. Rafi's free runs aren't used up.
- **Properties can't be sold back** (user, 2026-12-31): the base game buys back next to nothing, garages least of all, and the mod follows that. Spending shows what a lot cost, for anyone who wants to give themselves the money back with a mod menu.
- **`price_multiplier`** (2026-12-26, user; plugin 2.9.0): every price times 0 to 10, on the finished price, also over Rafi's cap. `Core.times` rounds to whole dollars, at least $1; 0 is the same as `everything_free`.
  Anything that isn't a number from 0 to 10 counts as 1. A delivery's two fees are rounded each, then added. Refunds give back what was paid. An older settings file isn't touched: the line has to be added by hand.
- **`armored_vehicles`:** see Rafi's Garage.
