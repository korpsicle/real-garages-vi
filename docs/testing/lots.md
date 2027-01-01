# Testing: Lots, registering, parking

How to run these, and what to do when one fails: [TESTING.md](../TESTING.md). Numbers never change; a new step gets the next one overall.

2. **Register.** Drive a car onto one of your lots, open Sunshine, register it. The fee matches the scanner's,
   the bank drops by it, Spending shows it, the car's page shows "Spent on it".
3. **Park and leave.** Drive it onto a free space, get out, walk away out of sight (100 m+). Come back: it's on
   its space, same colours and parts. No game car on top of it or in the next space.
8. **Cancel a registration.** The car stays in the world as an ordinary car; the app forgets it.
11. **Marina** (0.7.0). Buy Peacock Bay, Pier 2. In a boat in a slip, the app offers "Boat, N ft" at $500 a foot
    (a Shasa: 39 ft, $19,500); a car there, or a boat at a car lot, is turned away; a boat over 62 ft is "too long".
    Register, step off onto the pier: the log says it's tied up. Load the save from away and come back: it's in its
    slip on the water, the right way round, anchored, alone. From a beach, Deliver to me: it turns up on open water,
    anchored, with a map marker; getting in lifts the anchor.
13. **Aircraft** (0.9.0). Buy Southpoint Airfield. Land a plane at Stand 1: the app offers "Plane, … ft" priced by
    length; a Nimbus fits, a jet is "too big". Register it, get out, leave and come back: it's on the stand. A
    helicopter too big for the stand (Cargobob) is offered the Helipad; a plane never is. Armed aircraft: a LAZER
    costs $2,000,000 and Marv writes about it. No Deliver to me on an aircraft's page.
41. **No twin after registering** (0.20). Take a car off the street, register it on a lot, get out, go a mile off, come back and stay a
    minute: one car. The same with one registered and left standing somewhere else.
43. **A car the game registered** (0.20). In one, on your lot: Sunshine says the state already has it, no Register button. At Rafi's no
    registering either, and parts still stay on it. All four ways: each character in their own registered car, and in the other's.
    An unregistered street car is still taken.
79. **Gellhorn Raceway Paddock.** Buy it ($550,000): one map marker, in the middle of the row. Register a car at each end of the row. Fill it (22): walk along it, every car stands in its bay, straight, none in stairs or a wall, and the game stays smooth.
    Leave more vehicles out than you may, so the oldest go home, and look at them there: on their wheels, none hanging in the air.
    Leave and come back: all there. The rest of the paddock still has the game's own cars.
80. **Old Monarch Warehouse.** Buy it ($75,000). Five cars side by side, straight, doors free of each other; the second's back clear of the sign and its poles.
81. **Kalaga Backwoods Camp.** Buy it ($60,000). Four trucks: each stands on its wheels along the slope, none rolls off, sinks in or hangs. Leave and come back: the same.
82. **The lot for after the story.** On a save before the ending: not in the listings, no marker, and parked on its spaces the app doesn't offer it. On one after the ending: Marv texts about it, it's listed and marked; buy it ($300,000), three cars stand straight. Load the older save again: gone; the later one: still yours.
102. **Scuba gear with a registration.** Bring an L35P, a Marquis and a Sea Enchantress to your marina, one at a time. The card says "can have scuba gear"; Register shows "Add scuba gear, $1,500", not checked. The d-pad reaches it, A checks it and the total goes up; again takes it off.
    With cargo on board it says it's replaced. Pay: one payment, the gear on deck in a few seconds, `vise.log` says "scuba gear on board". Use it and dive. Leave until the boat's put away, come back; save and load: the gear is there each time and can be used again.
    Spending has the registration and "Scuba gear". Without the check: the boat and its cargo stay as they were. A boat the game has no gear for (an airboat) and one that has it already don't offer it.
    A registered boat without gear has **Add scuba gear** on its page: from far off "Go to your boat first.", beside it or in it the gear comes on deck and the button goes.
103. **Put away means gone.** Fill part of a lot, best the Gellhorn paddock, and a slip with a boat. Leave by car for a mile, wait ten seconds, and look at `vise.log`: each one "put away until you're back", some with "took 5 tries, let go and the plugin's delete"; none says "the delete didn't take". Come back: each is on its space, once,
    with its paint, parts and scuba gear. The one you used last may stay where it is.
111. **Your cars aren't stolen.** With people around, get into five of your cars on a lot, one after the other, and one that was delivered: nobody reacts as to a theft, no star. Load the save again and take one more. Then a street car: that still is a theft.
    Hitting someone with your own car still gets you wanted.
112. **Loot stays in the trunk.** With a bag of loot in the trunk of a car of yours (note what the bag screen says):
    - Leave it on the street, save, and load that save: the car is where you left it, the bag in it, the same on the bag screen.
    - The same with the car on its space at a lot. Then drive well away and come back: still there.
    - Take the bag out, save at once and load: it's **not** in that trunk as well. (Nor with you: the game puts a carried bag in the trunk of the character's own registered car.)
    - Put it back, take out two more cars and leave them: the first one goes back to its space with the bag in it, and has a marker on the map there, "(loot in the trunk)", until you take the bag out.
    - Two bags in one trunk, a load: both are back. Buy something at Rafi's that swaps the car (another version): the bags stay.
    - Blow the car up and have it delivered: the trunk is empty, and no marker of the game's own (a car in a turquoise ring) is left pointing at the old wreck. The same with it replaced right beside you. A car the game registered keeps its own loot, once.
    - Load, and open the pause menu for ten seconds as soon as you can move: both bags are there afterwards.
    - Have the car repaired at one of the game's own mod shops with a bag in it: still one bag, not none and not two.
    - Sell what came back: the buyer pays as for any other.
116. **Dino Golf.** Its listing says 11 Parking Spaces and 1 Helipad. Buy it, register a car at the parking spaces and a helicopter at the old driving range: the car gets a numbered space, the helicopter the Helipad, and neither takes the other's.
    Fill it, leave and come back: every car stands level on its space, none in a wall, on a roof or in the air (space 7 has something overhead, 11 is on a slope). With many vehicles, the app's list has them all.
117. **Sizes.** At a standard lot (Ocean Beach), an ambulance isn't taken, and the app says what the free spaces take; at Kalaga it is. At Dino Golf a small car gets space 7, the standard one, while it's free. A Marshall isn't taken anywhere but at Caladium Farm. At Rafi's, lots without a space for it say what they take.
    On an older save, a vehicle that's too big for its space is still on it, and parks there again after a drive.
118. **Caladium Farm.** Buy it: the game's trucks and trailers in the yard are gone once you've been away and back. A bus gets space 3 or later, a Dump space 1 or 2; with both taken, the app says what the free spaces take.
    Fill it and come back: every vehicle stands on its space, touching no other, no truck of the game's and nothing round it. Stand where the Dump goes while it's away: it waits till you've moved off.
119. **Pictures of the lots.** Lots for Sale and My Lots: every lot shows its own picture, on its card and larger on its page, and scrolling the list stays smooth.
124. **Move.** A parked vehicle's page, Move: to another space on its lot (free), standing beside it: the view tilts up and it's on the new space, once, with its loot. To another lot from far away: the price or a free run, and it's there when you come.
    To the lot you're standing on. A plane only gets stands it fits. Wanted, or sitting in it: it says why not. Drive it to another lot and leave it there: its own lot stays the same. Save and load.
129. **Jason's Place from indoors.** Own Jason's Place and walk into the house: within a second its marker is gone from the screen and the map, in every room, and the other lots' are still on the map. Step out (porch, yard, the space itself): it's back. Save inside and load: still gone, and back outside.
144. **A custom vehicle with a file.** Its `.ini` and JPG in `plugins\real-garages-vi\vehicles\`: `vise.log` says `custom vehicles: 1 of 1 files read`. Sit in it at a lot: its name, category and fee are in the app, no "est.". Register it:
    its picture is on its card and page. Rafi's opens with Rafi's Services and Leave only; damage it first and the repair works, nothing falls off. Leave the lot and come back, have it delivered, save and load.
    A second file with a wrong category and price, one without a name, and one for the game's own Elegy: the log names each, the Elegy keeps its name.
145. **Its mod gone.** Take the vehicle's own mod out, leave the file: the save loads, its space is empty, it's listed under its name with its picture. Deliver says its mod isn't in the game, and the bank stays the same. Put the mod back: it's on its space with all its parts.
146. **A custom vehicle's trunk.** `trunk_loot_visible=no`: no crate, and no tarp with a bag of loot in it; the Loadout, putting the bag in and taking it out still work, and after driving off, a delivery and a load nothing shows.
    `trunk_loadout=no`: no Loadout and no crate. Both: no Loadout, nothing shows. Without the lines: crate and tarp as on any car.
148. **A race car isn't there twice.** With a custom race car: park it on its space, drive 700 feet away in an ordinary car, wait a minute and come back: one on the space, whole.
    Then park one of your own cars and do the same in the race car: one again. Its marker while it's out is a car's. (Passed 2027-01-01, with the game calling it a car.)
