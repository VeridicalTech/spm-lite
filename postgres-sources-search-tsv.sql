-- sources_search_tsv v1: stored search vector for source recall.
--
-- search_sources() previously recomputed to_tsvector() over every row's
-- JSONB text per query (measured 4.3s on the 14.8k-row local tenant; 87%
-- parse CPU, 12% TOAST detoast, 0.2% disk).  The stored generated column
-- computes the identical vector once at write time; the GIN index serves
-- the @@ filter and ts_rank_cd reads the stored value, measured 0.69ms on
-- the same tenant (bd SPM-Polaris-5ez).
--
-- The expression is byte-identical to the legacy query-side expression,
-- including the simple regconfig literal (immutable two-argument form).
-- ADD COLUMN ... GENERATED ... STORED rewrites the table under ACCESS
-- EXCLUSIVE; deployments must run this inside the migration window.
--
-- Rollback/write-amplification note: the legacy expression GIN
-- (saas_sources_search_idx) is intentionally retained as the rollback
-- anchor while the stored-vector path is validated in production. Both
-- indexes are maintained on ingest (measured ~2.6ms/row of extra tsv
-- compute during the 14.9k-row backfill). Drop the legacy index in a
-- follow-up version-gated migration only after the stored-vector path is
-- sealed and a rollback window has passed.

alter table saas_sources
  add column if not exists search_tsv tsvector
  generated always as (
    to_tsvector(
      'simple'::regconfig,
      coalesce(source_id, '') || ' ' ||
      coalesce(payload->>'topic_id', '') || ' ' ||
      coalesce(payload->>'text', '')
    )
  ) stored;

create index if not exists saas_sources_search_tsv_idx
  on saas_sources using gin (search_tsv);

insert into spm_schema_versions(component, version, applied_at)
values ('sources_search_tsv', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = case
    when spm_schema_versions.version < excluded.version then excluded.applied_at
    else spm_schema_versions.applied_at
  end;
