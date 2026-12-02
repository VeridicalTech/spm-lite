# SPM Lite 0.1.6

Offline, evidence-gated memory for MCP agents. Answers must cite a stored
source; otherwise the call abstains with a reason (`no_candidate`,
`no_semantic_support`).

This release hardens the supply chain and settles the licence question.

## Changed

- Every image digest is signed keyless with cosign by the publishing workflow.
  [SECURITY.md](SECURITY.md) carries the `cosign verify` command; the identity
  is pinned to the workflow file on this repository.
- [LICENSE-FAQ.md](LICENSE-FAQ.md) answers the everyday questions in plain
  language: team use, consulting, redistribution, forks, and what the
  Community licence does not permit.
- README links the FAQ from the licence section and points at the signature
  check from the quick start.

## Fixed

- The loopback UI's verdict summary renders the gate reason, the answer and
  the source ids; 0.1.4 introduced the layout and 0.1.5 fixed the separator.

## Images

```
ghcr.io/veridicaltech/spm-personal:0.1.6-personal@sha256:3e2d99a1d54cf928fe4ec594a335987691128c9f6294c0e16dd144f26cf5bf75
ghcr.io/veridicaltech/spm-personal-embed:0.1.6-personal@sha256:2ca78bc1c2ba729f47b0950603c1075abad418ea0b29fcb71bdceec62e7c388a
```

Multi-arch, anonymously pullable, signed. Acceptance ran against these exact
digests with an empty Docker config, including the local `/mcp` handshake.

Verify before pulling:

```bash
cosign verify ghcr.io/veridicaltech/spm-personal@sha256:3e2d99a1d54cf928fe4ec594a335987691128c9f6294c0e16dd144f26cf5bf75 \
  --certificate-identity-regexp 'https://github.com/VeridicalTech/spm-polaris/.github/workflows/images.yml@.*' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

Limits unchanged: preview, lexical-first refusals, sourceless images, no
encryption at rest, loopback UI without login, arm64 unmeasured on a Pi.
