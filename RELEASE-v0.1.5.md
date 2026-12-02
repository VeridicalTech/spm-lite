# SPM Lite 0.1.5

Offline, evidence-gated memory for MCP agents. Answers must cite a stored
source; otherwise the call abstains with a reason.

## Changed

- The loopback UI leads with the verdict, the answer and the source ids; the raw
  payload with read tokens stays below. Screenshots of a passed and a refused
  verdict are in `docs/` and linked from the README.
- README opens with a 60-second verification transcript.

## Images

```
ghcr.io/veridicaltech/spm-personal:0.1.5-personal@sha256:fbb8a7bfc40bea1d2d12ab7003629d21690ecbfb63b9ec7aaafff0372c38e764
ghcr.io/veridicaltech/spm-personal-embed:0.1.5-personal@sha256:5a5f361e4b67acf2e8fe103a0613ff78efbb5cce20acd28706727d828b24133a
```

Multi-arch, anonymously pullable. Acceptance passed with an empty Docker
config, including the local `/mcp` handshake.

Limits unchanged: preview, lexical-first refusals, sourceless images, no
encryption at rest, loopback UI without login, arm64 unmeasured on a Pi.
