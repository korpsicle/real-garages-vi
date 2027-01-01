# Rafi: what he sells

Parts, prices, paint, services, trackers, presets. Where he works, the menu and the camera: [rafi-places.md](rafi-places.md).

## Parts, prices and services

- **A custom vehicle** (not the game's own) only gets a repair, its tracker out and registering: [custom-vehicles.md](custom-vehicles.md).
- **Any car can preview, only a registered one** (Sunshine's or the game's) **keeps what's bought.**
- **Prices:** the slot's base price x the car's class, a little more down the list, never over $10,000 a part. The game's
  own part prices can't be read. **Back to Factory Look** is free and refunds everything in the car's book; on a build of another kit, only once the fresh car has taken the old one's place (2026-12-26).
  A part that isn't from the game's own list for the car (`slot.extra`) is sold only once it's been seen to go on (`Parts.try_first`): press A early and he looks first, moving on calls it off.
- **What's fitted is always on its own page** (2026-12-24): a preset can bring a part the shop never lists (a Cheetah's Intake 4), so it's added to that page's list.
- **What a part adds to the engine** (2026-12-24): a line under the list on pages whose parts do ("Engine +20. Fitted now: +15."), from the game's files (`_partfx`, `Names.gain_line`). Only
  shown when the performance panel isn't there.
- **The performance panel** (2026-12-25, `_shop_perf`): bottom right, as the game's own mod shops have it (user's screenshot): speed, acceleration, asphalt and off-road handling, strength, and the two
  ratings, with what the part, preset or kit on the car changes, and a marker for the stock vehicle. The game's own numbers, measured on the car as it stands, over and over while the menu is open:
  no list of what parts do. Compared with the car without what's only being looked at. Drawn in `_shop_chart` with VISE's drawing kit
  only: **nothing new is built for a VISE without the kit** (user, 2026-12-25); the old overlay menu stays as it is. The kit gives the game's font where VISE can read it and its own Roboto where it can't, so text asks
  for a face by its job ("condensed") and gets better by itself. A page shows 5 to 8 rows beside the chart (a group's page names what's fitted on the highlighted row only), whatever fits in 390 pieces with the notice (`rows_that_fit`; without the game's own button pictures the kit builds LT and RT from 16 pieces each, so `_shop_draw` draws those two itself; the simulator fails a page that takes
  more). No `rgvi-perf.asi`: no panel.
- **More than the game's shop lists** (2026-12-22): parts the car's own kit takes but the shop leaves out (871 liveries, most
  of them traffic's; not crash damage panels), and the game's generic engine and transmission upgrades on land vehicles
  whose shop has none. They change the sound too. No gearbox on electrics, nothing on pedal bikes.
- **Rafi sells every part the vehicle's own kit takes** (2026-12-25, user: "anything compatible, not if a mod shop sells it"), not only what the game's shops list: `_kitparts_*`, from the game's files, 1,700 to 4,900 parts a model. The shop's own come first, then those with a
  name, then the rest as "Center Cap 212". A page without parts in any shop is there too (Pistons, Interior Props, Roll Cage). Left out: crash damage, the pieces paints are made of, base bodies, and slots nobody could name (the log says which).
  - They're split up when a page is opened (`Slots.fill`), and a page over 60 parts only has the rows near the highlight made: a livery page has over 1,400, and VISE stops a script that does too much in a frame. Left and right go 10 at a time there.
  - Every page has a name (`MORE_SLOTS`). The kit is the model's first one: a standout on another kit is offered the model's own parts.
- **Back to Factory Look** (2026-12-26) waits, as a repair does, until every job already asked for is done: they're paid one at a time, and would go on over it. So does another wear level: picked halfway, it left the car half one and half the other (user). It takes armor and a load off itself, as the preset may leave them on.
- **Loose Cargo** (2026-12-25, user: a preset left junk in a Bison's bed and nothing could take it out): slot `F225A922`, which no shop lists; cars have it too, in the trunk. Its page, under Body, has every load that fits (user: players should be able to pick), 172 on a Bison, on 200-odd models; $100 times the class, Empty is free. The game's names ("Propset Cargo 43") say nothing, so they're Load 1, Load 2 and so on. A vehicle that takes none has no page, unless a load is in it. A saved look without cargo takes off what a build brings (`G.apply_look`).
- **No Plate Holder and No Mirrors** (2026-12-25) are the game's own parts without a model, which only hide pieces by name: `EAB1EA41` for the mirrors (cars too, and each side alone). The plate holder, on motorcycles (a tail tidy delete: bracket, plate, its light and the rear turn signals): plate position `FE83473C`, no plate or mount, and `91532B00` (`slot.with`).
  No vehicle has that last one; `rgvi-loadout` 2.6.0 gives it the names on a motorcycle's tail while the game runs. Without the plugin the bracket is back and nothing else changes.
- **Custom Plate** (2026-12-25), first on the Plates page (last, the game's own Plate Text was taken for it): 8 characters, letter by letter, $500, the same on any vehicle. Only on Sunshine's vehicles, never one the game registered: the game would write the text in its own records (user).
  The text is in our save by the vehicle's number (part 7). The plugin puts it on (docs/research/custom-plates.md), `_plates` asks again whenever the car is made anew or has been at Rafi's. The newest choice counts: buying one of the game's Plate Texts takes ours off, a preset doesn't, and Back to Factory Look takes it off and pays it back.
- **The car settles after every change** (2026-12-25, user): asleep, it didn't show what tires, ride height or a preset do to how it sits. Whenever its parts change it gets a tiny lift (`Parts.tick_nudge`), not on the paint, light and plate pages.
- **Sizes and kinds** (2026-12-26, user: too many parts were only a number). Parts of the wheel, height, grip, tread, sidewall and brake pages are named and ordered by the game's own numbers (`_sizes`, from `tools/gen_sizes.py`; `_order` sorts).
  Such a page has one price: a price by place would make the biggest the dearest. Twins and odd sizes no factory build has are only listed when fitted. Where a page's name doesn't say what it does, a line under the list does (`Names.ABOUT`); no line claims one grip is better, that isn't known.
- **Performance is for parts that change stats** (user, 2026-12-26). Parts that are about looks and change stats too stay where the game has them, and the page says so: Spoiler and Aero (handling), some Exhausts (power). Tires and ride height stay in Wheels & Tires.
- **Parts that do nothing aren't sold** (user, 2026-12-26: only when that's certain). 55 parts have no model and change nothing you can see or measure (research/mod-parts.md, "Parts that do nothing"; `_sizes.nothing`, `Order.worth_selling`), and a page of nothing else is gone. A car that has one keeps it, with its receipt.
  Steering Rack is under Performance, on the two cars that take one that works. Weight has one part left whose effect wasn't found: under Body, and the line says so. The empty Exterior Prop is only listed where it can take another one off.
- **Air suspension** (2026-12-26) isn't a part of its own: the game gives it with a ride height of 2.0 in lower or more, on any car tried. The rear page's parts can bring it alone, so the front and rear pages send players to Ride Height for it (user). Rafi's says so in the line under the list; the rows have no letters left for it beside the chart.
- **"Won't fit"** (2026-12-25) is for a part that brought nothing: if the part isn't listed but what it brings is on the car (a tire's tread, grip and sidewall), it can be bought, and those are what's kept. The page then says stock on the next visit: left that way, it takes a very unusual build (user).
- **Handling Setup** (2026-12-25) is what Kerosene's list calls "Engine Tune": it's all grip and suspension. Its parts are Road, Off-Road, All-Round, Loose (less grip everywhere) or Standard by what the game's files say they do (`_setups`), numbered from mild to strong as the car has them. Each kind has a menu of its own (user, 2026-12-30).
  Same price as before, and no revving there.
- **Livery Studio** (user, 2026-12-31: "just as extensive as the paint shop, it should be in the main paintshop menu"): a row on the paint shop's first page, saying what's on. In it Customizable Livery first, then the wraps' menus. Stickers and the bumpers' and roof's liveries stay in Livery & Stickers.
- **Customizable Livery** (user, 2026-12-30: as in the game's shop, "but with all of the choices"; `_shop_livery`, `_shop_wraps`): in the Livery Studio, on vehicles with designs of their own. Pick a design, and one page has the rest, as in the game A finished livery (Curated, Made for This Vehicle) or Stock takes a design off: he says so first, and does it on a second press (2026-12-31).
  (user, 2026-12-30: "up/down the style, left/right the color, LB/RB the category"): its styles are the rows, over them the finish between LB and RB, a strip of swatches and the color's name. Another finish keeps the color. Y goes to the next shade: ours, as a
  finish has 250 colors here. Finished liveries aren't on it (they take no design). It opens on the color looked at last, or the one that's on. Research: mod-parts.md, "Customizable liveries".
  - The wrap goes on first, then the design, as the wrap opens its slot; a new wrap drops the design, so it's put on again each time (`Parts.fit_pair`). An undo does it in the same order.
  - A price for each of the two, only for what's new: a wrap by its finish (the game's price by the vehicle's class), a design 500 by class. Paid for only once both are seen on the vehicle. Take It Off is free and takes both.
  - A new wrap by itself keeps the design that's on. The bare Livery Layer 2 page is gone where Customizable Livery is.
- **Wraps in menus** (user, 2026-12-30: "needs swatches", "some sort of category"): what's made for this vehicle, Gloss, Matte, Metallic, Color and Chrome (by color inside, light to dark, with swatches), Fade, Pattern (Camo, Dazzle, Tribal, Animal Print,
  Lace & Ornate, others, numbered), Curated. The names are the game's; `tools/gen_wraps.py` makes the list. No swatch on fades and patterns: the files give no color for them.
- **Livery Layer 2 says LOCKED** until the car wears a livery that takes a second layer (2026-12-25). The game is asked (`G.slot_locked`).
- **Armor** (2026-12-22): a group of its own with Body Armor (four levels), Bulletproof Tires and Bulletproof Glass, the
  game's own parts that no shop lists (research/mod-parts.md). Only with `armored_vehicles=yes` (Settings, above): the
  tires and glass can't be shot out and level 4 takes a great many bullets, which is out of balance and nothing the game sells (user). Flat prices, no class and no $10,000 cap: body
  $110,000 / $125,000 / $140,000 / $150,000 (all over BuckMe silver's $100,000 limit, user 2026-12-23), tires and glass $150,000 each. Cars and trucks get all three, motorcycles only
  tires, boats and aircraft none. They're ordinary parts, so they save with the look, and stay on a vehicle when the setting
  goes back to no. Back to Factory Look takes them off itself, before the preset: no kit owns them, so the preset might leave them
  on after the refund.
- **Panels** (user, 2026-12-29; `_shop_panels`, data `_panels` from `tools/gen_panels.py`; research/mod-parts.md, "Panels"): under Body, **Doors** (front and rear on a car with four) and **Fender (Left)** and **(Right)** with Stock and Remove (the front doors one side
  at a time too), and Remove first on the Hood, Trunk, bumper and Grille pages where the kit takes it. $50 whatever the car, putting back is free. Door, Fender, Trunk, Body Shell and Side Skirt Material: carbon and plastic, named like the hood's twins, and the same
  panels in Two-Tone and Accent. On 98 models the game's list of door pieces has only the front ones (user, Caracara 4x4, 2026-12-29): rgvi-loadout 2.12.0 gives it the rear ones too, in memory. Ordinary parts no shop sells, so they save with the look. A model only gets what its kit takes and its chassis has a zone for (198 models). Side Skirt Material says LOCKED until there are skirts. Rear fenders are the body shell: they don't come off.
  **Door Handle Material** and **Badge Material** (a player's request, 2026-12-30): the game's shops change the exterior trim, the handles and the badges only together (their Trim, which Rafi has too, as Trim Set). Exterior Trim is the trim alone, and the other two have pages of their own beside it,
  with every finish a Trim has, named after it and in the order of its price there; also in Two-Tone and Accent. A Trim still changes all three, so the last one bought wins, and its page says so.
- **Widebody kits and custom fenders** (user, 2026-12-29; `_shop_panels`): the Elegy (1990) and Comet (1988) have a **Body Kit** page under Body, Stock and Widebody Kit, $6,000 times the class. The part is in the slot of the whole builds (Preset Looks), so two pages share
  a slot: both say what's really in it, the kit is left off the other one, and it's undone like an ordinary part, not like a build. Nine models have fenders of their own in the fender slots, listed after Remove as Fender 1, 2...: no preset or shop names them.
- **Rule: a part that changes a vehicle's looks or how it works is sold** (user, 2026-12-29). So the dented panels the game puts on traffic are on their pages, last ("Damaged Hood 1"; hood, trunk, bumpers, grille, fenders, windows...), and scrapyard doors and fenders in matte paint, $100 each whatever the car.
  New pages: tool boxes, foot steps, rust on work machines, trailer mudflaps, bed lights and a few more (`MORE_SLOTS`). Left out as faulty: `99F311ED` and `85579284`, one rear door off, which hide a front window too. Repair refits all of them (`gen_bodyparts.py`). What's still without a page: NEXT.
- **Parts that are only a color have its name** (user, 2026-12-30: "they need their colors"): tints, stitching, interior colorways, seat, engine, frame and trim finishes, soft top fabrics, ropes and tire sides, from the game's own color keys (`gen_colornames.py`; research/mod-parts.md, "Color keys").
  One that takes a paint of the car says which: Body, Two-Tone, Accent or Rim Color. An exact double on a page is hidden unless it's on the car. A number stays only where one vehicle has two of a name. Rows with one plain color have a swatch; the name carries it, the swatch is an extra.
  The three tint pages are Windscreen Tint, Window Tint (Front) and (Rear); which tint each piece of glass takes is on the Glass pages.
- **Body and Armor, from the menu review** (user, 2026-12-30; the parts: research/mod-parts.md, "Badges, scrapyard panels and paint underneath"):
  - Scrapyard front bumpers, hoods, rear bumpers and trunks are named so, $100, and last on their page. One of each, and one for each side of doors and fenders: the four the game has look the same (user). `SCRAP` and `SAME` in `_shop_panels`.
  - No Remove on the Comet S2's Hood, which is its rear lid; Trunk's takes the stock one off with the spoiler (seen in game), but not a bought hood, and its line says so on the ten models like it (`Panels.on_model`; research/mod-parts.md).
  - Armor levels say how much less damage: 20, 40, 60, 80%. Exhaust Flames, Spring & Shock Color and Chassis Color have one price each (`SAME_PRICE`), and the last two are named by color.
  - Left out: four empty panel parts, the two Badges and two Bodyworks nearly every vehicle takes (`_sizes.nothing`), and Badge Delete on models with no badge that comes off (`Panels.has_badges`). Bodywork's two only put every panel back in the car's own paint, which Stock in Materials & Trim does.
- **What was still left out** (user, 2026-12-30: "all the missing parts", for testing; 0.34.0): 103 pages, marked `true` in `MORE_SLOTS`. Rear rims (named after the same rim on the Rims page, `_twins`), stickers, signs, door logos, things on the seats, headrest logos, lights, siren lights, exhaust sounds, badges off and one-offs.
  Players can't guess what a number does (user, 2026-12-30), so about half of their parts are named after what the game files say: the picture on a sticker, a light's color, the pieces that go missing, how much more tire (`tools/part_names_own.tsv`; research/part-lookup.md). A page that only works on some vehicles says so under its name. The second "Rims" page is Missing Wheels.
  **Not settled yet**: a page that does nothing in game or breaks something goes, and "Light Set 4" or "Extras 2" gets a real name once it's seen. Their parts can come off again, so they have a Stock row, in the paint shop too. Prices by the page's whole name (`Data.garage.prices.pages`).
  Left out, and why: names and tags of builds (`57F3C1F7`, `830F093E`, `06601B00`, `14BE37BC`, Spec Level) do nothing; pieces of paint, wear and interior colors come with the pages that sell them; rear tires, rear tread, rear sidewall and the extra ride heights are covered (research/mod-parts.md);
  guns only come with a whole build; the car alarm and its locks (`02C719AD`, `2FBB0D9A`, `A352D2D2`, `B8ED7590`) are about stealing it; Damage Scale has every number at 1; whole bodies (`D418625E`). Taxi signs and ads are only on taxis' second kits, which Rafi's pages don't read.
- **The paint shop** (2026-12-25, `_shop_paintshop`; user: the list of slots was "very confusing to browse", choices hold over other choices): Paint & Wraps opens pages by what you're painting, not the game's slots.
  Whole Car (the game's Factory Paint and Paint Type, all paints at once), Body (the first paint), Two-Tone and Accent (the second and third), Wheels, Livery Studio, Livery & Stickers (what's left, as a plain list). Each has Color, Finish and, only when the finish on it
  shows one, Shift Color. Two-Tone and Accent also list the panels that can take them, switched on (at the material's price) and off (free) right there, back to what the panel had when that was this visit, else to the body's paint; a highlighted panel is shown in it. Locked panels are left out. A panel that's in the other paint says so ("In Accent"), and Body can take them all back at once, free. The materials' own pages (Materials & Trim) list them too, named
  after their paint ("In the Secondary Paint"); no shop lists them, so they're added for the paints the vehicle has.
  - **Materials & Trim** (user, 2026-12-30: materials under Body as well as Trim in the paint shop was "kind of confusing"): every panel's material is here and none under Body, which is for shapes. First Trim Set, the game's Trim, which changes the exterior trim, handles and badges at once; then a row for each part.
    Trim costs from $500 times the class: until then it was taken for a rim ("trim" has "rim" in it) and cost four times that.
    Fenders and Doors change both sides at once, and their pages say so: the game has no material for one side. Six models number their fenders another way (research/mod-parts.md, "Panels"; a Comet S2 with one carbon fender, user, 2026-12-30): on the Comet S2 the row is Fender (Right), and Body Shell says it changes the left one.
    Scrapyard fenders that would do nothing there are left out: the Comet S2's left ones, and the right ones of the five where both count as left (their left page says it changes both).
  - **The fourth and fifth paint** (user, 2026-12-30: "add soft top colors and the missing paints"): Color and Finish of their own, and Shift Color where the finish shows it, the same 250 names. No shop sells them. Listed only when a part on the vehicle takes them
    (`takes` in `_paints`: an engine, a boat's lines, a lorry's body) or, for the fourth, a panel can. The game's 80 ready-made fourth and fifth paints (`6B7CD98D`, `FCC27E2B`) are left out: the same colors in a bundle.
  - **Fabric roofs** (same day): Soft Top, Vinyl Roof or Canopy, by the kit's own slot (`5EA03F6E`, `E6C55472`, `AB67274F`; 32 vehicles). First the fabric; the nine called Colored Fabric then take a color (`1966440B`): 249 named ones in the families, and 69 fabrics whose
    look the files don't say, "Fabric 1" on. No Stock row: nothing says what a roof without a fabric looks like. A new fabric brings its own color.
  - Wheels (2026-12-25, user: their colors belong here): Color, Finish, Color Layout (the game's Factory Rims: how much of the rim takes the color) and Brake Calipers, taken out of Wheels & Tires. The same 250 names and families as the body. Whole Car leaves the wheels alone. What the car came with has no name of the shop's: "As Fitted".
  - Colors come in 12 families, each from light to dark, or all from A to Z, by the game's names with a swatch. The user is colorblind: the name, the family and the order carry it, the swatch is an extra. All colors cost the same.
  - A color brings its own shift, so a pearl or flip is right after a new color. What's on (OWNED, the tick) is worked out from what a bundle brought, as a bundle is never on the car (`_shop_paint`).
  - **Purchases take turns** (`Parts.order`, every page): what was bought counts as the car's own a moment later, and a second purchase before that undid the first, paid for and gone (user: panels picked quickly). `Parts.tick_bought` does both steps, and waits while a repair has the body parts off (2026-12-25), else they'd no longer count as the car's own. No repair starts while something is still going on.
  - **A quick second A** (2026-12-25) does nothing for 0.6 s on a panel just picked, or when a finished job has left the list and another slid under the highlight (`Buttons.slid`). Moving the highlight ends the wait.
  - A tracker taken off is also taken out of the car's own parts (`Parts.strip_tracker`), or undoing a preview would fit it again. No part pages open, and no leaving, while a bought preset settles; Presets waits for purchases still going on. Back to Factory Look leaves the car's own tracker on: only Remove Tracker takes it.
  - No performance chart here: paint changes no number, and the rows need the room. Data: `_paints`, from `tools/gen_paints.py` and `tools/paint_rgb.tsv` (read from the game once).
- **Rafi's Services** (2026-12-25, `_shop_restore`; user: one menu for restoring, under his services for flavor): Remove Tracker and Repair Vehicle when there's reason to (the first page's row says TRACKER or DAMAGED), Restore Paint, and the seven
  places that wear (Paintwork, Body Panels, Engine, Exhaust, Wheels, Tires, Interior), each saying how worn it is. A place opens a page with all six levels, Like New to Worn Out, shown as they're highlighted: better or worse, as someone might want
  a rust bucket (user, 2026-12-25). Whole Car sets every place at once, not shown first. It's the first row of his menu, and the page shows all its rows at once (up to 13; other pages 8). Flat prices whatever the class, about the game's own (`Data.garage.prices.wear`; user: Rafi's were far too high): paintwork, body panels and Restore Paint $200, engine and exhaust $50, wheels, tires and interior $100, whichever way it goes; what's at that level already isn't charged, and Back to Factory Look pays it back.
  Every place the vehicle's kit has wear for is there, also when it came without (a police car; "AS BUILT", 2026-12-25): its page starts on Good, and Restore Everything leaves it alone.
  Back to Factory Look is at the end of the page: all that restores a car is here (user, 2026-12-25).
  Restore Everything makes what's Used or worse like new. Good is what most cars come with, so it's left out (user: a sound car looked in need of $5,400 of work). The game's own shops restore to Like New too, for $50 to $200 a place on the user's
  test car (Paint, Bodywork, Engine with the exhaust, Wheels, Interior). Its single panels (Restore Hood...) aren't sold: Body Panels does them all.
- **A cheap respray is a disguise, never the car's paint** (2026-12-25, user's idea; `_respray`): the game's shops sell one that lowers the heat, and the game forgets the paint under it with a load. So a car's saved look keeps the paint it had
  (`Books.update_look`): a load or a car made anew brings it back for free, which is fine, as nobody saves while wanted. Rafi's Restore Paint puts it back on the spot, from that look. Until then his Paint & Wraps sends you there, as what's painted
  over it would be gone with the load. A look saved with the respray on, before this, has nothing to give back: then he just paints over it.
- **What the car wears is its look, whoever changed it** (user, 2026-12-26; `Out.tick_out`): twice a second Sunshine glances at the parts of the car you're in, and a change that's still there at the next glance goes in its look. So it's in the
  save about a second after you buy it, paint too, in any of the game's shops, another mod's or a trainer. A part only looked at is taken out the same way once it's put back. It never looks for a shop, a payment or the game's autosave.
  Every 10 seconds, and as you get out, the whole look is read as well. Not at Rafi's: there it's what you bought.
  A look still never loses paint it had (`Respray.keep`): the game's shop takes the finishes off for a moment.
  Only a missing finish counts as lost (2026-12-26): 152 presets on 52 models have a finish with no color under it, carbon most of all.
  If the cheap respray comes within 25 m of where another paint first got in the look, what it covers is the paint from before that (2026-12-26).
  The price: a new paint bought and then sprayed over in the same visit comes back as the one before it.
- **Slots with no Stock row** (paint, colourway, tint, wheels, kits): taking such a part off never redraws the car
  (research/mod-parts.md).
- **Repair** ($300 x class) shows only on a damaged car.
- **Register with Sunshine** (0.11.0) near the top of the menu, under his services, choosing a lot with a free space: register where you mod.

## Trackers (0.11.0)

Marv won't register a car that still has a tracker. Rafi takes it out for $1,500, and near his place it's jammed, as at
Randy's. No native makes a jam zone, hence the first plugin. A kit or preset never leaves a tracker on a car that came in
without one, and a saved look never includes one.

## Presets and standouts (0.13.0)

- The Presets page lists every factory version the game has for the model, the named ones (**standouts**) first with a pink
  stripe; the app marks standout cars the same way. $4,000, a standout $6,000, times the car's class, same cap.
- **What counts as a standout** (2026-12-29): a preset on the game's own list of standouts, found by its name part (research/standouts.md), or one whose catalog item has a name. Every one of the 281 in the players' guides is
  there. No name is left out for being a spoiler (user). Characters' own cars (Brian's Caracara 4x4) aren't on that list, but keep their names (user): after the standouts, at an
  ordinary preset's price, no pink stripe. A name the game has on several builds gets "(2)" and on in the list.
- A preset takes bought armor off. Its price stays on the book, so Back to Factory Look pays it back; the Presets page says so.
  Carrying armor over was turned down: too much code, above all for fresh-car builds (user, 2026-12-22).
- What a visit leaves out of the car's look (parts only tried, what Back to Factory Look took off, trackers) is `Core.visit_parts`.
  A preset or factory look bought puts its own parts back in the look, also ones left out before it.
- **The car takes the name of the last preset bought**; parts fitted after keep it, Back to Factory Look clears it
  (decided 2026-12-21).
- **A build on another mod kit** (police versions, Valiant Tempesta, Enforcer Coquette, Alpha Bison...) can't go on a car
  that exists: its body disappears. The game builds a **fresh car** from the preset instead, through `rgvi-loadout`, and the
  papers move over; about 4 s of black. The same goes for any preset, or the factory look, on a car already on another kit. If
  a step fails before the papers move, the old car comes back and the money is refunded.
  Whoever rides with you moves over too, each to their own seat, and the old car only goes once nobody is left in it; someone
  who won't sit is set down beside the car (2026-12-23).
- Rafi won't swap a car that's on the state's books: the game keeps that one.
- **Police and military builds keep the game's law tag**, so getting in one can bring a wanted level. Left that way on
  purpose (2026-12-21): it's realistic.
- Sunshine makes such a car the same way when it has to make it again (after a load, on its space, a delivery): from the preset, then the
  saved parts on top. Without the plugin, the plain way.
- Which builds need a fresh car comes from the game's data, not a list of models, so a game update sorts itself once the
  version tables are generated again.
- **Stock on the wheel pages** (user, 2026-12-30): Camber, Ride Height, Rim Offset, Track Width, Wheel Size, Wheel Width, Wheel Spacing, Tires (Rear), and Rim Size front and rear have a Stock row also on a car that came without such a part. Taking a part off doesn't redraw the car, so its own rims are fitted again 0.7 s later (`Slots.redraw_part`), as backing out already did.
- **No page for Taller Tires** (user, same day: a clunkier Rim Size): `FD903EB7`, `142F3ECC` and `9FF02482` add to the very number Rim Size sets, and come with a tire.
- **Tire Grip is under Performance** (user, same day): only the hold changes. A tire brings its own, and so does a wheel kit, through its tires; Handling Setup doesn't touch it. So the page is an override of what those brought, and its line says so.
- **Performance, second round** (user, 2026-12-30):
  - **Air Intakes and Induction go from weakest to strongest** by what the game's files say each adds to the engine (`Order.by_gain`), the shared ones in steps: Air Filter, Intake, Turbo and Supercharger Stage 1 and 2 are the lower steps of the game's named Upgrade, by their prices in the files. Dearer the stronger.
  - **Wheel Kits in menus by what they're for**, told by words in the name (`_shop_sections`): Choppers, Donk & Lowrider, Drag & Muscle, Lowered & Stance, Off-Road & Lift, Racing & Drift. The ones without a name in the game are ours, after their tires or their height. Two that are in every kit twice show once.
  - **Full Kits have the game's names**, "Racing Build - Elite" and so on, in a menu for each kind. They're a whole kit like a wheel kit (paint, rims, interior and often a wheel kit): the same price, a little more for Advanced and Elite, no Stock row, and a preview is undone as a kit's is. Motorcycles have each twice, the second on other rims.
  - **Wheel Kits and Full Kits are on top of Performance** (user, same day), under the names the game's shops use (Kerosene's list says Race Prep and Pro Builds). Both rows have the pink edge and text of a standout, as they replace what other pages set; their lines say what.
  - Exhaust Sound 1 and Exhaust Pops are numbered by the level the files give each. They stay though the user heard no difference while revving: the code does use them (research/mod-parts.md).
    A level goes on once the old one is off, and yours go on last after a preview. A new exhaust's own sound takes the place of yours; the pops stay (2026-12-30). All of that also when you leave right after buying; the look is read once it's done.
  - Each page's line shows inside it too, where it doesn't already say what a part adds. Presets says what a preset is.
