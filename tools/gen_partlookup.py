"""Writes the complete part lookup: one line for every vehicle part in the game files, none left out.

  part, name, where the name is from, slot, slot name, where that is from, shop price, sold (the game's shop can list
  it), how many mod kits take it, whose kits those are (models; a number when over 40), what it brings (linked parts),
  effects (hashes), and what the ones that change performance do (field, how, amount). Beside it OUT.kits.tsv: each kit, its models, its own parts and its groups; and each group's parts.

It's for us, to look things up and to feed the other generators: the mod doesn't load it. docs/research/part-lookup.md
says where each column comes from. Game files (build 1.0.2.1), read with vicerpf (tools/gen_versions.py has META_XML
and TEXT, both folders of it under one TEXT folder); from pack/story000/story000.rpf/data/itemdatabase:
  vicerpf convert <that>/catalog_sp.rpf -o CATALOGS -r      (what an item is called)
  vicerpf convert <that>/catalog_price_sp.rpf -o CATALOGS -r   (what it costs)
MODIFIERS is the converted ffa84d3f6db63be3.zmt from data.rpf: what performance effects change.
It also writes mod/scripts/lib/real_garages_partfx.luau, what each part adds to the engine, for Rafi's menu.
Names the game has no text for, and which model a kit belongs to, come from Kerosene (MIT, third_party/LICENSE-Kerosene.txt).

usage: python tools/gen_partlookup.py META_XML TEXT CATALOGS MODIFIERS.xml KEROSENE_DATA_DIR OUT.tsv"""
import collections, glob, json, os, re, sys
import xml.etree.ElementTree as ET
from multiprocessing import Pool
from pathlib import Path

LIB = Path(__file__).resolve().parent.parent / 'mod/scripts/lib'
LABEL, PRICE, DOLLARS = 0x1E32A1BB, 0xC96FEC6B, 0x7C407083
# Kerosene calls these "Engine Tune <n>", but their slot says otherwise; the armor's order is by its effects
# (docs/research/mod-parts.md).
NOT_ENGINE = {0xE6DE018F: 'Suspension', 0x3A25339A: 'Brakes'}
ARMOR = {0xCDFB47AB: 'Body Armor Level 1', 0xDB37E224: 'Body Armor Level 2', 0xF9951EE2: 'Body Armor Level 3',
         0x06F8B9A9: 'Body Armor Level 4', 0x814A5969: 'Bulletproof Tires', 0xB8F23806: 'Bulletproof Glass'}
PART, KIT, GROUP, SET, EFFECT = '_0x0CAEF606', '_0x78814510', '_0x63368D27', '_0x02EBC22C', '_0xB8A87455'
ENGINE = 0x81B322E1  # the field engine stages, intakes and the like add to (docs/research/part-lookup.md)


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
    return (h + (h << 15)) & 0xffffffff if s else 0


def hashes(e, tag):
    e = e.find(tag)
    return [H(x.text) for x in e] if e is not None else []


def flags(e):
    return int((e.findtext('_0x5F648F4F') or '0').strip() or '0', 16)


def read(path):
    parts, kits, groups, sets, links_to = {}, {}, {}, {}, {}
    for _, i in ET.iterparse(path):
        if i.tag != 'Item' or i.find('name') is None:
            continue
        t, n = i.get('type'), H(i.findtext('name'))
        if t == PART:
            links = [H(x.text) for x in i.find('elements').iter() if (x.text or '').strip().startswith('0x')]
            parts[n] = (i.findtext('slot').strip(), H(i.findtext('_0x73B59518')), flags(i), links, hashes(i, '_0x61E1E572'))
        elif t == KIT:
            kits[n] = (hashes(i, '_0x381BAF1B'), hashes(i, '_0xAB8E6E7D'), hashes(i, '_0xAEB6536D'))
        elif t == GROUP:
            groups[n] = (hashes(i, '_0xBF340AAB'), hashes(i, '_0x59A59C3E'), flags(i))
        elif t == SET:
            sets[n] = (hashes(i, '_0xAB8E6E7D'), flags(i))
        elif t == EFFECT:
            links_to[n] = H(i.findtext('HASH'))
    return parts, kits, groups, sets, links_to


def rows(root, wanted):
    """the catalog's tables are lists of key and record"""
    for i in root.iter('Item'):
        k, v = i.find('_0x6098A50E'), i.find('_0x063FA3F2')
        if k is not None and v is not None and H(k.text) in wanted:
            yield H(k.text), v


def clean(s):
    s = re.sub(r'~case_lower~(.*?)~case_end~', lambda m: m.group(1).lower(), s)
    return ' '.join(re.sub(r'~[a-z_]+~', '', s).split())


def main(meta, text_dir, catalogs, modifiers, kerosene, out):
    parts, kits, groups, sets, links_to = {}, {}, {}, {}, {}
    files = sorted(glob.glob(os.path.join(meta, '**', '*.xml'), recursive=True))
    with Pool(6) as pool:
        for got in pool.imap(read, files, chunksize=8):
            for d, new in zip((parts, kits, groups, sets, links_to), got):
                for k, v in new.items():
                    d.setdefault(k, v)

    text = {}
    for f in glob.glob(os.path.join(text_dir, '**', '*.json'), recursive=True):
        try:
            d = json.load(open(f, encoding='utf-8'))
        except ValueError:
            continue
        if isinstance(d, dict):
            for k, v in d.items():
                if isinstance(v, str) and k.startswith('0x'):
                    text.setdefault(int(k, 16), v)

    changes = {}  # modifier -> [(field, 0 set / 1 add / 2 add this fraction, amount)]
    for i in ET.parse(modifiers).getroot().iter('Item'):
        if i.get('type') == '_0x90779A14':
            changes[H(i.findtext('_0x93DB5464'))] = [(H(m.findtext('name')), int(m.findtext('_0x98B0F52D')), round(float(m.findtext('_0xD76D5429')), 4))
                                                    for m in i.iter('Item') if m.get('type') == '_0x53902009']

    def does(h):
        return [c for x in parts[h][4] for c in changes.get(links_to.get(x), ())]

    keys = {p[1] for p in parts.values()} - {0}
    label, price = {}, {}
    for f in glob.glob(os.path.join(catalogs, '**', '*.xml'), recursive=True):
        for key, rec in rows(ET.parse(f).getroot(), keys):
            for i in rec.iter('Item'):
                if i.get('type') == '_0x102B3CF2' and H(i.findtext('type')) == LABEL:
                    for x in hashes(i, '_0x33429E55'):
                        if x in text:
                            label.setdefault(key, clean(text[x]))
                if i.get('type') == '_0x1E28ED16' and H(i.findtext('kEY')) == PRICE:
                    for x in i.iter('Item'):
                        if x.get('type') == '_0x005E3366' and H(x.findtext('_0xD3B360C4')) == DOLLARS:
                            price.setdefault(key, x.findtext('_0x9EA8B8F4').strip())

    kero, model_of = {}, collections.defaultdict(set)
    for line in open(os.path.join(kerosene, 'vehicle_parts.txt'), encoding='utf-8'):
        q = line.rstrip('\n').split('|')
        if q[0] == 'P':
            kero[int(q[1], 16)] = clean(q[2])
        elif q[0] == 'K':
            model_of[int(q[2], 16)].add(q[1].lower())

    takes, sold = collections.defaultdict(set), set()
    for kit, (own, grps, collections_) in kits.items():
        for p in own:
            takes[p].add(kit)
            if p in parts and parts[p][2]:
                sold.add(p)
        # the shop's list has a part only if its set, its group and the part itself each have a shop flag; a kit's own parts
        # need only their own
        for g, open_ in [(g, True) for g in grps] + [(g, sets[s][1] != 0) for s in collections_ if s in sets for g in sets[s][0]]:
            if g in groups:
                for p in groups[g][0]:
                    takes[p].add(kit)
                    if p in parts and open_ and groups[g][2] and parts[p][2] and H(parts[p][0]) in groups[g][1]:
                        sold.add(p)

    def name(h):
        if parts[h][1] in label:
            return label[parts[h][1]], 'game'
        if h in ARMOR:
            return ARMOR[h], 'ours'
        kind = NOT_ENGINE.get(H(parts[h][0]))
        if kind and kero.get(h, '').startswith('Engine Tune'):
            return kero[h].replace('Engine Tune', kind), 'ours'
        return (kero[h], 'kerosene') if h in kero else ('', '')

    known = {int(a, 16): n for a, n in re.findall(r'\{ 0x([0-9A-F]{8}), "[^"]*", "([^"]*)" \}',
             (LIB / 'real_garages_slots.luau').read_text(encoding='utf-8'))}
    known.update({int(a, 16): n for a, n in re.findall(r'\[0x([0-9A-F]{8})\] = \{ "[^"]*", "([^"]*)" \}',
                 (LIB / 'real_garages_shop_slots.luau').read_text(encoding='utf-8'))})
    kinds = collections.defaultdict(collections.Counter)
    for h, p in parts.items():
        n = re.sub(r'( - \w+|\s*\(.*\))?[\s\d]*$', '', name(h)[0])
        if n:
            kinds[H(p[0])][n.split()[-1] if ' ' in n else n] += 1

    def slot(s):
        h = H(s)
        if h in known:
            return known[h], 'list'
        if not s.startswith('0x'):
            return s.capitalize(), 'game'
        # what most of the named parts in it are: "Roof Rack", "Retro Rack" -> Rack
        if kinds[h]:
            n, count = kinds[h].most_common(1)[0]
            return n, 'guess %d%%' % (100 * count // sum(kinds[h].values()))
        return '', ''

    stats = collections.Counter()
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        f.write('part\tname\tname from\tslot\tslot name\tslot from\tprice\tsold\tkits\tmodels\tbrings\teffects\tdoes\n')
        for h in sorted(parts):
            p, (n, src), (sn, ss) = parts[h], name(h), slot(parts[h][0])
            brings = [x for x in p[3] if x in parts and x != h]
            models = sorted(set().union(*[model_of.get(k, set()) for k in takes[h]])) if takes[h] else []
            stats['name: ' + (src or 'none')] += 1
            stats['slot: ' + (ss.split()[0] if ss else 'none')] += 1
            stats['price'] += p[1] in price
            stats['sold'] += h in sold
            stats['in no kit'] += not takes[h]
            f.write('\t'.join(['%08X' % h, n, src, '%08X' % H(p[0]), sn, ss, price.get(p[1], ''), 'yes' if h in sold else '',
                    str(len(takes[h])), ' '.join(models) if len(models) <= 40 else str(len(models)), ' '.join('%08X' % x for x in brings),
                    ' '.join('%08X' % x for x in p[4]), ' '.join('%08X%s%g' % (f, '=+*'[how], v) for f, how, v in does(h))]) + '\n')
    with open(out.removesuffix('.tsv') + '.kits.tsv', 'w', encoding='utf-8', newline='\n') as f:
        line = lambda *cells: f.write('\t'.join(c if isinstance(c, str) else ' '.join('%08X' % x for x in c) for c in cells) + '\n')
        line('kind', 'hash', 'models or slots', 'parts', 'groups')
        for k, (own, grps, collections_) in sorted(kits.items()):
            line('kit', [k], ' '.join(sorted(model_of.get(k, ()))), own, grps + [g for s in collections_ if s in sets for g in sets[s][0]])
        for g, (ps, slots, _) in sorted(groups.items()):
            line('group', [g], slots, ps, '')
    adds = collections.defaultdict(list)
    for h in sorted(parts):
        for f, how, v in does(h):
            if f == ENGINE and how in (1, 2) and v:
                adds['%+g' % v if how == 1 else '%+g%%' % (v * 100)].append('%08X' % h)
    lines = ['\t["%s"] = "%s",' % (k, ' '.join(v)) for k, v in sorted(adds.items(), key=lambda x: -len(x[1]))]
    (LIB / 'real_garages_partfx.luau').write_text(
        "-- Real Garages VI: what a part adds to the engine, as the game's files have it: [amount] = parts.\n"
        '-- Generated by tools/gen_partlookup.py from the game files (vicerpf). Do not edit by hand.\n'
        'return {\n' + '\n'.join(lines) + '\n}\n', encoding='utf-8', newline='\n')
    print('adds to the engine:', {k: len(v) for k, v in adds.items()})
    print(f'{len(parts)} parts, {len(kits)} kits, {len(groups)} groups')
    for k in sorted(stats):
        print(f'  {k}: {stats[k]}')


if __name__ == '__main__':
    if len(sys.argv) != 7:
        sys.exit(__doc__)
    main(*sys.argv[1:])
