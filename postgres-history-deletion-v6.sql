-- history_deletion schema v6 (2026-09-30): release the tenant advisory lock after row-lock fencing.
-- The preflight FOR UPDATE locks remain held through the atomic delete, so lease acquisition is still fenced.
-- ledger (consolidation v4) in the all-history count/purge functions.
-- Same access-path rule as consolidation v3: these run as spm_api through
-- SECURITY DEFINER functions; the underlying table stays worker-only.
--
-- Both functions change their returns-table signature (column appended), so
-- they must be dropped and recreated; ACLs are re-asserted below.

drop function if exists spm_count_tenant_history(text,bigint,bigint);
drop function if exists spm_purge_tenant_history(text,bigint,bigint,bigint);

create or replace function spm_count_tenant_history(
  p_tenant_id text, p_max_account_epoch bigint,
  p_max_namespace_generation bigint
)
returns table (
  sources bigint, candidates bigint, jobs bigint, dead_letters bigint,
  outbox bigint, active_extraction_leases bigint,
  retryable_extraction_jobs bigint, derived_lineage bigint,
  vector_cleanup_tasks bigint, active_vector_cleanup_leases bigint,
  observations bigint, consolidation_scopes bigint,
  active_consolidation_leases bigint, provider_attempts bigint,
  recovery_receipts bigint, consolidation_vector_outbox bigint,
  skip_receipts bigint
)
language sql stable security definer set search_path = public, pg_temp as $$
  select
    (select count(*) from saas_sources
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation),
    (select count(*) from saas_candidates
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation),
    (select count(*) from saas_extraction_jobs
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation),
    (select count(*) from saas_extraction_jobs
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation and state = 'dead_letter'),
    (select count(*) from saas_job_outbox
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation),
    (select count(*) from saas_extraction_jobs
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation and state = 'extracting'
        and leased_until > extract(epoch from now())::bigint),
    (select count(*) from saas_extraction_jobs
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation
        and state in ('queued', 'retry_pending', 'extracting')),
    (select count(*) from saas_derived_lineage
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation),
    (select count(*) from saas_vector_cleanup_tasks
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation),
    (select count(*) from saas_vector_cleanup_tasks
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation and state = 'extracting'
        and leased_until > extract(epoch from now())::bigint),
    (select count(*) from saas_observations
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation),
    (select count(*) from saas_consolidation_scopes
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation),
    (select count(*) from saas_consolidation_scopes
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation and state = 'running'
        and leased_until > extract(epoch from now())::bigint),
    (select count(*) from saas_consolidation_provider_attempts
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation),
    (select count(*) from saas_consolidation_recovery_receipts
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation),
    (select count(*) from saas_consolidation_vector_outbox
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation),
    (select count(*) from saas_consolidation_skip_receipts
      where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
        and namespace_generation <= p_max_namespace_generation)
$$;

create or replace function spm_purge_tenant_history(
  p_tenant_id text, p_max_account_epoch bigint,
  p_max_namespace_generation bigint, p_overview_clear_epoch bigint
)
returns table (
  deleted_sources bigint, deleted_candidates bigint, deleted_jobs bigint,
  deleted_dead_letters bigint, deleted_outbox bigint,
  deleted_derived_lineage bigint, deleted_vector_cleanup_tasks bigint,
  deleted_observations bigint, deleted_consolidation_scopes bigint,
  deleted_provider_attempts bigint, deleted_recovery_receipts bigint,
  deleted_consolidation_vector_outbox bigint, deleted_skip_receipts bigint
)
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_active bigint;
begin
  if coalesce(length(p_tenant_id), 0) = 0 or p_max_account_epoch < 1
     or p_max_namespace_generation < 1 or p_overview_clear_epoch < 1 then
    raise exception 'invalid bounded tenant history purge' using errcode = '22023';
  end if;
  -- Use a session-level lock so it can be released before the large deletes.
  perform pg_advisory_lock(hashtextextended(p_tenant_id, 0));
  perform 1 from saas_extraction_jobs
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation
   for update;
  perform 1 from saas_vector_cleanup_tasks
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation
   for update;
  perform 1 from saas_consolidation_scopes
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation
   for update;
  select count(*) into v_active from saas_extraction_jobs
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation and state = 'extracting'
     and leased_until > extract(epoch from now())::bigint;
  if v_active > 0 then
    raise exception 'extraction leases are still active' using errcode = '55000';
  end if;
  select count(*) into v_active from saas_vector_cleanup_tasks
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation and state = 'extracting'
     and leased_until > extract(epoch from now())::bigint;
  if v_active > 0 then
    raise exception 'vector cleanup leases are still active' using errcode = '55000';
  end if;
  select count(*) into v_active from saas_consolidation_scopes
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation and state = 'running'
     and leased_until > extract(epoch from now())::bigint;
  if v_active > 0 then
    raise exception 'consolidation leases are still active' using errcode = '55000';
  end if;
  -- Row locks acquired above continue fencing lease acquisition until commit.
  -- Release only the advisory lock before the large delete sequence so
  -- unrelated tenant discovery/purge operations do not convoy behind it.
  perform pg_advisory_unlock(hashtextextended(p_tenant_id, 0));
  select count(*) into deleted_dead_letters from saas_extraction_jobs
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation and state = 'dead_letter';
  delete from saas_consolidation_vector_outbox
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_consolidation_vector_outbox = row_count;
  delete from saas_consolidation_provider_attempts
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_provider_attempts = row_count;
  delete from saas_consolidation_recovery_receipts
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_recovery_receipts = row_count;
  delete from saas_consolidation_skip_receipts
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_skip_receipts = row_count;
  delete from saas_observations
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_observations = row_count;
  delete from saas_consolidation_scopes
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_consolidation_scopes = row_count;
  delete from saas_vector_cleanup_tasks
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_vector_cleanup_tasks = row_count;
  delete from saas_candidates
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_candidates = row_count;
  delete from saas_sources
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_sources = row_count;
  delete from saas_extraction_jobs
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_jobs = row_count;
  delete from saas_job_outbox
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_outbox = row_count;
  delete from saas_derived_lineage
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_derived_lineage = row_count;
  return next;
exception when others then
  perform pg_advisory_unlock(hashtextextended(p_tenant_id, 0));
  raise;
end;
$$;

revoke all on function spm_count_tenant_history(text,bigint,bigint),
  spm_purge_tenant_history(text,bigint,bigint,bigint) from public;
grant execute on function spm_count_tenant_history(text,bigint,bigint),
  spm_purge_tenant_history(text,bigint,bigint,bigint) to spm_api;

-- Keep the core-history purge function in the v6 upgrade path as well as the
-- bootstrap migration. Existing databases do not re-run the bootstrap file.
create or replace function spm_purge_core_tenant_history(
  p_tenant_id text, p_max_account_epoch bigint,
  p_max_namespace_generation bigint
)
returns table (
  deleted_records bigint, deleted_archived_records bigint,
  deleted_authority_events bigint, deleted_topic_edges bigint
)
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if coalesce(length(p_tenant_id), 0) = 0 or p_max_account_epoch < 1
     or p_max_namespace_generation < 1 then
    raise exception 'invalid bounded core history purge' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_tenant_id, 0));
  insert into core_ingest_tombstones(
    tenant_id, memory_namespace_id, account_epoch, namespace_generation, source_id
  )
  select distinct tenant_id, memory_namespace_id, account_epoch, namespace_generation, ''
    from (
      select tenant_id, memory_namespace_id, account_epoch, namespace_generation
        from records
       where tenant_id = p_tenant_id
         and account_epoch <= p_max_account_epoch
         and namespace_generation <= p_max_namespace_generation
      union all
      select tenant_id, memory_namespace_id, account_epoch, namespace_generation
        from archived_records
       where tenant_id = p_tenant_id
         and account_epoch <= p_max_account_epoch
         and namespace_generation <= p_max_namespace_generation
      union all
      select tenant_id, memory_namespace_id, account_epoch, namespace_generation
        from authority_events
       where tenant_id = p_tenant_id
         and account_epoch <= p_max_account_epoch
         and namespace_generation <= p_max_namespace_generation
      union all
      select tenant_id, memory_namespace_id, account_epoch, namespace_generation
        from topic_edges
       where tenant_id = p_tenant_id
         and account_epoch <= p_max_account_epoch
         and namespace_generation <= p_max_namespace_generation
      union all
      select tenant_id, memory_namespace_id, account_epoch, namespace_generation
        from core_ingest_jobs
       where tenant_id = p_tenant_id
         and account_epoch <= p_max_account_epoch
         and namespace_generation <= p_max_namespace_generation
      union all
      select tenant_id, memory_namespace_id, account_epoch, namespace_generation
        from core_scope_revisions
       where tenant_id = p_tenant_id
         and account_epoch <= p_max_account_epoch
         and namespace_generation <= p_max_namespace_generation
    ) affected
  on conflict do nothing;
  delete from records where tenant_id = p_tenant_id
    and account_epoch <= p_max_account_epoch
    and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_records = row_count;
  delete from archived_records where tenant_id = p_tenant_id
    and account_epoch <= p_max_account_epoch
    and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_archived_records = row_count;
  delete from authority_events where tenant_id = p_tenant_id
    and account_epoch <= p_max_account_epoch
    and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_authority_events = row_count;
  delete from topic_edges where tenant_id = p_tenant_id
    and account_epoch <= p_max_account_epoch
    and namespace_generation <= p_max_namespace_generation;
  get diagnostics deleted_topic_edges = row_count;
  return next;
end;
$$;

revoke all on function spm_purge_core_tenant_history(text,bigint,bigint) from public;
grant execute on function spm_purge_core_tenant_history(text,bigint,bigint) to spm_api;

insert into spm_schema_versions(component, version, applied_at)
values ('history_deletion', 6, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
