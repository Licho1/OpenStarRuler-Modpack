"""Turns the log of the scenario "flights" of Bench/combat into a script file for the harness.
python flights2data.py LOG [LOG ...] > data/flights.as"""
import re, sys
out = ['// Real flights, made by flights2data.py. One map per log: all systems and what an enemy sees of nine fleets.',
       'array<array<double>> mapSystems(%d);' % (len(sys.argv) - 1), 'array<array<double>> mapFlights(%d);' % (len(sys.argv) - 1), 'void loadFlights() {']
for n, name in enumerate(sys.argv[1:]):
    systems, rows = [], []
    last = {}
    for l in open(name, encoding='utf-8', errors='replace'):
        m = re.search(r'SYSTEM name=.* pos=(\S+) (\S+) (\S+) radius=(\d+)', l)
        if m:
            systems += m.groups()
        m = re.search(r'\[SC\] F (.*)', l)
        if m:
            v = m[1].split()
            # Every second value is enough
            if float(v[1]) - last.get(v[0], -9) >= 1.9:
                last[v[0]] = float(v[1])
                rows.append(', '.join(v))
    out.append('	{ array<double> d = {%s}; mapSystems[%d] = d; }' % (', '.join(systems), n))
    out.append('	{ array<double> d = {\n%s}; mapFlights[%d] = d; }' % (',\n'.join(rows), n))
print('\n'.join(out + ['}']))
