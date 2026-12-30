# New against old AI empires in the same long games:  python mixed.py .cache/combat/late/A .cache/combat/late/B
# In the games A-* the empires 1, 3 and 5 use the old code, in the games B-* the empires 2 and 4. Every game prints new / old.
import collections, glob, os, re, statistics as st, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
import clock

MARKS = (25, 45, 60, 75, 90, 105)
KEYS = {'planets': 'planets', 'str': 'fleet strength', 'fleets': 'fleets', 'size': 'size of the flagships', 'total': 'income', 'rem': 'money left',
	'outposts': 'outposts', 'platforms': 'armed stations', 'guardedplanets': 'valuable planets with a defence'}
EVENTS = {'attacks': 'Organizing an attack', 'fleets called back': 'RECALL: come',
	'defences ordered': 'DEFENCE ordered', 'given up': 'DEFENCE given up', 'lost': 'DEFENCE lost'}
means = collections.defaultdict(list)

for parity, prefix in enumerate(sys.argv[1:3]):
	for name in sorted(glob.glob(prefix + '-*.txt')):
		text = open(name, encoding='utf8', errors='replace').read()
		if not clock.valid(name, text):
			continue
		rows = collections.defaultdict(dict)
		for t, emp, rest in re.findall(r'\[LATE\] t=(\d+) (?:ECO|MIL|DEF) emp=(\d+) (.*)', text):
			for k, v in re.findall(r'(\S+)=(-?\d+)(?!\S)', rest):
				rows[round(int(t) / 60), int(emp)][k] = float(v)
		last = max(m for m, _ in rows)
		empires = sorted({e for _, e in rows})
		def mean(minute, key, new):
			return st.mean(rows[min(minute, last), e].get(key, 0) for e in empires if (e % 2 != parity) == new)
		line = []
		for m in MARKS:
			for k in KEYS:
				means[m, k].append((mean(m, k, True), mean(m, k, False)))
			line.append('%d: %.0f / %.0f planets, %.0fk / %.0fk' % (m, *means[m, 'planets'][-1], *(v / 1000 for v in means[m, 'str'][-1])))
		print(os.path.basename(name), ' | '.join(line))
		counts = collections.Counter()
		for number, message in re.findall(r'\[\d: Empire (\d+) AI[^\]]*\](.*)', text):
			for k, start in EVENTS.items():
				if start in message:
					counts[k, (int(number) - 1) % 2 != parity] += 1
		#A fleet is lost when it is missing in the later lists of all fleets. The log line 'lost fleet' also means that a fleet goes to another battle
		seen = {}
		for t, rest in re.findall(r'\[LATE\] t=(\d+) FLT (.*)', text):
			fleet = dict(re.findall(r'(\S+)=(\S+)', rest))
			seen[fleet['id']] = int(t), int(fleet['emp'])
		end = max((t for t, _ in seen.values()), default=0)
		for t, e in seen.values():
			if t < end - 10:
				counts['fleets lost', e % 2 != parity] += 1
		n = [sum((e % 2 != parity) == new for e in empires) for new in (False, True)]
		print('   per empire: ' + ', '.join('%s %.1f / %.1f' % (k, counts[k, True] / n[1], counts[k, False] / n[0]) for k in ('attacks', 'fleets lost', 'fleets called back', 'defences ordered', 'given up', 'lost')))

print('\nMean of all games, new / old, and in how many games the new empires have more')
for m in MARKS:
	print('minute %3d  ' % m + ', '.join('%s %s / %s (%d of %d)' % (label, *(('%.1f' if v < 100 else '%.0f') % v for v in (st.mean(a for a, _ in means[m, k]), st.mean(b for _, b in means[m, k]))),
		sum(a > b for a, b in means[m, k]), len(means[m, k])) for k, label in KEYS.items()))
