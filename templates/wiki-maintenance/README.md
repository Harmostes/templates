# wiki-maintenance

The human wiki layer's machine maintenance (KS item 10, ADR-0028 §3): a
wiki repo imported into the Knowledge Store and its graph validated.

**Shape** (graph-native — this template ships its own node graph):

```
clone (plugin: clone.sh)  →  import (kernel node type: wiki-import)
                          →  validate (kernel node type: store-validate)
```

- **clone** clones the watched wiki repo at its branch tip into the
  attempt workspace and emits the identity (`repo`, `dir`, `revision`).
- **import** parses the checkout deterministically — file → entity,
  wikilink/See-Also → edge, frontmatter → attributes, catalog page
  (`index.md` / `Home.md` / `_Sidebar.md`) → catalogue edges — and writes
  it into the Knowledge Scope `wiki-<repo-slug>`. Re-import replaces, not
  appends: edges the snapshot no longer carries are pruned; dead links
  stay surfaced (never invented as entities).
- **validate** is the graph-grounded gate: dead links, orphans,
  uncatalogued pages, type/directory mismatches, broken frontmatter, and
  store consistency (every page in the store under this repo's identity,
  with exactly the snapshot's edges). Violations are a RED node carrying
  the findings — the wiki's KNOWLEDGE integrity, while formatting checks
  (markdownlint, page size, mermaid render) stay in the wiki repo's own
  CI.

The mirror is **one-way** (ADR-0028 §1/§7): the store never writes the
wiki, so there is no publish stage — derived views (architecture, dossiers)
render from the store in the UI.

## Instances

Created in the UI (`/workflows/new`, template `wiki-maintenance`). Scope:

| Param | Meaning |
|---|---|
| `repo` | `owner/name` of the wiki repo (e.g. `Harmostes/harmostes.wiki`) — ALSO the push-arming scope; its slug names the Knowledge Scope |
| `branch` | the branch whose pushes arm maintenance (default `main`) |

Both wiki dialects are parsed without configuration: the llm-wiki-core
layout (`wiki/{entities,concepts,guides,reference}/` + frontmatter +
root `index.md` catalog) and the flat GitHub-wiki layout (root pages +
`./Page` links + `Home.md`/`_Sidebar.md`).

## Arming

Push-armed: the host delivers `push` events to
`POST /webhook/<workflow-name>`; the webhook handler annotates the trigger
revision and enforces the repo scope (`spec.config.repo` — a push of any
OTHER repo is accepted-but-not-triggered). Manual/schedule triggers also
work (clone runs at the branch tip).

## Requirements

- Worker pool with the knowledge PVC enabled (`worker.knowledge.enabled`
  in the deployment values — KS-3).
- Kernel ≥ the release carrying KS item 10 (node types `wiki-import` and
  `store-validate`, `ObjectiveKindWikiMaintenance`).

## Deliberately absent

- **No publish / render stage**: the store never writes the wiki
  (ADR-0028 §7); the retired `arch-sync`/`wiki-lint` render pipeline has
  nothing to replace.
- **No LLM enrichment**: distillation and contradiction claims land with
  the later knowledge-ingest / distillation items; this template's gate
  is deterministic end to end.
