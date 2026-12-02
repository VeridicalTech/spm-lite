-- Non-searchable raw context units. No extraction, jobs, candidates or sources.
-- Apply as a trusted migration role with SUPERUSER/BYPASSRLS: lifecycle helpers
-- intentionally span principals/generations while FORCE RLS remains enabled.
-- Functions stay owned by that migration role, NOT the non-bypass table owner.
-- The application must not be a member of the migration/BYPASSRLS owner role.
-- Existing deployments grant the shared spm_table_owner DDL role to app roles.
-- FORCE RLS still scopes their DML; DDL-capable members remain trusted and can
-- alter policies. This migration does not add or remove that membership.
do $$
begin
  if not exists (select 1 from pg_roles where rolname = current_user
                  and (rolsuper or rolbypassrls)) then
    raise exception 'context artifact migration requires a trusted RLS-bypass owner';
  end if;
  if to_regprocedure('public.spm_source_id_retired(text,text,bigint,text)') is null then
    raise exception 'context artifacts require history_deletion v5 permanent source retirement';
  end if;
end $$;

create table if not exists public.spm_context_artifacts (
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  principal_id text not null,
  user_partition text not null,
  artifact_id text not null,
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  payload bytea,
  state text not null default 'active' check (state in ('active', 'deleted')),
  origin_source_ids text[] not null,
  placement_version bigint not null check (placement_version > 0),
  authz_graph_version bigint not null check (authz_graph_version > 0),
  created_at timestamptz not null default statement_timestamp(),
  expires_at timestamptz not null,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation,
               principal_id, user_partition, artifact_id),
  check (artifact_id = 'ctxa-v1:' || sha256),
  check ((state = 'active' and payload is not null and octet_length(payload) between 1 and 262144)
      or (state = 'deleted' and payload is null)),
  constraint spm_context_artifacts_origins_bounded
    check (cardinality(origin_source_ids) between 1 and 64 and array_position(origin_source_ids, null) is null)
);
-- Reapplying a candidate migration must enforce the new binding invariant on
-- an existing local-verification table too, not just CREATE TABLE's first run.
alter table public.spm_context_artifacts alter column origin_source_ids drop default;
do $$
begin
  if not exists (select 1 from pg_constraint
                  where conrelid = 'public.spm_context_artifacts'::regclass
                    and conname = 'spm_context_artifacts_origins_bounded') then
    alter table public.spm_context_artifacts add constraint spm_context_artifacts_origins_bounded
      check (cardinality(origin_source_ids) between 1 and 64 and array_position(origin_source_ids, null) is null) not valid;
  end if;
  alter table public.spm_context_artifacts validate constraint spm_context_artifacts_origins_bounded;
end $$;
create index if not exists spm_context_artifacts_expires_active_idx
  on public.spm_context_artifacts (expires_at) where state = 'active';
create index if not exists spm_context_artifacts_origin_idx
  on public.spm_context_artifacts using gin (origin_source_ids);
create index if not exists spm_context_artifacts_tenant_created_active_idx
  on public.spm_context_artifacts (tenant_id, created_at) where state = 'active';
create index if not exists spm_context_artifacts_tenant_expires_active_idx
  on public.spm_context_artifacts (tenant_id, expires_at) where state = 'active';
-- The primary-key prefix serves scoped and bounded-history lookups.
alter table public.spm_context_artifacts enable row level security;
alter table public.spm_context_artifacts force row level security;
drop policy if exists spm_context_artifacts_scope on public.spm_context_artifacts;
create policy spm_context_artifacts_scope on public.spm_context_artifacts
  using (
    tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint
    and principal_id = current_setting('app.artifact_principal_id', true)
    and user_partition = current_setting('app.artifact_partition', true)
  ) with check (
    tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint
    and principal_id = current_setting('app.artifact_principal_id', true)
    and user_partition = current_setting('app.artifact_partition', true)
  );
revoke all on public.spm_context_artifacts from public;

create or replace function public.spm_count_context_artifacts_history(
  p_tenant_id text, p_max_account_epoch bigint, p_max_namespace_generation bigint
) returns bigint language plpgsql security definer set search_path = pg_catalog, pg_temp as $$
declare v_count bigint;
begin
  if p_tenant_id is null or p_tenant_id = ''
     or current_setting('app.tenant_id', true) is distinct from p_tenant_id
     or p_max_account_epoch is null or p_max_account_epoch < 1
     or p_max_namespace_generation is null or p_max_namespace_generation < 1 then
    raise exception 'invalid artifact history scope' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_tenant_id, 0));
  select count(*) into v_count from public.spm_context_artifacts
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation and payload is not null;
  return v_count;
end $$;

create or replace function public.spm_purge_context_artifacts_history(
  p_tenant_id text, p_max_account_epoch bigint, p_max_namespace_generation bigint
) returns bigint language plpgsql security definer set search_path = pg_catalog, pg_temp as $$
declare v_count bigint;
begin
  if p_tenant_id is null or p_tenant_id = ''
     or current_setting('app.tenant_id', true) is distinct from p_tenant_id
     or p_max_account_epoch is null or p_max_account_epoch < 1
     or p_max_namespace_generation is null or p_max_namespace_generation < 1 then
    raise exception 'invalid artifact history scope' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_tenant_id, 0));
  delete from public.spm_context_artifacts
   where tenant_id = p_tenant_id and account_epoch <= p_max_account_epoch
     and namespace_generation <= p_max_namespace_generation;
  get diagnostics v_count = row_count;
  return v_count;
end $$;

create or replace function public.spm_delete_context_artifacts_by_source(
  p_tenant_id text, p_namespace_id text, p_account_epoch bigint,
  p_namespace_generation bigint, p_source_id text
) returns bigint language plpgsql security definer set search_path = pg_catalog, pg_temp as $$
declare v_count bigint;
begin
  if p_tenant_id is null or p_tenant_id = '' or p_namespace_id is null or p_namespace_id = ''
     or current_setting('app.tenant_id', true) is distinct from p_tenant_id
     or current_setting('app.namespace_id', true) is distinct from p_namespace_id
     or nullif(current_setting('app.account_epoch', true), '')::bigint is distinct from p_account_epoch
     or nullif(current_setting('app.namespace_generation', true), '')::bigint is distinct from p_namespace_generation
     or p_account_epoch is null or p_account_epoch < 1
     or p_namespace_generation is null or p_namespace_generation < 1
     or p_source_id is null or length(p_source_id) not between 1 and 256 then
    raise exception 'invalid artifact source scope' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock_shared(
    hashtextextended(jsonb_build_array(p_tenant_id, p_namespace_id)::text, 0));
  if not exists (select 1 from public.saas_memory_fences
                 where tenant_id = p_tenant_id and namespace_id = p_namespace_id
                   and account_epoch = p_account_epoch and namespace_generation = p_namespace_generation) then
    raise exception 'stale_fence' using errcode = '22023';
  end if;
  update public.spm_context_artifacts set payload = null, state = 'deleted'
   where tenant_id = p_tenant_id and namespace_id = p_namespace_id
     and account_epoch = p_account_epoch and namespace_generation <= p_namespace_generation
     and origin_source_ids @> array[p_source_id] and state = 'active';
  get diagnostics v_count = row_count;
  return v_count;
end $$;

create or replace function public.spm_expire_context_artifacts(p_batch_limit integer default 1000)
returns bigint language plpgsql security definer set search_path = pg_catalog, pg_temp as $$
declare v_count bigint;
begin
  if p_batch_limit is null or p_batch_limit not between 1 and 1000 then
    raise exception 'invalid artifact expiry batch' using errcode = '22023';
  end if;
  with expired as (
    select tenant_id, namespace_id, account_epoch, namespace_generation,
           principal_id, user_partition, artifact_id
      from public.spm_context_artifacts
     where state = 'active' and expires_at <= statement_timestamp()
     order by expires_at limit p_batch_limit for update skip locked
  )
  update public.spm_context_artifacts a set payload = null, state = 'deleted'
    from expired e
   where (a.tenant_id,a.namespace_id,a.account_epoch,a.namespace_generation,a.principal_id,a.user_partition,a.artifact_id)
       = (e.tenant_id,e.namespace_id,e.account_epoch,e.namespace_generation,e.principal_id,e.user_partition,e.artifact_id);
  get diagnostics v_count = row_count;
  return v_count;
end $$;

create or replace function public.spm_expire_context_artifacts_for_tenant(
  p_tenant text, p_retention_days integer, p_limit integer default 1000
) returns bigint language plpgsql security definer set search_path = pg_catalog, pg_temp as $$
declare v_count bigint;
begin
  if p_tenant is null or length(p_tenant) not between 1 and 512
     or p_retention_days is null or p_retention_days not between 1 and 365
     or p_limit is null or p_limit not between 1 and 1000 then
    raise exception 'invalid artifact tenant retention batch' using errcode = '22023';
  end if;
  -- Separate indexed ranges avoid an OR scan of an entire tenant. Both
  -- branches lock at most p_limit rows TOTAL, skipping rows owned elsewhere.
  with expired as materialized (
    select tenant_id, namespace_id, account_epoch, namespace_generation,
           principal_id, user_partition, artifact_id
      from public.spm_context_artifacts
     where tenant_id = p_tenant and state = 'active'
       and expires_at <= statement_timestamp()
     order by expires_at limit p_limit for update skip locked
  ), policy_expired as materialized (
    select tenant_id, namespace_id, account_epoch, namespace_generation,
           principal_id, user_partition, artifact_id
      from public.spm_context_artifacts
     where tenant_id = p_tenant and state = 'active'
       and expires_at > statement_timestamp()
       and created_at <= statement_timestamp() - p_retention_days * interval '1 day'
     order by created_at limit (p_limit - (select count(*) from expired))
     for update skip locked
  ), victims as (
    select * from expired union all select * from policy_expired
  )
  update public.spm_context_artifacts a set payload = null, state = 'deleted'
    from victims v
   where (a.tenant_id,a.namespace_id,a.account_epoch,a.namespace_generation,a.principal_id,a.user_partition,a.artifact_id)
       = (v.tenant_id,v.namespace_id,v.account_epoch,v.namespace_generation,v.principal_id,v.user_partition,v.artifact_id);
  get diagnostics v_count = row_count;
  return v_count;
end $$;

create or replace function public.spm_context_artifact_tenants(
  p_after text default '', p_limit integer default 64
) returns table(tenant_id text)
language plpgsql security definer set search_path = pg_catalog, pg_temp as $$
declare v_after text := p_after; v_next text; v_step integer;
begin
  if p_after is null or length(p_after) > 512
     or p_limit is null or p_limit not between 1 and 64 then
    raise exception 'invalid artifact tenant cursor' using errcode = '22023';
  end if;
  -- A bounded loose-index scan: one seek per distinct tenant, rather than
  -- reading every capture of a large tenant to compute DISTINCT. No payload.
  for v_step in 1..p_limit loop
    select a.tenant_id into v_next from public.spm_context_artifacts a
     where a.state = 'active' and a.payload is not null and a.tenant_id > v_after
     order by a.tenant_id limit 1;
    exit when not found;
    tenant_id := v_next;
    return next;
    v_after := v_next;
  end loop;
end $$;

revoke all on function public.spm_count_context_artifacts_history(text,bigint,bigint) from public;
revoke all on function public.spm_purge_context_artifacts_history(text,bigint,bigint) from public;
revoke all on function public.spm_delete_context_artifacts_by_source(text,text,bigint,bigint,text) from public;
revoke all on function public.spm_expire_context_artifacts(integer) from public;
revoke all on function public.spm_expire_context_artifacts_for_tenant(text,integer,integer) from public;
revoke all on function public.spm_context_artifact_tenants(text,integer) from public;
do $$
declare r text;
begin
  if exists (select 1 from pg_roles where rolname = 'spm_table_owner') then
    alter table public.spm_context_artifacts owner to spm_table_owner;
  end if;
  foreach r in array array['anon', 'authenticated'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on public.spm_context_artifacts from %I', r);
      execute format('revoke all on function public.spm_count_context_artifacts_history(text,bigint,bigint) from %I', r);
      execute format('revoke all on function public.spm_purge_context_artifacts_history(text,bigint,bigint) from %I', r);
      execute format('revoke all on function public.spm_delete_context_artifacts_by_source(text,text,bigint,bigint,text) from %I', r);
      execute format('revoke all on function public.spm_expire_context_artifacts(integer) from %I', r);
      execute format('revoke all on function public.spm_expire_context_artifacts_for_tenant(text,integer,integer) from %I', r);
      execute format('revoke all on function public.spm_context_artifact_tenants(text,integer) from %I', r);
    end if;
  end loop;
  foreach r in array array['spm_api', 'spm_recall_worker'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('grant select, insert on public.spm_context_artifacts to %I', r);
      execute format('grant execute on function public.spm_count_context_artifacts_history(text,bigint,bigint) to %I', r);
      execute format('grant execute on function public.spm_purge_context_artifacts_history(text,bigint,bigint) to %I', r);
      execute format('grant execute on function public.spm_delete_context_artifacts_by_source(text,text,bigint,bigint,text) to %I', r);
    end if;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'spm_api') then
    revoke all on function public.spm_expire_context_artifacts(integer) from spm_api;
    revoke all on function public.spm_expire_context_artifacts_for_tenant(text,integer,integer) from spm_api;
    revoke all on function public.spm_context_artifact_tenants(text,integer) from spm_api;
  end if;
  if exists (select 1 from pg_roles where rolname = 'spm_recall_worker') then
    grant execute on function public.spm_expire_context_artifacts(integer) to spm_recall_worker;
    grant execute on function public.spm_expire_context_artifacts_for_tenant(text,integer,integer) to spm_recall_worker;
    grant execute on function public.spm_context_artifact_tenants(text,integer) to spm_recall_worker;
  end if;
  if to_regclass('public.spm_schema_versions') is not null then
    insert into public.spm_schema_versions(component, version, applied_at)
    values ('context_artifacts', 1, now()) on conflict (component) do update
      set version = greatest(spm_schema_versions.version, excluded.version), applied_at = now();
  end if;
end $$;
