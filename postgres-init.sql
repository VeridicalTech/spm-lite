do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'spm_core_tenant') then
    execute 'create role spm_core_tenant nologin nosuperuser nobypassrls';
  end if;
  if not exists (select 1 from pg_roles where rolname = 'spm_api') then
    execute 'create role spm_api nologin nosuperuser nobypassrls';
  end if;
  if not exists (select 1 from pg_roles where rolname = 'spm_recall_worker') then
    execute 'create role spm_recall_worker nologin nosuperuser nobypassrls';
  end if;
  execute 'alter role spm_core_tenant nologin nosuperuser nobypassrls';
  if current_user <> 'spm_core_tenant'
     and not pg_has_role(current_user, 'spm_core_tenant', 'MEMBER') then
    execute format('grant spm_core_tenant to %I', current_user);
  end if;
end
$$;

create table if not exists placement_events (
  tenant_id text not null,
  sequence bigint not null,
  placement_version integer not null,
  event_type text not null,
  payload jsonb not null,
  created_at timestamptz not null default now(),
  primary key (tenant_id, sequence)
);

create table if not exists placement_current (
  tenant_id text primary key,
  placement_version integer not null,
  isolation_level text not null,
  vector_namespace text not null,
  metadata_schema text not null,
  home_region text not null default 'local',
  projection_version integer not null,
  source_sequence bigint not null,
  cell_id text not null default '',
  cell_capability text not null default 'legacy'
);

-- Additive placement-cell migration: legacy rows remain legacy until an
-- authorized placement operation assigns an explicit Global Cell.
alter table placement_current add column if not exists cell_id text not null default '';
alter table placement_current add column if not exists cell_capability text not null default 'legacy';

create table if not exists audit_events (
  tenant_id text not null,
  event_id bigserial primary key,
  actor_id text not null,
  request_id text not null,
  event_type text not null,
  decision text not null,
  reason text not null default '',
  object_ref text not null default '',
  payload jsonb not null default '{}',
  created_at timestamptz not null default now()
);

create table if not exists records (
  record_id text not null,
  tenant_id text not null,
  memory_namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1,
  namespace_generation bigint not null default 1,
  user_id text not null,
  payload jsonb not null,
  primary key (tenant_id, memory_namespace_id, account_epoch, namespace_generation, record_id)
);

create table if not exists archived_records (
  record_id text not null,
  tenant_id text not null,
  memory_namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1,
  namespace_generation bigint not null default 1,
  user_id text not null,
  payload jsonb not null,
  primary key (tenant_id, memory_namespace_id, account_epoch, namespace_generation, record_id)
);

create table if not exists authority_events (
  event_id text not null,
  tenant_id text not null,
  memory_namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1,
  namespace_generation bigint not null default 1,
  user_id text not null,
  payload jsonb not null,
  primary key (tenant_id, memory_namespace_id, account_epoch, namespace_generation, event_id)
);

create table if not exists topic_edges (
  tenant_id text not null,
  memory_namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1,
  namespace_generation bigint not null default 1,
  source_topic text not null,
  target_topic text not null,
  relation text not null,
  weight double precision not null default 1.0,
  primary key (tenant_id, memory_namespace_id, account_epoch, namespace_generation, source_topic, target_topic, relation)
);

create table if not exists core_scope_revisions (
  tenant_id text not null,
  memory_namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  revision bigint not null default 0 check (revision >= 0),
  primary key (tenant_id, memory_namespace_id, account_epoch, namespace_generation)
);

alter table records add column if not exists memory_namespace_id text not null default '__legacy__';
alter table records add column if not exists account_epoch bigint not null default 1;
alter table records add column if not exists namespace_generation bigint not null default 1;
alter table archived_records add column if not exists memory_namespace_id text not null default '__legacy__';
alter table archived_records add column if not exists account_epoch bigint not null default 1;
alter table archived_records add column if not exists namespace_generation bigint not null default 1;
alter table authority_events add column if not exists memory_namespace_id text not null default '__legacy__';
alter table authority_events add column if not exists account_epoch bigint not null default 1;
alter table authority_events add column if not exists namespace_generation bigint not null default 1;
alter table topic_edges add column if not exists memory_namespace_id text not null default '__legacy__';
alter table topic_edges add column if not exists account_epoch bigint not null default 1;
alter table topic_edges add column if not exists namespace_generation bigint not null default 1;

alter table records no force row level security;
alter table archived_records no force row level security;
alter table authority_events no force row level security;
alter table topic_edges no force row level security;

update records set account_epoch = 1 where account_epoch < 1;
update records set namespace_generation = 1 where namespace_generation < 1;
update archived_records set account_epoch = 1 where account_epoch < 1;
update archived_records set namespace_generation = 1 where namespace_generation < 1;
update authority_events set account_epoch = 1 where account_epoch < 1;
update authority_events set namespace_generation = 1 where namespace_generation < 1;
update topic_edges set account_epoch = 1 where account_epoch < 1;
update topic_edges set namespace_generation = 1 where namespace_generation < 1;

do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'records'::regclass and conname = 'records_positive_fence') then
    alter table records add constraint records_positive_fence check (account_epoch > 0 and namespace_generation > 0);
  end if;
end $$;
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'archived_records'::regclass and conname = 'archived_records_positive_fence') then
    alter table archived_records add constraint archived_records_positive_fence check (account_epoch > 0 and namespace_generation > 0);
  end if;
end $$;
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'authority_events'::regclass and conname = 'authority_events_positive_fence') then
    alter table authority_events add constraint authority_events_positive_fence check (account_epoch > 0 and namespace_generation > 0);
  end if;
end $$;
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'topic_edges'::regclass and conname = 'topic_edges_positive_fence') then
    alter table topic_edges add constraint topic_edges_positive_fence check (account_epoch > 0 and namespace_generation > 0);
  end if;
end $$;

do $$
declare current_constraint text; current_definition text;
begin
  select conname::text, pg_get_constraintdef(oid) into current_constraint, current_definition
    from pg_constraint where conrelid = 'records'::regclass and contype = 'p' limit 1;
  if regexp_replace(coalesce(current_definition, ''), '[[:space:]]+', '', 'g') <> 'PRIMARYKEY(tenant_id,memory_namespace_id,account_epoch,namespace_generation,record_id)' then
    execute 'create unique index if not exists records_scope_pkey_idx on records (tenant_id, memory_namespace_id, account_epoch, namespace_generation, record_id)';
    if current_constraint is not null then execute format('alter table records drop constraint %I', current_constraint); end if;
    execute 'alter table records add constraint records_scope_pkey primary key using index records_scope_pkey_idx';
  end if;
end $$;
do $$
declare current_constraint text; current_definition text;
begin
  select conname::text, pg_get_constraintdef(oid) into current_constraint, current_definition
    from pg_constraint where conrelid = 'archived_records'::regclass and contype = 'p' limit 1;
  if regexp_replace(coalesce(current_definition, ''), '[[:space:]]+', '', 'g') <> 'PRIMARYKEY(tenant_id,memory_namespace_id,account_epoch,namespace_generation,record_id)' then
    execute 'create unique index if not exists archived_records_scope_pkey_idx on archived_records (tenant_id, memory_namespace_id, account_epoch, namespace_generation, record_id)';
    if current_constraint is not null then execute format('alter table archived_records drop constraint %I', current_constraint); end if;
    execute 'alter table archived_records add constraint archived_records_scope_pkey primary key using index archived_records_scope_pkey_idx';
  end if;
end $$;
do $$
declare current_constraint text; current_definition text;
begin
  select conname::text, pg_get_constraintdef(oid) into current_constraint, current_definition
    from pg_constraint where conrelid = 'authority_events'::regclass and contype = 'p' limit 1;
  if regexp_replace(coalesce(current_definition, ''), '[[:space:]]+', '', 'g') <> 'PRIMARYKEY(tenant_id,memory_namespace_id,account_epoch,namespace_generation,event_id)' then
    execute 'create unique index if not exists authority_events_scope_pkey_idx on authority_events (tenant_id, memory_namespace_id, account_epoch, namespace_generation, event_id)';
    if current_constraint is not null then execute format('alter table authority_events drop constraint %I', current_constraint); end if;
    execute 'alter table authority_events add constraint authority_events_scope_pkey primary key using index authority_events_scope_pkey_idx';
  end if;
end $$;
do $$
declare current_constraint text; current_definition text;
begin
  select conname::text, pg_get_constraintdef(oid) into current_constraint, current_definition
    from pg_constraint where conrelid = 'topic_edges'::regclass and contype = 'p' limit 1;
  if regexp_replace(coalesce(current_definition, ''), '[[:space:]]+', '', 'g') <> 'PRIMARYKEY(tenant_id,memory_namespace_id,account_epoch,namespace_generation,source_topic,target_topic,relation)' then
    execute 'create unique index if not exists topic_edges_scope_pkey_idx on topic_edges (tenant_id, memory_namespace_id, account_epoch, namespace_generation, source_topic, target_topic, relation)';
    if current_constraint is not null then execute format('alter table topic_edges drop constraint %I', current_constraint); end if;
    execute 'alter table topic_edges add constraint topic_edges_scope_pkey primary key using index topic_edges_scope_pkey_idx';
  end if;
end $$;

drop index if exists records_tenant_user_idx;
create index if not exists records_scope_user_idx
  on records(tenant_id, memory_namespace_id, account_epoch, namespace_generation, user_id);

create index if not exists records_topic_idx
  on records(tenant_id, memory_namespace_id, account_epoch, namespace_generation, user_id, (payload->>'topic_id'));

create index if not exists records_topic_key_idx
  on records(tenant_id, memory_namespace_id, account_epoch, namespace_generation, user_id,
             (payload->>'topic_id'), (payload->>'key'));

create extension if not exists pg_trgm;
create index if not exists records_value_trgm_idx
  on records using gin (lower(payload->>'value') gin_trgm_ops);

create index if not exists archived_records_scope_user_idx
  on archived_records(tenant_id, memory_namespace_id, account_epoch, namespace_generation, user_id);

create index if not exists authority_events_scope_user_idx
  on authority_events(tenant_id, memory_namespace_id, account_epoch, namespace_generation, user_id);

create index if not exists topic_edges_scope_idx
  on topic_edges(tenant_id, memory_namespace_id, account_epoch, namespace_generation);

grant usage on schema public to spm_core_tenant;
grant select, insert, update, delete on records, archived_records, authority_events, topic_edges to spm_core_tenant;
grant select, insert, update on core_scope_revisions to spm_core_tenant;

create table if not exists saas_sources (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1 check (account_epoch > 0),
  namespace_generation bigint not null default 1 check (namespace_generation > 0),
  source_id text not null,
  acl_scope text[] not null default array['recall']::text[],
  placement_version integer not null default 1 check (placement_version > 0),
  authz_graph_version integer not null default 1 check (authz_graph_version > 0),
  payload jsonb not null,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, source_id)
);

alter table saas_sources add column if not exists acl_scope text[] not null default array['recall']::text[];
alter table saas_sources add column if not exists placement_version integer not null default 1;
alter table saas_sources add column if not exists authz_graph_version integer not null default 1;
-- Capture channel (2026-11-29): proxy | ingest | mcp, '' on rows written before
-- the dimension existed. A column, not a payload key: the extraction workers
-- decode the payload with their own dataclass and reject unknown keys.
alter table saas_sources add column if not exists origin text not null default '';
update saas_sources set acl_scope = array['recall']::text[] where acl_scope is null;
update saas_sources set placement_version = 1 where placement_version < 1;
update saas_sources set authz_graph_version = 1 where authz_graph_version < 1;
alter table saas_sources drop constraint if exists saas_sources_placement_version_positive;
alter table saas_sources add constraint saas_sources_placement_version_positive
  check (placement_version > 0) not valid;
alter table saas_sources validate constraint saas_sources_placement_version_positive;
alter table saas_sources drop constraint if exists saas_sources_authz_graph_version_positive;
alter table saas_sources add constraint saas_sources_authz_graph_version_positive
  check (authz_graph_version > 0) not valid;
alter table saas_sources validate constraint saas_sources_authz_graph_version_positive;

create table if not exists saas_candidates (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1 check (account_epoch > 0),
  namespace_generation bigint not null default 1 check (namespace_generation > 0),
  candidate_id text not null,
  payload jsonb not null,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id)
);

-- Consolidation cursor (2026-08-24): monotonic per-row insertion sequence.
-- core_record.created_at has seconds precision, so a (created_at, id)
-- watermark could skip same-second inserts; the bigserial default is
-- evaluated per row, giving the consolidation worker a gap-free high-water
-- mark in insertion order.
create sequence if not exists saas_candidates_consolidated_seq;
alter table saas_candidates
  add column if not exists consolidated_seq bigint not null default nextval('saas_candidates_consolidated_seq');
alter table saas_candidates
  alter column consolidated_seq set default nextval('saas_candidates_consolidated_seq');

create index if not exists saas_candidates_consolidated_seq_idx
  on saas_candidates (tenant_id, namespace_id, account_epoch, namespace_generation, consolidated_seq);

-- Reverse index for the derived-evidence governance cascade (design doc
-- 2026-08-10, L1): one row per (source, derived) pair.
create table if not exists saas_derived_lineage (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1 check (account_epoch > 0),
  namespace_generation bigint not null default 1 check (namespace_generation > 0),
  source_id text not null,
  derived_id text not null,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, source_id, derived_id)
);

grant select, insert, update, delete on saas_derived_lineage to spm_core_tenant;

-- A missing descriptor is reserved for an empty fenced scope. Existing
-- candidates are therefore marked for explicit reindex, never guessed.
create table if not exists tenant_embedding_state (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  embedding_space_id text not null,
  reindex_required boolean not null default false,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation)
);

insert into tenant_embedding_state (
  tenant_id, namespace_id, account_epoch, namespace_generation,
  embedding_space_id, reindex_required
)
select distinct tenant_id, namespace_id, account_epoch, namespace_generation, '', true
from saas_candidates
on conflict (tenant_id, namespace_id, account_epoch, namespace_generation) do nothing;

grant select, insert, update, delete on tenant_embedding_state to spm_core_tenant;

create index if not exists saas_candidates_search_idx
  on saas_candidates using gin (
    to_tsvector(
      'simple',
      coalesce(payload#>>'{core_record,topic_id}', '') || ' ' ||
      coalesce(payload#>>'{core_record,key}', '') || ' ' ||
      coalesce(payload#>>'{core_record,value}', '')
    )
  );

create extension if not exists pg_trgm;

create index if not exists saas_candidates_core_record_value_trgm_idx
  on saas_candidates using gin ((coalesce(payload#>>'{core_record,value}', '')) gin_trgm_ops);

create index if not exists saas_sources_search_idx
  on saas_sources using gin (
    to_tsvector(
      'simple',
      coalesce(source_id, '') || ' ' ||
      coalesce(payload->>'topic_id', '') || ' ' ||
      coalesce(payload->>'text', '')
    )
  );

create index if not exists saas_sources_source_id_trgm_idx
  on saas_sources using gin (source_id gin_trgm_ops);

create index if not exists saas_sources_text_trgm_idx
  on saas_sources using gin ((payload->>'text') gin_trgm_ops);

create table if not exists saas_jti_replay (
  issuer text not null,
  audience text not null,
  jti text not null,
  expires_at bigint not null,
  primary key (issuer, audience, jti)
);

-- Index supports the TTL-eviction DELETE on every record_jti call without a seq scan.
create index if not exists saas_jti_replay_expires_idx
  on saas_jti_replay (expires_at);

create table if not exists saas_extraction_jobs (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1 check (account_epoch > 0),
  namespace_generation bigint not null default 1 check (namespace_generation > 0),
  job_id text not null,
  source_id text not null,
  payload jsonb not null,
  state text not null,
  attempts integer not null default 0,
  max_attempts integer not null default 3,
  leased_by text not null default '',
  leased_until bigint not null default 0,
  available_at bigint not null default 0,
  last_error text not null default '',
  created_at bigint not null,
  updated_at bigint not null,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, job_id)
);

create table if not exists saas_job_outbox (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1 check (account_epoch > 0),
  namespace_generation bigint not null default 1 check (namespace_generation > 0),
  event_id bigserial primary key,
  job_id text not null,
  event_type text not null,
  payload jsonb not null,
  created_at timestamptz not null default now()
);

create table if not exists saas_purge_records (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1 check (account_epoch > 0),
  namespace_generation bigint not null default 1 check (namespace_generation > 0),
  purge_id text not null,
  payload jsonb not null,
  created_at bigint not null,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, purge_id)
);

create table if not exists saas_source_purge_records (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1 check (account_epoch > 0),
  namespace_generation bigint not null default 1 check (namespace_generation > 0),
  source_id text not null,
  purge_id text not null,
  payload jsonb not null,
  created_at bigint not null,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, source_id)
);

create table if not exists saas_vector_cleanup_tasks (
  task_id text primary key,
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  candidate_ids jsonb not null,
  state text not null,
  attempts integer not null default 0,
  available_at bigint not null default 0,
  last_error text not null default '',
  leased_by text not null default '',
  leased_until bigint not null default 0,
  updated_at bigint not null default 0
);

alter table saas_vector_cleanup_tasks
  add column if not exists leased_by text not null default '';
alter table saas_vector_cleanup_tasks
  add column if not exists leased_until bigint not null default 0;

create index if not exists saas_purge_records_source_lookup_idx
  on saas_purge_records(tenant_id, ((payload->>'source_id')))
  where coalesce(payload->>'source_id', '') <> '';

-- Consolidation engine (2026-08-24, Hindsight B1): evolving observations with
-- proof_count / source references / evolution history, plus per-scope
-- consolidation watermarks. Recall exposure goes through saas_candidates rows
-- (authority='derived', derived_kind='observation') linked by
-- saas_derived_lineage, so the existing purge cascade invalidates the
-- recallable projection in the same transaction as the source purge; the
-- bookkeeping row here is reconciled to 'invalidated' by the worker.
create table if not exists saas_observations (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1 check (account_epoch > 0),
  namespace_generation bigint not null default 1 check (namespace_generation > 0),
  observation_id text not null,
  text text not null,
  topic_id text not null default 'general',
  proof_count integer not null default 0 check (proof_count >= 0),
  fact_ids jsonb not null default '[]'::jsonb,
  source_ids jsonb not null default '[]'::jsonb,
  history jsonb not null default '[]'::jsonb,
  status text not null default 'active' check (status in ('active', 'invalidated', 'deleted')),
  consolidator_version text not null default '',
  created_at text not null,
  updated_at text not null,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, observation_id)
);

grant select, insert, update, delete on saas_observations to spm_core_tenant;

-- One standing row per tenant scope: the freshness watermark (opaque cursor
-- of the last consolidated candidate — saas_candidates.consolidated_seq in
-- Postgres), the worker lease, and cumulative LLM token accounting.
create table if not exists saas_consolidation_scopes (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1 check (account_epoch > 0),
  namespace_generation bigint not null default 1 check (namespace_generation > 0),
  watermark text not null default '',
  state text not null default 'idle',
  attempts integer not null default 0,
  consecutive_failures integer not null default 0,
  leased_by text not null default '',
  leased_until bigint not null default 0,
  available_at bigint not null default 0,
  last_error text not null default '',
  tokens_used bigint not null default 0,
  created_at bigint not null default 0,
  updated_at bigint not null default 0,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation)
);

grant select, insert, update, delete on saas_consolidation_scopes to spm_core_tenant;

create table if not exists saas_quota_windows (
  tenant_id text not null,
  window_start bigint not null,
  requests integer not null default 0,
  tokens bigint not null default 0,
  retries integer not null default 0,
  primary key (tenant_id, window_start)
);

create table if not exists saas_recall_usage(
  tenant_id text not null,
  day date not null,
  count bigint not null default 0,
  primary key (tenant_id, day)
);

grant select, insert, update on saas_recall_usage to spm_core_tenant;

create table if not exists saas_memory_fences(
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  overview_clear_epoch bigint not null check (overview_clear_epoch > 0),
  updated_at timestamptz not null default now(),
  primary key (tenant_id, namespace_id)
);

grant select on saas_memory_fences to spm_core_tenant;

alter table placement_events enable row level security;
alter table placement_current enable row level security;
alter table audit_events enable row level security;
alter table records enable row level security;
alter table archived_records enable row level security;
alter table authority_events enable row level security;
alter table topic_edges enable row level security;
alter table saas_sources enable row level security;
alter table saas_candidates enable row level security;
alter table saas_derived_lineage enable row level security;
alter table tenant_embedding_state enable row level security;
alter table saas_extraction_jobs enable row level security;
alter table saas_job_outbox enable row level security;
alter table saas_purge_records enable row level security;
alter table saas_source_purge_records enable row level security;
alter table saas_vector_cleanup_tasks enable row level security;
alter table saas_observations enable row level security;
alter table saas_consolidation_scopes enable row level security;
alter table saas_quota_windows enable row level security;
alter table placement_events force row level security;
alter table placement_current force row level security;
alter table audit_events force row level security;
alter table records force row level security;
alter table archived_records force row level security;
alter table authority_events force row level security;
alter table topic_edges force row level security;
alter table core_scope_revisions enable row level security;
alter table core_scope_revisions force row level security;
alter table saas_sources force row level security;
alter table saas_candidates force row level security;
alter table saas_derived_lineage force row level security;
alter table tenant_embedding_state force row level security;
alter table saas_extraction_jobs force row level security;
alter table saas_job_outbox force row level security;
alter table saas_purge_records force row level security;
alter table saas_source_purge_records force row level security;
alter table saas_vector_cleanup_tasks force row level security;
alter table saas_observations force row level security;
alter table saas_consolidation_scopes force row level security;
alter table saas_quota_windows force row level security;

drop policy if exists tenant_placement_events on placement_events;
drop policy if exists tenant_placement_current on placement_current;
drop policy if exists tenant_audit_events on audit_events;
drop policy if exists tenant_records on records;
drop policy if exists tenant_archived_records on archived_records;
drop policy if exists tenant_authority_events on authority_events;
drop policy if exists tenant_topic_edges on topic_edges;
drop policy if exists tenant_core_scope_revisions on core_scope_revisions;
drop policy if exists tenant_saas_sources on saas_sources;
drop policy if exists tenant_saas_candidates on saas_candidates;
drop policy if exists tenant_saas_derived_lineage on saas_derived_lineage;
drop policy if exists tenant_embedding_state_scope on tenant_embedding_state;
drop policy if exists tenant_saas_extraction_jobs on saas_extraction_jobs;
drop policy if exists tenant_saas_job_outbox on saas_job_outbox;
drop policy if exists tenant_saas_purge_records on saas_purge_records;
drop policy if exists tenant_saas_source_purge_records on saas_source_purge_records;
drop policy if exists tenant_saas_vector_cleanup_tasks on saas_vector_cleanup_tasks;
drop policy if exists worker_saas_vector_cleanup_tasks on saas_vector_cleanup_tasks;
drop policy if exists tenant_saas_observations on saas_observations;
drop policy if exists tenant_saas_consolidation_scopes on saas_consolidation_scopes;
drop policy if exists tenant_saas_quota_windows on saas_quota_windows;

create policy tenant_placement_events on placement_events
  using (tenant_id = current_setting('app.tenant_id', true))
  with check (tenant_id = current_setting('app.tenant_id', true));

create policy tenant_placement_current on placement_current
  using (tenant_id = current_setting('app.tenant_id', true))
  with check (tenant_id = current_setting('app.tenant_id', true));

create policy tenant_audit_events on audit_events
  using (tenant_id = current_setting('app.tenant_id', true))
  with check (tenant_id = current_setting('app.tenant_id', true));

create policy tenant_records on records
  using (tenant_id = current_setting('app.tenant_id', true)
    and memory_namespace_id = current_setting('app.memory_namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and memory_namespace_id = current_setting('app.memory_namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy tenant_archived_records on archived_records
  using (tenant_id = current_setting('app.tenant_id', true)
    and memory_namespace_id = current_setting('app.memory_namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and memory_namespace_id = current_setting('app.memory_namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy tenant_authority_events on authority_events
  using (tenant_id = current_setting('app.tenant_id', true)
    and memory_namespace_id = current_setting('app.memory_namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and memory_namespace_id = current_setting('app.memory_namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy tenant_topic_edges on topic_edges
  using (tenant_id = current_setting('app.tenant_id', true)
    and memory_namespace_id = current_setting('app.memory_namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and memory_namespace_id = current_setting('app.memory_namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy tenant_core_scope_revisions on core_scope_revisions
  using (tenant_id = current_setting('app.tenant_id', true)
    and memory_namespace_id = current_setting('app.memory_namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and memory_namespace_id = current_setting('app.memory_namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy tenant_saas_sources on saas_sources
  using (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy tenant_saas_candidates on saas_candidates
  using (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy tenant_saas_derived_lineage on saas_derived_lineage
  using (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy tenant_embedding_state_scope on tenant_embedding_state
  using (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy tenant_saas_extraction_jobs on saas_extraction_jobs
  using (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  )
  with check (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  );

create policy tenant_saas_job_outbox on saas_job_outbox
  using (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  )
  with check (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  );

create policy tenant_saas_purge_records on saas_purge_records
  using (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy tenant_saas_source_purge_records on saas_source_purge_records
  using (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy tenant_saas_quota_windows on saas_quota_windows
  using (tenant_id = current_setting('app.tenant_id', true))
  with check (tenant_id = current_setting('app.tenant_id', true));

create policy tenant_saas_vector_cleanup_tasks on saas_vector_cleanup_tasks
  to spm_api
  using (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
  with check (tenant_id = current_setting('app.tenant_id', true)
    and namespace_id = current_setting('app.namespace_id', true)
    and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
    and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint);

create policy worker_saas_vector_cleanup_tasks on saas_vector_cleanup_tasks
  to spm_recall_worker
  using (true)
  with check (true);

-- Consolidation tables mirror the extraction-job policy shape: tenant-scoped
-- GUC match for the API path, or the worker role for the background worker.
create policy tenant_saas_observations on saas_observations
  using (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  )
  with check (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  );

create policy tenant_saas_consolidation_scopes on saas_consolidation_scopes
  using (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  )
  with check (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  );

create table if not exists spm_schema_versions(
  component text primary key,
  version integer not null check (version > 0),
  applied_at timestamptz not null default now()
);

insert into spm_schema_versions(component, version, applied_at)
values ('core_memory', 3, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();

insert into spm_schema_versions(component, version, applied_at)
values ('recall_metadata', 10, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
