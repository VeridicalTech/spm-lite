-- Core memory topic pushdown index for
-- PostgresRepository.list_records_for_topics: ingest adjudication filters live
-- records by (scope, user, payload topic), and without this index that filter
-- degrades to a per-user payload scan on every write.
-- Idempotent (already applied out-of-band on 2026-09-13).

create index if not exists records_topic_idx
  on records(tenant_id, memory_namespace_id, account_epoch, namespace_generation, user_id, (payload->>'topic_id'));

insert into spm_schema_versions(component, version, applied_at)
values ('core_topic_index', 1, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
