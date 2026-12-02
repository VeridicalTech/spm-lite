begin;

create index if not exists saas_derived_lineage_reverse_idx
  on saas_derived_lineage (
    tenant_id, namespace_id, account_epoch, namespace_generation,
    derived_id, source_id
  );

insert into spm_schema_versions(component, version, applied_at)
values ('lineage_graph_expansion', 1, now())
on conflict (component) do update
set version = greatest(spm_schema_versions.version, excluded.version),
    applied_at = case
      when spm_schema_versions.version < excluded.version then excluded.applied_at
      else spm_schema_versions.applied_at
    end;

commit;
