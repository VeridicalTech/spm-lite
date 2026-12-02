begin;

create index if not exists saas_candidates_observation_lookup_idx
  on saas_candidates (
    tenant_id, namespace_id, account_epoch, namespace_generation, candidate_id
  )
  where payload->>'derived_kind' = 'observation'
    and payload->>'state' = 'candidate_ready_for_gate'
    and coalesce(payload->>'tombstone_state', 'active') = 'active';

insert into spm_schema_versions(component, version, applied_at)
values ('observation_candidate_lookup', 1, now())
on conflict (component) do update
set version = greatest(spm_schema_versions.version, excluded.version),
    applied_at = case
      when spm_schema_versions.version < excluded.version then excluded.applied_at
      else spm_schema_versions.applied_at
    end;

commit;
