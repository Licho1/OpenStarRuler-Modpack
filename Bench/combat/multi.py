# Fights in which the human attacks several systems at the same moment:  python multi.py own new
# Reads .cache/combat/multi_*/<arm>-*.txt. "income kept": how much of the income of the attacked planets the AI got in the 1000 seconds
import collections, glob, os, re, statistics as st, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
import clock

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '.cache', 'combat')
print('scenario | arm | fights | income kept % | planets at the end | changes of goal per fight | first fight after (s) | AI strength left % | human strength left % | AI fleets lost')
total = collections.defaultdict(lambda: collections.defaultdict(list))
for folder in sorted(glob.glob(os.path.join(root, 'multi_*'))) + ['all']:
	for arm in sys.argv[1:]:
		sums = total[arm] if folder == 'all' else collections.defaultdict(list)
		for name in sorted(glob.glob(os.path.join(folder, arm + '-*.txt'))):
			text = open(name, encoding='utf8', errors='replace').read()
			if not clock.valid(name, text):
				continue
			multi = re.search(r'MULTI held=(\d+)/(\d+) planets=(\S+) changes=(\d+) flown=\d+ income=(\d+)', text)
			result = re.search(r'RESULT (.*)', text)
			if not multi or not result or re.search(r'script_exceptions=[1-9]', text):
				print('  no result:', name)
				continue
			r = dict(x.split('=') for x in result[1].split())
			alive, all_fleets = map(int, r['aiAlive'].split('/'))
			row = dict(kept=int(multi[5]), held=int(multi[1]), planets=int(multi[2]), changes=int(multi[4]),
				ai=100 * int(r['aiLeft']) / int(r['aiStart']), human=100 * int(r['humanLeft']) / int(r['humanStart']), lost=all_fleets - alive)
			if int(r['contact']) >= 0:
				row['contact'] = int(r['contact'])
			for k, v in row.items():
				sums[k].append(v)
				total[arm][k].append(v)
		if sums['held']:
			print(' | '.join([os.path.basename(folder), arm, str(len(sums['held'])), '%.0f' % st.mean(sums['kept']), '%d of %d' % (sum(sums['held']), sum(sums['planets'])),
				'%.1f' % st.mean(sums['changes']), '%.0f' % (st.median(sums['contact']) if sums['contact'] else -1), '%.0f' % st.mean(sums['ai']), '%.0f' % st.mean(sums['human']), str(sum(sums['lost']))]))
