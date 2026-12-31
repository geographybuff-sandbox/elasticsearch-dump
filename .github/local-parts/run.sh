#!/bin/bash
# run.sh test|cli <base dir> <branch dir>
set -eu
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd); what=$1 base=$2 branch=$3; tmp=$(mktemp -d)
if [ "$what" = test ]; then
  git -C "$base" checkout -q "$(git -C "$branch" rev-parse HEAD)" -- test/delete.tests.js
  echo "changes in master tree (the new test file only):"; git -C "$base" status --short -uno
  for side in base branch; do
    dir=${!side}; rc=0
    echo "=== $side $(git -C "$dir" rev-parse HEAD), node $(node --version)"
    (cd "$dir" && npx mocha --exit test/delete.tests.js) > "$tmp/$side" 2>&1 || rc=$?
    sed '/^  [0-9]* failing/q' "$tmp/$side"
    { grep -E '^    [0-9]+\) ' "$tmp/$side" || true; } | sed -E 's/^ +[0-9]+\) //' | sort > "$tmp/$side.failed"
    echo "RESULT $side: exit code $rc,$(grep -E '^  [0-9]+ (passing|failing)' "$tmp/$side" | tr '\n' ' ')"
  done
  diff "$here/expected_failures.txt" "$tmp/base.failed"
  echo "OK master: exactly the $(wc -l < "$here/expected_failures.txt") expected tests fail"
  [ ! -s "$tmp/branch.failed" ]; grep -q '^  14 passing' "$tmp/base"; grep -q '^  32 passing' "$tmp/branch"
  echo "OK branch: 32 passing, 0 failing"
else
  for i in 1 2 3; do for c in missing-folder disk-full s3-refused ctrl-c; do
    node "$here/cli.js" "$base" "run $i master" $c; node "$here/cli.js" "$branch" "run $i branch" $c
  done; done | tee "$tmp/out"
  [ "$(grep -c '^RESULT .* branch .*: lost=0 of' "$tmp/out")" = 12 ]
  [ "$(grep '^RESULT .* master ' "$tmp/out" | grep -vc 'lost=0 of')" = 12 ]
  ! grep -q KILLED "$tmp/out"
  # each case has to fail for the reason it is about
  for x in missing-folder:ENOENT disk-full:ENOSPC s3-refused:denied; do
    [ "$(grep "${x%:*}" "$tmp/out" | grep -c "error=${x#*:}")" = 6 ] || { echo "DIFFERENT: $x"; exit 1; }
  done
  echo "OK: master lost documents in 12 of 12 runs, the branch in 0 of 12"
fi
