#!/bin/sh
# code-graph/clone (KS-6, ADR-0028 §4): clone the watched repo at the tip of
# its branch into the attempt workspace, and emit the identity the snapshot
# node imports under.
#
# Contract env (PluginEnv): HARMOSTES_SPEC (this node's config JSON — the
# `config` sub-object carries repo/branch, overlaid per-KEY from the
# instance's spec.config by ApplyTemplateDefaults), HARMOSTES_WORKDIR.
# Contract out (stdout, last JSON line): changed/status/event — event fields
# become the node's outputs (repo, dir, revision) the codegraph node
# template-resolves against.
#
# Deterministic-adjacent: the clone is a pure fetch of a fixed ref; the
# emitted revision is the exact SHA the snapshot will pin (the scope slug's
# other half). No credentials for public repos; a private repo relies on the
# host token the worker injects for git (HARMOSTES_GIT_TOKEN-shaped helpers
# stay in the git-host plugin — this plugin clones the REPO WE WATCH, not an
# untrusted PR).
set -eu

WORKDIR="${HARMOSTES_WORKDIR:?HARMOSTES_WORKDIR required}"
# Note: never write "${HARMOSTES_SPEC:-{}}" — the parameter expansion ends at
# the first '}', so the value gets a stray trailing '}' appended and the JSON
# parse fails ("Extra data: char 105"). Assign the empty default separately.
SPEC="${HARMOSTES_SPEC:-}"
[ -n "$SPEC" ] || SPEC='{}' 

log() { echo "[clone] $*" >&2; }
fail() { log "ERROR: $*"; echo "{\"changed\":false,\"status\":\"failed\",\"event\":{\"error\":$(printf '%s' "$*" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))')}}"; exit 1; }

# ── Config: the instance overlay wins (per-KEY) ────────────────────────────
REPO=$(printf '%s' "$SPEC" | python3 -c '
import json, sys
spec = json.load(sys.stdin)
cfg = spec.get("config") or {}
print(cfg.get("repo") or spec.get("repo") or "")
') || true
BRANCH=$(printf '%s' "$SPEC" | python3 -c '
import json, sys
spec = json.load(sys.stdin)
cfg = spec.get("config") or {}
print(cfg.get("branch") or spec.get("branch") or "main")
') || true
HOST=$(printf '%s' "$SPEC" | python3 -c '
import json, sys
spec = json.load(sys.stdin)
cfg = spec.get("config") or {}
print(cfg.get("host") or spec.get("host") or "github.com")
') || true

[ -n "$REPO" ] || fail "no repo in node config (spec.config.repo empty) — the instance's scope[] must set it"
[ -n "$HOST" ] || HOST=github.com

# owner/name sanity (the webhook repo-scope check enforces the same shape
# on push events; this guards manual/schedule triggers too).
printf '%s' "$REPO" | grep -Eq '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' \
  || fail "repo \"$REPO\" is not owner/name"
printf '%s' "$HOST" | grep -Eq '^[A-Za-z0-9.-]+(:[0-9]+)?$' \
  || fail "host \"$HOST\" is not a bare git host (owner/name only in repo)"

# ── Clone at the branch tip ────────────────────────────────────────────────
REPO_DIR="$WORKDIR/repo"
rm -rf "$REPO_DIR"

# Clone URL: https anonymous works for public repos; the worker env carries
# git credentials for private ones (git resolves via its own config).
# HOST selects the forge (github.com by default; git.rezus.cloud for Forgejo).
CLONE_URL="https://$HOST/$REPO.git"

log "cloning $REPO@$HOST (branch=$BRANCH) → $REPO_DIR"
if ! git clone --quiet --depth 50 --branch "$BRANCH" "$CLONE_URL" "$REPO_DIR" 2>&1 | tail -1; then
  fail "clone of $REPO@$HOST@$BRANCH failed (private repo without worker git credentials? branch missing?)"
fi

REVISION=$(git -C "$REPO_DIR" rev-parse HEAD) || fail "rev-parse on fresh clone failed"
SHORT=$(printf '%s' "$REVISION" | cut -c1-12)
log "cloned at $SHORT"

# The snapshot node indexes this dir and refuses to reuse a stale graph.
rm -rf "$REPO_DIR/../snapshot"

echo "{\"changed\":true,\"status\":\"succeeded\",\"event\":{\"repo\":\"$REPO\",\"branch\":\"$BRANCH\",\"host\":\"$HOST\",\"dir\":\"$REPO_DIR\",\"revision\":\"$REVISION\",\"short\":\"$SHORT\"}}"
