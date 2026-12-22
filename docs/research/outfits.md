# Outfits at the trunk (research, 2026-12-19)

The game's trunk loadout also lets you change outfits. That half does **not** need option A (making a Sunshine car
the current personal vehicle): saving and wearing looks works from plain Luau through VISE, at any Sunshine car.

**Not needed for trunks since 0.12.0:** the game's own Loadout, clothes included, works at Sunshine cars
(trunk-stash.md, labs 20-25). Kept for anything else that dresses a character.

## Sources and licenses

- **VISE `docs/luau-cookbook.md`** (MIT, letilav0; read at commit 0674cd5): sections
  "Dressing a Ped From an Outfit Collection" (~line 959) and the one on `VISE::_GET_OUTFIT_COLLECTION_ITEM`
  (~line 1183). **Build from this.** MIT: credit VISE, keep its notice if we copy code.
- **tcat's AIO** (github.com/trashcat710/tcats-aio, 1.0.0-rc.6, commit 253b5f8): has a working wardrobe (three
  saved looks per character, job uniforms, backup and "change back"). **No license** (no LICENSE file, GitHub shows
  none), so all rights reserved. Our study clone was deleted 2026-12-19 at the user's request: keep none of its
  code. It only showed the method works in game. Ask the author before reusing anything.

## Method (VISE natives exist since VISE 0.4.0, so 0.8.0 has them)

Save a look:
1. `MISC::_REQUEST_OUTFIT_COLLECTION` `->i32` makes an empty collection.
2. `MISC::_COPY_PED_OUTFIT_TO_COLLECTION` `h,i32->b` copies what the ped wears.
3. `VISE::_GET_OUTFIT_COLLECTION_ITEM` `i32,i32->u64` reads item i (0..95) as "0x" + 16 hex digits; an all-zero id
   ends the list. Store the ids as text (vise.storage), per character model.
4. `MISC::_RELEASE_OUTFIT_COLLECTION` `i32->`.

Wear a look:
1. Request a collection, `MISC::_INSERT_OUTFIT_COLLECTION_ITEM` `i32,u64->b` for each saved id.
2. `VISE::_LOAD_OUTFIT_COLLECTION` `i32->b` asks the game to load it (without it,
   `_GET_APPEARANCE_OF_OUTFIT_COLLECTION` gives only the empty default).
3. Each tick: `MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION` `i32->h` (a 12-byte request), then
   `MISC::_HAS_OUTFIT_REQUEST_LOADED` `h->b`; once loaded, `INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED` `h,h,b->b`
   (ped, request, false). Give up after a few seconds; release the collection after, and in `vise.on_unload`.
4. Check: snapshot again and compare with the saved ids.

Sensible guards: on foot, no mission, no save in progress, no character switch, no cutscene.
Swapping only clothing (keeping body items) is possible with `MISC::_GET_KIT_CATEGORY` `u32->u32` on the low 32
bits of an id.

## Open

- These are our own saved looks, captured from what you wear, not the outfits saved in the game's wardrobe.
  Untested natives that might reach the game's list: `MISC::_GET_DEFAULT_OUTFIT_COLLECTION_FOR_PERSCHAR`,
  `MISC::_COPY_OUTFIT_COLLECTION_TO_PERSCHAR_OUTFIT` (lab).
- Nothing tested in game by us yet.
