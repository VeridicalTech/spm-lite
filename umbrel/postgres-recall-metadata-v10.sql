-- recall_metadata v9 -> v10: consolidation circuit-breaker accounting.
-- Adds the consecutive_failures counter used to drive exponential backoff and
-- quarantine for persistently failing consolidation scopes (2026-08-29).
-- Idempotent so it is safe to re-run via the version gate in postgres-migrate.sh.

alter table saas_consolidation_scopes
  add column if not exists consecutive_failures integer not null default 0;

insert into spm_schema_versions(component, version, applied_at)
values ('recall_metadata', 10, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
