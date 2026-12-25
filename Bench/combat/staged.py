"""Summary of the staged fights: python staged.py <arm> [<arm> ...]   (reads .cache/combat/<scenario>/<arm>-<n>.txt)
Strength is sqrt(HP*DPS) summed over the fleets of the scenario. Values: median (smallest..largest)."""
import re, sys, glob, os, statistics as st
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '.cache', 'combat')
order = ['counterattack', 'piecemeal', 'together', 'fortress', 'retreat', 'defend_weak', 'defend_strong']
def f(a): return '-' if not a else f"{st.median(a):.0f} ({min(a):.0f}..{max(a):.0f})"
print("scenario | arm | runs | AI lost % | human lost % | AI fleets lost | contact s | runs with contact | planet")
for sc in order:
    for arm in sys.argv[1:] or ['base']:
        ai, hu, con, fl, own, n = [], [], [], [], [], 0
        for p in glob.glob(os.path.join(root, sc, arm + '-[0-9]*.txt')):
            m = re.search(r'RESULT (.*)', open(p, encoding='utf8', errors='replace').read())
            if not m: print('  no result:', p); continue
            r = dict(x.split('=') for x in m.group(1).split()); n += 1
            ai.append(100 * (1 - min(1, int(r['aiLeft']) / int(r['aiStart']))))
            if int(r['humanStart']): hu.append(100 * (1 - min(1, int(r['humanLeft']) / int(r['humanStart']))))
            a, b = map(int, r['aiAlive'].split('/')); fl.append(b - a)
            con.append(int(r['contact'])); own.append(r['planet'])
        if n:
            c = [x for x in con if x >= 0]
            print(f"{sc} | {arm} | {n} | {f(ai)} | {f(hu)} | {f(fl)} | {f(c)} | {len(c)}/{n} | {', '.join(f'{k} {own.count(k)}' for k in sorted(set(own)))}")
