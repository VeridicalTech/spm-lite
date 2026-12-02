# SPM Lite 0.1.2

Offline, evidence-gated memory for MCP agents. Answers must cite a stored
source; otherwise the call abstains with `no_candidate` or
`no_semantic_support`.

## Changed

- Images carry `io.modelcontextprotocol.server.name` so the OCI package can be
  submitted to the MCP registry.
- Added `OPERATIONS.md` (backup, restore, upgrade, rollback) and `CHANGELOG.md`.
- README links the operations guide and warns before `destroy`.

## Images

```
ghcr.io/veridicaltech/spm-personal:0.1.2-personal@sha256:7d22c9508e449609d64e5d7f421cbeae7b8a0abc860239b1438e673976efd5d6
ghcr.io/veridicaltech/spm-personal-embed:0.1.2-personal@sha256:fa9dba2c0c401133d9c20ca4731213a28133652ce2524b878dcf01d0081a51aa
```

Both are multi-arch (amd64/arm64) and anonymously pullable. Acceptance passed
with an empty Docker config.

## Unchanged limits

Preview; lexical-first recall can refuse paraphrases; images are sourceless;
no encryption at rest; loopback UI without login; arm64 not measured on a Pi;
Linux only for now. See [INSTALL.md](INSTALL.md) and [SECURITY.md](SECURITY.md).
