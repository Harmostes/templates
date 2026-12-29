# templates

The harmostes workflow templates — **one repo, one directory each**. Until
2026-12-14 these lived as four standalone repos (`harmostes-template-*`);
the redundant prefix died with the consolidation (#1073). Delivery: Flux + four landing webhooks — verified live 2026-12-13 (prod + dev)

| Directory        | What it delivers                                                                     |
|------------------|--------------------------------------------------------------------------------------|
| `fork-maintenance` | The template CR + the fork-conflict-resolver Deployment + the whole engine payload (scripts/checks/hooks/skill) as pool-mounted ConfigMaps + the litellm-provider pi extension |
| `pr-review`        | The template CR + the task text (the agent's briefing) + vendored plugins (pr-review, workspace, git-host) + the task-text ↔ kernel contract suite |
| `noop`             | The template CR only — the deterministic-only pipeline                              |
| `code-graph`       | The template CR + a clone plugin — per-SHA enola snapshots into the Knowledge Store (`clone` → `codegraph`) |
| `wiki-maintenance` | The template CR + a clone plugin — wiki repo structural import + graph-grounded gate (`clone` → `wiki-import` → `store-validate`) |

## Delivery

Flux: one `GitRepository` (this repo) → one `Kustomization` per template
directory (`templates/<name>`), each applying its own `kustomization.yaml`.
The Kustomization names are the delivery identity — prune labels, ownership.

Each template's `template.yaml` declares `spec.source` pointing back here
(`repo: Harmostes/templates`, `path: templates/<name>/template.yaml`). That
declaration drives:

- **The MR-bridge propose path** — UI edits become branch+commit+PRs against
  exactly `spec.source.path` in this repo (document mode).
- **Landing correlation** — `POST /webhook/templates/<name>` (one webhook per
  template, all on this repo, same HMAC secret) annotates a pending landing;
  the controller's history recorder consumes it on the next spec append.
  A push touching one template annotates all four — the recorders for
  templates whose spec didn't change no-op and clear the annotation.

## CI

One workflow, per-template jobs (`fm-*`, `prr-*`, `np-*`, `cg-*`, `wm-*`), each
scoped to its directory (`working-directory` + conformance `-objects`).
Kernel pins are **per-template state** — the drift guards compare vendored
content against the pinned tag, so a pin bump must ride the sync that makes
the copy match:

| Template         | Conformance | Drift/contract |
|------------------|-------------|----------------|
| fork-maintenance | `v1.12.45` (`-allow-workloads`) | `v1.12.45` (extension copy) — also the resolver image pin (one train) |
| pr-review        | `v1.10.0` | `v1.9.4` (plugins + task-contract) |
| ~~wiki-lint~~ | — | RETIRED (#1076 item 9): the template WAS arch-sync end to end (rig-emit → arch-sync prose → wiki-lint gate → git-push); arch-sync retires with the rendered artifacts — architecture renders from the Knowledge Store in the UI, agents query per-SHA graphs via `graph_query`. Its wiki-maintenance successor arrives as phase 3 item 10 (`wiki-maintenance`). |
| noop             | `v1.10.0` | `v1.9.2` (plugins) |
| code-graph       | `v1.12.39` | — (no vendored kernel copies; `clone.sh` is template-original) |
| wiki-maintenance | `v1.12.31` | — (no vendored kernel copies; `clone.sh` is template-original) |

The agents-repo references (`tibrezus/agents`) are deliberate: user
configuration stays in the user's GitHub area; the private content arrives
via REST tarball (`HARMOSTES_GITHUB_TOKEN`).
