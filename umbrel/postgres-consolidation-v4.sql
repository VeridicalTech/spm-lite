-- consolidation schema v4 (2026-09-02): ambient poison-batch skip ledger.
--
-- The ring-aware skip (handover §59 integration) lets the consolidation
-- workflow advance past a repeatedly contract-failing batch ONLY when every
-- fact in it is a Ring-1 ambient proxy capture (assistant/tool_output).
-- Explicit Ring-0 facts still quarantine. Skips are durable, audited, and
-- body-free (fact ids + hashes, never content).
--
-- v3 lesson applied: any new worker-only table must be covered by the
-- SECURITY DEFINER count/purge functions in the SAME migration, or every
-- spm_api quota/purge path 500s (2026-09-02 incident).

create table if not exists saas_consolidation_skip_receipts (
  skip_id text primary key,
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  from_watermark text not null,
  to_watermark text not null,
  candidate_ids jsonb not null,
  prompt_sha256 text not null check (prompt_sha256 ~ '^[0-9a-f]{64}$'),
  failure_class text not null,
  attempt_count integer not null check (attempt_count >= 1),
  tokens_spent bigint not null default 0 check (tokens_spent >= 0),
  receipt_hash text not null check (receipt_hash ~ '^[0-9a-f]{64}$'),
  created_at bigint not null,
  check (length(skip_id) between 1 and 128),
  check (jsonb_typeof(candidate_ids) = 'array')
);

create index if not exists saas_consolidation_skip_receipts_scope_idx
  on saas_consolidation_skip_receipts(
    tenant_id, namespace_id, account_epoch, namespace_generation, created_at
  );

grant select, insert on saas_consolidation_skip_receipts to spm_recall_worker;

alter table saas_consolidation_skip_receipts enable row level security;
alter table saas_consolidation_skip_receipts force row level security;

drop policy if exists worker_saas_consolidation_skip_receipts
  on saas_consolidation_skip_receipts;
create policy worker_saas_consolidation_skip_receipts
  on saas_consolidation_skip_receipts
  using (current_user = 'spm_recall_worker')
  with check (current_user = 'spm_recall_worker');

-- Exact-scope counter gains the skip ledger (17th column, appended; existing
-- positions unchanged). Drop+recreate because the returns-table type changes;
-- the ACL is re-asserted below.
drop function if exists spm_count_tenant_data(text,text,bigint,bigint);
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
  retryable_extraction_jobs bigint, skip_receipts bigint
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
        and state in ('queued', 'retry_pending', 'extracting')),
    (select count(*) from saas_consolidation_skip_receipts
      where tenant_id = p_tenant_id and namespace_id = p_namespace_id
        and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation)
$$;

-- Exact-scope purge covers the skip ledger.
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
  delete from saas_consolidation_skip_receipts
    where tenant_id = p_tenant_id and namespace_id = p_namespace_id
      and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation;
end;
$$;

-- drop+create above loses the function ACL; re-assert the v3 contract.
revoke all on function spm_count_tenant_data(text,text,bigint,bigint),
  spm_purge_consolidation_scope(text,text,bigint,bigint) from public;
grant execute on function spm_count_tenant_data(text,text,bigint,bigint),
  spm_purge_consolidation_scope(text,text,bigint,bigint) to spm_api;

insert into spm_schema_versions(component, version, applied_at)
values ('consolidation', 4, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();

-- 2026-09-04 post-launch grant fix: the hotfix migrations created tables
-- without grants for the app role, breaking the data-plane ingest path
-- (500 DATA_PLANE_INGEST_FAILED). Idempotent grants follow.
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.saas_consolidation_provider_attempts TO spm_api;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.saas_consolidation_recovery_receipts TO spm_api;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.saas_consolidation_scopes TO spm_api;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.saas_consolidation_skip_receipts TO spm_api;
