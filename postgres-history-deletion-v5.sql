-- history_deletion schema v5 (2026-09-15): permanent source_id retirement.
--
-- Defect this closes: ingest fencing resolved tombstones through
-- `get_source_purge_record`, whose predicate includes namespace_generation,
-- and `saas_source_purge_records` carries a generation-scoped RLS policy. A
-- full purge advances the generation, so after it the tombstone is invisible
-- and the same source_id could be ingested again. The application reported
-- "purged in this memory generation", which was literally true and exactly the
-- hole: the caller only had to wait for the next generation.
--
-- Why a SECURITY DEFINER function instead of a wider RLS policy: the policy has
-- to keep applying to spm_api, otherwise every application query on these two
-- tables starts returning other generations of purge receipts. Localising the
-- cross-generation read to one reviewed predicate keeps the blast radius at
-- "one boolean". The function returns no payload, so no actor, request id or
-- counter crosses the boundary.
--
-- Access-path rule (see spm_purge_core_tenant_history): EXECUTE only for
-- spm_api, revoked from public. The underlying table keeps its own grants.
--
-- Idempotent: create-or-replace plus a monotonic version row.

-- Lookup index for the retirement question. Measured on production before
-- this index existed: dropping the generation predicate turned the fence's
-- index-only seek into a prefix scan of the scope's whole tombstone range --
-- 1.29 ms -> 53.70 ms and 3 -> 443 buffers on the largest scope (~15k rows),
-- paid on every ingest. This index restores an exact seek while keeping the
-- question generation-agnostic. Additive and safe to create online; the
-- predicate is not partial because the question has no generation to filter
-- on.
create index if not exists saas_source_purge_records_retirement_lookup_idx
  on saas_source_purge_records(
    tenant_id, namespace_id, account_epoch, source_id
  );

create or replace function spm_source_id_retired(
  p_tenant_id text, p_namespace_id text,
  p_account_epoch bigint, p_source_id text
)
returns boolean
language sql security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from saas_source_purge_records
     where tenant_id = p_tenant_id
       and namespace_id = p_namespace_id
       and account_epoch = p_account_epoch
       and source_id = p_source_id
    union all
    select 1 from saas_purge_records
     where tenant_id = p_tenant_id
       and namespace_id = p_namespace_id
       and account_epoch = p_account_epoch
       and payload->>'source_id' = p_source_id
  )
$$;

revoke all on function spm_source_id_retired(text,text,bigint,text) from public;
grant execute on function spm_source_id_retired(text,text,bigint,text) to spm_api;

insert into spm_schema_versions(component, version, applied_at)
values ('history_deletion', 5, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
