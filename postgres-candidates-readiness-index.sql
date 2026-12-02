-- candidates_readiness_index v1: fence-scoped expression index over the JSON
-- state/tombstone/source_id fields of saas_candidates.
--
-- tenant_readiness (Gateway Gate-C / elision readiness) and the recall
-- state scans previously seq-scanned the whole saas_candidates payload JSON.
-- Measured 2026-09-11 on production (6548 rows, idle):
--   ready-candidates count      1410 ms
--   ready_source_ids (128 ids)  2092 ms
-- The gateway caps each status call at SPM_GATEWAY_STATUS_TIMEOUT_SECONDS
-- (default 3.0 s), so readiness checks failed deterministically and every
-- compression request fell back to bypassed_recall_degraded.
-- Idempotent so it is safe to re-run via the version gate in postgres-migrate.sh.

create index if not exists saas_candidates_readiness_idx
  on saas_candidates (
    tenant_id,
    namespace_id,
    account_epoch,
    namespace_generation,
    (payload->>'state'),
    (coalesce(payload->>'tombstone_state', 'active')),
    (payload->>'source_id')
  );

insert into spm_schema_versions(component, version, applied_at)
values ('candidates_readiness_index', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
