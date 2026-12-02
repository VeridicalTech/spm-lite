# Personal edition (self-hosted, no control plane)

Status: **working slice**. Ingest, extraction, recall, purge, export/import and
the stdio MCP adapter run with no hosted control plane and no external model.
Included: local UI, storage read-only refusal, partition wipe. Not yet
included: account teardown across generations, license, arm64 image.

## Install the CLI

From a checkout (the CLI resolves the compose file relative to the repo):

```bash
uv pip install --python .venv/bin/python -e ".[saas,local-embed]"
```

## Run

```bash
bin/spm-local init             # secrets + migrations + state under ./data
bin/spm-local up               # compose, ports on 127.0.0.1 only
bin/spm-local doctor
bin/spm-local remember "Retry cap is 3; upstream 502s spike under load."
bin/spm-local recall "What is the retry cap and why?"
bin/spm-local forget <source_id>   # synchronous purge, frees the row
bin/spm-local wipe                 # purge the whole partition (bumps the fence)
bin/spm-local export ./bundle      # checksummed JSONL bundle of the partition
bin/spm-local import ./bundle --partition repo-other
bin/spm-local reindex            # after changing the embedding model
```

`recall` exits 0 only on `gate_reason=passed`; every other reason is an
abstention. Embeddings come from a local ONNX model (bge-small-zh-v1.5, 512
dimensions, MIT) baked into the image; set `SPM_LOCAL_EMBEDDING_BACKEND=hash`
only to trade quality for image size.

MCP clients (Claude Code, Cursor) run `bin/spm-local mcp` as a stdio server; the
adapter reads `~/.spm/local.json` (override with `SPM_LOCAL_STATE`).

A loopback-only page at <http://127.0.0.1:18000/local> does remember/recall/
forget and lists sources. It has no login: the port is bound to 127.0.0.1, so
do not publish it without a proxy that adds auth.

## How it differs from the hosted stack

- `SPM_DEPLOYMENT_PROFILE=local` + `SPM_PLAN_AUTHORITY=local`: plan and tenant
  versions are answered by the data plane (`integrations/saas_api/deps.py`),
  so no `SPM_BILLING_CONTROL_DSN`, no Supabase, no Stripe.
- One tenant (`personal`), one owner. Seat counting does not exist yet.
- The local plan is `local_community` with no stored or monthly cap; the rate
  window is 120 requests/minute.
- `docker/compose.personal.yml` is separate from `compose.yml` because Compose
  interpolates `${VAR:?}` even for services filtered out by profile.

## Acceptance

`scripts/personal_acceptance.sh` runs recall positive/negative, restart,
export/import and purge against a throwaway partition. It tears the stack down
unless `KEEP=1`.

## Store packaging

`docker/compose.personal.images.yml` is the image-only variant (no build, no
host ports) and `docker/umbrel/` is an Umbrel package skeleton. Both validate
with `docker compose config`; neither has been installed on a store yet.

## Deliberate gaps

- Source purge is synchronous on the data plane (`forget`/MCP `delete`), so no
  deletion worker is needed for single-source deletes. Account-level teardown
  and the control-plane queue are still absent.
- Vectors live in Postgres (pgvector); the span index is still a no-op.
- Quality is below hosted: paraphrase without a shared term still refuses.
  `SPM_RECALL_VECTOR_WITNESS_MIN_SCORE` defaults to 0.42 here (0.55 hosted was
  voyage-calibrated); the multisignal path only admits when lexical partial
  support exists.

Baseline on `tests/fixtures/chinese_recall_set.jsonl` (20 positives with a
shared term, 20 negatives): positive pass 0.95, negative refusal 1.00, leaks 0.
Run `scripts/eval_local_recall.py` against a live stack to reproduce; the set
is small and not a benchmark.
- `models.dev` catalog refresh still reaches the network on first use.
