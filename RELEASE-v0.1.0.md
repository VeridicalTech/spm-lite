# SPM Lite 0.1.0

Offline, self-hosted memory for MCP agents. Runs on your machine: Postgres with
pgvector and a bundled ONNX embedding model, no account, no telemetry, no
external API.

Answers are evidence-gated: a question is answered only when a stored source
supports it, otherwise the call abstains with a reason (`no_candidate`,
`no_semantic_support`).

## Included

- `bin/spm-local` with `init`, `up`, `down`, `doctor`, `remember`, `recall`,
  `forget`, `wipe`, `export`, `import`, `reindex`, `mcp` and `destroy`
- stdio MCP adapter (`bin/spm-local mcp`) for Claude Code, Cursor and other
  MCP hosts
- loopback UI at `http://127.0.0.1:8000/local`
- synchronous purge, partition wipe, checksummed export/import
- multi-arch images (linux/amd64, linux/arm64), pinned by digest in
  `compose.yml`
- Umbrel package skeleton under `umbrel/`

## Images

```
ghcr.io/veridicaltech/spm-personal:0.1.0-personal@sha256:e0bca370407b69eced8eb3c3c0eb93d11c560e76b195b6084e926d4850a672cc
ghcr.io/veridicaltech/spm-personal-embed:0.1.0-personal@sha256:05ffd539f3a77d9c08370a82ccd5c8d6a205e086d5a7c4e39f14cfd1813c7562
```

## Known limits

- arm64 images build; Raspberry Pi has not been measured. 8 GB RAM advised.
- Recall is lexical-first: a paraphrase without a shared term can be refused.
- No signed licences, no seat counting, one tenant (`personal`).
- The loopback UI has no login; do not expose the port without a proxy.
- Preview quality; the licence carries no support commitment.

## Start

See [INSTALL.md](INSTALL.md). Short form:

```bash
git clone https://github.com/VeridicalTech/spm-lite && cd spm-lite
bin/spm-local init
bin/spm-local up
bin/spm-local remember "Retry cap is 3; upstream 502s spike under load."
bin/spm-local recall "What is the retry cap?"
```

Licence: [Community Edition](LICENSE-COMMUNITY.md). The `@spmos/spm-mcp`
client is MIT in its own repository.
