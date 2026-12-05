# Changelog

## Unreleased

- acceptance also checks team deletion and the `read`/`remember` delegate
  scope aliases when the running core carries them

## 0.1.8

- recall follows the hosted behaviour: a question phrased in another language
  than the corpus is restated additively instead of being refused
- an existing but empty partition answers `424 PARTITION_EMPTY`, distinct from
  `424 NO_READY_EVIDENCE`; harnesses can tell "wait" from "not known"
- `/v2/sources` reports the capture channel (`origin`) and the lifecycle state;
  corrections keep the previous body as a version
- schema: source-scoped candidate indexes, the candidate readiness/lexical
  projections, partitioned read view, profile store, retention sweep and the
  history-deletion v6/v7 fences; migration numbering is collision-free (030-038)
- `governance.list_sources` requires the `audit` scope, and the local UI reads
  lesson and skill lists under it

## 0.1.7

- owner control: correct a source without losing the old text, rate what helped,
  promote or reject lessons distilled from a session
- skills: create, publish and apply `{{slot}}` templates
- hand-off: teams, presence heartbeats, case artifacts, a case timeline and
  delegated keys confined to a team partition
- `/v2/usage` reports the recall allowance; `/v2/lessons`, `/v2/teams` and the
  rest of the surface answer on the same local key
- acceptance now exercises every new surface before the release gate

## 0.1.6

- images are keyless-signed with cosign; SECURITY documents verification
- licence FAQ in plain language

## 0.1.5

- UI separator actually escapes

## 0.1.4

- fix the UI verdict script (newline escape) so the summary renders

## 0.1.3

- loopback UI leads with the gate verdict and source ids instead of raw JSON

## 0.1.2

- image label `io.modelcontextprotocol.server.name` so the OCI package can be
  listed in the MCP registry
- `OPERATIONS.md`, this changelog
- docs: `demo` in the quick start, backup warning before `destroy`

## 0.1.1

- export waits for extraction; import and reindex use one event loop; import is
  idempotent and checks the bundle format; short idempotency keys explain
- API serves `/mcp` behind the data-plane bearer; `bin/spm-local endpoint`
- provider catalogue is offline by default
- `SECURITY.md`, `THIRD_PARTY_NOTICES.md`, repo description/topics
- `demo` command; default host port 8790 (8000 collided with common tools)

## 0.1.0

- first public preview: offline personal edition, multi-arch images, Umbrel
  package skeleton, checksummed export/import, loopback UI
