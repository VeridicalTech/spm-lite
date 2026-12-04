-- history_deletion schema v7 (2026-10-01): fence edge-only core scopes.
--
-- v6 databases already have the core purge function and therefore skip the
-- bootstrap/v6 SQL.  Recreate only that function here so the migration is safe
-- to run on an existing database without replaying the larger SaaS history
-- function signatures.  The affected-scope union must include topic_edges:
-- an edge-only scope has no records, jobs, or revision row to seed its wildcard
-- tombstone before the purge deletes the edge.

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
values ('history_deletion', 7, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
