# Testing Real Garages VI

Two kinds of test: the offline tests check the rules (records, prices, the save's size), and the in-game run
checks everything that needs the game (cars in the world, the phone, saves). Run both before a release.

## Offline tests

Needs the Luau command-line tools (`luau.exe`, `luau-analyze.exe`) from
[github.com/luau-lang/luau/releases](https://github.com/luau-lang/luau/releases). From the repo root:

```
luau tests/core_test.luau
luau-analyze mod/scripts/lib/real_garages_core.luau mod/scripts/lib/real_garages_messages.luau mod/scripts/lib/real_garages_looks.luau mod/scripts/lib/real_garages_buttons.luau
```

The first must end `N passed, 0 failed`. The second must report no type errors (style warnings in the tests are
fine). What they cover:

- **The ledger** (the mod's records in each story save): every record saves and loads back exactly; foreign data
  is refused; unknown or bad records are skipped, never fatal; older saves still read.
- **The save's size.** The ledger has 4096 bytes. The worst case the mod can reach (every space of every lot taken
  by a damaged car, every message, a full Spending list) must fit with a quarter to spare, and the test prints how
  many more spaces there's room for. Adding a lot? Run it: if the room gets short, the ledger needs compacting
  before the lot ships. Past the limit the Spending list gives way, oldest first; the totals stay.
- **Prices:** registration fees (the scanner's own, the site's list, estimates, off the books at 3x for work
  vehicles only, boats and aircraft by length), delivery ($20 + $30 a mile), repairs (damage x 5% of the fee), Rafi's free runs.
- **Spending:** totals by kind and by car, refunds, the list keeping the newest 12, a cancelled car.
- **The phone's buttons:** one press each, from the keyboard, a pad or both.
- **Car looks** pack and unpack; **Marv's messages** arrive when they should.

Also, after installing: the game must log `[real-garages] v<version> loaded; all game calls found` in
`vise.log`, with no `real_garages` errors. VISE's validator misses some Luau syntax errors; the log doesn't.

## In-game run (about 15 minutes)

Use a test save (with money), never the real one, and back up the saves first. Start the game, load the test save,
and after each step glance at the app and at `vise.log`.

1. **Load.** The log says the version loaded and the records loaded (LLC, lots, vehicles). Lot markers show on
   the pause map.
2. **Register.** Drive a car onto one of your lots, open Sunshine, register it. The fee matches the scanner's,
   the bank drops by it, Spending shows it, the car's page shows "Spent on it".
3. **Park and leave.** Drive it onto a free space, get out, walk away out of sight (100 m+). Come back: it's on
   its space, same colours and parts. No game car on top of it or in the next space.
4. **Take it out and leave it.** Drive it somewhere, get out, leave in another car. The app says "Left ... from
   you". Go far enough for the game to clear it; come back to the lot later: it's back on its space.
5. **Damage.** Bang a car up, park it, leave and come back: it isn't on fire and you can get in. Its page shows the
   condition.
6. **Deliver.** From far away, Deliver to me: the price is $20 + $30 a mile plus repairs, the car arrives at a curb
   facing with traffic, fixed, with a map marker. With Rafi: a free run, and the count goes down.
7. **Call off.** Ask for a delivery somewhere it can't come (or with the cops on you): you get refunded, and
   Spending shows the refund.
8. **Cancel a registration.** The car stays in the world as an ordinary car; the app forgets it.
9. **Phone.** Open and close Sunshine several times, on foot and driving. Scroll with the d-pad and the right
   stick; Jason's head stays still. Nothing hides under the header. The phone keeps working afterwards.
   Then with the keyboard (arrows, Enter, Backspace): one press moves one row, Buy asks first, Cancel closes the sheet.
10. **Saves.** Save, register one more car, then load the save: the car you registered after it is gone from the app
    and the money is back. Marv's messages also match the save.
11. **Marina** (0.7.0). Buy Peacock Bay, Pier 2. In a boat in a slip, the app offers "Boat, N ft" at $500 a foot
    (a Shasa: 39 ft, $19,500); a car there, or a boat at a car lot, is turned away; a boat over 62 ft is "too long".
    Register, step off onto the pier: the log says it's tied up. Load the save from away and come back: it's in its
    slip on the water, the right way round, anchored, alone. From a beach, Deliver to me: it turns up on open water,
    anchored, with a map marker; getting in lifts the anchor.
12. **Getting around** (0.8.0). On a vehicle's page, Deliver to me is first: it's there in about 4 s. From a dirt
    track off the road network, it still comes (the log says "brought beside a track"). Set GPS on a parked car routes
    to its space; on a boat at Peacock Bay, to the pier gate, where a notice says the slips are at the far end. A lot
    for sale opens its own page with Buy and Set GPS. In-game notices fit on one line.
13. **Aircraft** (0.9.0). Buy Southpoint Airfield. Land a plane at Stand 1: the app offers "Plane, … ft" priced by
    length; a Nimbus fits, a jet is "too big". Register it, get out, leave and come back: it's on the stand. A
    helicopter too big for the stand (Cargobob) is offered the Helipad; a plane never is. Armed aircraft: a LAZER
    costs $2,000,000 and Marv writes about it. No Deliver to me on an aircraft's page.
14. **Rafi's Garage** (0.10.0). Drive a registered car up to Euroform's back door: the roller door opens and takes you in
    (or stop outside and press D-pad right). Preview parts, buy one, back out of another: only the bought one stays, and
    the price came off. Race Prep previewed and backed out leaves nothing behind. Back to Factory Look refunds the book.
    In an unregistered car you can look but not keep. Leave: you can drive off normally.
15. **Trackers** (0.11.0). In a stolen car with a tracker, Sunshine refuses to register it and says why. Near Rafi's the
    tracker icon goes grey; drive off and it comes back. Remove Tracker costs $1,500. Register with Sunshine at Rafi's
    puts the car on the lot you pick.
16. **Trunk Loadout** (0.12.0). At the back of a Sunshine car: the gear crate and Loadout, and swapping a gun and clothes
    works with the animation. On a motorcycle: gun swaps, no crate. `vise.log` says rgvi-loadout is in.
17. **Presets** (0.13.0). At Rafi's, Presets lists standouts first with a pink stripe. Buy one: the car takes its name,
    in the app too. Buy a NEW CAR build (a police Riot, the Valiant Tempesta): a few seconds of black, then the
    car is whole, lights working, the old one gone, and still yours in the app. Park it, leave, come back: still whole.
    Back to Factory Look gives a fresh factory car and clears the name.
18. **Hidden parts** (0.14.0). At Rafi's in a Shifter: Livery / Wrap lists 72 and each preview shows on the van. In a
    Mule or Stockade: Performance has Engine (4 stages) and Transmission (3 levels). Time a run before and after Stage 4.
    Buy a livery and an engine stage, park at a lot, leave and come back: both are still on.
19. **Trunks for vehicles without one** (0.14.0). `vise.log` says 15 models got 10 spaces. At the back of a Stockade and
    a Mule: crate, Loadout and 10 spaces. A Patriot: the same with 6. A Boxville: Loadout. Contents are gone after a
    load: expected.
20. **Long vehicles at Rafi's** (0.14.0). A Taco Van (9.0 m) goes up to the roof, sits clear of everything there, and
    comes back lined up along the alley, clear of the walls, without the door taking it in again. A car or a Mule still
    comes back facing out of the door.
21. **Armor** (0.15.0). With `armored_vehicles=no`, Rafi has no Armor group. Set it to yes and
    restart. At Rafi's in a car, a truck and a motorcycle: Armor lists Body Armor (4 levels), Bulletproof
    Tires and Bulletproof Glass, only the tires on the motorcycle, and nothing says WON'T FIT. Buy them and shoot the tires,
    windows and body, next to the same car without. Park it, load the save: still on. Back to Factory Look takes them off and
    pays them back.
22. **Rafi's book per playthrough** (0.15.0). Buy a part, then load a save from another playthrough: its cars don't show
    that spending at Back to Factory Look. Go back: it's still there.
23. **Settings file** (0.15.0). Delete `plugins\real-garages-vi.ini` and start the game: it's back, both settings no, and
    prices are normal. With `everything_free=yes`: lots, Deliver to me, and everything at Rafi's say Free, and the bank
    balance doesn't move. Back to no: the prices are back. Something bought before still refunds what it cost; something had
    for free refunds nothing.
24. **Repair, replace, deliver** (0.15.0). Beside an undamaged car: no button. Damage it: Repair, with a price; the
    phone goes away, the view tilts up at the sky and back, and the car is whole. Sitting in it works too, moving doesn't.
    Blow it up: Wrecked, and Replace: same shot, and a new one stands there with its paint, parts and armor, the wreck gone,
    one car and not two. Leave a damaged or wrecked one over 500 ft away: Deliver to me, and it comes repaired.
25. **Notices at Rafi's** (0.15.0). The line under the list shows in full, over several lines, also for a car that isn't
    registered. In a registered car, Presets warns that a preset takes armor off.
26. **Vehicles stay where you leave them** (0.15.0). Have a van delivered, put something in its trunk and leave it. Take a
    car, drive over a mile away: the van's marker stays, orange with its kind and name (your last car has the game's own marker
    too). Have the van delivered: `vise.log` says
    "the same car, moved", and the trunk still has it. Leave both, have a third delivered: the view tilts up, the one used
    longest ago is off the map and on its space, and the other hasn't moved. Drive a third off a lot instead: no look at the
    sky, the oldest goes once you're away from it. Leave a motorcycle, a boat, a helicopter and a
    plane out besides two cars: all six stay, one of each, also the ones you used last of their kind. A second boat sends the first home once you've been in the second. Save, load:
    both markers are back, and each vehicle is there about 20 s after you reach it. Never two of one.
27. **Rebuild an aircraft** (0.15.0). Blow up a plane or helicopter that's out, go over 500 ft away: its page says Wrecked
    and Rebuild. Press it: Parked, and one whole aircraft on its space with its paint and parts, no wreck left behind.
28. **The game's copy** (0.15.0). Use a boat, leave it, go a mile off, come back and stay two minutes: one boat, whole,
    all along. The same with a car that has a bag in its trunk (still there) and with a plane. A street car you leave still
    behaves as in the plain game. The log says "clearing it" if a copy came. A minute later your boat can be damaged again.
29. **The bank** (0.15.1). Pay for something in the app, then use an ATM and buy something charged to BuckMe: both work. Buy
    three parts at Rafi's quickly one after another: each is charged once. Factory look: the money comes back once. Register
    a car with a tracker there: one charge for both, the tracker gone. Call off a paid delivery: refunded.
30. **Marv in the phone** (0.15.1, VISE 0.9.8+). When a text comes in: the game's message bubble with his picture and the
    phone's sound. Up while it shows: his conversation, long texts whole, over several bubbles; Back works. The app shows them read.
    Later, Messages lists Marv, the game's own conversations still open and are right. Pick him in Contacts: a notice, no call. A
    text that comes due with the phone out waits till it's away. Load another save: only that save's texts. With an older
    VISE: the card notice.
31. **Marv's texts about what you do** (0.16.0). Register something odd (a work truck, a police vehicle, a bicycle), a named standout
    and an old car: a text about each after about 40 seconds, one at a time, that fits and says nothing about livery or cargo. A bubble that shows only the start ends in "...". Cancel a
    registration, have Rafi take a tracker out and build a preset: a text once you're out of the bay. The app and the phone's
    Messages show the same ones. Save, load: the texts are still there, and one from after the save is gone.
32. **Uninstall** (before a release only). Remove the mod's files and load the save: the game works, no Marv in
    the phone's Messages or Contacts, no stray markers. Put the mod back: everything is as it was.
33. **The phone host** (0.17.0). On its own, without phone-kit: one Sunshine tile, the app opens, `real_garages_phone.log` has
    no errors. With phone-kit and another app of its: both open one after the other, B leaves each, one Sunshine tile. With the
    app open: crash a car, get out of one, get hit; the app stays or closes, and the phone opens again. Hold Enter on a lot: it
    isn't bought. Backspace, Esc and the key bound to Back (R by default) each go back one screen; a key newly bound to the d-pad or A works too, one step a press.
    The same keys in Rafi's menu, held arrows scrolling. Over 0.16.0's files: with phone-kit in, one tile, lots and vehicles as before.
    With `rgvi-phone.asi` out: about a minute after a save loads, a notice that files are missing; the same without
    `rgvi-phone-host.exe`. With VISE 0.6.0: a notice that VISE is out of date.
34. **Rafi's menu drawn by the game.** With frame generation around, no ViceHook plugin (Kerosene out), no `frame_gen_compat` in
    vise.ini: `vise.log` says "Frame generation safe mode", and Rafi's door opens, the screen goes black for the trip and the
    menu shows in the game's font with button icons. Every row, the long notices (Presets) and the hints at the bottom right are whole, no
    flicker. Pause, press A and the d-pad there, come back: the menu is still there, on
    the same row, nothing picked or bought. With Kerosene in: the same menu, once, not twice.
    With VISE's `ui_kit_draw.luau` taken out: a notice at the door, it stays shut, and you keep control.
35. **Revving at Rafi's.** Performance, Engine: the bonnet opens, the camera goes to the engine, the hint says Rev, and the right trigger
    revs, more the further it's pressed. The car doesn't move and you can't get out. Back: the bonnet shuts, the camera goes back and the
    triggers zoom again. Same on a car with its engine in the back (the boot opens), and on a motorcycle (nothing opens). Pause while revving,
    and leave Rafi's: the engine idles, the car drives as usual, the bonnet is shut.
36. **Rafi's camera and exit.** Bumpers, skirts, spoiler, hood, roof, rims (front and rear), brakes, exhaust, headlights, glass, seats, plates: the
    camera glides to each and nothing hides it; back goes to the three-quarter view. Try a car, a van, a motorcycle and a long truck. Hold B
    on the first page and inside a part: a line fills under the hint, then you're out, with nothing kept that wasn't bought. A tap doesn't leave.
37. **Night for lights, lamps before daylight.** Come at 7:00 and at 3:00: the car is well lit but on Lights, no glare, on wheel and engine pages too. Rafi's, Lights: it turns to night and the headlights come on, and stays so from one light part to the next; Turn Signal
    Tint blinks. A roof light bar lights up, previewed or fitted, is as it was on leaving, and the game's vehicle menu still switches it. Back on the first page it's noon and the lights are as they were. Leave from inside Lights with B held: the real time and
    your own lights are back. After midnight with free runs used up, a visit doesn't bring the runs back.
    No "gains lost" from the fitness app, in the shop or after leaving, visiting in the afternoon, in the morning and at night.

Anything that fails: note the step, what you saw, and the time, so the log can be matched to it.
