# SPM Lite

Self-hosted, offline memory for agents. Answers must be backed by a stored
source; unsupported questions are refused with a reason (`no_candidate`,
`no_semantic_support`) instead of invented. Memory follows a partition you
choose — by default the repository — and an MCP client can use it over stdio.

Everything runs on your machine: Postgres with pgvector and a bundled ONNX
embedding model. No account, no telemetry, no external API. This repository
holds the deployment assets; the runtime images are public on GHCR and the
core is proprietary under the [Community licence](LICENSE-COMMUNITY.md).

## Quick start

Requirements: Docker with Compose v2, 8 GB RAM, 20 GB free disk.

```bash
git clone https://github.com/VeridicalTech/spm-lite && cd spm-lite
docker compose run --rm postgres_migrate     # first start only
docker compose up -d
```

Create a key and a first memory through the loopback UI at
<http://127.0.0.1:8000/local>, then point an MCP client at the stdio adapter:

```json
{
  "mcpServers": {
    "spm": {
      "command": "docker",
      "args": ["compose", "exec", "-T", "spm-api", "python", "-m", "integrations.mcp.personal_stdio"],
      "env": { "SPM_LOCAL_STATE": "/data/local.json" }
    }
  }
}
```

Full steps, the state file and the CLI: [INSTALL.md](INSTALL.md).

## Status

Preview. Source purge, partition wipe, export/import and the loopback UI work.
Account teardown, arm64 images and signed licences are still open. Recall is
lexical-first: a paraphrase without a shared term can be refused.

## Licence

[Community Edition](LICENSE-COMMUNITY.md). The `@spmos/spm-mcp` client is MIT
in its own repository.
