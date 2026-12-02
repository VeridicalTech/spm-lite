-- Core memory adjudication index for PostgresRepository.list_records_for_topics.
-- Adjudication reads a candidate's own (scope, user, topic, payload key) bucket
-- plus any topic row whose payload value can conflict with a candidate value.
-- records_topic_idx covers the topic, but not the key, so that key filter still
-- degrades to a payload scan of the whole topic -- expensive exactly when one
-- topic dominates its scope (the hot tenant: 267,713 of 272,951 rows).
--
-- Idempotent, and safe to run after the index already exists. Build it out of
-- band with CREATE INDEX CONCURRENTLY on a live database (bypassing pgbouncer,
-- as records_topic_idx was) so ingest is not blocked; this file only makes the
-- index reproducible for fresh and migrated databases.

create index if not exists records_topic_key_idx
  on records(tenant_id, memory_namespace_id, account_epoch, namespace_generation, user_id,
             (payload->>'topic_id'), (payload->>'key'));

insert into spm_schema_versions(component, version, applied_at)
values ('core_topic_key_index', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
