-- consolidation schema v3 (2026-09-02): exact-scope count/purge privilege repair.
--
-- Incident: every plan-quota-guarded ingest failed with
-- 500 DATA_PLANE_INGEST_FAILED (InsufficientPrivilege on
-- saas_consolidation_provider_attempts), and the exact-scope purge path
-- could not delete from the three v2 consolidation tables.
--
-- Root cause: v2 deliberately keeps saas_consolidation_provider_attempts /
-- saas_consolidation_recovery_receipts worker-only (RLS + grants), with
-- saas_consolidation_vector_outbox readable-but-not-writable by spm_api.
-- That isolation is an intended invariant (asserted by
-- tests/test_consolidation_recovery_pg.py). But the exact-scope counter
-- (PostgresMetadataStore.count_tenant_data, reached through the plan write
-- quota at the single ingest choke point) and the exact-scope purge loop
-- were extended to those tables with direct SQL running as spm_api.
--
-- v3 fixes the access paths, not the privilege model, following the
-- pattern history_deletion v3 already established for the all-history
-- counter/purge (spm_count_tenant_history / spm_purge_tenant_history):
-- exact-scope counting and consolidation-ledger deletion move into
-- SECURITY DEFINER functions owned by the migration owner, with EXECUTE
-- revoked from public and granted only to spm_api. Table-level privileges
-- and RLS policies are unchanged: spm_api still cannot read, insert,
-- update, or delete the worker-only ledger directly.

create or replace function spm_count_tenant_data(
  p_tenant_id text, p_namespace_id text,
  p_account_epoch bigint, p_namespace_generation bigint
)
returns table (
  sources bigint, candidates bigint, jobs bigint, dead_letters bigint,
  outbox bigint, derived_lineage bigint, vector_cleanup_tasks bigint,
  active_vector_cleanup_leases bigint, observations bigint,
  consolidation_scopes bigint, active_consolidation_leases bigint,
  provider_attempts bigint, recovery_receipts bigint,
  consolidation_vector_outbox bigint, active_extraction_leases bigint,
  retryable_extraction_jobs bigint
)
language sql stable security definer set search_path = public, pg_temp as $$
  select
    (select count(*) from saas_sources
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation),
    (select count(*) from saas_candidates
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation),
    (select count(*) from saas_extraction_jobs
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation),
    (select count(*) from saas_extraction_jobs
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation
        and state = 'dead_letter'),
    (select count(*) from saas_job_outbox
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation),
    (select count(*) from saas_derived_lineage
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation),
    (select count(*) from saas_vector_cleanup_tasks
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation),
    (select count(*) from saas_vector_cleanup_tasks
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation
        and state = 'extracting'
        and leased_until > extract(epoch from now())::bigint),
    (select count(*) from saas_observations
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation),
    (select count(*) from saas_consolidation_scopes
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation),
    (select count(*) from saas_consolidation_scopes
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation
        and state = 'running'
        and leased_until > extract(epoch from now())::bigint),
    (select count(*) from saas_consolidation_provider_attempts
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation),
    (select count(*) from saas_consolidation_recovery_receipts
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation),
    (select count(*) from saas_consolidation_vector_outbox
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation),
    (select count(*) from saas_extraction_jobs
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation
        and state = 'extracting'
        and leased_until > extract(epoch from now())::bigint),
    (select count(*) from saas_extraction_jobs
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation
        and state in ('queued', 'retry_pending', 'extracting'))
$$;

create or replace function spm_purge_consolidation_scope(
  p_tenant_id text, p_namespace_id text,
  p_account_epoch bigint, p_namespace_generation bigint
)
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  delete from saas_consolidation_vector_outbox
    where tenant_id = p_tenant_id and namespace_id = p_namespace_id
      and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation;
  delete from saas_consolidation_provider_attempts
    where tenant_id = p_tenant_id and namespace_id = p_namespace_id
      and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation;
  delete from saas_consolidation_recovery_receipts
    where tenant_id = p_tenant_id and namespace_id = p_namespace_id
      and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation;
end;
$$;

revoke all on function spm_count_tenant_data(text,text,bigint,bigint),
  spm_purge_consolidation_scope(text,text,bigint,bigint) from public;
grant execute on function spm_count_tenant_data(text,text,bigint,bigint),
  spm_purge_consolidation_scope(text,text,bigint,bigint) to spm_api;

insert into spm_schema_versions(component, version, applied_at)
values ('consolidation', 3, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();

-- 2026-09-04 post-launch grant fix: the hotfix migrations created tables
-- without grants for the app role, breaking the data-plane ingest path
-- (500 DATA_PLANE_INGEST_FAILED). Idempotent grants follow.
-- saas_consolidation_skip_receipts is created by the v4 migration, which runs
-- after this one, so each grant is skipped when its table is not present yet.
-- A bare GRANT would abort the whole chain on a fresh database.
DO $$
BEGIN
  IF to_regclass('public.saas_consolidation_provider_attempts') IS NOT NULL THEN
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.saas_consolidation_provider_attempts TO spm_api;
  END IF;
  IF to_regclass('public.saas_consolidation_recovery_receipts') IS NOT NULL THEN
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.saas_consolidation_recovery_receipts TO spm_api;
  END IF;
  IF to_regclass('public.saas_consolidation_scopes') IS NOT NULL THEN
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.saas_consolidation_scopes TO spm_api;
  END IF;
  IF to_regclass('public.saas_consolidation_skip_receipts') IS NOT NULL THEN
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.saas_consolidation_skip_receipts TO spm_api;
  END IF;
END $$;
