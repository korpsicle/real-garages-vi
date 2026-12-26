"""Writes mod/scripts/lib/real_garages_paints.luau: the game's named paint colors and its finishes, for Rafi's paint pages.

A color as the shop sells it (Factory Paint, slot 45080836) is a bundle of three premixes, one for each of the first three
paints; a premix is a bundle of the color you see and the color a pearl or flip finish shifts to. A Paint Type (1B060A0C)
is a bundle of three finishes. Bundles are never on the car themselves (docs/research/mod-parts.md, "How paint works").

META_XML: the game's part records read with vicerpf (see tools/gen_versions.py); PARTS_TSV: from tools/gen_partlookup.py.
usage: python tools/gen_paints.py META_XML PARTS_TSV"""
import colorsys, glob, os, re, sys
from multiprocessing import Pool
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / 'mod/scripts/lib/real_garages_paints.luau'
FACTORY, TYPE = '45080836', '1B060A0C'
PREMIX = ['6111A819', '0EE0D415', 'AF7C31EC']
BASE = ['FDB508CB', '96853611', '5A3D8325', 'E2A9482F']
SHIFT = ['ACE68306', '7F520968', '05271C29']
FINISH = ['C22B0BD3', '1FD596CB', 'DD9E4400']
# the wheels' own: three colors with their shifts, three finishes, and Factory Rims, which says what of a rim takes which color
RIM, RIM_TYPE, RIM_LAYOUT = 'E3BFB1AC', '69916BD7', '9377C44B'
RIM_COLORS = ['8AC08784', '5DEA4CAC', '838441F1', '4FDCEC19', 'DD63A61F', '37F76518']
RIM_FINISH = ['B4E0AA5F', '815F9AAD', 'DB0D6047']
PART, BUNDLE, VARIANT = '_0x0CAEF606', '_0xF5E9D7DF', '_0x1F6C6730'
SHIFTS = ('5851B8EA', '812113D4', '2D3673FC')  # the finishes' ways of using the shift color
# a panel's material slot has parts that hand the panel to one of the paints: the game's own two-tone
PANELS = ['2D2757FB', '0D18AAB9', '138DFF3F', 'AD04B881', '0C11AE5A', '18EC47FB', '1B5879F1']
PAINT_NO = {'7ED76B9F': 1, '4C440679': 2, 'A16130B6': 3, '70DECFAE': 4}
USES = '_0x501FF112'
ITEM = re.compile(r'<Item type="(_0x[0-9A-F]+)">\n(.*?)\n    </Item>', re.S)


def read(path):
    parts, effects = {}, {}
    for kind, body in ITEM.findall(Path(path).read_text(encoding='utf8', errors='replace')):
        name = re.search(r'<name>0x([0-9A-F]+)</name>', body)
        if not name:
            continue
        if kind == PART:
            fx = re.search(r'<_0x61E1E572[^>]*>(.*?)</_0x61E1E572>', body, re.S)
            slot = re.search(r'<slot>(?:0x)?(\w+)</slot>', body).group(1)
            parts[name.group(1)] = (slot, re.findall(r'0x([0-9A-F]{8})', fx.group(1)) if fx else [])
        else:
            effects[name.group(1)] = (kind, body)
    return parts, effects


FAMILIES = ['Whites & Creams', 'Grays', 'Blacks', 'Reds', 'Pinks', 'Oranges & Coppers', 'Browns & Tans', 'Yellows & Golds', 'Greens', 'Teals', 'Blues', 'Purples']

# where the name says more than the numbers
BY_NAME = {'Dried Rose': 'Reds', 'Cranberry': 'Reds', 'Guilty Red': 'Reds', 'Pale Rose': 'Pinks', 'Cheeky': 'Pinks', 'Blush Pink': 'Pinks', 'Ivory': 'Whites & Creams',
           'Haystack': 'Yellows & Golds', 'Cedar': 'Browns & Tans', 'Frosted': 'Greens', 'Berry': 'Purples', 'Grape Soda': 'Purples', 'Sunrise': 'Oranges & Coppers'}


def light(rgb):
    return 0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2]


def family_of(rgb):
    h, s, v = colorsys.rgb_to_hsv(*(c / 255 for c in rgb))
    h, chroma = h * 360, s * v
    if v < 0.16 or (v < 0.24 and chroma < 0.06):
        return 'Blacks'
    if light(rgb) > 190 and chroma < 0.22 and not 90 < h < 330:
        return 'Whites & Creams'
    if chroma < 0.07:
        return 'Whites & Creams' if v > 0.8 else 'Grays'
    if h < 14 or h >= 345:
        return 'Pinks' if v > 0.75 and s < 0.6 else 'Browns & Tans' if s < 0.55 and v < 0.75 else 'Reds'
    if h < 40:
        return 'Oranges & Coppers' if s > 0.62 and v > 0.55 else 'Browns & Tans'
    if h < 66:
        return 'Yellows & Golds' if s > 0.5 and v > 0.5 else 'Browns & Tans' if h < 50 else 'Greens'
    if h < 160:
        return 'Greens'
    if h < 195:
        return 'Teals'
    if h < 250:
        return 'Blues'
    if h < 300:
        return 'Purples'
    return 'Pinks' if v > 0.45 else 'Purples'


def main(meta, tsv):
    rgb = {}  # read from the game once, with _GET_PURCHASABLE_PAINT_RGB
    for line in (Path(__file__).with_name('paint_rgb.tsv')).read_text().split('\n')[1:]:
        if line.strip():
            h, *c = line.split('\t')
            rgb[h] = tuple(map(int, c))
    parts, effects = {}, {}
    with Pool(6) as pool:
        for p, e in pool.imap(read, sorted(glob.glob(os.path.join(meta, '**', '*.xml'), recursive=True)), chunksize=8):
            for k, v in p.items():
                parts.setdefault(k, v)
            for k, v in e.items():
                effects.setdefault(k, v)
    names, sold = {}, set()
    for line in Path(tsv).read_text(encoding='utf8').split('\n')[1:]:
        c = line.split('\t')
        if len(c) > 7:
            names[c[0]] = c[1]
            if c[7] == 'yes':
                sold.add(c[0])

    def holds(p):
        return [k for e in parts[p][1] if effects.get(e, ('',))[0] == BUNDLE for k in re.findall(r'<Item>0x(\w+)', effects[e][1])]

    def one(ps, slot):
        got = [p for p in ps if parts[p][0] == slot]
        assert len(got) == 1, (ps, slot, got)
        return got[0]

    def looks(p):  # what the color is, whichever paint it's for
        return tuple(sorted(re.sub(r'<(name|Group)>.*?</\1>|\s', '', effects[e][1]) for e in parts[p][1] if e in effects))

    fourth = {}
    for p, (slot, _) in parts.items():
        if slot == BASE[3]:
            fourth.setdefault(looks(p), p)
    premix = [{}, {}, {}]  # by what the color is: one Factory Paint in the game brings another color's third paint
    for p, (slot, _) in parts.items():
        if slot in PREMIX:
            i = PREMIX.index(slot)
            premix[i].setdefault(looks(one(holds(p), BASE[i])), p)
    rows, missing = [], 0
    for f, (slot, _) in parts.items():
        kids = holds(f) if slot == FACTORY else []
        if [parts[k][0] for k in kids if k in parts] != PREMIX:
            continue
        own = looks(one(holds(kids[0]), BASE[0]))
        for i in 1, 2:
            right = premix[i].get(own, kids[i])
            if looks(one(holds(kids[i]), BASE[i])) != own:
                print(names.get(f), 'brings another color for paint', i + 1, kids[i], '->', right)
                kids[i] = right
        bases = [one(holds(k), BASE[i]) for i, k in enumerate(kids)]
        four = fourth.get(looks(bases[0]))
        missing += four is None
        assert names.get(f), f
        rows.append((names[f], [f] + kids + bases + [four or '00000000', ] + [one(holds(k), SHIFT[i]) for i, k in enumerate(kids)]))
    rows.sort(key=lambda r: (r[0].lower(), r[1][0]))
    assert len({r[0] for r in rows}) == len(rows), 'two colors with one name'
    for i in range(1, 9):
        assert len({r[1][i] for r in rows}) == len(rows), ('one part for two colors', i)
    types = []
    for p, (slot, _) in parts.items():
        if slot == TYPE:
            fins = [one(holds(p), s) for s in FINISH]
            uses = any('0x' + k in effects[e][1] for e in parts[fins[0]][1] if effects.get(e, ('',))[0] == VARIANT for k in SHIFTS)
            types.append((names.get(p) or 'Paint Type', p, fins, uses, p in sold))
    types.sort(key=lambda t: (t[0].lower(), t[1]))
    panels = {}  # (slot, the panels it covers) -> by paint
    for p, (slot, fx) in parts.items():
        if slot in PANELS:
            uses = [re.search(r'_0x178CC382>0x(\w+).*?_0x662D9B79>0x(\w+)', effects[e][1], re.S).groups() for e in fx if effects.get(e, ('',))[0] == USES]
            to = {PAINT_NO[g] for g, _ in uses if g in PAINT_NO}
            if len(to) == 1:
                family = panels.setdefault((slot, tuple(sorted({r for g, r in uses if g in PAINT_NO}))), ['00000000'] * 4)
                family[to.pop() - 1] = p
    # wheels: every bundle, sold or not, its parts in the order of these slots; the colors first, in the body colors' order
    lay = sorted({parts[k][0] for p, (slot, _) in parts.items() if slot == RIM_LAYOUT for k in holds(p) if k in parts})
    wheels = {}
    for kind, sl, order in ('color', RIM, RIM_COLORS), ('finish', RIM_TYPE, RIM_FINISH), ('layout', RIM_LAYOUT, lay):
        wheels[kind] = l = []
        for p, (slot, _) in parts.items():
            if slot == sl:
                has = {parts[k][0]: k for k in holds(p) if k in parts}
                if any(s in has for s in order):
                    l.append((names.get(p) or '', p, p in sold, [has.get(s, '00000000') for s in order]))
        l.sort(key=lambda r: (not r[2], r[0].lower(), r[1]))
    at = {n: i for i, (n, _) in enumerate(rows)}
    named = {r[0]: r for r in wheels['color'] if r[0] in at and r[2]}
    assert len(named) == len(rows), 'a body color the wheels do not have'
    wheels['color'] = [named[n] for n, _ in rows] + [r[:2] + (False,) + r[3:] for r in wheels['color'] if r[0] not in at]
    out = ['-- Generated by tools/gen_paints.py from the game files. Do not edit by hand.',
           '-- colors: name, Factory Paint, its premix for paint 1, 2, 3, the colors those put on (1, 2, 3), the same color for paint 4, the shift colors (1, 2, 3), what it looks like (RGB)',
           '-- families: name, and its colors from light to dark, by their place in the list',
           '-- panels: material slot, the material that hands the panel to paint 1, 2, 3, 4 (0: none)',
           '-- finishes: name, Paint Type, the finish for paint 1, 2, 3, whether it shows the shift color, whether the shops sell it',
           '-- wheels: name, the bundle, whether the shops sell it, and what it brings, by slot (0: nothing there). The colors are in the order of colors, then the factory ones',
           'return {', '\tcolors = {']
    out += ['\t\t{ "%s", %s, %s },' % (n, ', '.join('0x' + h for h in hs), '0x%02X%02X%02X' % rgb[hs[4]]) for n, hs in rows]
    out += ['\t},', '\tfamilies = {']
    by = {f: [] for f in FAMILIES}
    for i, (n, hs) in enumerate(rows, 1):
        by[BY_NAME.get(n) or family_of(rgb[hs[4]])].append((-light(rgb[hs[4]]), i))
    out += ['\t\t{ "%s", { %s } },' % (f, ', '.join(str(i) for _, i in sorted(l))) for f, l in by.items()]
    out += ['\t},', '\tfinishes = {']
    out += ['\t\t{ "%s", %s, %s, %s },' % (n, ', '.join('0x' + h for h in [p] + fs), str(u).lower(), str(s).lower()) for n, p, fs, u, s in types]
    out += ['\t},', '\tpanels = {']
    out += ['\t\t{ 0x%s, %s },' % (slot, ', '.join('0x' + p for p in ps)) for (slot, _), ps in sorted(panels.items())]
    out += ['\t},', '\twheels = {']
    for kind, l in wheels.items():
        out += ['\t\t%s = {' % kind]
        out += ['\t\t\t{ "%s", 0x%s, %s, { %s } },' % (n, p, str(s).lower(), ', '.join('0x' + k if k != '00000000' else '0' for k in ks)) for n, p, s, ks in l]
        out += ['\t\t},']
    out += ['\t},', '}', '']
    OUT.write_text('\n'.join(out), encoding='utf8', newline='\n')
    print(len(panels), 'kinds of panel,', len(rows), 'colors,', missing, 'without a fourth paint,', len(types), 'finishes,', sum(t[3] for t in types), 'show the shift,', OUT.stat().st_size, 'bytes')


if __name__ == '__main__':
    main(*sys.argv[1:])
