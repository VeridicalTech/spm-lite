-- recall_metadata v10 is stamped by postgres-init.sql, so ensure_schema()
-- returns before its saas_candidates.vector DDL runs. A separate version gate
-- is required to install the column on existing databases too.

begin;

alter table saas_candidates
  add column if not exists vector bytea;
alter table saas_candidates
  alter column vector set storage external;

insert into spm_schema_versions(component, version, applied_at)
values ('vector_externalization', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();

commit;
