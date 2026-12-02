# SPM Lite 0.1.1

Offline, self-hosted memory for MCP agents. Answers are evidence-gated: a
question is answered only when a stored source supports it, otherwise the call
abstains with a reason (`no_candidate`, `no_semantic_support`).

This release closes the blockers found while preparing the launch.

## Fixed

- `export` waits for in-flight extraction instead of silently writing an empty
  bundle (`--wait`, default 120 s).
- `import` runs on one event loop (no more `Event loop is closed`), derives
  bundle-scoped source ids so a second import is idempotent, and checks the
  bundle `format`.
- `reindex` runs on one event loop and processes every source.
- An idempotency key shorter than 8 characters now explains itself instead of
  raising.
- The API serves `/mcp` for the `@spmos/spm-mcp` shim, authenticated with the
  local data-plane bearer. `bin/spm-local endpoint` prints URL and key.
- The provider catalogue is offline by default; the hosted stack opts in.

## Images

```
ghcr.io/veridicaltech/spm-personal:0.1.1-personal@sha256:5875053d3ba8c37b97b404023411d89104914b4b0d4bdeba1ce946706eca2a62
ghcr.io/veridicaltech/spm-personal-embed:0.1.1-personal@sha256:746682ff1fe7a46732a8f7157ee67ca4809430bc8408d11d953de801693d5893
```

## Included

- `bin/spm-local`: `init`, `up`, `down`, `doctor`, `remember`, `recall`,
  `forget`, `wipe`, `export`, `import`, `reindex`, `mcp`, `endpoint`, `destroy`
- stdio MCP adapter and loopback UI at `http://127.0.0.1:8790/local`
- synchronous purge, partition wipe, checksummed export/import
- multi-arch images (linux/amd64, linux/arm64), pinned by digest

## Known limits

- Preview. arm64 images build; a Raspberry Pi has not been measured. 8 GB RAM
  and 20 GB disk advised; Linux only for now (WSL and macOS unverified).
- Recall is lexical-first: a paraphrase without a shared term can be refused.
  A shared term does not prove the answer is in the source.
- Images are compiled and sourceless; the licence allows internal commercial
  use but not resale or rebranding.
- No signed licences, no encryption at rest, one tenant (`personal`).
- The UI has no login; keep the port on loopback or put an authenticating
  proxy in front.

## Start

```bash
git clone https://github.com/VeridicalTech/spm-lite && cd spm-lite
bin/spm-local init
bin/spm-local up
bin/spm-local remember "Retry cap is 3; upstream 502s spike under load."
bin/spm-local recall "What is the retry cap?"
```

See [INSTALL.md](INSTALL.md). Export before `destroy`.

Licence: [Community Edition](LICENSE-COMMUNITY.md).
