"""Reads the [CB] lines of combat bench games and prints how the AI empires fight.
Usage: python analyze.py <folder or files...>

An attack = one empire enters a system with planets of an enemy and without own planets. It lasts until no fleet of
that empire was in the system for 60 seconds. Strength is sqrt(HP*DPS), so fleets can be added."""
import re, sys, glob, os, statistics as st
from collections import defaultdict
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
import clock

GAP = 60

def parse(path):
    for line in open(path, encoding='utf8', errors='replace'):
        m = re.search(r'\[CB\] (.*)', line)
        if not m: continue
        toks = m.group(1).split()
        e = {'what': next(x for x in toks if '=' not in x)}
        for x in toks:
            if '=' in x:
                k, v = x.split('=', 1)
                try: e[k] = int(v)
                except ValueError: e[k] = v
        yield e

def med(a): return round(st.median(a), 2) if a else None
def pct(a, f): return f"{100 * sum(map(f, a)) / len(a):.0f}%" if a else '-'

def quant(name, a, d=2):
    if not a: print(f"  {name}: none"); return
    q = sorted(a); g = lambda p: round(q[min(len(q) - 1, int(p * len(q)))], d)
    print(f"  {name}: n={len(a)} p10={g(.1)} median={g(.5)} p90={g(.9)}")

files = []
for a in sys.argv[1:] or ['.']:
    files += sorted(glob.glob(os.path.join(a, '*.txt'))) if os.path.isdir(a) else [a]
files = [f for f in files if clock.valid(f, open(f, encoding='utf8', errors='replace').read())]

attacks, sieges, lost, mins, planets, leaves = [], [], [], [], [], []
for f in files:
    open_a, open_s = {}, {}
    for e in parse(f):
        e['game'] = os.path.basename(f); w = e['what']; key = (e.get('emp'), e.get('sys'))
        if w == 'ENTER':
            a = open_a.get(key)
            if a and a['present'] == 0 and e['t'] - a['last'] > GAP: a = None; open_a.pop(key)
            if a is None and e['side'] == 'enemy':
                a = open_a[key] = dict(game=e['game'], t=e['t'], emp=e['emp'], sys=e['sys'], arr=[], present=0, last=e['t'], lost=0, lostN=0,
                                       left=0, planets=0, foe=e['ef'] + e['ep'] + e['eo'], ef=e['ef'], ep=e['ep'], eo=e['eo'])
                attacks.append(a)
            if a: a['arr'].append((e['t'] - a['t'], e['str'], e['ship'], e['sup'])); a['present'] += 1; a['last'] = e['t']
            s = open_s.get(key)
            if s and s['resp'] is None: s['resp'] = e['t'] - s['t']; s['respStr'] = e['own']
        elif w in ('LEAVE', 'LOST'):
            a = open_a.get(key)
            if a:
                a['present'] = max(0, a['present'] - 1); a['last'] = e['t']
                if w == 'LOST': a['lost'] += e['max']; a['lostN'] += 1
            (lost if w == 'LOST' else leaves).append(e)
        elif w == 'SIEGE':
            s = open_s[key] = dict(game=e['game'], t=e['t'], emp=e['emp'], sys=e['sys'], own=e['own'], ownN=e['ownN'], ef=e['ef'], resp=0 if e['ownN'] else None,
                                   respStr=e['own'], end=None, planets=0)
            sieges.append(s)
        elif w == 'CLEAR':
            s = open_s.pop(key, None)
            if s: s['end'] = e['t'] - s['t']
        elif w == 'PLANET':
            planets.append(e)
            for (emp, sy), a in open_a.items():
                if sy == e['sys'] and emp == e['to']: a['planets'] += 1
            for (emp, sy), s in open_s.items():
                if sy == e['sys'] and emp == e['from']: s['planets'] += 1
        elif w == 'MIN': mins.append(e)

print(f"games: {len(files)}")
print("\nATTACKS (entered an enemy system)")
real = [a for a in attacks if a['foe'] > 0]
print(f"  attacks: {len(attacks)}, against armed systems: {len(real)}")
for a in attacks:
    ids = {}
    for off, s, ship, sup in a['arr']: ids.setdefault(ship, (off, s))
    a['first'] = {k: v for k, v in ids.items()}
    tot = sum(v[1] for v in ids.values())
    a['n'] = len(ids); a['tot'] = tot
    a['spread'] = max(v[0] for v in ids.values())
    a['s0'] = sum(v[1] for v in ids.values() if v[0] <= 5)
    a['s30'] = sum(v[1] for v in ids.values() if v[0] <= 30)
multi = [a for a in attacks if a['n'] > 1]
quant("fleets per attack", [a['n'] for a in attacks])
quant("arrival spread of attacks with 2+ fleets, seconds", [a['spread'] for a in multi])
quant("part of the strength there after 5 s", [a['s0'] / a['tot'] for a in multi if a['tot']])
quant("part of the strength there after 30 s", [a['s30'] / a['tot'] for a in multi if a['tot']])
quant("own/enemy strength at first contact", [a['s0'] / a['foe'] for a in real])
quant("own/enemy strength, all fleets", [a['tot'] / a['foe'] for a in real])
print("  first contact weaker than the enemy:", pct(real, lambda a: a['s0'] < a['foe']))
print("  attacks that lost a flagship:", pct(attacks, lambda a: a['lostN'] > 0), " that took a planet:", pct(attacks, lambda a: a['planets'] > 0))
print("  strength lost in attacks:", sum(a['lost'] for a in attacks), " flagships lost:", sum(a['lostN'] for a in attacks), " planets taken:", sum(a['planets'] for a in attacks))

print("\nDEFENCE (own system contested)")
print(f"  sieges: {len(sieges)}")
print("  nobody at home at the start:", pct(sieges, lambda s: s['ownN'] == 0))
away = [s for s in sieges if s['ownN'] == 0]
quant("seconds until the first own fleet came", [s['resp'] for s in away if s['resp'] is not None], 0)
print("  no fleet came at all:", pct(away, lambda s: s['resp'] is None))
quant("own/enemy fleet strength when the first fleet came", [s['respStr'] / s['ef'] for s in away if s['resp'] is not None and s['ef'] > 0])
quant("siege length, seconds", [s['end'] for s in sieges if s['end'] is not None], 0)
print("  planets lost during sieges:", sum(s['planets'] for s in sieges))

print("\nFLAGSHIPS LOST")
major = [e for e in lost if e['ef'] + e['ep'] + e['eo'] > 0]
print(f"  all: {len(lost)}, near enemy empires: {len(major)}, near creeps only: {sum(1 for e in lost if e not in major and e['cr'] > 0)}, nothing hostile seen: {sum(1 for e in lost if e['ef'] + e['ep'] + e['eo'] + e['cr'] == 0)}")
by = defaultdict(int)
for e in major: by[e['side']] += 1
print("  place:", dict(by))
print("  alone (no other own fleet there):", pct(major, lambda e: e['ownN'] == 0))
quant("enemy strength there / max strength of the lost fleet", [(e['ef'] + e['ep'] + e['eo']) / e['max'] for e in major if e['max']])
ret = [e for e in leaves if e['str'] < 0.6 * e['max'] and e['ef'] + e['ep'] + e['eo'] > 0]
print(f"  damaged fleets that left an enemy (retreats): {len(ret)}")

print("\nFLEETS BY TIME (median per empire)")
for lo, hi in ((10, 15), (15, 20), (20, 30), (30, 40), (40, 46)):
    m = [e for e in mins if lo * 60 <= e['t'] < hi * 60 and e['planets'] > 0]
    if not m: continue
    war = [e for e in m if e['wars'] != '-']
    big = []
    for e in m:
        w = defaultdict(int)
        for x in str(e['where']).split(','):
            if ':' in x: k, v = x.split(':'); w[k] += int(v)
        if e['str'] > 0 and e['fleets'] > 1: big.append(max(w.values()) / e['str'])
    print(f"  min {lo}-{hi}: fleets {med([e['fleets'] for e in m])}, idle {pct(m, lambda e: 0) if 0 else med([e['idle'] / max(1, e['fleets']) for e in m])}, "
          f"str {med([e['str'] for e in m])}, health {med([e['str'] / max(1, e['max']) for e in m])}, at war {pct(m, lambda e: e['wars'] != '-')}, "
          f"idle at war {med([e['idle'] / max(1, e['fleets']) for e in war])}, share of strength in one system {med(big)}")
