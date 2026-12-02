-- Allow the API to compensate derived vectors only inside its current fence.
-- The background worker keeps independent cross-tenant queue access.
-- This migration is additive, transactional, and safe to re-run.

begin;

grant select, insert, update, delete on saas_vector_cleanup_tasks to spm_api;

alter table saas_vector_cleanup_tasks enable row level security;
alter table saas_vector_cleanup_tasks force row level security;

drop policy if exists tenant_saas_vector_cleanup_tasks on saas_vector_cleanup_tasks;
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

drop policy if exists worker_saas_vector_cleanup_tasks on saas_vector_cleanup_tasks;
create policy worker_saas_vector_cleanup_tasks on saas_vector_cleanup_tasks
  to spm_recall_worker
  using (true)
  with check (true);

insert into spm_schema_versions(component, version, applied_at)
values ('vector_cleanup_rls', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();

commit;
