#!/usr/bin/env bash
set -euo pipefail

: "${POSTGRES_DB:?POSTGRES_DB is required}"
: "${SPM_API_DB_PASSWORD:?SPM_API_DB_PASSWORD is required}"
: "${SPM_WORKER_DB_PASSWORD:?SPM_WORKER_DB_PASSWORD is required}"
: "${SPM_CONTROL_DB_PASSWORD:?SPM_CONTROL_DB_PASSWORD is required}"

psql --set=ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  --set=api_password="$SPM_API_DB_PASSWORD" \
  --set=worker_password="$SPM_WORKER_DB_PASSWORD" \
  --set=control_password="$SPM_CONTROL_DB_PASSWORD" \
  --set=db_name="$POSTGRES_DB" <<'SQL'
select format(
  'create role spm_api login password %L nosuperuser nobypassrls',
  :'api_password'
) where not exists (select 1 from pg_roles where rolname = 'spm_api') \gexec
select format('alter role spm_api login password %L nosuperuser nobypassrls', :'api_password') \gexec

select format(
  'create role spm_recall_worker login password %L nosuperuser nobypassrls',
  :'worker_password'
) where not exists (select 1 from pg_roles where rolname = 'spm_recall_worker') \gexec
select format(
  'alter role spm_recall_worker login password %L nosuperuser nobypassrls',
  :'worker_password'
) \gexec

select format(
  'create role spm_control login password %L nosuperuser nobypassrls',
  :'control_password'
) where not exists (select 1 from pg_roles where rolname = 'spm_control') \gexec
select format(
  'alter role spm_control login password %L nosuperuser nobypassrls',
  :'control_password'
) \gexec

grant connect on database :"db_name" to spm_api, spm_recall_worker, spm_control;
grant usage on schema public to spm_api, spm_recall_worker, spm_control;
grant select on spm_schema_versions, saas_memory_fences to spm_api, spm_recall_worker;
grant select, insert, update, delete on
  placement_events, placement_current, audit_events,
  saas_sources, saas_candidates, saas_extraction_jobs, saas_job_outbox,
  saas_purge_records, saas_source_purge_records, saas_quota_windows,
  saas_vector_cleanup_tasks,
  saas_jti_replay
to spm_api;
grant select, insert, update, delete on
  placement_events, placement_current, audit_events,
  saas_sources, saas_candidates, saas_extraction_jobs, saas_job_outbox,
  saas_purge_records, saas_source_purge_records, saas_quota_windows,
  saas_vector_cleanup_tasks,
  saas_jti_replay
to spm_recall_worker;
grant usage, select on all sequences in schema public to spm_api, spm_recall_worker;
grant spm_core_tenant to spm_api, spm_recall_worker;
grant select, insert, update on saas_memory_fences to spm_control;

-- PostgreSQL 15+: public schema CREATE is no longer granted by default.
-- Required so apply_core_schema / ensure_schema can issue CREATE TABLE at startup.
grant create on schema public to spm_api, spm_recall_worker;

-- Both saas_api (spm_api) and extraction_worker (spm_recall_worker) run the same
-- ensure_schema() at startup which issues ALTER TABLE on every table.  A single table
-- can only have one owner, so we introduce a shared DDL role and grant it to both
-- service users.  PostgreSQL allows any member of an owning role to ALTER the table.
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'spm_table_owner') then
    create role spm_table_owner nologin nosuperuser nobypassrls;
  end if;
end $$;
grant spm_table_owner to spm_api, spm_recall_worker;
-- superuser (spm_app) also gets it so migration scripts can transfer ownership later
do $$
begin
  if not pg_has_role(current_user, 'spm_table_owner', 'member') then
    execute format('grant spm_table_owner to %I', current_user);
  end if;
end $$;

alter table records owner to spm_table_owner;
alter table archived_records owner to spm_table_owner;
alter table authority_events owner to spm_table_owner;
alter table topic_edges owner to spm_table_owner;
alter table tenant_embedding_state owner to spm_table_owner;
alter table placement_events owner to spm_table_owner;
alter table placement_current owner to spm_table_owner;
alter table audit_events owner to spm_table_owner;
alter table saas_sources owner to spm_table_owner;
alter table saas_candidates owner to spm_table_owner;
alter table saas_extraction_jobs owner to spm_table_owner;
alter table saas_job_outbox owner to spm_table_owner;
alter table saas_quota_windows owner to spm_table_owner;
alter table saas_jti_replay owner to spm_table_owner;
alter table saas_memory_fences owner to spm_table_owner;
alter table spm_schema_versions owner to spm_table_owner;
alter table saas_purge_records owner to spm_table_owner;
alter table saas_source_purge_records owner to spm_table_owner;
alter table saas_vector_cleanup_tasks owner to spm_table_owner;
SQL
