"""The languages: finds every line a player can read in the scripts and the phone app, checks languages/<code>.txt against them, and writes
what the mod loads: mod/scripts/lib/real_garages_lang_<code>.luau and the phone app's lang/<code>.js.
And real_garages_letters.luau: the letters Rafi's menu needs in each language, which it asks VISE for in one go.
Beside each .js the same words as plain lang/<code>.json, and en.json with every line of the app: for a program that draws the app itself (the Linux port).

  python tools/gen_lang.py            write them; lists what's missing, out of date or too long
  python tools/gen_lang.py --check    write nothing; exit code 1 if something is wrong or the written files aren't up to date
  python tools/gen_lang.py --lines    only look the language files over (the check on a pull request)
  python tools/gen_lang.py --new de   start another language: languages/de.txt with every line, nothing translated yet
  python tools/gen_lang.py --add      add the lines a language file hasn't got yet, not translated, at the end of their section

A language file is plain text: the English line, then "= " and the translation. Lines with # are notes. {name} in a line is filled in by
the game: it stays as it is, wherever it fits in the sentence. An empty translation shows as English.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LIB = ROOT / 'mod/scripts/lib'
PAGE = ROOT / 'mod/scripts/real_garages_phone/apps/sunshine/index.html'
SHOP = 'real_garages_shop_'
STRING = r'"(?:[^"\\\n]|\\.)*"' + r"|'(?:[^'\\\n]|\\.)*'"
NOTICE = 40  # letters the game's notice shows of a line


def read(name):
    return (LIB / f'{name}.luau').read_text(encoding='utf-8')


def plain(literal):
    return re.sub(r'\\(.)', lambda m: {'n': '\n', 't': '\t'}.get(m[1], m[1]), literal[1:-1])


def strip_comments(text):
    """without --comments, strings left alone"""
    return re.sub(STRING + r'|--[^\n]*', lambda m: m[0] if m[0][0] in '"\'' else '', text)


def joined(code):
    """the texts in a piece of code: "a" .. "b" is one; what a value is compared with, or looked up by, isn't one"""
    out, at, last = [], 0, None
    for m in re.finditer(STRING, code):
        before = code[at:m.start()]
        if last is not None and re.fullmatch(r'\s*(\.\.|\+)\s*', before):
            out[-1] += plain(m[0])
        elif re.search(r'([=~!]=|\[)\s*$', code[:m.start()]):
            last, at = None, m.end()
            continue
        else:
            out.append(plain(m[0]))
        last, at = m, m.end()
    return out


def first_argument(text, start):
    """the code from start to the , or ) that ends the first argument"""
    depth, i = 0, start
    while i < len(text):
        m = re.compile(STRING).match(text, i)
        if m:
            i = m.end()
            continue
        c = text[i]
        if c in '([{':
            depth += 1
        elif c in ')]}':
            if depth == 0:
                break
            depth -= 1
        elif c == ',' and depth == 0:
            break
        i += 1
    return text[start:i]


def asked(text, call):
    out = []
    for m in re.finditer(call, text):
        out += joined(first_argument(text, m.end()))
    return out


def fields(text, *names):
    """the texts of name = "..." .. "..." """
    out = []
    for m in re.finditer(r'\b(?:' + '|'.join(names) + r') = (?=["(])', text):
        out += joined(first_argument(text, m.end()))
    return out


def table(text, head):
    """the texts in the table that starts with this line"""
    at = text.index(head) + len(head)
    return joined(first_argument(text, text.index('{', at - 1) + 1))


def between(text, a, b):
    i = text.index(a)
    return text[i:text.index(b, i)]


def names():
    """what Rafi's pages call things: groups, slots, sizes, paints, and the part names that come up most"""
    out = [n for pair in re.findall(r'\{ 0x\w+, "([^"]+)", "([^"]+)" \}', read('real_garages_slots')) for n in pair]
    slots = strip_comments(read(SHOP + 'slots'))
    out += joined(between(slots, 'local MORE_SLOTS', '\n}\n'))
    out += [n for n in joined(between(slots, 'local NUMBERED', '}'))]
    out += fields(slots, 'stock', 'label') + re.findall(r'preset_label\[[^\n]*?\] = "([^"]+)"', slots)
    out += ['No Mount', 'No Right Mirror', 'Scuba Gear', 'Loaded', 'Empty', 'Its own', 'Preset', 'Preset Look', 'Livery']
    out += re.findall(r'name = "([^"]+)"', read(SHOP + 'names')) + re.findall(r'SLOT_INFO\[\w+\]\.name = "([^"]+)"', read(SHOP + 'names'))
    panels = strip_comments(read(SHOP + 'panels'))
    out += joined(between(panels, 'local NAMES', '\n}\n')) + re.findall(r'name = "([^"]+)"', panels)
    out += ['Body Kit', 'Widebody Kit', 'Remove', 'Remove Left', 'Remove Right', 'Scrapyard', 'Scrapyard Left', 'Scrapyard Right', 'Damaged']
    out += re.findall(r'\{ "([^"]+)", \{ 0x', read('real_garages_setups')) + re.findall(r'\{ "([^"]+)", \{ 0x', read('real_garages_rimkinds'))
    out += re.findall(r'name = "([^"]+)"', read(SHOP + 'sections')) + re.findall(r'(?:OTHER|EXTRAS|ALL) = "([^"]+)"', read(SHOP + 'sections'))
    out += re.findall(r'\n\t+\{ "([^"]+)", (?:\d|\{)', read('real_garages_wraps')) + ['Made for This Vehicle', 'Other Designs', 'Plain Layer']
    paints = read('real_garages_paints')
    out += re.findall(r'\n\t\t\{ "([^"]+)", \{', between(paints, 'families = {', 'finishes = {'))
    out += [n for n in re.findall(r'\{ "([^"]+)"', between(paints, 'finishes = {', '\n\t},')) if n != 'Paint Type']
    paint = strip_comments(read(SHOP + 'paint'))
    kinds = joined(between(paint, 'local NAMES', '}'))
    out += [k + end for k in kinds for end in ('', ' Finish', ' Shift')] + ['In the ' + k for k in kinds] + ['Cheap Respray']
    restore = strip_comments(read(SHOP + 'restore'))
    out += joined(between(restore, 'local WORDS', '}')) + re.findall(r'\{ 0x\w+, "([^"]+)"', restore)
    # sizes: one line for every number of them ("Lower {n} in"); the makers' names stay
    for n in re.findall(r'\{ [\d.]+, "([^"]+)" \}', read('real_garages_sizes')):
        n = re.sub(r'\d[\d.]*', '{n}', n, count=1)
        if re.search(r'\{n\}| Grip| Disc| Stock', n):
            out.append(n)
    out += COMMON
    return [base(n) for n in out if not re.match(r'Animscript|Taxi Ads|Damage Scale|Spec Level|Wear Lock', n)]


def base(n):
    """as Lang.name looks it up: without the number or the side at the end, which it puts back"""
    was = None
    while n != was:
        was = n
        n = re.sub(r' (\d+|\{n\}|\((\d+|\{n\})\))$', '', n.strip())
        n = re.sub(r' \((Front|Rear|Left|Right|Full|Large|Medium|Small|Pickup)\)$', '', n)
    return n


SIDES = ['(Front)', '(Rear)', '(Left)', '(Right)', '(Full)', '(Large)', '(Medium)', '(Small)', '(Pickup)']
# part names the game has on many vehicles or by the hundred (the rest are the game's own words when it's in the same language)
COMMON = ['Soft Top', 'Vinyl Roof', 'Canopy', 'Fabrics', 'Fabric', 'Colored Fabric', 'Plain Fabric',  # (the paint shop's roofs)
          'Paint', 'Style', 'Wear', 'Plate', 'Font Type', 'Light', 'Seat', 'Wheel', 'Door', 'Tread', 'Dirt', 'Track', 'Height', 'Width', 'Spacing', 'Chassis',
          'Aerial', 'Mudflap', 'Cargo', 'Load', 'Painted', 'Stock', 'Modern', 'Standard', 'Custom', 'Classic', 'Damaged Hood', 'Damaged Front Bumper', 'Damaged Rear Bumper',
          'Damaged Trunk', 'Damaged Grill', 'Damaged Front Left Fender', 'Damaged Front Right Fender', 'Twin Stripe', 'Twin Stripe Shaded', 'Twin Stripe Outlined',
          'Side Stripe', 'Wide Stripe', 'Luxury Stripe', 'Sports Stripe', 'Interior Colorway', 'Factory Paint', 'Stock Rear Bumper', 'Stock Truck Bed', 'Vented Hood', 'Street Hood',
          'Stripped Hood', 'Custom Skirts', 'Street Skirts', 'Curved Skirt', 'Custom Splitter', 'Standard Splitter', 'Street Splitter', 'Custom Exhaust', 'Street Exhaust', 'Custom Seat', 'Custom Bumper',
          'Modern Bumper', 'Off-Road Bumper', 'Custom Wing', 'Race Wing', 'Small Wing', 'Flat Wing', 'Angled Wing', 'Ducktail', 'Large Ducktail', 'Roof Rack',
          'Modern Roof Rack', 'Classic Roof Rack', 'Standard Roof Rack', 'Roof Bars', 'Modern Roof Bars', 'Roof Rails', 'Roof Box', 'Tow Hook', 'Tow Hitch', 'Winch', 'Roll Cage',
          'Roof Scoop', 'Small Roof Scoop', 'Custom Diffuser', 'Race Diffuser', 'Street Diffuser', 'Simple Diffuser', 'Side Steps', 'Modern Side Steps', 'Full Side Steps', 'Bug Catcher',
          'Overriders', 'Drag Chute', 'Spare Wheel Mount', 'Mystery Paint Job', 'Engine Upgrade Stage', 'Suspension', 'Grip', 'Caliper', 'Security', 'Race Prep',
          'Armor', 'Body Armor', 'Bulletproof Tires', 'Bulletproof Glass', 'Armor Level {n} (20%)', 'Armor Level {n} (40%)', 'Armor Level {n} (60%)', 'Armor Level {n} (80%)', 'Interior Respray', 'Exterior Respray',
          'Boat Interior Respray', 'Boat Respray', 'Chassis Respray', 'Rim Respray', 'Paint Wear', 'Factory Trim Preset', 'Factory Interior Config',
          'Factory Paint Color', 'Factory Wheel Layout', 'Factory Engine Colourway', 'Interior Colormatch Stitching', 'Interior Colormatch Exterior',
          'Exterior Colormatch Trim', 'Exterior Colormatch Neon', 'Double Bash Bar', 'Single Bash Bar', 'Double Rear Bash Bars',
          'Single Rear Bash Bar', 'Brake Preset', 'Brake Set', 'Wheel Set', 'Roof Light', 'Interior Prop', 'Door Prop', 'Intake', 'Badge',
          'Badge Sticker', 'Spoiler Sticker', 'Bolted Tow Hook', 'Triple Emergency Lights', 'Five Emergency Lights', 'Aggressive Off-Road Bumper',
          'Tall Off-Road Bumper', 'Modern Off-Road Bumper', 'Reinforced Wheelie Bar', 'Single Wheelie Bar', 'Double Wheelie Bars', 'Ball Tow Hitch',
          'Modern Roof Box', 'Double Spare Wheel Mount', 'Exposed Air Filter', 'Dual Square Exhausts', 'Side Facing Exhausts', 'Rear Facing Exhausts',
          'Angular Diffuser', 'Flat Diffuser', 'Race Splitter', 'Simple Splitter', 'Race Skirts', 'Race Hood', 'Drag Wing', 'GT Wing', 'Sports Wing',
          'Curved Wing', 'Stock Roof', 'Large Bore Exhaust', 'Tuner Exhaust', 'Oval Exhausts', 'Plain Gloss Carbon', 'Plain Dry Carbon',
          'Forged Gloss Carbon', 'Forged Dry Carbon', 'Black Plastic', 'Transparent Sunstrip', 'Two Tone', 'Damaged Fuel Tank',
          'Racing Build - Standard', 'Racing Build - Advanced', 'Racing Build - Elite', 'Off-Road Build - Standard', 'Off-Road Build - Advanced',
          'Off-Road Build - Elite', 'Hot Rod Build - Standard', 'Hot Rod Build - Advanced', 'Hot Rod Build - Elite', 'Donk Build - Standard',
          'Donk Build - Advanced', 'Donk Build - Elite', 'Street Racing Build - Standard', 'Street Racing Build - Advanced',
          'Street Racing Build - Elite', 'Luxury Build - Standard', 'Luxury Build - Advanced', 'Luxury Build - Elite', 'Lowrider Build - Standard',
          'Lowrider Build - Advanced', 'Lowrider Build - Elite', 'Muscle Build - Standard', 'Muscle Build - Advanced', 'Muscle Build - Elite',
          'Retro Build - Standard', 'Retro Build - Advanced', 'Retro Build - Elite', 'Classic Build - Standard', 'Classic Build - Advanced',
          'Classic Build - Elite']


class Page:
    """the phone app's page: its fixed text, and what the script in it says"""

    def __init__(self):
        from html.parser import HTMLParser
        text = PAGE.read_text(encoding='utf-8')
        js = text[text.index('<script>') + 8:text.rindex('</script>')]
        found = []

        class P(HTMLParser):
            skip = []

            def handle_starttag(self, tag, attrs):
                a = dict(attrs)
                if tag in ('style', 'script', 'title') or 'data-own' in a:
                    self.skip.append(tag)
                elif self.skip and tag == self.skip[-1]:
                    self.skip.append(tag)

            def handle_endtag(self, tag):
                if self.skip and tag == self.skip[-1]:
                    self.skip.pop()

            def handle_data(self, data):
                key = re.sub(r'\s+', ' ', data).strip()
                if not self.skip and re.search(r'[A-Za-z]{2}', key):
                    found.append(key)
        P(convert_charrefs=True).feed(text[:text.index('<script>')])
        tables = [between(js, a, b) for a, b in (('const UNITS = {', '} };'), ('const STATE = {', '};'), ('const KIND = {', '};'))]
        self.lines = found + asked(js, r'(?<![\w.$])t\(')
        for x in tables:
            self.lines += joined(x)
        self.lines += re.findall(r"hint: '([^']+)'", js)
        self.lines += re.findall(r"const bring = .*?;", js, re.S) and joined(re.search(r"const bring = (.*?);\n", js, re.S)[1])


def every_section():
    """[(name, a note for translators, the lines)], a line in each section that has it"""
    data = strip_comments(read('real_garages_data'))
    data = re.sub(r'"\s*\.\.\s*TIPSTER\s*\.\.\s*"', re.search(r'TIPSTER = "(\w+)"', data)[1], data)
    lots = fields(data, 'blurb', 'told', 'entrance_note', 'spaces_text')
    out = [('phone app', 'The app on the phone.', Page().lines + categories() + sorted(set(re.findall(r'label = "([^"]+)"', data)))
            + [x for x in joined(between(strip_comments(read('real_garages_core')), 'Core.SIZES', '}'))])]
    rest, rafi = [], []
    call = r'(?<![\w.])(?:T|Lang\.t|Lang\.name)\('
    for p in sorted([*LIB.glob('*.luau'), *(ROOT / 'mod/scripts').glob('*.luau')]):
        if p.stem in ('real_garages_lang', 'real_garages_marv', 'real_garages_messages') or p.stem.startswith('real_garages_lang_'):
            continue
        shop = p.stem.startswith(SHOP) or p.stem == 'real_garages_garage'
        text = strip_comments(p.read_text(encoding='utf-8'))
        (rafi if shop else rest).extend(asked(text, call))
        if p.stem in ('real_garages_session', 'real_garages_live'):
            rest += [x for m in re.finditer(r'\bclosed = ', text) for x in joined(re.split(r'\n', text[m.end():], maxsplit=1)[0])]
    extra(rest, rafi)
    out.append(('calls and notices', 'What the app and the game\'s notices say. The notices (*) show about 40 letters.', rest))
    out.append(('lots', 'The listings.', lots + re.findall(r'"((?:Slip|Stand|Pad|Helipad|Space)[^"]*)"', between(data, 'lots = {', '\n\t},'))))
    messages = strip_comments(read('real_garages_messages'))
    out.append(('Marv, business', 'Marv Tolliver, a lawyer who bends the rules: dry, quick, polite to the client. A preview is a notice too (*).',
                fields(messages, 'preview', 'text') + [plain(x) for x in re.findall(r'\b(?:then|else) (' + STRING + ')', messages) if ' ' in x] + asked(messages, call)))
    texts = re.findall(r'\{\s*"\w+"\s*,\s*(' + STRING + r'(?:\s*\.\.\s*(?:' + STRING + r'))*)', strip_comments(read('real_garages_marvtexts')))
    out.append(('Marv, about what you do', 'His texts about your vehicles. Every {name} has to be there, once or more.', [joined(x)[0] for x in texts] + asked(strip_comments(read('real_garages_marv')), call)))
    lines = strip_comments(read(SHOP + 'lines'))
    out.append(('Rafi says', 'Rafi, a mechanic moonlighting behind his supervisor\'s back: short and friendly.',
                [x for x in joined(lines) if re.search(r'[a-z] |\.$', x) and x != 'Rafi: ']))
    about = strip_comments(read(SHOP + 'names'))
    rafi += re.findall(r'"([^"]+)"', between(about, 'Names.ABOUT_MOST', '\n} do'))
    shop = strip_comments(read(SHOP + 'paintshop'))
    rafi += joined(between(shop, 'local PLACES', '}')) + [x for x in joined(between(shop, 'local IN =', '}')) if x]
    rafi += ['Color Layout', 'Brake Calipers']
    rafi += [x for x in joined(between(strip_comments(read(SHOP + 'paint')), 'function Paint.note', '\nend')) if ' ' in x]
    rafi += [plain(m) for m in re.findall(r'(?:PRESET_WARN\w*|Page\.HINT|GROUP|NAME|STUDIO|REST) = (' + STRING + ')', ''.join(strip_comments(p.read_text(encoding='utf-8')) for p in sorted(LIB.glob(SHOP + '*.luau'))))]
    out.append(('Rafi\'s Garage', 'His menu. Room is short: keep it near the length of the English. Titles are shown in capitals.', rafi + ['Select', 'Back', 'Turn', 'Zoom', 'Rev', 'Look', 'Buy', 'Hold to exit']))
    out.append(('names of parts and pages', 'At the end of a name the game adds a number or a side by itself.', names() + SIDES))
    return out


def sections():
    """the same, each line once, in the first section it belongs to"""
    seen, clean = set(), []
    for title, note, lines in every_section():
        mine = []
        for x in lines:
            if x and x not in seen and re.search(r'[A-Za-z]{2}', re.sub(r'\{\w+\}', '', x)):
                seen.add(x)
                mine.append(x)
        clean.append((title, note, mine))
    return clean


def categories():
    return sorted(set(re.findall(r'\{ "[^"]+", "[^"]+", "([^"]+)" \}', read('real_garages_models')))) + ['Unknown']


def extra(rest, rafi):
    """texts that reach the player through a variable"""
    rest += [n for n in joined(between(read('real_garages_app'), 'local SPEND_KINDS', ' } }')) if n[0].isupper()]
    rest += [plain(x) for x in re.findall(r'return say\((' + STRING + r')\)', read('real_garages_core'))]
    rest += [plain(x) for x in re.findall(r'\] = ("Sunshine doesn\'t register[^"]*")', read('real_garages_data'))]
    rest += [plain(x) for x in re.findall(r'custom = ("Marv: [^"]*")', read('real_garages_data'))]
    rafi += ['Livery & Stickers', 'Custom Plate'] + [x for x in joined(between(strip_comments(read(SHOP + 'menu')), 'local PRESET_WARN =', '\n\n'))]
    rafi += ["Rafi's Garage can't show its menu. Update VISE and restart."]  # the Linux version's own line, which takes its words from ours
    rest += ["VISE couldn't read them, load the save again", 'Scuba gear', "The phone app isn't running. See real_garages_phone.log."]


# ---- the language files -----------------------------------------------------------------------------------------

def language_file(code):
    return ROOT / f'languages/{code}.txt'


def load(path):
    """English -> translation, from a language file; and what's wrong with its layout"""
    out, bad, english = {}, [], None
    for n, line in enumerate(path.read_text(encoding='utf-8-sig').splitlines(), 1):
        if not line.strip() or line.startswith('#'):
            continue
        if line.startswith('='):
            if english is None:
                bad.append(f'line {n}: a translation without its English line above')
                continue
            if english in out:
                bad.append(f'line {n}: "{english[:50]}" is there twice')
            out[english], english = line[1:].strip(), None
        else:
            if english is not None:
                bad.append(f'line {n}: "{english[:50]}" has no line with = under it')
            english = line.strip()
    if english is not None:
        bad.append(f'the last line, "{english[:50]}", has no line with = under it')
    return out, bad


def dump(code, head, words):
    out = list(head)
    for title, note, lines in sections():
        out += ['', '# ' + '=' * 110, f'# {title}', f'# {note}', '']
        for x in lines:
            out += [x.strip(), '= ' + words.get(x.strip(), ''), '']
    language_file(code).parent.mkdir(exist_ok=True)
    language_file(code).write_text('\n'.join(out).rstrip() + '\n', encoding='utf-8', newline='\n')


def holes(x):
    return re.findall(r'\{\w+\}', x)


def notices():
    """the lines the game's notices show: (translator's limit) about 40 letters, the vehicle's or lot's name not counted"""
    out = set()
    for title, _, lines in sections():
        if title == 'Marv, business':
            out |= {x for x in fields(strip_comments(read('real_garages_messages')), 'preview')}
    js = PAGE.read_text(encoding='utf-8')
    for m in re.finditer(r"act\('ssr\.\w+', \[[^\n]*", js):
        found = re.findall(r"t\(('(?:[^'\\]|\\.)*')", m[0])
        if found:
            out.add(plain(found[-1]))
    for name in ('delivery', 'mail', 'lots', 'parked', 'out', 'gear', 'screen', 'session', 'move', 'books'):
        text = strip_comments(read('real_garages_' + name))
        for m in re.finditer(r'(?:[Nn]otice|company|drop_delivery)\w*\(', text):
            out |= {x for x in asked(first_argument(text, m.end()) + ')', r'(?<![\w.])T\(')}
    return out


def check(code, words):
    """(errors, notes) for one language"""
    wrong, notes = [], []
    lines = {x.strip(): title for title, _, ls in sections() for x in ls}
    short = notices()
    for x in lines:
        if not words.get(x):
            notes.append(f'not translated: {x[:90]}')
    for x, w in words.items():
        if x not in lines:
            notes.append(f'no longer in the mod: {x[:90]}')
            continue
        if not w:
            continue
        if set(holes(x)) != set(holes(w)):
            wrong.append(f'the {{names}} differ: {x[:80]} -> {w[:80]}')
        if re.search(r'[<>]|\{(?!\w+\})', w):
            wrong.append(f'< > or a stray brace: {w[:80]}')
        bare = len(re.sub(r'\{\w+\}', '', w))
        if x in short and bare > max(40, len(re.sub(r'\{\w+\}', '', x))):
            wrong.append(f'{bare} letters, a notice shows 40: {w}')
        elif lines[x] in ("Rafi's Garage", 'names of parts and pages', 'Rafi says') and len(w) > max(len(x) * 1.6, len(x) + 14):
            notes.append(f'long for his menu, {len(w)} letters for {len(x)}: {w}')
    return wrong, notes


def written(code, words):
    """what the mod loads: (path, text)"""
    page = {x.strip() for x in Page().lines} | set(categories())
    lua = {x.strip(): x for title, _, ls in sections() for x in ls}
    head = f'Generated by tools/gen_lang.py from languages/{code}.txt. Do not edit by hand.'
    q = lambda x: '"' + x.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n') + '"'
    end = lambda x, w: w + (' ' if x.endswith(' ') else '')
    whole = [(lua[x], end(lua[x], w)) for x, w in words.items() if w and x in lua]
    out = f'-- Real Garages VI: {head}\nreturn {{\n' + ''.join(f'\t[{q(x)}] = {q(w)},\n' for x, w in whole) + '}\n'
    js = {x: PAGE_TYPE.get(code, str)(w) for x, w in words.items() if w and x in page}
    flat = json.dumps(js, ensure_ascii=False, indent=1)
    return [(LIB / f'real_garages_lang_{code}.luau', out), (PAGE.parent / f'lang/{code}.json', flat + '\n'),
            (PAGE.parent / f'lang/{code}.js', f'// {head}\nWORDS.{code} = {flat};\n')]


def french(w):
    """on the page, French punctuation stays with its word"""
    return re.sub(r' (?=[?!:;»%])', '\u00a0', w).replace('« ', '«\u00a0')


PAGE_TYPE = {'fr': french}
MOST_LETTERS = 900  # VISE takes 1,024 for all mods together


def letters(all_words):
    """(path, text): what real_garages_shop_draw asks VISE for before the menu opens. Asked for a page at a time, VISE makes its picture of
    them again for each, and after a few of those the game can go on showing an old one: sliced characters (docs/design/languages.md)"""
    lines = {x.strip() for title, _, ls in every_section() if title in ('Rafi says', "Rafi's Garage", 'names of parts and pages') for x in ls}
    lines |= {plain(x) for x in re.findall(r'return say\((' + STRING + r')\)', read('real_garages_core'))}  # Sunshine's answers, shown there
    lines |= {x.strip() for x in categories() + asked(strip_comments(read('real_garages_game') + read('real_garages_books')), r'(?<![\w.])(?:T|Lang\.t)\(')}
    # names that stay English have a few too ("Crème Brûlée")
    own = {c for p in LIB.glob('real_garages_*.luau') if re.search(r'_(partnames_\d|paints|wraps|models|sizes)$', p.stem)
           for c in strip_comments(p.read_text(encoding='utf-8')) if ord(c) > 0x7F}
    out = '-- Real Garages VI: Generated by tools/gen_lang.py: the letters past plain English in what Rafi\'s menu shows. Do not edit by hand.\nreturn {\n'
    for code, words in all_words.items():
        found = sorted(own | {c for x in lines for c in words.get(x, '') if ord(c) > 0x7F})
        if len(found) > MOST_LETTERS:
            sys.exit(f'{code}: Rafi\'s menu needs {len(found)} letters, VISE takes 1,024 for all mods together')
        out += f'\t{code} = "{"".join(found)}",\n'
    return LIB / 'real_garages_letters.luau', out + '}\n'


def main():
    arg = sys.argv[1] if len(sys.argv) > 1 else ''
    if arg == '--new':
        code = sys.argv[2]
        if language_file(code).exists():
            sys.exit(f'{language_file(code)} is there already')
        dump(code, HEAD, {})
        return print(f'languages/{code}.txt: every line, to translate. Add "{code}" to Lang.LIST, the entry scripts and the page\'s Settings too.')
    failed = False
    english = PAGE.parent / 'lang/en.json'
    lines = sorted(({x.strip() for x in Page().lines} | set(categories())) - {''})
    text = json.dumps({x: x for x in lines}, ensure_ascii=False, indent=1) + '\n'
    if arg == '--check':
        failed = not english.exists() or english.read_text(encoding='utf-8') != text
        if failed:
            print('en  WRONG: not up to date, run tools/gen_lang.py: en.json')
    elif arg != '--lines':
        english.parent.mkdir(exist_ok=True)
        english.write_text(text, encoding='utf-8', newline='\n')
    every = {}
    for path in sorted((ROOT / 'languages').glob('*.txt')):
        code = path.stem
        words, bad = load(path)
        if arg == '--add':
            head = []
            for line in path.read_text(encoding='utf-8-sig').splitlines():
                if not line.startswith('#'):
                    break
                head.append(line)
            dump(code, head, words)
            words, bad = load(path)
        every[code] = words
        wrong, notes = check(code, words)
        wrong = bad + wrong
        stale = [p.name for p, text in written(code, words) if not p.exists() or p.read_text(encoding='utf-8') != text]
        if arg == '--lines':
            stale = []
            for x in notes:
                print(f'{code}  note: {x}')
        elif arg != '--check':
            for p, text in written(code, words):
                p.parent.mkdir(exist_ok=True)
                p.write_text(text, encoding='utf-8', newline='\n')
            for x in notes:
                print(f'{code}  note: {x}')
        if stale and arg == '--check':
            wrong.append(f'not up to date, run tools/gen_lang.py: {", ".join(stale)}')
        for x in wrong:
            print(f'{code}  WRONG: {x}')
        failed = failed or bool(wrong)
        left = sum(1 for x in notes if x.startswith('not translated'))
        print(f'{code}: {sum(1 for w in words.values() if w)} lines translated, {left} still in English, {len(wrong)} wrong')
    path, text = letters(every)
    if arg == '--check':
        if not path.exists() or path.read_text(encoding='utf-8') != text:
            print(f'WRONG: not up to date, run tools/gen_lang.py: {path.name}')
            failed = True
    elif arg != '--lines':
        path.write_text(text, encoding='utf-8', newline='\n')
    sys.exit(1 if failed else 0)


HEAD = [
    '# Real Garages VI in another language. The English line, and under it "= " and the translation. Change only the lines with =.',
    '# {car}, {lot}, {n} and the like are filled in by the game: keep each one, wherever it fits in your sentence.',
    '# Nothing after the = leaves that line in English. Names of places, makers and people stay as they are.',
    '# The notices of the game cut a line at about 40 letters, and Rafi\'s menu is narrow: keep those as short as the English.',
    '# How to send in a correction: README.md, "Languages".',
]


if __name__ == '__main__':
    main()
