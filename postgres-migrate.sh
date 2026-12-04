#!/usr/bin/env bash
set -euo pipefail

: "${POSTGRES_DB:?POSTGRES_DB is required}"
: "${POSTGRES_USER:?POSTGRES_USER is required}"
: "${POSTGRES_PASSWORD:?POSTGRES_PASSWORD is required}"
POSTGRES_HOST="${POSTGRES_HOST:-postgres}"

export PGPASSWORD="$POSTGRES_PASSWORD"
until pg_isready -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB"; do
  sleep 1
done

schema_version="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'recall_metadata'), '0') end")"
if [[ ! "$schema_version" =~ ^[0-9]+$ ]]; then
  echo "invalid recall metadata schema version: $schema_version" >&2
  exit 1
fi
if (( schema_version < 9 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/001-saas.sql
fi
PGHOST="$POSTGRES_HOST" bash /migrations/002-roles.sh

# Lineage (008) creates saas_derived_lineage, which consolidation v3 alters;
# the consolidation block must therefore run after it (2026-12-04).
migration_008="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'lineage_graph_expansion'), '0') end")"
if [[ ! "$migration_008" =~ ^[0-9]+$ ]]; then
  echo "invalid lineage_graph_expansion schema version: $migration_008" >&2
  exit 1
fi
if (( migration_008 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/008-lineage-graph.sql
fi

migration_005="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'consolidation'), '0') end")"
if [[ ! "$migration_005" =~ ^[0-9]+$ ]]; then
  echo "invalid consolidation schema version: $migration_005" >&2
  exit 1
fi
if (( migration_005 < 2 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/005-consolidation.sql
fi
# v3 first, then v4: v4 drops and recreates spm_count_tenant_data with the
# skip-receipt column, so running it first would make v3's create-or-replace
# fail on the return type and leave v3 permanently skipped (its version gate
# has already advanced). v3's grant on the skip-receipt table that v4 creates
# is guarded inside v3, so a fresh database converges in one pass.
if (( migration_005 < 3 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/030-consolidation-v3.sql
fi
if (( migration_005 < 4 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/011-consolidation-v4.sql
fi
if (( migration_005 < 5 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/019-consolidation-v5.sql
fi
if (( migration_005 < 6 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/020-consolidation-v6.sql
fi

# v10 alters saas_consolidation_scopes, which postgres-init.sql creates on a
# fresh volume but 005/010/011 create on a database that predates it. Run it
# after the consolidation block, never before (2026-12-04).
if (( schema_version < 10 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/009-recall-metadata-v10.sql
fi

migration_003="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'history_deletion'), '0') end")"
if [[ ! "$migration_003" =~ ^[0-9]+$ ]]; then
  echo "invalid history_deletion schema version: $migration_003" >&2
  exit 1
fi
if (( migration_003 < 3 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/003-history-deletion.sql
fi
if (( migration_003 < 4 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/012-history-deletion-v4.sql
fi
if (( migration_003 < 5 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/031-history-deletion-v5.sql
fi
if (( migration_003 < 6 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/032-history-deletion-v6.sql
fi
if (( migration_003 < 7 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/034-history-deletion-v7.sql
fi

context_artifacts_version="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select coalesce((select version from public.spm_schema_versions where component='context_artifacts'),0)")"
if [[ ! "$context_artifacts_version" =~ ^[0-9]+$ ]]; then
  echo "invalid context_artifacts schema version" >&2
  exit 1
fi
if (( context_artifacts_version < 1 )); then
  psql --set=ON_ERROR_STOP=1 --single-transaction -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/033-context-artifacts-v1.sql
fi

recall_usage_version="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select coalesce((select version from public.spm_schema_versions where component='recall_usage'),0)")"
if [[ ! "$recall_usage_version" =~ ^[0-9]+$ ]]; then
  echo "invalid recall_usage schema version" >&2
  exit 1
fi
if (( recall_usage_version < 1 )); then
  psql --set=ON_ERROR_STOP=1 --single-transaction -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/036-recall-usage-v1.sql
fi

migration_004="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'candidate_identifier_search'), '0') end")"
if [[ ! "$migration_004" =~ ^[0-9]+$ ]]; then
  echo "invalid candidate_identifier_search schema version: $migration_004" >&2
  exit 1
fi
if (( migration_004 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/004-candidate-identifier-search.sql
fi

migration_006="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'vector_cleanup_rls'), '0') end")"
if [[ ! "$migration_006" =~ ^[0-9]+$ ]]; then
  echo "invalid vector_cleanup_rls schema version: $migration_006" >&2
  exit 1
fi
if (( migration_006 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/006-vector-cleanup-rls.sql
fi

migration_007="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'observation_candidate_lookup'), '0') end")"
if [[ ! "$migration_007" =~ ^[0-9]+$ ]]; then
  echo "invalid observation_candidate_lookup schema version: $migration_007" >&2
  exit 1
fi
if (( migration_007 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/007-observation-lookup.sql
fi

migration_010="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'core_topic_index'), '0') end")"
if [[ ! "$migration_010" =~ ^[0-9]+$ ]]; then
  echo "invalid core_topic_index schema version: $migration_010" >&2
  exit 1
fi
if (( migration_010 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/010-records-topic-index.sql
fi

migration_016="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'core_topic_key_index'), '0') end")"
if [[ ! "$migration_016" =~ ^[0-9]+$ ]]; then
  echo "invalid core_topic_key_index schema version: $migration_016" >&2
  exit 1
fi
if (( migration_016 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/016-records-topic-key-index.sql
fi

migration_017="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'core_value_trgm_index'), '0') end")"
if [[ ! "$migration_017" =~ ^[0-9]+$ ]]; then
  echo "invalid core_value_trgm_index schema version: $migration_017" >&2
  exit 1
fi
if (( migration_017 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/017-records-value-trgm-index.sql
fi

migration_018="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'candidates_source_scoped_index'), '0') end")"
if [[ ! "$migration_018" =~ ^[0-9]+$ ]]; then
  echo "invalid candidates_source_scoped_index schema version: $migration_018" >&2
  exit 1
fi
if (( migration_018 < 2 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/018-candidates-source-scoped-index.sql
fi

migration_projections="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'candidate_projections'), '0') end")"
if [[ ! "$migration_projections" =~ ^[0-9]+$ ]]; then
  echo "invalid candidate_projections schema version: $migration_projections" >&2
  exit 1
fi
if (( migration_projections < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/023-candidate-projections-v1.sql
fi

migration_retention_sweep="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'retention_sweep_index'), '0') end")"
if [[ ! "$migration_retention_sweep" =~ ^[0-9]+$ ]]; then
  echo "invalid retention_sweep_index schema version: $migration_retention_sweep" >&2
  exit 1
fi
if (( migration_retention_sweep < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/037-retention-sweep-index.sql
fi

migration_009="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'worker_generation_lock'), '0') end")"
if [[ ! "$migration_009" =~ ^[0-9]+$ ]]; then
  echo "invalid worker_generation_lock schema version: $migration_009" >&2
  exit 1
fi
if (( migration_009 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/013-worker-generation-lock-v1.sql
fi

migration_014="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'candidates_readiness_index'), '0') end")"
if [[ ! "$migration_014" =~ ^[0-9]+$ ]]; then
  echo "invalid candidates_readiness_index schema version: $migration_014" >&2
  exit 1
fi
if (( migration_014 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/014-candidates-readiness-index.sql
fi

migration_015="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'extraction_jobs_index'), '0') end")"
if [[ ! "$migration_015" =~ ^[0-9]+$ ]]; then
  echo "invalid extraction_jobs_index schema version: $migration_015" >&2
  exit 1
fi
if (( migration_015 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/015-extraction-jobs-index.sql
fi

migration_021="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'partition_readiness_index'), '0') end")"
if [[ ! "$migration_021" =~ ^[0-9]+$ ]]; then
  echo "invalid partition_readiness_index schema version: $migration_021" >&2
  exit 1
fi
if (( migration_021 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/035-partition-readiness-index.sql
fi

migration_022="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc \
  "select case when to_regclass('public.spm_schema_versions') is null then '0' else coalesce((select version::text from spm_schema_versions where component = 'sources_search_tsv'), '0') end")"
if [[ ! "$migration_022" =~ ^[0-9]+$ ]]; then
  echo "invalid sources_search_tsv schema version: $migration_022" >&2
  exit 1
fi
if (( migration_022 < 1 )); then
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -f /migrations/038-sources-search-tsv.sql
fi

# ---------------------------------------------------------------------------
# Auto-grant audit (2026-09-14 structural fix for the 4x-recurring
# "migration creates table without app-role grants" incident).
#
# After ALL migrations run, scan for tables where the application role
# (SPM_APP_ROLE, default: spm_api) has zero grants, then automatically
# grant the standard set. This closes the gap permanently: any future
# migration SQL that forgets the GRANT gets caught on the next container
# start, not on the first production 500.
#
# The audit is idempotent: already-granted tables are skipped (the NOT
# EXISTS subquery filters them out). Results are logged for the deploy
# trail.
# ---------------------------------------------------------------------------
SPM_APP_ROLE="${SPM_APP_ROLE:-spm_api}"
echo "postgres-migrate: running auto-grant audit for role '$SPM_APP_ROLE'..."

GRANT_COUNT="$(psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc "
  with zero_grant as (
    select t.tablename
      from pg_tables t
     where t.schemaname = 'public'
       and t.tablename like 'saas_%'
       and not exists (
             select 1
               from information_schema.role_table_grants g
              where g.table_name = t.tablename
                and g.table_schema = 'public'
                and g.grantee = '$SPM_APP_ROLE'
           )
  )
  select count(*) from zero_grant
")"

if (( GRANT_COUNT > 0 )); then
  echo "postgres-migrate: AUTO-GRANTING $GRANT_COUNT table(s) to '$SPM_APP_ROLE' (was zero-grant):"
  psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc "
    with zero_grant as (
      select t.tablename
        from pg_tables t
       where t.schemaname = 'public'
         and t.tablename like 'saas_%'
         and not exists (
               select 1
                 from information_schema.role_table_grants g
                where g.table_name = t.tablename
                  and g.table_schema = 'public'
                  and g.grantee = '$SPM_APP_ROLE'
             )
    )
    select 'GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.' || tablename || ' TO $SPM_APP_ROLE;'
      from zero_grant
  " | while IFS= read -r grant_sql; do
    echo "  $grant_sql"
    psql --set=ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "$grant_sql"
  done
  echo "postgres-migrate: auto-grant complete ($GRANT_COUNT table(s) fixed)."
else
  echo "postgres-migrate: auto-grant audit clean (0 zero-grant saas_* tables)."
fi
