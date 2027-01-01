"""Runs the scripts offline in a pretend game (world.luau) and compares versions of them.

  python tests/sim/run.py LUAU                      the scripts here: any error, and how much of them ran
  python tests/sim/run.py LUAU --against COMMIT     the same sessions on COMMIT's scripts too: every game call, log line and
                                                    save must be the same, in the same order
  python tests/sim/run.py LUAU --update-from COMMIT  sessions that start on COMMIT's scripts and update to these
  python tests/sim/run.py LUAU --lang fr            the game in that language: no errors, Rafi's menu fits, and the saves and
                                                    payments are the same as in English; lists the texts it has no words for
  --seeds N (default 12), --ticks N (default 1200)   how many sessions, and how long

LUAU is the luau program (github.com/luau-lang/luau releases). Sessions run side by side. It proves nothing about the
real game: only that nothing errors and that a refactor changed nothing.
"""
import argparse
import hashlib
import os
import pathlib
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = pathlib.Path(__file__).resolve().parents[2]
# VISE stops a script past 120,000 steps in one callback, and Luau's pattern matching counts at least one for every character
# it tries: SCANNED counts those characters (the loops and calls aren't counted here)
ORDERED = '''local SCANNED = 0
local LIB = string
local string: any = table.clone(LIB)
string.gsub = function(s: any, ...: any): any SCANNED += #tostring(s) + 1; return LIB.gsub(s, ...) end
string.match = function(s: any, ...: any): any SCANNED += #tostring(s) + 1; return LIB.match(s, ...) end
string.gmatch = function(s: any, ...: any): any SCANNED += #tostring(s) + 1; return LIB.gmatch(s, ...) end
string.find = function(s: any, p: any, at: any, plain: any): any
	if not plain then SCANNED += #tostring(s) + 1 end
	return LIB.find(s, p, at, plain)
end
local function before(a: any, b: any): boolean
	if type(a) ~= type(b) then return type(a) == "number" end
	return a < b
end
local function ORDERED(t: any, a: any, b: any): any
	if t == next then t = a end
	if type(t) ~= "table" or getmetatable(t) then return t, a, b end
	local keys, i = {}, 0
	for k in t do table.insert(keys, k) end
	if #keys ~= #t then table.sort(keys, before) end
	return function(): any
		i += 1
		while keys[i] ~= nil and t[keys[i]] == nil do i += 1 end
		return keys[i], t[keys[i]]
	end
end
'''
ENTRIES = ('real_garages', 'real_garages_garage')


def sources(commit):
    """name -> text, from the working folder or from a commit"""
    out = {}
    if commit is None:
        for p in [*(ROOT / 'mod/scripts').glob('*.luau'), *(ROOT / 'mod/scripts/lib').glob('*.luau')]:
            out[p.stem] = p.read_text(encoding='utf-8')
    else:
        names = subprocess.run(['git', 'ls-tree', '-r', '--name-only', commit, 'mod/scripts'], cwd=ROOT, capture_output=True,
                               text=True, check=True).stdout.split()
        for n in names:
            if re.fullmatch(r'mod/scripts/(lib/)?[a-z0-9_]+\.luau', n):
                out[pathlib.PurePosixPath(n).stem] = subprocess.run(['git', 'show', f'{commit}:{n}'], cwd=ROOT,
                                                                    capture_output=True, check=True).stdout.decode('utf-8')
    out['real_garages_dev'] = ('return { tools = { mark = true, near = true, hide = true, slots = true, bay = true, messages = true, '
                               'driver = true } }')
    return out


def ordered(text):
    """Luau walks a table's names in an order that depends on when memory was last cleaned up: sorted here instead"""
    return re.sub(r'\bfor ([^=\n]*?) in (.+?) do\b', r'for \1 in ORDERED(\2) do', text)


LANGS = {'en': 0x08659ED8, 'fr': 0xAA176149, 'es': 0xC15B10C4, 'zh': 0xFD3F6CF4}


def bundle(src, seed, ticks, path, before=None, lang='en'):
    """one file: each script and module as a function, then the world. Returns the first line of each part."""
    parts, at, line = [], {}, 1

    def add(text):
        nonlocal line
        parts.append(text)
        line += text.count('\n')

    add(f'local SEED, TICKS, LANG = {seed}, {ticks}, {LANGS[lang]}\nlocal MODULES: any, SCRIPTS: any = {{}}, {{}}\n' + ORDERED)
    for name, text in sorted(src.items()):
        if name == 'real_garages_phone':
            continue
        table = 'SCRIPTS' if name in ENTRIES else 'MODULES'
        add(f'{table}["{name}"] = function(vise: any, require: any): any\n')
        at[name] = (line, text.count('\n') + 1)
        add(re.sub(r'^(\s*)export type', r'\1type', ordered(text), flags=re.M).rstrip('\n') + '\nend\n')
    if before:
        add('local OLD_MODULES: any, OLD_SCRIPTS: any = {}, {}\n')
        for name, text in sorted(before.items()):
            if name != 'real_garages_phone':
                table = 'OLD_SCRIPTS' if name in ENTRIES else 'OLD_MODULES'
                add(f'{table}["{name}"] = function(vise: any, require: any): any\n'
                    + re.sub(r'^(\s*)export type', r'\1type', ordered(text), flags=re.M).rstrip('\n') + '\nend\n')
    else:
        add('local OLD_MODULES: any, OLD_SCRIPTS: any = nil, nil\n')
    add('local OLD_LEDGER = (function(): any\n' + ordered((ROOT / 'tests/old_ledger.luau').read_text(encoding='utf-8')) + 'end)()\n')
    # types can't leave a function: the bundle runs without them
    whole = ''.join(parts)
    at['world'] = (line, 0)
    path.write_text(whole + ordered((ROOT / 'tests/sim/world.luau').read_text(encoding='utf-8')), encoding='utf-8')
    return at


def session(luau, path, coverage):
    cwd = path.parent / path.stem
    cwd.mkdir(exist_ok=True)
    args = [luau] + (['--coverage'] if coverage else []) + [str(path)]
    r = subprocess.run(args, cwd=cwd, capture_output=True, text=True, encoding='utf-8', errors='replace')
    # an error names a line of the bundle, which moves between versions
    lines = []
    for x in (r.stdout + r.stderr).split('\n'):
        if x.startswith('Coverage dump written'):
            continue
        if '.luau:' in x:
            x = re.sub(r'[^\s"=]*[\\/](?:new|old)\d+\.luau:(\d+)', r'line \1' if coverage else 'line', x)
        lines.append(x)
    return '\n'.join(lines), cwd / 'coverage.out'


def kept(trace):
    return '\n'.join(x for x in trace.split('\n') if re.match(r'(save|store|unstore) |VISE::_BANK|== ', x))


def without_language(trace):
    """a version from before the languages doesn't ask the game for its own"""
    # the prints between the calls come a little earlier or later then
    lines = [re.sub(r',(?:lang|lang_choice|lang_game)=[^,}]*(?=[,}])', '', x) for x in trace.split('\n')
             if not re.search(r'GET_CURRENT_LANGUAGE|\] language: |^(STATUS|PILE|CARS|LONG|moves:|[A-Z ]+ checked)', x)]
    return re.sub(r'(END seed \d+: )\d+ calls', r'\1 calls', '\n'.join(lines))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('luau')
    ap.add_argument('--against')
    ap.add_argument('--update-from', help='each session starts on this commit\'s scripts, then updates to the ones here: '
                    'every vehicle, its look and its receipt must come over')
    ap.add_argument('--lang', choices=['fr', 'es', 'zh'])
    ap.add_argument('--seeds', type=int, default=12)
    ap.add_argument('--ticks', type=int, default=1200)
    ap.add_argument('--keep', help='folder for the traces (default: a temporary one, deleted)')
    ap.add_argument('--missed', action='store_true', help='list the lines no session reached')
    a = ap.parse_args()
    luau = str(pathlib.Path(a.luau).resolve())
    tmp = None if a.keep else tempfile.TemporaryDirectory(prefix='rgvi-sim-')
    work = pathlib.Path(a.keep or tmp.name).resolve()
    work.mkdir(parents=True, exist_ok=True)
    new = sources(None)
    old = sources(a.against) if a.against else new if a.lang else None
    before = sources(a.update_from) if a.update_from else None
    jobs, maps = [], {}
    for seed in range(1, a.seeds + 1):
        for tag, src in (('new', new), ('old', old)):
            if src is not None:
                p = work / f'{tag}{seed}.luau'
                maps[tag, seed] = bundle(src, seed, a.ticks, p, before, a.lang if a.lang and tag == 'new' else 'en')
                jobs.append((tag, seed, p))
    # every session is a program of its own; two cores are left for the rest of the PC
    with ThreadPoolExecutor(max(1, min(12, (os.cpu_count() or 4) - 2))) as pool:
        done = list(pool.map(lambda j: session(luau, j[2], j[0] == 'new'), jobs))
    out = {(t, s): r for (t, s, _), r in zip(jobs, done)}
    bad = 0
    hits = {}
    for seed in range(1, a.seeds + 1):
        text, cov = out['new', seed]
        last = text.rstrip().rsplit('\n', 1)[-1]
        errs = [x for x in text.split('\n') if x.startswith('ERROR ')]
        if not last.startswith('END '):
            bad += 1
            print(f'seed {seed}: stopped early:\n  ' + '\n  '.join(text.rstrip().split('\n')[-6:])[:1500])
        else:
            print(last[4:] + f', trace {hashlib.sha1(text.encode()).hexdigest()[:10]}')
        for x in text.split('\n'):
            if x.startswith('UPDATE '):
                print('  ' + x)
        for e in errs[:8]:
            bad += 1
            print('  ' + e[:900 if 'fullest page' in e else 300])
        if a.keep:
            (work / f'new{seed}.txt').write_text(text, encoding='utf-8')
        if old is not None:
            was = out['old', seed][0]
            if a.keep:
                (work / f'old{seed}.txt').write_text(was, encoding='utf-8')
            same = re.sub(r'\bline \d+(?=: )', 'line', text)
            if a.lang:
                # the words differ, what's kept and paid doesn't
                was, same = kept(was), kept(same)
            elif 'real_garages_language' not in old:
                same, was = without_language(same), without_language(was)
            if was != same:
                bad += 1
                x, y = was.split('\n'), same.split('\n')
                i = next((i for i, (p, q) in enumerate(zip(x, y)) if p != q), min(len(x), len(y)))
                print(f'  NOT THE SAME, from line {i + 1}:')
                for k in range(max(0, i - 3), min(i + 2, max(len(x), len(y)))):
                    print('    was ' + (x[k] if k < len(x) else '(end)')[:200])
                    print('    now ' + (y[k] if k < len(y) else '(end)')[:200])
        if cov.exists():
            for m in re.finditer(r'^DA:(\d+),(\d+)', cov.read_text(), re.M):
                n = int(m[1])
                hits[n] = hits.get(n, 0) + int(m[2])
    if a.lang:
        for x in sorted({x for (t, _), r in out.items() if t == 'new' for x in r[0].split('\n') if x.startswith('MISSED ')}):
            print(x)
        late = {}
        for (t, _), r in out.items():
            for x in re.findall(r'^UNASKED (.*)', r[0], re.M) if t == 'new' else []:
                late.setdefault(x.split(' in ')[0], x)
        if late:
            bad += 1
            print(f"Rafi's menu drew {len(late)} letters it hadn't asked VISE for (tools/gen_lang.py, letters()): " + '; '.join(sorted(late.values())))
    if before:
        # a check that saw nothing to bring over proves nothing
        moved = [re.findall(r'^UPDATE saved.*?: (\d+) vehicle\(s\), (\d+) look\(s\), (\d+) receipt', t, re.M) for (t, _) in out.values()]
        sums = [sum(int(m[0][i]) for m in moved if m) for i in range(3)]
        print('brought over in all: %d vehicles, %d looks, %d receipts' % tuple(sums))
        if not sums[0] or not sums[1]:
            bad += 1
            print('nothing to bring over: these sessions prove nothing')
    ran = total = 0
    lines_of = maps['new', 1]
    for name, (start, count) in lines_of.items():
        if name == 'world' or re.match(r'real_garages_((modelparts|partnames|partcodes)_\d|(fees|models|codes|presets|versions|extras|slots|bodyparts|marvtexts|lang_[a-z]+)$)', name):
            continue
        mine = {n - start + 1: h for n, h in hits.items() if start <= n < start + count}
        ran += sum(1 for h in mine.values() if h)
        total += len(mine)
        if a.missed:
            gone = [n for n, h in sorted(mine.items()) if not h]
            print(f'{name}: {len(mine) - len(gone)} of {len(mine)} lines ran; not: {gone}')
    if total:
        print(f'{ran} of {total} lines of code ran ({100 * ran // total}%)')
    print('FAILED' if bad else ('the same, call for call' if old is not None else 'no errors'))
    sys.exit(1 if bad else 0)


main()
