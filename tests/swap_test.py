"""Runs Rafi's fresh-car swap offline with someone riding along (swap_test.luau has the pretend game).

  python tests/swap_test.py LUAU [SWAP_FILE]     must end "N passed, 0 failed"
"""
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
swap = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / 'mod/scripts/lib/real_garages_shop_swap.luau'
text = ('local SWAP = function(vise: any, require: any): any\n' + swap.read_text(encoding='utf-8') + '\nend\n'
        + (ROOT / 'tests/swap_test.luau').read_text(encoding='utf-8'))
with tempfile.TemporaryDirectory(prefix='rgvi-swap-') as d:
    p = pathlib.Path(d) / 'swap.luau'
    p.write_text(text, encoding='utf-8')
    r = subprocess.run([sys.argv[1], str(p)], capture_output=True, text=True, encoding='utf-8', errors='replace')
out = (r.stdout + r.stderr).strip()
print(out)
sys.exit(0 if out.endswith(', 0 failed') else 1)
