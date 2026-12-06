#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p obj/release
ulimit -t 600
prove() {
  gnatprove -P labwright_rsrc.gpr -XLW_MODE=release -j0 --level=2 --proof=per_check:all --counterexamples=off --timeout=0 --report=fail --warnings=error "$@"
}
tally() {
  python3 -I - "$1" obj/release/gnatprove obj/release/proof <<'EOF'
import glob, json, os, sys

n, results, record = int(sys.argv[1]), sys.argv[2], sys.argv[3]
bounded = ('Valid', 'Invalid', 'Unknown', 'Step limit\nexceeded', 'Out of\nmemory')


def key(check):
    return '%s:%d:%d:%s' % (check['check_file'], check['check_line'], check['check_col'], check['rule'])


def load(path):
    with open(path) as f:
        return json.load(f)


def save(path, unit):
    with open(path, 'w') as f:
        json.dump(unit, f)


def fail(message):
    print('prove.sh: pass %d: %s' % (n, message))
    sys.exit(1)


def attempts(goal):
    for prover, attempt in goal.get('proof_attempts', {}).items():
        yield prover, attempt
    for children in goal.get('transformations', {}).values():
        for child in children if isinstance(children, list) else [children]:
            yield from attempts(child)


def guard(path):
    for check in load(path)['proof']:
        for goal in check['check_tree']:
            for prover, attempt in attempts(goal):
                if not attempt['result'].startswith(bounded):
                    fail('%s ended with "%s" on %s' % (prover, attempt['result'].replace('\n', ' '), key(check)))


if n == 1:
    os.makedirs(record, exist_ok=True)
    for path in glob.glob(record + '/*'):
        os.remove(path)
    for path in sorted(glob.glob(results + '/*.spark')):
        name = os.path.basename(path)
        if os.path.exists('src/' + name[:-len('.spark')] + '.ads'):
            guard(path)
            save(os.path.join(record, name), load(path))
else:
    listed = {}
    with open(record + '/left') as f:
        for line in f:
            name, where = line.split()
            listed.setdefault(name, set()).add(where)
    for name, wheres in sorted(listed.items()):
        path = os.path.join(results, name)
        if not os.path.exists(path):
            fail('no results for %s' % name)
        guard(path)
        fresh = {}
        for check in load(path)['proof']:
            fresh.setdefault(key(check), []).append(check)
        unit = load(os.path.join(record, name))
        old = {}
        for check in unit['proof']:
            old.setdefault(key(check), []).append(check)
        for where in wheres:
            if len(fresh.get(where, [])) != len(old[where]):
                fail('%s is reported %d times, not %d' % (where, len(fresh.get(where, [])), len(old[where])))
        proof = []
        for check in unit['proof']:
            where = key(check)
            if where not in wheres:
                proof.append(check)
            elif where in fresh:
                proof.extend(fresh.pop(where))
        unit['proof'] = proof
        save(os.path.join(record, name), unit)
total = 0
left = set()
for path in sorted(glob.glob(record + '/*.spark')):
    name = os.path.basename(path)
    unit = load(path)
    for check in unit['flow']:
        if check['severity'] != 'info':
            fail('flow analysis leaves %s' % key(check))
    for check in unit['proof']:
        if check['severity'] != 'info':
            left.add('%s %s\n' % (name, key(check)))
    total += len(unit['flow']) + len(unit['proof'])
if n == 1:
    with open(record + '/total', 'w') as f:
        f.write('%d\n' % total)
with open(record + '/total') as f:
    first = int(f.read())
if total != first:
    fail('the record holds %d checks, not the %d of the first pass' % (total, first))
with open(record + '/left', 'w') as f:
    f.writelines(sorted(left))
with open(record + '/lines', 'w') as f:
    f.writelines(sorted({line.split()[1] + '\n' for line in left}))
if left:
    print('prove.sh: pass %d leaves %d of %d checks' % (n, len(left), total))
else:
    print('prove.sh: every check is proved (%d checks)' % total)
EOF
}
pass() {
  n=$1
  shift
  if [ "$n" -eq 1 ]; then
    set -- --proof-warnings=on --proof-warnings-timeout=600 "$@"
  else
    set -- --proof-warnings=off --limit-lines="$PWD/obj/release/proof/lines" "$@"
  fi
  prove "$@" >obj/release/prove_"$n".log 2>&1 || { cat obj/release/prove_"$n".log; exit 1; }
  tally "$n"
  [ -s obj/release/proof/left ] || exit 0
}
pass 1 --prover=z3 --steps=1000 "$@"
pass 2 --prover=cvc5 --steps=10000 "$@"
pass 3 --prover=z3 --steps=20000 "$@"
pass 4 --prover=altergo --steps=40000 "$@"
echo "prove.sh: checks are left after the regular passes; every limit is doubled"
pass 5 --prover=cvc5 --steps=20000 "$@"
pass 6 --prover=z3 --steps=40000 "$@"
pass 7 --prover=altergo --steps=80000 "$@"
cat obj/release/proof/left
exit 1
