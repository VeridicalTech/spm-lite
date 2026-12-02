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

## Supported versions

Preview: only the latest `0.1.x` release is supported.
