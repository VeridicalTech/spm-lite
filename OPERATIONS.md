# Backup, restore, upgrade

The data directory (`./data` by default) holds the Postgres cluster and the
secret file. Everything else is disposable. There is no encryption at rest;
put the disk encryption you trust underneath.

## Backup

```bash
bin/spm-local export /data/backup-$(date +%F)
```

`export` waits for in-flight extraction (`--wait`, default 120 s) and writes a
checksummed JSONL bundle. Copy the bundle off the machine. Verify it before you
need it:

```bash
cd /data/backup-YYYY-MM-DD && sha256sum -c CHECKSUMS
```

## Restore into a fresh stack

```bash
bin/spm-local init
bin/spm-local up
bin/spm-local import /data/backup-YYYY-MM-DD
```

Import is idempotent for the same bundle; importing it twice counts the second
pass without duplicating.

## Upgrade

1. Export first (above).
2. Read the release notes and the new digests.
3. Pull the new images, then `bin/spm-local up`.
4. Run `bin/spm-local doctor` and one known `recall`.

To pin a version, set `SPM_IMAGE` and `SPM_EMBED_IMAGE` to the released
`tag@sha256` pair.

## Rollback

Set `SPM_IMAGE` / `SPM_EMBED_IMAGE` back to the previous pair, `bin/spm-local
down`, then `up`. Database migrations are forward-only; restoring a bundle into
a fresh stack is the safe path if a migration changed the schema.

## Disaster recovery

Secrets live in `./data/.env.personal`. Without them the database cannot be
opened. Keep the bundle and the env file together, offline, with the same care
as the machine.
