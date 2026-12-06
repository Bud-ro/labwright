#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
share_percent=${LW_PROOF_SHARE_PERCENT:-50}
listed=${LW_PROOF_LISTED:-20}
results="$here/obj/release/gnatprove"
ls "$results"/*.spark >/dev/null 2>&1 || {
  echo "proof_margin: no proof results in $results; run prove.sh first"
  exit 1
}
exec python3 -I - "$results" "$here/prove.sh" "$share_percent" "$listed" <<'EOF'
import glob, json, re, sys

results, prove, share_percent, listed = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
limits = {}
with open(prove) as f:
    for line in f:
        provers = re.search(r'--prover=(\S+)', line)
        steps = re.search(r'--steps=(\d+)', line)
        if provers and steps:
            for name in provers.group(1).split(','):
                limits[name.lower()] = max(limits.get(name.lower(), 0), int(steps.group(1)))
if not limits:
    print('proof_margin: prove.sh names no prover with a step limit')
    sys.exit(1)


def cheapest(goal):
    best = None
    for prover, attempt in goal.get('proof_attempts', {}).items():
        if attempt['result'] != 'Valid':
            continue
        limit = limits.get(prover.lower())
        use = (0, attempt['steps'], prover) if limit is None else (attempt['steps'] * 100 / limit, attempt['steps'], prover)
        if best is None or use < best:
            best = use
    for children in goal.get('transformations', {}).values():
        parts = [cheapest(c) for c in (children if isinstance(children, list) else [children])]
        if parts and all(p is not None for p in parts):
            split = max(parts)
            if best is None or split < best:
                best = split
    return best


checks = []
unproved = []
for path in sorted(glob.glob(results + '/*.spark')):
    with open(path) as f:
        unit = json.load(f)
    for check in unit.get('proof', []):
        where = '%s:%s:%s' % (check['file'], check['line'], check['col'])
        goals = [cheapest(g) for g in check.get('check_tree', [])]
        if check['severity'] != 'info' or any(g is None for g in goals):
            unproved.append(where)
            continue
        checks.append((max(goals, default=(0, 0, 'none')), where, check['rule']))

checks.sort(reverse=True)
count = len(checks)
over = [c for c in checks if c[0][0] > share_percent]
print('proof_margin: %d checks proved by a prover; step limits %s; allowed %d%% of a limit'
      % (count, ', '.join('%s %d' % kv for kv in sorted(limits.items())), share_percent))
if count:
    shares = sorted(c[0][0] for c in checks)
    print('proof_margin: largest share %.1f%%, 99.9th percentile %.1f%%, 99th percentile %.1f%%'
          % (shares[-1], shares[count * 999 // 1000], shares[count * 99 // 100]))
for (share, steps, prover), where, rule in checks[:listed]:
    print('  %5.1f%% %7d %-8s %-44s %s' % (share, steps, prover, where, rule))
for where in unproved:
    print('proof_margin: unproved: %s' % where)
for (share, steps, prover), where, rule in over:
    print('proof_margin: %s (%s) needs %d steps of %s, %.1f%% of its limit' % (where, rule, steps, prover, share))
sys.exit(1 if over or unproved or not count else 0)
EOF
