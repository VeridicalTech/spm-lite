# SPM Lite 0.1.8

Schema and behaviour parity with the hosted data plane, on the same local
stack. Nothing here changes the install flow: `bin/spm-local` and the compose
file work as before.

## Behaviour

- Recall restates a question asked in another language than the corpus and
  keeps the first phrasing as an additional candidate; the lexical floor still
  decides admission.
- An existing but empty partition answers `424 PARTITION_EMPTY`. It is the
  "wait for ingest" signal; `424 NO_READY_EVIDENCE` stays the "nothing ready"
  one.
- `GET /v2/sources` reports the capture `origin` (`proxy`, `ingest`, `mcp`)
  and the lifecycle state. `PATCH /v2/sources/{source_id}` keeps the previous
  body as a source version.
- Listing lessons and skills now goes through the `audit` scope, matching the
  hosted console.

## Schema

The image carries the migrations the hosted plane applied since 0.1.7:

- source-scoped candidate index and the readiness/lexical projection tables
  with their triggers, RLS and the partitioned `saas_candidates_read` view
  (`postgres-candidate-projections-v1.sql`)
- `origin`, `source_state` and `source_user_partition` columns
- the profile store, retention sweep index, sources `search_tsv` index and the
  history-deletion v6/v7 fences

Migration mount names are now unique (030-038); the previous duplicate 010,
018, 020, 021 and 022 labels are gone. Existing volumes converge because the
gates are component-version based.

## Upgrade

```bash
bin/spm-local upgrade
```

A fresh install pulls the 0.1.8 images by default. Roll back with
`SPM_IMAGE=ghcr.io/veridicaltech/spm-personal:0.1.7-personal`.
