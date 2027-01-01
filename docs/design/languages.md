# Languages

Every text a player reads.

## Languages (2026-12-29)

English, French, Spanish and Simplified Chinese: the app, the game's notices, Marv's texts, Rafi and his menu. Text only: nothing about it is in the save, and a save goes back and forth between languages.
- **Which one:** the game's own when it's one of ours, else English. Asked every two seconds: it can be changed while playing (user, 2026-12-29: the app stayed English). The app's Settings, Language, can pick another (user: the game in Chinese, Sunshine in Spanish). It's in `vise.storage` (`language`), about the player and not the playthrough, so the same for every save.
- **English is in the code, where it's used, and is the key:** `T("Your {car} is here.", { car = name })`, on the page `t('{n} free', { n })`. A line without a translation shows in English. Whole sentences, never pieces put together: other languages have another order.
  Names double as keys in Rafi's shop and so do the vehicle categories: they stay English in the code and are translated where they're drawn (`Lang.name`, `Names.show`, the page's `t(category)`).
- **The words are in `languages/<code>.txt`,** plain text and never script: the English line, then `= ` and the translation. `tools/gen_lang.py` finds every line in the code, checks the files ({names}, length, missing, no longer used) and writes
  `real_garages_lang_<code>` and the app's `lang/<code>.js`. The same words are in `lang/<code>.json`, flat `"English": "translation"`, with `en.json` for every line of the app: asked for by the Linux port (2026-12-29), which draws the app itself. The app doesn't read them. A changed English line is a new line: its translation has to be done again. `check.ps1` fails when one is missing.
- **Scripts share no state,** so each has its own copy of the words: the main script decides (`_language`) and tells Rafi's and the phone's through exports. So a script never compares a text it got from another one: that may be in the language of a moment ago.
- **Parts:** groups, pages, sizes, finishes, builds and the commonest part names are ours. The other few thousand are in English: the game has no words for them that a script can get (research/languages.md). Color names, places, makers and vehicles stay English, as do feet, miles and dollars.
- **Chinese** (`zh`; asked for and translated by MrHuangJser, GitHub pull request 20, 2026-12-30; the lines new in 0.34.0 are Claude's): for the game in Simplified Chinese, or picked in Settings. Traditional Chinese isn't ours: English.
  There are no spaces to break at, and a character is three bytes. So `Messages.bubbles`, `Marv.preview` and Rafi's notices (`wrap` in `_shop_draw`) break after Chinese punctuation or between characters, never inside one; a line never starts with a comma or full stop.
  VISE's drawing kit loads at most 1,024 letters the game's font hasn't got, for all mods together: Rafi's menu needs about 820.
  **It asks for all of them in one go, from 60 m off** (`ask_letters` in `_shop_draw`, 2027-01-01). VISE makes one picture of the letters asked for so far, sorted, so page by page nearly all of them moved each time, and after a few times the game went on showing an older picture: sliced characters, on Darner and on Linux. `gen_lang.py` writes the letters of each language to `real_garages_letters`; `tests/sim/run.py --lang` fails when the menu draws one that isn't in it. On the page `lang` is `zh-Hans`, for the simplified letterforms.
- **Length:** a notice shows about 40 letters; Rafi's menu may draw 390 pieces a frame and every letter is one. The simulated sessions run in the other languages too (`tests/sim/run.py --lang`): the menu has to fit, and what's saved and paid has to be the same as in English.
  On a first page too full for it the notice under the list is left out.
- **Tone:** French says "vous" in the app and with Marv, "tu" with Rafi; Spanish says "tú", Chinese "你". Nothing gives the player a gender, and vehicles are "Votre {car}" and "Tu {car}", which fits every name.
- **Corrections** come as a pull request on a language file or an issue. The first French and Spanish are Claude's. A new language: `gen_lang.py --new <code>`, then `Lang.LIST`, both entry scripts, `GAME` in `_lang` and the button in Settings.
