-- Core memory adjudication: make the conflict-term probe indexable.
--
-- PostgresRepository.list_records_for_topics narrows a write to rows that share the
-- candidate's own key or whose value can conflict with a candidate value. The key
-- probe uses records_topic_key_idx; the conflict probe currently scans the topic and
-- evaluates position(term in lower(payload->>'value')), so a tenant whose fallback
-- key covers ~95% of the topic (measured: 78,612 / 82,175 rows on lane cf70fccd)
-- still pays O(topic) per write.
--
-- pg_trgm lets that probe become a trigram index lookup. This is additive: the
-- predicate stays a superset of _records_conflict and the compiler still runs the
-- exact test, so adjudication decisions do not change.
--
-- Idempotent. Build the index out of band with CREATE INDEX CONCURRENTLY on a live
-- database (bypassing pgbouncer, as records_topic_idx was) so ingest is not blocked.

create extension if not exists pg_trgm;

create index if not exists records_value_trgm_idx
  on records using gin (lower(payload->>'value') gin_trgm_ops);

insert into spm_schema_versions(component, version, applied_at)
values ('core_value_trgm_index', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();

