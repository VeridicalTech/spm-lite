-- Extraction lease hot-path partial indexes (2026-09-12, five-day audit P1 #4).
-- lease_extraction_job scans saas_extraction_jobs with state/available_at and
-- state/leased_until predicates that the primary key never served; at tenant
-- burst scale this degraded to a production sequential scan per poll across
-- 15 workers. Additive and idempotent; applied directly to the production DB.
create index if not exists saas_extraction_jobs_queued_available_idx
  on saas_extraction_jobs (available_at)
  where state in ('queued', 'retry_pending');

create index if not exists saas_extraction_jobs_extracting_leased_idx
  on saas_extraction_jobs (leased_until)
  where state = 'extracting';
