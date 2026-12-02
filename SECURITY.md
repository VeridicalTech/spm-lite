# Security

## Reporting

Use GitHub's private vulnerability reporting on this repository
(Security → Report a vulnerability). Do not open a public issue for a
suspected vulnerability. Expect an acknowledgement within five working days.

## What the local edition assumes

- The stack binds the API to `127.0.0.1` only. Publishing it needs a proxy that
  adds authentication.
- The loopback UI has no login of its own; cross-origin POSTs are rejected, but
  anyone who can reach the port can read and write memory.
- `./data` holds the Postgres cluster and the secret file (`.env.personal`,
  mode 0600). There is no encryption at rest; use full-disk encryption.
- The images run the API as the invoking user, not root. Postgres keeps its own
  uid.
- `destroy` deletes the data directory; export first.

## Verifying an image

Each release is signed keyless by the publishing workflow. With cosign:

```bash
cosign verify ghcr.io/veridicaltech/spm-personal@sha256:<digest> \
  --certificate-identity-regexp 'https://github.com/VeridicalTech/spm-polaris/.github/workflows/images.yml@.*' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

The same digest also carries an SBOM and build provenance attestation. What you
cannot verify is the runtime source: it is compiled and sourceless.

## Supported versions

Preview: only the latest `0.1.x` release is supported.
