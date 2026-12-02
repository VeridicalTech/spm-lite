# Personal edition (self-hosted, no control plane)

Status: **working slice**. Ingest, extraction, recall, purge, export/import and
the stdio MCP adapter run with no hosted control plane and no external model.
Included: local UI, storage read-only refusal, partition wipe, full teardown.
Not yet included: signed licenses. Images are built for amd64 and arm64; a Pi
has not been run yet.

## Requirements

Docker with Compose v2, 8 GB RAM, 20 GB free disk. Nothing else: the wrapper
runs the CLI inside the published image, so there is no Python to install.

## Run

```bash
bin/spm-local init             # secrets + migrations + state under ./data
bin/spm-local up               # compose, ports on 127.0.0.1 only
bin/spm-local doctor
bin/spm-local demo                # the three verdicts, fixed corpus
bin/spm-local remember "Retry cap is 3; upstream 502s spike under load."
bin/spm-local recall "What is the retry cap and why?"
bin/spm-local forget <source_id>   # synchronous purge, frees the row
bin/spm-local wipe                 # purge the whole partition (bumps the fence)
bin/spm-local export /data/bundle  # checksummed JSONL bundle under ./data
bin/spm-local import /data/bundle --partition repo-other
bin/spm-local reindex            # after changing the embedding model
bin/spm-local destroy            # stop, delete containers and ./data
```

`recall` exits 0 only on `gate_reason=passed`; every other reason is an
abstention. Embeddings come from a local ONNX model (bge-small-zh-v1.5, 512
dimensions, MIT) baked into the image; set `SPM_LOCAL_EMBEDDING_BACKEND=hash`
only to trade quality for image size.

Claude Code and other local MCP hosts can run `bin/spm-local mcp` as a stdio
server, which needs no URL or key. Hosts that only speak HTTP can use the
`@spmos/spm-mcp` shim against the local endpoint:

```bash
bin/spm-local endpoint     # prints SPM_BASE_URL and SPM_API_KEY
SPM_BASE_URL=http://127.0.0.1:8790 SPM_API_KEY=<token> npx -y @spmos/spm-mcp
```

`bin/spm-local endpoint` prints the local bearer; it is the same secret the
stack uses internally, so treat it like a password.
The adapter reads the state file in `./data` (override with `SPM_LOCAL_STATE`).

A loopback-only page at <http://127.0.0.1:8790/local> does remember/recall/
forget and lists sources. It has no login: the port is bound to 127.0.0.1, so
do not publish it without a proxy that adds auth.

## How it differs from the hosted stack

- `SPM_DEPLOYMENT_PROFILE=local` + `SPM_PLAN_AUTHORITY=local`: plan and tenant
  versions are answered by the data plane (`integrations/saas_api/deps.py`),
  so no `SPM_BILLING_CONTROL_DSN`, no Supabase, no Stripe.
- One tenant (`personal`), one owner. Seat counting does not exist yet.
- The local plan is `local_community` with no stored or monthly cap; the rate
  window is 120 requests/minute.
- `compose.yml` here is the image-only variant: no build section, no source
  checkout. The build variant stays in the source repository.

## Acceptance

`personal_acceptance.sh` runs recall positive/negative, restart,
export/import and purge against a throwaway partition. It tears the stack down
unless `KEEP=1`.

## Store packaging

`compose.yml` is the image-only variant and `umbrel/` is an Umbrel package
skeleton. Both validate with `docker compose config`; neither has been
installed on a store yet.

## Deliberate gaps

- Source purge is synchronous on the data plane (`forget`/MCP `delete`), so no
  deletion worker is needed for single-source deletes. `destroy` removes the
  stack and the data directory; export first if the data should survive.
- Vectors live in Postgres (pgvector); the span index is still a no-op.
- Quality is below hosted: paraphrase without a shared term still refuses.
  `SPM_RECALL_VECTOR_WITNESS_MIN_SCORE` defaults to 0.42 here (0.55 hosted was
  voyage-calibrated); the multisignal path only admits when lexical partial
  support exists.
- The `models.dev` catalog is the snapshot bundled in the image; `SPM_PROVIDER_CATALOG_LIVE=false` keeps the live refresh off the network. Set it to `true` to opt in.

Baseline on the source repository's `chinese_recall_set.jsonl` (20 positives
with a shared term, 20 negatives): positive pass 0.95, negative refusal 1.00,
leaks 0. The set is small and not a benchmark.
