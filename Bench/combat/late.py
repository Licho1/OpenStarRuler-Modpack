# Tables from the [LATE] lines of late games:  python late.py .cache/combat/late/m52d2-*.txt
# One column per 15 game minutes, medians over all empires of all games. Empires that are gone are left out.
import collections, glob, re, statistics, sys

rows = collections.defaultdict(dict)  # (file, emp, minute) -> values
galaxy = collections.defaultdict(dict)
events = collections.Counter()
KINDS = [('research bought', 'Purchase research:'), ('research, second cost', 'Attempt secondary research:'), ('artifact used', 'Activate artifact'),
	('new fleet ordered', 'Ordering a new fleet'), ('war declared', 'Declar.* war '), ('attack planned', 'PLAN: value'), ('raid planned', 'PLAN RAID'),
	('nothing to develop', 'Develop ran out'), ('capture', 'BATTLE: Capture')]
files = [f for a in sys.argv[1:] for f in glob.glob(a)]
for f in files:
	for l in open(f, encoding='utf8', errors='replace'):
		m = re.search(r'\[LATE\] t=(\d+) (\w+)(.*)', l)
		if m:
			minute = round(int(m[1]) / 60)
			v = dict(p.split('=', 1) for p in m[3].split() if '=' in p)
			if m[2] == 'MAP':
				galaxy[f, minute] = v
				continue
			row = rows[f, v.pop('emp'), minute]
			for k, x in v.items():
				row[m[2] + '.' + k] = x
			continue
		m = re.match(r'\s*(\d+):(\d+):(\d+) \[(\d+): .*? AI\]', l)
		if m:
			for name, text in KINDS:
				if re.search(text, l):
					events[name, (int(m[1]) * 60 + int(m[2])) // 15 * 15] += 1

def num(x):
	return float(x.split('/')[0])

last = max((k[2] for k in rows), default=0)
marks = [m for m in range(15, last + 1, 15)] + ([last] if last % 15 > 5 else [])
def table(title, source, keys):
	print('\n' + title + '\n' + ' ' * 22 + ''.join('%9d' % m for m in marks))
	for k in keys:
		line = ''
		for m in marks:
			vals = [num(v[k]) for key, v in source.items() if key[-1] == m and k in v and (source is galaxy or num(v.get('ECO.planets', '0')) > 0)]
			line += '%9.0f' % statistics.median(vals) if vals else '%9s' % '-'
		print('%-22s' % k + line)

print(len(files), 'games')
table('Galaxy', galaxy, ['freesys', 'systems', 'freeplanets', 'freeart'])
keys = collections.OrderedDict()
for v in rows.values():
	for k in v:
		if k not in ('ECO.wars', 'MIL.sizes'):
			keys[k] = 1
for part, title in (('ECO', 'Economy'), ('TECH', 'Research'), ('PLN', 'Planets'), ('MIL', 'Military'), ('BLD', 'Buildings (only empires that have them)')):
	table(title, rows, [k for k in keys if k.startswith(part + '.')])
print('\nShare of empires at war')
print(' ' * 22 + ''.join('%8.0f%%' % (100 * statistics.mean([v.get('ECO.wars', '-') != '-' for k, v in rows.items() if k[2] == m] or [0])) for m in marks))
print('\nEvents per empire in the 15 minutes that start at')
starts = list(range(0, last + 1, 15))
empires = max(len({k[:2] for k in rows}), 1)
print(' ' * 22 + ''.join('%9d' % s for s in starts))
for name, _ in KINDS:
	print('%-22s' % name + ''.join('%9.1f' % (events[name, s] / empires) for s in starts))
