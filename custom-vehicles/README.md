# Custom vehicles in Real Garages VI

For people who make or port vehicles. With one small text file, your vehicle gets its own name, category, picture and
registration fee in the Sunshine app. **Needs Real Garages VI 0.35.0 or later.**

A vehicle without a file can be registered too, for $500. It's just called something like "Vehicle 33A4C5", with no picture.

## Quick start

1. Copy [template.ini](template.ini) and name it after your vehicle: `mycar.ini`.
2. Fill in `model` and `name`. Set `category` if you can.
3. Add a picture with the same name: `mycar.jpg`, 512 x 256 pixels, 4 MB at most.
4. Put both in `plugins\real-garages-vi\vehicles\`, in the folder that has VISE's `plugins` and `scripts` in it.
5. Restart the game, spawn your vehicle, drive it to a Sunshine lot and register it.

## What goes in the file

| | Line | What it does | Without it |
| --- | --- | --- | --- |
| **Needed** | `model` | The model name you spawn it with (letters, digits, _ and -) | The file is skipped |
| **Needed** | `name` | What players see, up to 32 characters | The file is skipped |
| **Preferred** | `category` | Where it's sorted, and its icon | "Unknown", with a car's icon |
| **Preferred** | a JPG beside the file | Its picture in the app | Only the icon |
| Optional | `price` | The registration fee in whole dollars, 0 to 10000000 | $500 |
| Optional | `register` | `no`: Marv won't register it | `yes` |
| Optional | `trunk_loadout` | `no`: no Loadout (guns and clothes) at its trunk | `yes` |
| Optional | `trunk_loot_visible` | `no`: the gear crate and the tarp over loot aren't shown | `yes` |

**Category** is one of these, spelled the same:

- **Cars:** Super, Sports, Sports Classics, Muscle, Coupes & Sedans, SUVs & Pickups, Off-Road, Vans & Buses
- **Work and service:** Industrial & Utility, Emergency & Military
- **Everything else:** Motorcycles & Bicycles, Boats, Helicopters, Planes

Good to know:

- Trailers can't be registered.
- The game decides whether something is a boat, an aircraft or a land vehicle, so it's kept in the right kind of place even if the category is wrong.
- **No trunk to speak of, like a race car?** The crate and the tarp would float in the open. `trunk_loot_visible=no` hides them, and the Loadout and
  storage still work. With `trunk_loadout=no` as well there's no Loadout either; loot can still be stored if your vehicle has a trunk door.
- Both trunk lines count for vehicles registered with Sunshine, not for one that was only spawned.
- An armed aircraft costs what the game's armed ones do, whatever `price` says.
- The player's own settings come on top: `price_multiplier` changes your price too, and `everything_free` makes it free.
- The game's own vehicles can't be changed this way. A file for one is skipped.
- **Rafi's Garage** repairs it, takes out a tracker and registers it. He doesn't sell parts, paint or plates for custom vehicles yet.
- A mistake never stops the mod: the line or file is skipped, and `vise.log` says which one and why.
- The picture is shown wide, and its sides are cut off in lists: keep the vehicle in the middle. Use one you're allowed to share.

## Putting it in your download

Pack the files in the folders they belong in, so players can unpack your zip where they unpack every VISE mod:

```
packages\mycar\...                                (your vehicle)
plugins\real-garages-vi\vehicles\mycar.ini
plugins\real-garages-vi\vehicles\mycar.jpg
```

Players without Real Garages VI can ignore the two files: they do nothing on their own. An update of Real Garages VI leaves them alone.

## If a player removes your vehicle

Tried with two add-on cars: the save still loaded, their spaces at the lot stayed empty and they were still listed in the app. A delivery or a
move is refused, without charge. With the vehicles back in, they came back with all their parts. Ask players to keep a backup of their save all the same.

## Before you share it

These are problems that crash the game, not only this mod:

- **Built on one of the game's vehicles? Change every name and number of the original.** One left in a file can make the game mix the two up, and
  crash minutes later, when one of them is unloaded.
- **Add your own rows to the game's shared tables, don't replace a whole table.** VISE 1.2.5 and later merge the rows of several mods (`tables/tables.json`,
  in the [vise-vfs guide](https://github.com/letilav0/VISE/tree/main/plugins/vise-vfs)). With a whole table, only one such mod works at a time.
- **Test it for 20 minutes or more:** drive, crash, repair it, go through traffic, and spawn and delete the original beside it.
- **Test it in Sunshine:** register it, leave and come back, have it delivered, save and load.
- **Then remove your vehicle and load that save.**
