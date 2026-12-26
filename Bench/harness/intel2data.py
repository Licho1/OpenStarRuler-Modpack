"""Makes data/military.as from [INTEL] lines of natural games: python intel2data.py <log files...>
A row is what one AI knows about a neighbour at one moment, and the real strength of its fleets."""
import re, sys, os

rows = []
for path in sys.argv[1:]:
    for line in open(path, encoding='utf8', errors='replace'):
        m = re.match(r'\d+:(\d+):\d+ .*INTEL (.*)', line)
        if not m or int(m[1]) < 15: continue
        r = {k: v for k, v in (x.split('=') for x in m[2].split())}; r.pop('n')
        r = {k: int(float(v)) for k, v in r.items()}
        if r['real'] <= 0 or r['own'] <= 0 or r['shared'] + r['border'] == 0: continue
        rows.append([r['p6000'], r['k600'], r['points'], r['icon'], r['own'], r['ownTotal'], r['ownPoints'], r['ownIcon'], r['total'], r['real'], r['p600']])
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'data', 'military.as'), 'w', newline='\n') as f:
    f.write('// What AI empires knew about their neighbours in real games, made by intel2data.py\n'
            '// known fleets, seen in the last 10 minutes, their points, their icon, own fleets, own total, own points, own icon, their real total, their real fleets, known fleets of the last 10 minutes with all supports\n')
    f.write('array<array<double>> military = {\n' + ',\n'.join('\t{' + ', '.join(map(str, r)) + '}' for r in rows) + '\n};\n')
print(len(rows), 'rows')
