#!/bin/sh
set -u
cd "$(dirname "$0")"

SAMPLES=20000
SEED=1
DEPTH=66
failed=0

expect() {
  want=$1
  shift
  everystate "$@" > /dev/null
  got=$?
  if [ "$got" -eq "$want" ]; then
    echo "ok   exit $got: $*"
  else
    echo "FAIL exit $got, expected $want: $*"
    failed=1
  fi
}

expect 0 taylor_test.tla
expect 12 -config taylor_test_mutated_table.cfg taylor_test.tla
expect 0 -simulate num=$SAMPLES -seed $SEED -depth $DEPTH random_programs.tla
for cfg in witnesses/*.cfg; do
  expect 12 -simulate num=$SAMPLES -seed $SEED -depth $DEPTH -config "$cfg" random_programs.tla
done

exit $failed
