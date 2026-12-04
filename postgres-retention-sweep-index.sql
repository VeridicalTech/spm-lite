-- retention_sweep_index v1 (2026-11-14, bd SPM-Polaris-ua1).
--
-- The ring-hygiene sweep filters one scope by
--   candidate_source_id like 'gateway:%' and candidate_source_id ~ <lane>
--   and candidate_tombstone_state = 'active'
-- The only supporting index was a plain btree on (payload->>'source_id'),
-- which a LIKE prefix cannot range-scan under the database's default collation
-- (text_pattern_ops is required), so the 2026-10-10 pass over the
-- 790k-candidate AML scope degenerated into a sequential scan that ran for
-- hours at 424% CPU.
--
-- saas_candidates.candidate_source_id and candidate_tombstone_state are the
-- generated columns introduced by postgres-candidates-source-scoped-index-v1,
-- so this index is dense (no JSONB expression evaluation at scan time) and
-- restricted to live rows.
--
-- Idempotent: the production apply runs CREATE INDEX CONCURRENTLY first, so
-- the plain IF NOT EXISTS below converges to a no-op there while still
-- building the index on a fresh database.

create index if not exists idx_saas_candidates_retention_sweep
  on saas_candidates (
    tenant_id,
    namespace_id,
    account_epoch,
    namespace_generation,
    candidate_source_id text_pattern_ops
  )
  where candidate_tombstone_state = 'active';

insert into spm_schema_versions(component, version, applied_at)
values ('retention_sweep_index', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
