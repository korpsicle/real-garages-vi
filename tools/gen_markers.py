"""Draws the map markers' pictures (real_garages_phone/apps/sunshine/map_*.png) from the app's own vehicle drawings.

    python tools/gen_markers.py

White on Sunshine orange, a full square: the mod has VISE cut it into a circle. Uses Edge (headless) to draw.
"""
import os
import pathlib
import re
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = ROOT / "mod/scripts/real_garages_phone/apps/sunshine"
EDGE = next(p for p in (pathlib.Path(os.environ[v]) / "Microsoft/Edge/Application/msedge.exe"
                        for v in ("ProgramFiles(x86)", "ProgramFiles")) if p.exists())
# the app's motorcycle is seen from the front: at map size it doesn't read as one, so the marker has its own, from the side
BIKE = ('<svg viewBox="0 0 24 24"><g fill="none" stroke="#fff" stroke-width="2"><circle cx="5" cy="16" r="3.6"/>'
        '<circle cx="19" cy="16" r="3.6"/><path d="M19 16 15.6 7h-3" stroke-linecap="round" stroke-linejoin="round"/></g>'
        '<path d="M3 9.2h6.2l1.6 1.3h5.4l1 2.6-3 .6-1.4 3.6H9.6L8.4 13z"/></svg>')
page = (APP / "index.html").read_text(encoding="utf-8")

for kind in ("car", "bike", "boat", "heli", "plane"):
    svg = BIKE if kind == "bike" else re.search(rf"^    {kind}: '(<svg.*?</svg>)',$", page, re.M).group(1)
    html = ("<style>*{margin:0}body{width:256px;height:256px;background:#F47B20;overflow:hidden}"
            "svg{position:absolute;left:46px;top:46px;width:164px;height:164px;fill:#fff}</style>"
            + svg.replace("<svg ", '<svg xmlns="http://www.w3.org/2000/svg" ', 1))
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        src = pathlib.Path(tmp) / "m.html"
        src.write_text(html, encoding="utf-8")
        out = APP / f"map_{kind}.png"
        subprocess.run([str(EDGE), "--headless", "--disable-gpu", "--hide-scrollbars", f"--user-data-dir={tmp}/p",
                        "--window-size=256,256", f"--screenshot={out}", src.as_uri()],
                       check=True, timeout=40, capture_output=True)
    print(out.name, out.stat().st_size)
