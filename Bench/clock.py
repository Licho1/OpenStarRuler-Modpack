"""Says whether the AI and the objects got their time in a bench game.  python Bench/clock.py <result files...>

The engine prints [CLOCK] lines at the end of a game (run-tests.ps1 -SyncClock). They say how much game time passed between two ticks
of the server threads (one per empire, it runs the AI), of the objects and of the projectiles. A game is valid when 95 % of the gaps are
not longer than 0.25 s and none is longer than 1 s. Other games depend on the load of the PC, so the readers of the benchmarks leave them out."""
import glob, re, sys

P95, LONGEST = 0.25, 1.0

def problem(text):
	"""Why the game is not valid, or an empty string."""
	stuck = re.search(r'\[CLOCK\] STUCK.*', text)
	if stuck:
		return stuck[0]
	rows = re.findall(r'\[CLOCK\] (\S+) ticks=(\d+) gap_median=\S+ gap_p95=(\S+) gap_max=(\S+)', text)
	if not rows or not any('empireTickThread' in r[0] for r in rows):
		return 'no [CLOCK] lines, so the load of the PC is unknown'
	for name, ticks, p95, longest in rows:
		if float(p95) > P95 or float(longest) > LONGEST:
			return '%s waited too long: 95 %% of the gaps up to %s s, the longest %s s of game time' % (name, p95, longest)
	return ''

def valid(name, text):
	"""Whether the game counts. Prints the reason if not."""
	reason = problem(text)
	if reason:
		print('  LEFT OUT %s: %s' % (name, reason))
	return not reason

if __name__ == '__main__':
	files = [f for a in sys.argv[1:] for f in sorted(glob.glob(a))]
	good = sum(valid(f, open(f, encoding='utf8', errors='replace').read()) for f in files)
	print('%d of %d games are valid' % (good, len(files)))
	sys.exit(0 if files and good == len(files) else 1)
