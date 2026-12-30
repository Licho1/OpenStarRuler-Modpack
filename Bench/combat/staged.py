"""Summary of the staged fights: python staged.py <arm> [<arm> ...]   (reads .cache/combat/<scenario>/<arm>-<n>.txt)
Strength is sqrt(HP*DPS) summed over the fleets of the scenario. "lost" is the largest drop after the first contact,
because fleets repair themselves after the fight. Values: median (smallest..largest)."""
import re, sys, glob, os, statistics as st
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
import clock
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '.cache', 'combat')
order = ['counterattack', 'piecemeal', 'together', 'fortress', 'away', 'calloff', 'blind_piecemeal', 'blind_calloff', 'retreat', 'defend_weak', 'defend_strong', 'defend_second', 'defend_food', 'defend_chain', 'loaded']
def f(a): return '-' if not a else f"{st.median(a):.0f} ({min(a):.0f}..{max(a):.0f})"
print("scenario | arm | runs | AI lost % | human lost % | AI fleets lost | contact s | runs with contact | entry spread s | planet")
for sc in order:
    for arm in sys.argv[1:] or ['base']:
        ai, hu, con, fl, own, spr, n = [], [], [], [], [], [], 0
        for p in glob.glob(os.path.join(root, sc, arm + '-[0-9]*.txt')):
            text = open(p, encoding='utf8', errors='replace').read()
            if not clock.valid(p, text): continue
            m = re.search(r'RESULT (.*)', text)
            if not m: print('  no result:', p); continue
            r = dict(x.split('=') for x in m.group(1).split()); n += 1
            if r["aiStart"] == "0": print("  not measured, the computer was too busy:", p); n -= 1; continue
            if sc.startswith('defend') and r['planet'] == '-': print('  the AI had no planet to defend:', p); n -= 1; continue
            low_ai, low_hu, seen = int(r['aiLeft']), int(r['humanLeft']), False
            for line in text.splitlines():
                seen = seen or ' CONTACT ' in line
                m = re.search(r'STATE ai=(\d+) .* human=(\d+) .* guards=(\d+)', line)
                if m and seen: low_ai, low_hu = min(low_ai, int(m[1])), min(low_hu, int(m[2]) + int(m[3]))
            if int(r['contact']) < 0: low_ai, low_hu = int(r['aiStart']), int(r['humanStart'])
            ai.append(100 * (1 - min(1, low_ai / int(r['aiStart']))))
            # In retreat the human strength is the one after the reinforcement
            if sc not in ('retreat', 'calloff', 'blind_calloff'): hu.append(100 * (1 - min(1, low_hu / max(1, int(r['humanStart'])))))
            a, b = map(int, r['aiAlive'].split('/')); fl.append(b - a)
            con.append(int(r['contact'])); spr.append(int(r.get('spread', -1))); own.append(r['planet'])
        if n:
            c = [x for x in con if x >= 0]
            print(f"{sc} | {arm} | {n} | {f(ai)} | {f(hu)} | {f(fl)} | {f(c)} | {len(c)}/{n} | {f([x for x in spr if x >= 0])} | {', '.join(f'{k} {own.count(k)}' for k in sorted(set(own)))}")
