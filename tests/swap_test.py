"""Runs Rafi's fresh-car swap offline with someone riding along (swap_test.luau has the pretend game), and the undoing of
what was only looked at, on a car that takes parts late (undo_test.luau), which paint is on (paint_test.luau), and
the camera inside the car (inside_test.luau). License plate texts too (plates_test.luau).

  python tests/swap_test.py LUAU [SWAP_FILE]     must end "N passed, 0 failed"
"""
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
swap = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / 'mod/scripts/lib/real_garages_shop_swap.luau'
def lib(name):
    return (ROOT / f'mod/scripts/lib/{name}.luau').read_text(encoding='utf-8').replace('--!strict\n', '')


text = ('local INSIDE_TALLY = { 0, 0 }\nlocal VIEWS = (function(): any\n' + lib('real_garages_views') + '\nend)()\n'
        + 'local CAMERA = function(vise: any, require: any): any\n' + lib('real_garages_shop_camera') + '\nend\n'
        + (ROOT / 'tests/inside_test.luau').read_text(encoding='utf-8') + '\n'
        + 'local PAINT = (function(require: any): any\n' + lib('real_garages_shop_paint') + '\nend)(function(_)\n' + lib('real_garages_paints') + '\nend)\n'
        + (ROOT / 'tests/paint_test.luau').read_text(encoding='utf-8') + '\n'
        + 'local RESTORE = (function(): any\n' + lib('real_garages_shop_restore') + '\nend)()\n'
        + 'local RESPRAY = (function(): any\n' + lib('real_garages_respray') + '\nend)()\n'
        + 'local PAINTSHOP = function(require: any): any\n' + lib('real_garages_shop_paintshop') + '\nend\n'
        + (ROOT / 'tests/paintshop_test.luau').read_text(encoding='utf-8') + '\n'
        + 'local PLATES = function(vise: any, require: any): any\n' + lib('real_garages_plates') + '\nend\n'
        + 'local PLATE_PAGE = function(require: any): any\n' + lib('real_garages_shop_plate') + '\nend\n'
        + (ROOT / 'tests/plates_test.luau').read_text(encoding='utf-8') + '\n'
        + 'local SWAP = function(vise: any, require: any): any\n' + swap.read_text(encoding='utf-8') + '\nend\n'
        + 'local PARTS = function(require: any): any\n' + (ROOT / 'mod/scripts/lib/real_garages_shop_parts.luau').read_text(encoding='utf-8') + '\nend\n'
        + (ROOT / 'tests/undo_test.luau').read_text(encoding='utf-8') + '\n'
        + (ROOT / 'tests/swap_test.luau').read_text(encoding='utf-8'))
with tempfile.TemporaryDirectory(prefix='rgvi-swap-') as d:
    p = pathlib.Path(d) / 'swap.luau'
    p.write_text(text, encoding='utf-8')
    r = subprocess.run([sys.argv[1], str(p)], capture_output=True, text=True, encoding='utf-8', errors='replace')
out = (r.stdout + r.stderr).strip()
print(out)
sys.exit(0 if out.endswith(', 0 failed') else 1)
