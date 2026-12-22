"""Writes mod/scripts/lib/real_garages_extras.luau: what Rafi offers beyond the game's own shop lists.

- Parts a model's own mod kit takes but the shop never lists (their part group has no shop flags), in slots where the
  shop does list others: 71 of the Shifter's 72 liveries. Crash damage panels are left out, and so are unnamed parts
  other than liveries (nobody could tell what they are).
- Which land vehicles have no engine or transmission upgrades in the shop: Rafi fits the game's generic ones.

From the game files (build 1.0.2.1), read with vicerpf (see tools/gen_versions.py for the command):
  _0x78814510 = a mod kit: _0x381BAF1B its own parts, _0xAB8E6E7D the part groups it takes
  _0x63368D27 = a part group: _0xBF340AAB its parts, _0x5F648F4F its shop flags (all zero: never listed)
  any record with a name and a <slot> = a part, with its own _0x5F648F4F
  _0x48AEA8BE = the model's type tags (cycle, wheelchair, electric...)
Part names, each model's own kit and its factory-look parts come from Kerosene's data (MIT,
third_party/LICENSE-Kerosene.txt).

usage: python tools/gen_extras.py META_XML KEROSENE_DATA_DIR"""
import collections, glob, os, re, sys
import xml.etree.ElementTree as ET
from multiprocessing import Pool

ENGINE, GEARBOX = 0x1324C9DA, 0x03BC4FB4
LIVERIES = {0x805D8F10, 0x46268FEE}  # livery, livery layer 2
NOT_LAND = {'Boats', 'Planes', 'Helicopters', 'Trailers & Trains'}
NONE = '0' * 16


def H(s):
    s = (s or '').strip()
    if s.startswith('0x'):
        return int(s, 16)
    h = 0
    for c in s.lower().encode():
        h = (h + c) & 0xffffffff
        h = (h + (h << 10)) & 0xffffffff
        h ^= h >> 6
    h = (h + (h << 3)) & 0xffffffff
    h ^= h >> 11
    return (h + (h << 15)) & 0xffffffff


NO_ENGINE, ELECTRIC = {H('cycle'), H('wheelchair')}, H('electric')


def listed(flags):
    return bool(flags) and flags.strip() != NONE


def read(path):
    parts, groups, kits, tags = {}, {}, {}, set()
    for _, i in ET.iterparse(path):
        if i.tag == '_0x48AEA8BE':
            tags |= {H(x.text) for x in i}
        if i.tag != 'Item' or not i.get('type') or i.find('name') is None:
            continue
        name, t = H(i.findtext('name')), i.get('type')
        if t == '_0x78814510':
            kits[name] = [[H(x.text) for x in i.find(tag)] for tag in ('_0x381BAF1B', '_0xAB8E6E7D')]
        elif t == '_0x63368D27':
            groups[name] = ([H(x.text) for x in i.find('_0xBF340AAB')], listed(i.findtext('_0x5F648F4F')))
        elif i.find('slot') is not None:
            parts[name] = (H(i.findtext('slot')), listed(i.findtext('_0x5F648F4F')))
    return parts, groups, {k: v + [tags] for k, v in kits.items()}


def main():
    meta, ker = sys.argv[1:3]
    lib = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'mod', 'scripts', 'lib')
    files = sorted(glob.glob(os.path.join(meta, '**', '*.xml'), recursive=True), key=os.path.getsize, reverse=True)
    parts, groups, kits = {}, {}, {}
    with Pool(min(6, os.cpu_count() or 1)) as pool:
        for p, g, k in pool.imap(read, files, chunksize=4):
            for h, v in p.items():
                parts.setdefault(h, v)
            groups.update(g)
            kits.update(k)
    names, own, looks = {}, {}, {}
    for line in open(os.path.join(ker, 'vehicle_parts.txt'), encoding='utf-8'):
        q = line.rstrip('\n').split('|')
        if q[0] == 'P':
            names[int(q[1], 16)] = q[2]
        elif q[0] == 'K':
            own.setdefault(q[1].lower(), int(q[2], 16))
    for line in open(os.path.join(ker, 'vehicle_model_parts.txt'), encoding='utf-8'):
        if '|' in line and line[0] != '#':
            m, items = line.strip().split('|', 1)
            looks[m.strip().lower()] = {int(h, 16) for h in items.split(',') if h.strip()}
    classes = dict(re.findall(r'\{ "([^"]+)", "[^"]+", "([^"]+)"',
                              open(os.path.join(lib, 'real_garages_models.luau'), encoding='utf-8').read()))
    rows, count = [], collections.Counter()
    for m in sorted(own):
        if own[m] not in kits:
            continue
        direct, grp, tags = kits[own[m]]
        takes, shop = set(direct), {x for x in direct if parts.get(x, (0, False))[1]}
        for g in grp:
            if g in groups:
                takes |= set(groups[g][0])
                if groups[g][1]:
                    shop |= set(groups[g][0])
        slots = {parts[x][0] for x in shop if x in parts}
        add = []
        for x in sorted((takes & looks.get(m, set())) - shop):
            slot, name = parts.get(x, (0, False))[0], names.get(x)
            if slot not in slots or slot in (ENGINE, GEARBOX):
                continue
            if name.lower().startswith('damaged') if name else slot not in LIVERIES:
                continue
            add.append(x)
        stages = ''
        if m in classes and classes[m] not in NOT_LAND and not tags & NO_ENGINE:
            stages = ('E' if ENGINE not in slots else '') + ('T' if GEARBOX not in slots and ELECTRIC not in tags else '')
        if add or stages:
            rows.append((m, stages, add))
            count['engine'] += 'E' in stages
            count['gearbox'] += 'T' in stages
            count['parts'] += len(add)
            count['liveries'] += sum(parts[x][0] in LIVERIES for x in add)
    got = {m: stages for m, stages, _ in rows}
    for m, want in (('bmx', ''), ('scorcher', ''), ('raiden', 'E'), ('mule', 'ET'), ('patriot3', 'E'), ('marquis', '')):
        assert got.get(m, '') == want, (m, got.get(m, ''), 'expected', want)
    with open(os.path.join(lib, 'real_garages_extras.luau'), 'w', encoding='utf-8', newline='\n') as f:
        f.write('-- Real Garages VI: what Rafi offers beyond the game\'s own shop lists, generated by tools/gen_extras.py from the\n'
                '-- game files (vicerpf) and Kerosene\'s data (MIT, third_party/LICENSE-Kerosene.txt). Do not edit by hand.\n'
                '-- [model name] = "<stages>;<part>,<part>,...": stages E / T = the shop has no engine / transmission upgrades\n'
                '-- for it; parts (hex) = ones its own kit takes that the shop leaves out of a slot it lists.\n'
                'return {\n')
        for m, stages, add in rows:
            f.write('\t["%s"] = "%s;%s",\n' % (m, stages, ','.join('%08X' % x for x in add)))
        f.write('}\n')
    print(len(rows), 'models;', dict(count))


if __name__ == '__main__':
    main()
