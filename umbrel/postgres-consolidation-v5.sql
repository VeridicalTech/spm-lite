-- consolidation schema v5 (2026-09-03): per-source derived purge access path.
--
-- Incident: MCP delete 500 on sources with derived lineage —
-- _invalidate_derived_for_source trimmed saas_consolidation_vector_outbox
-- with a direct UPDATE as spm_api, but the table is worker-only writable
-- (api has SELECT only). Same class as the v3 incident; the v3/v4 function
-- coverage missed this per-source path. This closes it with the established
-- SECURITY DEFINER pattern. No table/privilege model changes.

create or replace function spm_trim_consolidation_outbox_derived(
  p_tenant_id text, p_namespace_id text,
  p_account_epoch bigint, p_namespace_generation bigint,
  p_derived_ids jsonb
)
returns void
language sql security definer set search_path = public, pg_temp as $$
  update saas_consolidation_vector_outbox o
     set candidate_ids=coalesce((
           select jsonb_agg(j.id order by j.ordinality)
             from jsonb_array_elements_text(o.candidate_ids)
                  with ordinality as j(id, ordinality)
              where not (j.id in (select value from jsonb_array_elements_text(p_derived_ids)))
         ), '[]'::jsonb),
         updated_at=extract(epoch from now())::bigint
   where o.tenant_id=p_tenant_id and o.namespace_id=p_namespace_id
     and o.account_epoch=p_account_epoch and o.namespace_generation=p_namespace_generation
     and exists (
       select 1 from jsonb_array_elements_text(o.candidate_ids) j(id)
        where j.id in (select value from jsonb_array_elements_text(p_derived_ids))
     )
$$;

revoke all on function spm_trim_consolidation_outbox_derived(text,text,bigint,bigint,jsonb) from public;
grant execute on function spm_trim_consolidation_outbox_derived(text,text,bigint,bigint,jsonb) to spm_api;

insert into spm_schema_versions(component, version, applied_at)
values ('consolidation', 5, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
