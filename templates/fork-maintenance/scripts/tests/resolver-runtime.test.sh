#!/usr/bin/env bash
# RESOLVER RUNTIME (#1020): the fork-conflict-resolver runs the fleet's own
# worker image and the Go harmostes-agent primitive — with NO startup code
# fetch of any kind. This suite pins that end-state so the class cannot
# return:
#
#   Guards (repo content, hermetic):
#     - resolver.yaml: image is the worker image at the KERNEL pin, no
#       llm-wiki-controller, no harmostes.py, HARMOSTES → the baked binary.
#     - conflict-subscriber.py: ZERO network-fetch code (the harmostes.py /
#       yq / gh startup downloads of #1020 are gone — the image carries
#       every tool).
#     - resolve-conflict.sh: no harmostes.py fallback, no bare-'harmostes'
#       ops-CLI trap (the ops CLI has no task verb), full task flag surface.
#
#   Go-path smoke (needs the real binary):
#     - harmostes-agent usage/exit codes match the resolver's invocation
#       contract (task subcommand, required flags, exit 2 on pi spawn
#       failure) — the equivalence evidence that resolve-conflict.sh's
#       Phase 2 drives the SAME primitive the worker pool runs.
#
# Needs: KERNEL_CHART env (the per-template kernel pin — CI exports it),
# harmostes-agent on PATH (CI: go install …/cmd/harmostes-agent@v$KERNEL_CHART).
#
# Run: KERNEL_CHART=1.12.45 bash scripts/tests/resolver-runtime.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok: $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL: $1" >&2; }

RESOLVER_YAML="$ROOT/resolver.yaml"
SUBSCRIBER="$ROOT/scripts/conflict-subscriber.py"
RESOLVE="$ROOT/scripts/resolve-conflict.sh"
for f in "$RESOLVER_YAML" "$SUBSCRIBER" "$RESOLVE"; do
  [ -f "$f" ] || { echo "FATAL: missing $f" >&2; exit 1; }
done

if [ -z "${KERNEL_CHART:-}" ]; then
  fail "KERNEL_CHART env must be set (the per-template kernel pin; CI exports it)"
  echo "FAIL: $PASS passed, $FAIL failed"; exit 1
fi

# ── resolver.yaml: the fleet image at the kernel pin ────────────────────────
echo "# resolver image + env"
if grep -q "image: ghcr.io/harmostes/harmostes-worker:${KERNEL_CHART}$" "$RESOLVER_YAML"; then
  ok "image is the worker image at the kernel pin (${KERNEL_CHART})"
else
  fail "resolver image must be ghcr.io/harmostes/harmostes-worker:${KERNEL_CHART} — the tag rides the per-template kernel pin, same train as the drift guards"
fi
grep -q "llm-wiki-controller" "$RESOLVER_YAML" \
  && fail "the #507-era llm-wiki-controller image reference is back" \
  || ok "no llm-wiki-controller reference"
grep -q "harmostes.py" "$RESOLVER_YAML" \
  && fail "resolver.yaml still references the python stub" \
  || ok "no harmostes.py reference in resolver.yaml"
grep -q 'value: /usr/local/bin/harmostes-agent' "$RESOLVER_YAML" \
  && ok "HARMOSTES points at the baked Go primitive" \
  || fail "HARMOSTES env must be /usr/local/bin/harmostes-agent"
grep -q 'automountServiceAccountToken: false' "$RESOLVER_YAML" \
  && ok "pod holds no cluster token (automount off, no SA)" \
  || fail "the resolver pod must not carry a k8s token it does not use"
grep -q 'cp /extensions/sol-pi/sol-pi.json' "$RESOLVER_YAML" \
  && ok "startup restores the shipped sol-pi profile into the home emptyDir" \
  || fail "startup must copy the shipped sol-pi profile (the home emptyDir shadows the baked one)"
SETTINGS=$(grep -o "'{\"defaultProjectTrust[^']*'" "$RESOLVER_YAML" | tr -d "'")
if printf '%s' "$SETTINGS" | grep -q 'defaultProjectTrust' && ! printf '%s' "$SETTINGS" | grep -q 'packages'; then
  ok "pi settings: fleet contract, NO packages key (pi-searxng stays out — deliberate)"
else
  fail "pi settings must carry the fleet contract and must NOT register packages (pi-searxng absence is deliberate)"
fi

# ── conflict-subscriber.py: zero startup downloads ──────────────────────────
echo "# subscriber: no startup code fetch"
if grep -nE 'urllib|urlretrieve|urlopen|tarfile|ensure_' "$SUBSCRIBER" >/dev/null; then
  fail "subscriber still carries network-fetch code: $(grep -nE 'urllib|urlretrieve|urlopen|tarfile|ensure_' "$SUBSCRIBER" | head -3 | tr '\n' ';')"
else
  ok "no urllib/urlretrieve/urlopen/tarfile/ensure_ — nothing is fetched at startup"
fi

# ── resolve-conflict.sh: binary resolution + flag surface ───────────────────
echo "# resolve-conflict.sh: orchestrator resolution"
grep -q "harmostes.py" "$RESOLVE" \
  && fail "resolve-conflict.sh still has the .py fallback branch" \
  || ok "no harmostes.py fallback"
grep -qE 'command -v harmostes( |>)' "$RESOLVE" \
  && fail "bare 'command -v harmostes' trap is back — the ops CLI has NO task verb (#1020)" \
  || ok "no bare-harmostes ops-CLI trap"
grep -qE ':-(harmostes)}|=\(harmostes\)' "$RESOLVE" \
  && fail "bare-harmostes default/assignment is back (must be harmostes-agent)" \
  || ok "no bare-harmostes default or array assignment"
grep -q 'command -v harmostes-agent' "$RESOLVE" \
  && ok "PATH fallback targets harmostes-agent" \
  || fail "expected a harmostes-agent PATH fallback"
for flag in --skill --model --tools --workdir --task-file --gate --max-fixes --log --timeout; do
  grep -q -- "$flag" "$RESOLVE" \
    && ok "task invocation carries $flag" \
    || fail "task invocation lost $flag"
done

# ── Go-path smoke: the real primitive at the kernel pin ─────────────────────
echo "# harmostes-agent Go-path smoke"
BIN="${HARMOSTES_AGENT_BIN:-harmostes-agent}"
if ! command -v "$BIN" >/dev/null 2>&1; then
  fail "harmostes-agent not on PATH — CI installs it at v\${KERNEL_CHART}; locally: go install github.com/Harmostes/harmostes/cmd/harmostes-agent@v\${KERNEL_CHART}"
  echo "FAIL: $PASS passed, $FAIL failed"; exit 1
fi
ok "binary present: $BIN"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# usage: bare invocation → exit 2 + the task subcommand named
OUT=$("$BIN" 2>&1); RC=$?
if [ "$RC" -eq 2 ] && printf '%s' "$OUT" | grep -q "task"; then
  ok "bare invocation: exit 2 + usage names 'task'"
else
  fail "bare invocation: want exit 2 + 'task' in usage, got rc=$RC: $OUT"
fi

# required-flag enforcement
OUT=$("$BIN" task 2>&1); RC=$?
if [ "$RC" -eq 2 ] && printf '%s' "$OUT" | grep -qi "required"; then
  ok "task without flags: exit 2 + 'required' named"
else
  fail "task without flags: want exit 2 + required-flags error, got rc=$RC: $OUT"
fi

# full flag surface + pi spawn failure → exit 2 (never a silent pass):
# a PATH-shimmed `pi` that dies instantly must surface as a start/mid-turn
# RPC failure — NOT as a green gate — so the resolver never reads rc=0 from
# a broken RPC.
SHIM="$WORK/bin"; mkdir -p "$SHIM" "$WORK/ws"
printf '#!/usr/bin/env bash\nexit 1\n' > "$SHIM/pi"; chmod +x "$SHIM/pi"
printf 'resolve the conflict regions on the sync branch\n' > "$WORK/task.txt"
OUT=$(PATH="$SHIM:$PATH" "$BIN" task \
  --skill "$ROOT/skill/SKILL.md" --model litellm/example --tools read,bash \
  --workdir "$WORK/ws" --task-file "$WORK/task.txt" \
  --gate "bash -c 'exit 0'" --max-fixes 1 --log "$WORK/events.jsonl" --timeout 30 2>&1)
RC=$?
if [ "$RC" -eq 2 ] && printf '%s' "$OUT" | grep -q "pi exited\\|start pi" && ! printf '%s' "$OUT" | grep -q "gate GREEN"; then
  ok "dead pi shim: exit 2, RPC failure surfaced (flags parsed, no false green)"
else
  fail "dead pi shim: want exit 2 + pi failure (never GREEN), got rc=$RC: $OUT"
fi

echo ""
if [ "$FAIL" -eq 0 ]; then
  echo "OK: resolver runtime contract holds ($PASS assertions)"
  exit 0
fi
echo "FAIL: $PASS passed, $FAIL failed"
exit 1
