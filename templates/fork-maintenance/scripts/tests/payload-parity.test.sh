#!/usr/bin/env bash
# PAYLOAD PARITY (tibrezus/harmostes-template-fork-maintenance#35): the
# script payload is mounted from EXPLICIT file lists (kustomization.yaml —
# never globs, by design), while the scripts invoke each other through
# $SCRIPT_DIR/<name>.sh at RUNTIME. Nothing diffed the two ends, and
# fork-alert.sh — invoked by sync-fork.sh line 383 before the health emit —
# was missing from both payload lists. Every fork walk failed at `prepare`
# with "…/fork-alert.sh: No such file or directory" while every hermetic
# suite stayed green, because suites cp the whole scripts/ directory.
#
# THE CONTRACT UNDER TEST: every $SCRIPT_DIR/<file> invocation made by a
# payload-listed script must itself be payload-listed (in BOTH lists — the
# resolver workspace and the worker pool mount the same engine), and every
# payload-listed file must exist on disk. A new inter-script call without a
# payload row is red HERE, not on the cluster at 04:00 on a Saturday.
#
# Run: bash scripts/tests/payload-parity.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok: $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL: $1" >&2; }

KUSTOMIZATION="$ROOT/kustomization.yaml"

# ── parse the payload lists ────────────────────────────────────────────────
# The two blocks that mount the ENGINE scripts: resolver-scripts (resolver
# workspace) and fork-maintenance-scripts (worker pool, static name).
payload_files() {
  awk -v block="$1" '
    $0 ~ "^  - name: " block "$" { inblock=1; next }
    inblock && /^  - name:/ { exit }
    inblock && $0 ~ /^      - / {
      f=$2
      sub(/^scripts\//, "", f)
      print f
    }' "$KUSTOMIZATION"
}

RESOLVER_LIST=$(payload_files resolver-scripts)
POOL_LIST=$(payload_files fork-maintenance-scripts)

[ -n "$RESOLVER_LIST" ] && ok "resolver-scripts list parsed ($(echo "$RESOLVER_LIST" | wc -l) files)" \
  || fail "resolver-scripts list EMPTY — the awk block key drifted"
[ -n "$POOL_LIST" ] && ok "fork-maintenance-scripts list parsed ($(echo "$POOL_LIST" | wc -l) files)" \
  || fail "fork-maintenance-scripts list EMPTY — the awk block key drifted"

# ── every listed file exists ───────────────────────────────────────────────
for list_name in RESOLVER_LIST POOL_LIST; do
  while IFS= read -r f; do
    [ -f "$ROOT/scripts/$f" ] && ok "$list_name: scripts/$f exists" \
      || fail "$list_name lists scripts/$f, which does not exist"
  done < "${!list_name}"
done

# ── every runtime $SCRIPT_DIR invocation is payload-listed ─────────────────
# only real script filenames — `$SCRIPT_DIR/..` style relative hops are not
# payload members
INVOKED=$(grep -rhoE '\$SCRIPT_DIR/[A-Za-z0-9._-]+\.(sh|py)' "$ROOT/scripts/" --include='*.sh' \
  | sed 's|\$SCRIPT_DIR/||' | sort -u)

for inv in $INVOKED; do
  grep -qx -- "$inv" <<<"$RESOLVER_LIST" \
    && ok "invoked scripts/$inv is in resolver-scripts" \
    || fail "scripts invoke \$SCRIPT_DIR/$inv but resolver-scripts does not carry it (the prepare-node wall, live 2026-12-10..12)"
  grep -qx -- "$inv" <<<"$POOL_LIST" \
    && ok "invoked scripts/$inv is in fork-maintenance-scripts" \
    || fail "scripts invoke \$SCRIPT_DIR/$inv but fork-maintenance-scripts does not carry it"
done

# ── the specific regression that motivated this suite ──────────────────────
grep -q "fork-alert.sh" <<<"$RESOLVER_LIST" && grep -q "fork-alert.sh" <<<"$POOL_LIST" \
  && ok "fork-alert.sh is in BOTH payload lists (the #35 regression stays dead)" \
  || fail "fork-alert.sh missing from a payload list — the exact #35 defect"

echo
echo "payload-parity: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ] || exit 1
