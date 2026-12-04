-- candidates_source_scoped_index v2: planner-visible candidate readiness keys.
--
-- Every synchronous Add pays for source-scoped candidate reads
-- (_retire_previous_candidates -> list_source_candidates) and the status
-- readiness probe pays a DISTINCT payload->>'source_id' scan. With the
-- namespace holding 140k+ rows these degenerated into multi-second JSONB
-- scans; production sampling on 2026-09-29 showed 92.5% of active DB time
-- on saas_candidates source-scoped lookups.
-- Measured after indexes (idle, production snapshot):
--   list_source_candidates       0.191 ms (was 100s-ms under load)
--   user_partition read          0.993 ms (was 7721 ms)
--   readiness distinct (16 ids)   49.8 ms
-- Idempotent so it is safe to re-run via the version gate in postgres-migrate.sh.

create index if not exists idx_saas_candidates_source
  on saas_candidates (
    tenant_id,
    namespace_id,
    account_epoch,
    namespace_generation,
    (payload->>'source_id')
  );

create index if not exists idx_saas_candidates_user_partition
  on saas_candidates (
    tenant_id,
    namespace_id,
    account_epoch,
    namespace_generation,
    (coalesce(payload->>'user_partition', ''))
  );

-- Materialize the JSON keys used by readiness.  Besides making the source
-- driven query planner-visible, generated columns let PostgreSQL satisfy the
-- exact candidate count with an index-only scan (including generic prepared
-- plans, where a partial-index predicate with parameter values is not implied).
alter table saas_candidates
  add column if not exists candidate_source_id text
    generated always as (payload->>'source_id') stored;
alter table saas_candidates
  add column if not exists candidate_state text
    generated always as (payload->>'state') stored;
alter table saas_candidates
  add column if not exists candidate_tombstone_state text
    generated always as (coalesce(payload->>'tombstone_state', 'active')) stored;

drop index if exists saas_candidates_ready_source_scope_idx;
create index saas_candidates_ready_source_scope_idx
  on saas_candidates (
    tenant_id,
    namespace_id,
    account_epoch,
    namespace_generation,
    candidate_source_id,
    candidate_state,
    candidate_tombstone_state
  );

insert into spm_schema_versions(component, version, applied_at)
values ('candidates_source_scoped_index', 2, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
