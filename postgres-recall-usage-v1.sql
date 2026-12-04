-- Recall metering v1 (2026-12-04): one row per tenant per UTC day.
-- Read by the recall route for plan enforcement and by /v2/usage.

create table if not exists saas_recall_usage(
  tenant_id text not null,
  day date not null,
  count bigint not null default 0,
  primary key (tenant_id, day)
);

grant select, insert, update on saas_recall_usage to spm_core_tenant;

insert into spm_schema_versions(component, version, applied_at)
values ('recall_usage', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
