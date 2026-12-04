-- partition_readiness_index v1: partition-aware readiness probes.
--
-- tenant_readiness() and span_index_readiness() keep the legacy aggregate
-- branch when user_partition is NULL, but partition-scoped calls add JSON
-- predicates to sources, candidates, and extraction jobs.  These indexes put
-- the existing fence columns first, then the exact partition expression used
-- by the queries.  No partial predicate is used: the empty partition remains
-- an ordinary indexed value and generic prepared plans retain the same
-- semantics as the aggregate branch.
--
-- The jobs index keeps the key set narrow enough for generic prepared plans
-- to choose it for the readiness count.  span_index_readiness still benefits
-- from the scope+partition prefix and sorts only the bounded partition slice.

create index if not exists saas_sources_partition_readiness_idx
  on saas_sources (
    tenant_id,
    namespace_id,
    account_epoch,
    namespace_generation,
    (coalesce(payload->>'user_partition', '')),
    source_id,
    (payload->>'state')
  );

create index if not exists saas_candidates_partition_readiness_idx
  on saas_candidates (
    tenant_id,
    namespace_id,
    account_epoch,
    namespace_generation,
    (coalesce(payload->>'user_partition', '')),
    (payload->>'state'),
    (coalesce(payload->>'tombstone_state', 'active')),
    (payload->>'source_id')
  );

create index if not exists saas_extraction_jobs_partition_readiness_idx
  on saas_extraction_jobs (
    tenant_id,
    namespace_id,
    account_epoch,
    namespace_generation,
    (coalesce(payload->'principal_payload'->>'user_partition', '')),
    source_id,
    state
  );

insert into spm_schema_versions(component, version, applied_at)
values ('partition_readiness_index', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = case
    when spm_schema_versions.version < excluded.version then excluded.applied_at
    else spm_schema_versions.applied_at
  end;
