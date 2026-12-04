-- Candidate readiness / lexical projections, applied 2026-11-29 on production
-- straight from fleet-ops and only now committed (2026-12-04). The repo's
-- docker/test-pg.sh carried a simplified stand-in; this file is the real DDL
-- so a fresh deploy and CI build the same objects production already has.
--
-- Why they exist: the tenant_readiness probe and the lexical lane read these
-- projections instead of JSONB predicates, so a readiness count is an index
-- range scan and the lexical lane never touches saas_candidates.payload.
-- saas_candidates_read joins the partition projection back onto the base row,
-- which keeps FORCE RLS satisfied without exposing payload to the reader.
--
-- Idempotent: every object is created only when absent and the backfill is a
-- plain upsert, so re-running is a no-op.

-- The view below selects these; candidates_source_scoped_index also adds them,
-- so both orders of application stay valid.
alter table saas_candidates
  add column if not exists candidate_source_id text
    generated always as (payload->>'source_id') stored;
alter table saas_candidates
  add column if not exists candidate_state text
    generated always as (payload->>'state') stored;
alter table saas_candidates
  add column if not exists candidate_tombstone_state text
    generated always as (coalesce(payload->>'tombstone_state', 'active')) stored;

alter table saas_sources
  add column if not exists source_user_partition text;
alter table saas_sources
  add column if not exists source_state text;

update saas_sources
   set source_user_partition = coalesce(payload->>'user_partition', ''),
       source_state = payload->>'state'
 where source_user_partition is distinct from coalesce(payload->>'user_partition', '')
    or source_state is distinct from payload->>'state';

create or replace function public.spm_project_source_readiness()
returns trigger
language plpgsql
set search_path to 'pg_catalog'
as $function$
declare repaired integer;
begin
  if new.source_user_partition is distinct from coalesce(new.payload->>'user_partition', '')
     or new.source_state is distinct from new.payload->>'state' then
    execute format('update %I.%I set source_user_partition=coalesce(payload->>''user_partition'', ''''), source_state=payload->>''state'' where tenant_id=$1 and namespace_id=$2 and account_epoch=$3 and namespace_generation=$4 and source_id=$5 and (source_user_partition is distinct from coalesce(payload->>''user_partition'', '''') or source_state is distinct from payload->>''state'')', tg_table_schema, tg_table_name)
      using new.tenant_id, new.namespace_id, new.account_epoch, new.namespace_generation, new.source_id;
    get diagnostics repaired = row_count;
    if repaired <> 1 then
      raise exception 'readiness projection repair requires one fenced row';
    end if;
  end if;
  return null;
end $function$;

drop trigger if exists saas_sources_readiness_projection on saas_sources;
create trigger saas_sources_readiness_projection
  after insert or update on saas_sources
  for each row execute function public.spm_project_source_readiness();

create table if not exists saas_candidate_read_projection (
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null,
  namespace_generation bigint not null,
  candidate_id text not null,
  candidate_user_partition text,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id)
);

create table if not exists saas_candidate_lexical_projection (
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null,
  namespace_generation bigint not null,
  candidate_id text not null,
  candidate_user_partition text,
  candidate_state text,
  tombstone_state text,
  search_tsv tsvector,
  value_text text,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id)
);

create index if not exists saas_candidate_read_projection_partition_idx
  on saas_candidate_read_projection (
    tenant_id, namespace_id, account_epoch, namespace_generation,
    candidate_user_partition, candidate_id
  );

create index if not exists saas_candidate_lexical_projection_scope_idx
  on saas_candidate_lexical_projection (
    tenant_id, namespace_id, account_epoch, namespace_generation,
    candidate_user_partition, candidate_state, tombstone_state
  );

create index if not exists idx_lexical_proj_search_tsv
  on saas_candidate_lexical_projection using gin (search_tsv);

alter table saas_candidate_read_projection enable row level security;
alter table saas_candidate_read_projection force row level security;
alter table saas_candidate_lexical_projection enable row level security;
alter table saas_candidate_lexical_projection force row level security;

drop policy if exists tenant_saas_candidate_read_projection on saas_candidate_read_projection;
create policy tenant_saas_candidate_read_projection on saas_candidate_read_projection
  for all
  using (
    tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = (nullif(current_setting('app.account_epoch', true), ''))::bigint
    and namespace_generation = (nullif(current_setting('app.namespace_generation', true), ''))::bigint
  )
  with check (
    tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = (nullif(current_setting('app.account_epoch', true), ''))::bigint
    and namespace_generation = (nullif(current_setting('app.namespace_generation', true), ''))::bigint
  );

drop policy if exists tenant_saas_candidate_lexical_projection on saas_candidate_lexical_projection;
create policy tenant_saas_candidate_lexical_projection on saas_candidate_lexical_projection
  for all
  using (
    tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = (nullif(current_setting('app.account_epoch', true), ''))::bigint
    and namespace_generation = (nullif(current_setting('app.namespace_generation', true), ''))::bigint
  )
  with check (
    tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = (nullif(current_setting('app.account_epoch', true), ''))::bigint
    and namespace_generation = (nullif(current_setting('app.namespace_generation', true), ''))::bigint
  );

grant select, insert, update, delete on saas_candidate_read_projection to spm_api, spm_recall_worker;
grant select, insert, update, delete on saas_candidate_lexical_projection to spm_api, spm_recall_worker;

create or replace function public.spm_sync_candidate_read_projection()
returns trigger
language plpgsql
set search_path to 'pg_catalog'
as $function$
begin
  if tg_op='DELETE' or (tg_op='UPDATE' and
      (old.tenant_id,old.namespace_id,old.account_epoch,old.namespace_generation,old.candidate_id)
      is distinct from (new.tenant_id,new.namespace_id,new.account_epoch,new.namespace_generation,new.candidate_id)) then
    execute format('delete from %I.saas_candidate_read_projection where tenant_id=$1 and namespace_id=$2 and account_epoch=$3 and namespace_generation=$4 and candidate_id=$5',tg_table_schema)
      using old.tenant_id,old.namespace_id,old.account_epoch,old.namespace_generation,old.candidate_id;
  end if;
  if tg_op<>'DELETE' then
    execute format('insert into %I.saas_candidate_read_projection as p(tenant_id,namespace_id,account_epoch,namespace_generation,candidate_id,candidate_user_partition) values($1,$2,$3,$4,$5,$6) on conflict(tenant_id,namespace_id,account_epoch,namespace_generation,candidate_id) do update set candidate_user_partition=excluded.candidate_user_partition where p.candidate_user_partition is distinct from excluded.candidate_user_partition',tg_table_schema)
      using new.tenant_id,new.namespace_id,new.account_epoch,new.namespace_generation,new.candidate_id,coalesce(new.payload->>'user_partition','');
  end if;
  return null;
end $function$;

create or replace function public.spm_sync_candidate_lexical_projection()
returns trigger
language plpgsql
set search_path to 'pg_catalog'
as $function$
begin
  if tg_op='DELETE' or (tg_op='UPDATE' and
      (old.tenant_id,old.namespace_id,old.account_epoch,old.namespace_generation,old.candidate_id)
      is distinct from (new.tenant_id,new.namespace_id,new.account_epoch,new.namespace_generation,new.candidate_id)) then
    execute format('delete from %I.saas_candidate_lexical_projection where tenant_id=$1 and namespace_id=$2 and account_epoch=$3 and namespace_generation=$4 and candidate_id=$5',tg_table_schema)
      using old.tenant_id,old.namespace_id,old.account_epoch,old.namespace_generation,old.candidate_id;
  end if;
  if tg_op<>'DELETE' then
    execute format('insert into %I.saas_candidate_lexical_projection as p(tenant_id,namespace_id,account_epoch,namespace_generation,candidate_id,candidate_user_partition,candidate_state,tombstone_state,search_tsv,value_text) values($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) on conflict(tenant_id,namespace_id,account_epoch,namespace_generation,candidate_id) do update set candidate_user_partition=excluded.candidate_user_partition,candidate_state=excluded.candidate_state,tombstone_state=excluded.tombstone_state,search_tsv=excluded.search_tsv,value_text=excluded.value_text where (p.candidate_user_partition,p.candidate_state,p.tombstone_state,p.search_tsv,p.value_text) is distinct from (excluded.candidate_user_partition,excluded.candidate_state,excluded.tombstone_state,excluded.search_tsv,excluded.value_text)',tg_table_schema)
      using new.tenant_id,new.namespace_id,new.account_epoch,new.namespace_generation,new.candidate_id,
        coalesce(new.payload->>'user_partition',''),new.payload->>'state',
        coalesce(new.payload->>'tombstone_state','active'),
        to_tsvector('simple',coalesce(new.payload#>>'{core_record,topic_id}','') || ' ' ||
          coalesce(new.payload#>>'{core_record,key}','') || ' ' || coalesce(new.payload#>>'{core_record,value}','')),
        coalesce(new.payload#>>'{core_record,value}','');
  end if;
  return null;
end $function$;

drop trigger if exists saas_candidates_readiness_projection on saas_candidates;
create trigger saas_candidates_readiness_projection
  after insert or delete or update of payload, tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id
  on saas_candidates
  for each row execute function public.spm_sync_candidate_read_projection();

drop trigger if exists saas_candidates_lexical_projection on saas_candidates;
create trigger saas_candidates_lexical_projection
  after insert or delete or update of payload, tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id
  on saas_candidates
  for each row execute function public.spm_sync_candidate_lexical_projection();

-- Backfill: the triggers only fire for rows written after this point.
insert into saas_candidate_read_projection as p (
  tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id, candidate_user_partition
)
select tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id,
       coalesce(payload->>'user_partition', '')
  from saas_candidates
on conflict (tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id)
do update set candidate_user_partition = excluded.candidate_user_partition
 where p.candidate_user_partition is distinct from excluded.candidate_user_partition;

insert into saas_candidate_lexical_projection as p (
  tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id,
  candidate_user_partition, candidate_state, tombstone_state, search_tsv, value_text
)
select tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id,
       coalesce(payload->>'user_partition', ''), payload->>'state',
       coalesce(payload->>'tombstone_state', 'active'),
       to_tsvector('simple', coalesce(payload#>>'{core_record,topic_id}','') || ' ' ||
         coalesce(payload#>>'{core_record,key}','') || ' ' || coalesce(payload#>>'{core_record,value}','')),
       coalesce(payload#>>'{core_record,value}','')
  from saas_candidates
on conflict (tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id)
do update set candidate_user_partition = excluded.candidate_user_partition,
              candidate_state = excluded.candidate_state,
              tombstone_state = excluded.tombstone_state,
              search_tsv = excluded.search_tsv,
              value_text = excluded.value_text
 where (p.candidate_user_partition, p.candidate_state, p.tombstone_state, p.search_tsv, p.value_text)
       is distinct from (excluded.candidate_user_partition, excluded.candidate_state, excluded.tombstone_state, excluded.search_tsv, excluded.value_text);

create or replace view saas_candidates_read as
select b.tenant_id,
       b.namespace_id,
       b.account_epoch,
       b.namespace_generation,
       b.candidate_id,
       b.payload,
       b.consolidated_seq,
       b.vector,
       b.candidate_source_id,
       b.candidate_state,
       b.candidate_tombstone_state,
       p.candidate_user_partition
  from saas_candidates b
  join saas_candidate_read_projection p
    using (tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id);

grant select on saas_candidates_read to spm_api, spm_recall_worker;

insert into spm_schema_versions(component, version, applied_at)
values ('candidate_projections', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
