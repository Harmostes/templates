#!/usr/bin/env bash
# Tests for divergence-track auto baseline relative to MERGE BASE:
# a far-behind fork (no fork-side commits) must NOT classify files that
# upstream later deleted/renamed as "fork-added divergences" and reapply
# them back into the merge result (the zed stale-template / conflict-marker
# poisoning class).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok: $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL: $1" >&2; }

WORK=$(mktemp -d /var/tmp/div.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
git config --global user.email t@local >/dev/null 2>&1 || true
git config --global user.name test >/dev/null 2>&1 || true
git config --global init.defaultBranch main >/dev/null 2>&1 || true

# upstream: base has old.txt + keep.txt; later deletes old.txt and adds upstream-new.txt
U="$WORK/up"; git init -q "$U"; cd "$U"
printf 'old\n' > old.txt; printf 'keep\n' > keep.txt
git add . && git commit -qm base
BASE=$(git rev-parse HEAD)
printf 'new\n' > upstream-new.txt; git add upstream-new.txt && git commit -qm u1
git rm -q old.txt && git commit -qm 'upstream deletes old.txt'

# fork: identical to BASE (far behind, zero fork additions)
F="$WORK/fork"; git init -q "$F"; cd "$F"
git fetch -q "$U" "$BASE"
git checkout -q -b rezus/main FETCH_HEAD
git remote add upstream "$U"
git fetch -q upstream main
BASE_REF="$BASE"
# Run capture via the real script
printf '' > /tmp/div-add.$$ ; printf '' > /tmp/div-del.$$
BASELINE="$WORK/baseline.json"
bash "$ROOT/scripts/divergence-track.sh" capture "$F" "upstream/main" "rezus/main" "$BASELINE" /tmp/div-add.$$ /tmp/div-del.$$ >/dev/null
n=$(jq '.added | length' "$BASELINE")
if [ "$n" = "0" ]; then ok "far-behind identical fork: zero auto divergences (old upstream.txt not classified)"; else fail "expected 0 auto divergences, got $n: $(jq -c '.added' "$BASELINE")"; fi
rm -f /tmp/div-add.$$ /tmp/div-del.$$

# Now give the fork a REAL addition relative to merge-base and prove it is captured.
echo forkonly > forkonly.txt && git add forkonly.txt && git commit -qm 'fork adds'
bash "$ROOT/scripts/divergence-track.sh" capture "$F" "upstream/main" "rezus/main" "$BASELINE" /tmp/div-add.$$ /tmp/div-del.$$ >/dev/null
if jq -e '.added == ["forkonly.txt"]' "$BASELINE" >/dev/null; then ok "real fork addition captured relative to merge-base"; else fail "unexpected added roots: $(jq -c '.added' "$BASELINE")"; fi

echo "passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ]
