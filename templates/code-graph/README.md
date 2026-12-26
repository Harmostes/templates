# code-graph

Per-SHA structural code graphs into the Knowledge Store (KS-6, ADR-0028 §4).

**Shape** (graph-native — this template ships its own node graph):

```
clone (plugin: clone.sh)  →  snapshot (kernel node type: codegraph)  →  validate (kernel node type: codegraph-validate)
```

- **clone** clones the watched repo at its branch tip into the attempt
  workspace and emits the identity (`repo`, `dir`, `revision`). `host`
  selects the forge for the clone URL (`github.com` by default;
  `git.rezus.cloud` for Forgejo repos).
- **snapshot** runs the worker image's vendored `enola` binary
  (`enola --generate <dir>` — the single-repo index writes `<dir>/.enola`;
  `--out` is a cluster-mode flag and is only passed for a non-default
  target), verifies the snapshot against its receipt (format_version
  gate, facts-hash check), and imports it into the Knowledge Scope
  `codegraph-<repo-slug>-<sha12>`.
- **validate** is the import gate (kernel `codegraph-validate`, `op=cycles`
  over the imported scope): cyclic findings turn the node RED with the
  findings as feedback; an acyclic graph passes.

Deterministic end to end: same tree, same graph, same scope — re-import
is upsert, not append. No LLM agent: the snapshot's receipt contract governs
the import and `codegraph-validate` is the deterministic import gate (an
empty graph is a refusal, not a green node).

## Instances

Created in the UI (`/workflows/new`, template `code-graph`). Scope:

| Param | Meaning |
|---|---|
| `repo` | `owner/name` of the watched repo — ALSO the push-arming scope |
| `branch` | the branch whose pushes arm imports (default `main`) |
| `host` | git host for the clone URL (default `github.com`; `git.rezus.cloud` for Forgejo) |

## Arming

Push-armed: the host delivers `push` events to
`POST /webhook/<workflow-name>`; the webhook handler annotates the
trigger revision and enforces the repo scope (`spec.config.repo` — a
push of any OTHER repo is accepted-but-not-triggered). Identity is
`code-graph|repo|SHA`: re-pushing the same SHA resolves the SAME attempt
(idempotent), a new SHA supersedes the prior attempt. Register one host
webhook per instance pointing at the workflow's webhook URL with the
workflow's HMAC secret.

Manual/schedule triggers also work (clone runs at the branch tip; the
snapshot pins whatever SHA the tip resolves to).

## Requirements

- Worker pool with the knowledge PVC enabled (`worker.knowledge.enabled`
  in the deployment values — KS-3).
- Kernel ≥ the release carrying KS-6 (node type `codegraph`,
  `WorkflowTemplateSpec.graph`, `WorkflowConfigRepo` push scope).

## Cluster pass

`enola` auto-detects a folder containing ≥2 git repositories and links
them into ONE graph (client call ↔ server route). v1 indexes one repo
per instance; the multi-repo cluster pass is a scope evolution (an
`extraRepos[]` param cloned as siblings) — the importer already handles
the `matched_routes` links such a snapshot carries.
