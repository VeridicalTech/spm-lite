# SPM Lite 0.1.7

Offline, evidence-gated memory for MCP agents. Answers must cite a stored
source; otherwise the call abstains with a reason (`no_candidate`,
`no_semantic_support`).

This release brings the owner-control and hand-off surfaces to the Personal
edition.

## Added

- Correct a source in place: the same id keeps the old text as a version.
- Feedback on a source (`useful` true/false) so later curation has a signal.
- Lessons: propose, list by state, promote into another partition or reject.
- Sessions: commit a summary plus its turns, then distill pending lessons.
- Skills: create, publish, apply a `{{slot}}` template.
- Hand-off: teams, member and partition registration, agent heartbeats, case
  artifacts, a case timeline, and delegated keys confined to a team partition.
- `/v2/usage` reports `recalls_used_this_month`, the included allowance and
  whether the plan hard-caps.

## Changed

- `personal_acceptance.sh` mints a fresh capability token per `/v2` call and
  walks every new surface: lesson gate, skill render, team key confinement,
  artifact and timeline, usage meter. It fails the release gate if any step
  regresses.
- Migrations run in dependency order on a fresh volume; the recall-usage table
  ships in `postgres-recall-usage-v1.sql`.

## Images

```
ghcr.io/veridicaltech/spm-personal:0.1.7-personal@sha256:4684cc72736ace3a31f9f8206948c66fd6213b282fa6545f567ec6b8c87a7692
ghcr.io/veridicaltech/spm-personal-embed:0.1.7-personal@sha256:d6238e08e1b8e0c71a9fa1913a1a8f9226b15ee9e84b0410b8e45f95abf8a9f9
```

Multi-arch, anonymously pullable, signed. Acceptance ran against these exact
digests with an empty Docker config, including the local `/mcp` handshake.

Verify before pulling:

```bash
cosign verify ghcr.io/veridicaltech/spm-personal@sha256:4684cc72736ace3a31f9f8206948c66fd6213b282fa6545f567ec6b8c87a7692 \
  --certificate-identity-regexp 'https://github.com/VeridicalTech/spm-polaris/.github/workflows/images.yml@.*' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

Limits unchanged: preview, lexical-first refusals, sourceless images, no
encryption at rest, loopback UI without login, arm64 unmeasured on a Pi.
