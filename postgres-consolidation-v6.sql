-- Vector publication attempt record.
--
-- The publish path writes vectors outside any database transaction (the
-- advisory-lock guard that used to serialize the upload is gone, see
-- PLA_CONSOLIDATION_POSTCOMMIT_2026-09-18.md). A source purge trims
-- `candidate_ids` in place, so a resumed attempt could no longer tell which ids
-- an earlier, failed attempt had already written to the vector store; those
-- vectors would be orphaned and no purge task can cover a write that happened
-- after the purge swept. `attempted_ids` records the ids an attempt is about to
-- write before it writes them, so the next attempt can compensate the
-- difference. Additive, idempotent; no RLS, policy or grant change (column on
-- an existing table).

alter table saas_consolidation_vector_outbox
  add column if not exists attempted_ids jsonb not null default '[]'::jsonb;

-- Same shape guarantee as candidate_ids. Guarded so a database that already
-- applied the column (before this check existed) converges on a re-run.
do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'saas_consolidation_vector_outbox_attempted_ids_array'
  ) then
    alter table saas_consolidation_vector_outbox
      add constraint saas_consolidation_vector_outbox_attempted_ids_array
      check (jsonb_typeof(attempted_ids) = 'array');
  end if;
end $$;

insert into spm_schema_versions(component, version, applied_at)
values ('consolidation', 6, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
