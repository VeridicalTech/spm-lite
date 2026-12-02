-- Additive generic identifier substring lookup for fenced candidate retrieval.

create extension if not exists pg_trgm;

create index if not exists saas_candidates_core_record_value_trgm_idx
  on saas_candidates using gin ((coalesce(payload#>>'{core_record,value}', '')) gin_trgm_ops);

insert into spm_schema_versions(component, version, applied_at)
values ('candidate_identifier_search', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
