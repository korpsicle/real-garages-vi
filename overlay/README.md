# Real Garages VI — Optional Multi-Language WebView2 Overlay

This directory contains an **optional**, standalone, transparent WebView2 overlay for Rafi's Garage (`rgvi-overlay.asi` + `rgvi-overlay-host.exe` + `ui/`).

If `rgvi-overlay.asi` is **not** installed, Real Garages VI automatically uses the stock native `ui_kit_draw` renderer (or VISE's built-in overlay) with zero configuration and zero impact.

## Why WebView2?

VISE's in-game drawing kit shares a single font atlas capped at **1,024 extra glyphs** across all mods, which is enough for Rafi's core menu labels in Simplified Chinese (`languages/zh.txt`) but not for the ~27,000 vehicle mod part names and 250 paint names.

Rendering Rafi's menu in an external, transparent, click-through DirectComposition WebView2 window lifts that cap completely:

- Full system font rendering for any script (CJK, accented Latin, Cyrillic, etc.)
- Optional dictionary translation for vehicle part names, paint colors, finishes, and wheel layouts
- Automatic **GPU hibernation** (`put_IsVisible(FALSE)` 150 ms after hiding) so idle overhead stays near zero
- Instant Alt+Tab focus tracking (`SetWinEventHook`) and automatic exit when the game closes
- Zero game hooks — communicates purely over VISE's deferred JSON event bus (`rgvi_overlay.to_host` / `rgvi_overlay.host`) and anonymous pipes

## Building

No prebuilt binaries or WebView2 SDK files are committed to this repository.

Prerequisites:
- Visual Studio Build Tools with x64 C++20
- VISE SDK located at `..\..\VISE\sdk\include` (or set `VISE_SDK_INCLUDE`)
- Microsoft.Web.WebView2 SDK extracted locally, with `WEBVIEW2_DIR` pointing to it (supports both NuGet `build\native\{include,x64}` and flat `{include,lib\x64}` layouts)

Build:

```cmd
set WEBVIEW2_DIR=C:\path\to\Microsoft.Web.WebView2
overlay\build.cmd
```

Output:
- `overlay\build\rgvi-overlay.asi` -> copy to `<VISE>\plugins\`
- `overlay\build\rgvi-overlay\` -> copy folder to `<VISE>\plugins\rgvi-overlay\`

## Configuration (`ui/overlay_config.json`)

```json
{
  "enabled": true,
  "show_english_sub": false,
  "lang_override": ""
}
```

- `enabled` — set `false` to silence rendering in the overlay UI.
- `show_english_sub` — when `true`, displays the original English part name as a subtle subtitle under the highlighted row when a translation differs.
- `lang_override` — optional language code (e.g. `"zh"`, `"fr"`, `"en"`) to override the code sent by Luau (`Lang.code`).

## Adding a New Language Pack

Core UI labels (prompt key hint, `ROAD` / `OFF-ROAD`, key hints, footer notices) are automatically localized from `languages/<code>.txt` and passed by `real_garages_shop_draw.luau` in the `labels` payload.

To add translated vehicle part and paint names for any language `<code>`:

1. Copy `overlay/ui/lang/template.json` to `overlay/ui/lang/partnames_<code>.json`.
2. Fill in the schema:

```json
{
  "meta": {
    "lang": "fr",
    "name": "Français",
    "join_cjk": false,
    "strip_suffixes": ["s", "ed", "ing"]
  },
  "exact": {
    "Stock": "Origine"
  },
  "phrases": [
    ["Front Bumper", "Pare-chocs avant"]
  ],
  "words": {
    "front": "avant"
  }
}
```

### `meta` options

- `lang` — language code (matched against `Lang.code`, e.g. `zh`, `fr`, `es`, `ja`, `ko`).
- `name` — human-readable language name.
- `join_cjk` — when `true` (e.g. Chinese/Japanese), removes redundant spaces between adjacent CJK glyphs after word replacement; keep `false` for space-delimited languages (French, Spanish, German, etc.).
- `strip_suffixes` — optional English suffix fallback list used when a word isn't found directly in `words`.

### Runtime JS Extension API

Community extensions can also register or switch dictionaries at runtime without modifying `overlay.js` or C++:

```js
window.RGVIOverlayI18n.register("fr", dictObject);
window.RGVIOverlayI18n.setLanguage("fr");
window.RGVIOverlayI18n.getLanguage();       // "fr"
window.RGVIOverlayI18n.translate("Stock");  // "Origine"
window.RGVIOverlayI18n.clearCache();
```

### Regenerating the Simplified Chinese Part Dictionary

```cmd
python -X utf8 overlay\tools\gen_partnames_zh.py --parts-dir <path-to-partnames> --paints <path-to-real_garages_paints.luau> --verify
```
