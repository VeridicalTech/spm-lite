-- Consolidation engine schema (2026-08-24, Hindsight B1).
--
-- postgres_store.ensure_schema() returns early once recall_metadata reaches
-- v9, so the additive consolidation DDL below never runs on an existing
-- production database; it only executes on a fresh volume via
-- postgres-init.sql. This migration applies the same DDL to an existing v9
-- database. Idempotent; safe to re-run.

create sequence if not exists saas_candidates_consolidated_seq;

alter table saas_candidates
  add column if not exists consolidated_seq bigint not null default nextval('saas_candidates_consolidated_seq');
alter table saas_candidates
  alter column consolidated_seq set default nextval('saas_candidates_consolidated_seq');

create index if not exists saas_candidates_consolidated_seq_idx
  on saas_candidates (tenant_id, namespace_id, account_epoch, namespace_generation, consolidated_seq);

grant usage, select on sequence saas_candidates_consolidated_seq to spm_core_tenant;

create table if not exists saas_observations (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1 check (account_epoch > 0),
  namespace_generation bigint not null default 1 check (namespace_generation > 0),
  observation_id text not null,
  text text not null,
  topic_id text not null default 'general',
  proof_count integer not null default 0 check (proof_count >= 0),
  fact_ids jsonb not null default '[]'::jsonb,
  source_ids jsonb not null default '[]'::jsonb,
  history jsonb not null default '[]'::jsonb,
  status text not null default 'active' check (status in ('active', 'invalidated', 'deleted')),
  consolidator_version text not null default '',
  created_at text not null,
  updated_at text not null,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, observation_id)
);

grant select, insert, update, delete on saas_observations to spm_core_tenant;

create table if not exists saas_consolidation_scopes (
  tenant_id text not null,
  namespace_id text not null default '__legacy__',
  account_epoch bigint not null default 1 check (account_epoch > 0),
  namespace_generation bigint not null default 1 check (namespace_generation > 0),
  watermark text not null default '',
  state text not null default 'idle',
  attempts integer not null default 0,
  consecutive_failures integer not null default 0,
  leased_by text not null default '',
  leased_until bigint not null default 0,
  available_at bigint not null default 0,
  last_error text not null default '',
  tokens_used bigint not null default 0,
  created_at bigint not null default 0,
  updated_at bigint not null default 0,
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation)
);

grant select, insert, update, delete on saas_consolidation_scopes to spm_core_tenant;

create table if not exists saas_consolidation_provider_attempts (
  attempt_id text primary key,
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  lease_token_hash text not null check (lease_token_hash ~ '^[0-9a-f]{64}$'),
  model text not null,
  status_code integer,
  latency_ms double precision not null check (latency_ms >= 0),
  outcome text not null,
  failure_class text not null default '',
  prompt_tokens bigint,
  completion_tokens bigint,
  total_tokens bigint,
  cached_prompt_tokens bigint,
  reasoning_tokens bigint,
  diagnostics jsonb not null default '{}'::jsonb,
  receipt_hash text not null check (receipt_hash ~ '^[0-9a-f]{64}$'),
  created_at bigint not null,
  check (length(attempt_id) between 1 and 128),
  check (status_code is null or status_code between 100 and 599),
  check (outcome in (
    'success','transport_error','http_error','malformed_json',
    'malformed_content','empty_selection'
  )),
  check (length(model) between 1 and 512),
  check (length(failure_class) <= 80),
  check (jsonb_typeof(diagnostics) = 'object'),
  check (prompt_tokens is null or prompt_tokens >= 0),
  check (completion_tokens is null or completion_tokens >= 0),
  check (total_tokens is null or total_tokens >= 0),
  check (
    total_tokens is null or prompt_tokens is null or completion_tokens is null
    or total_tokens >= prompt_tokens + completion_tokens
  )
);

create index if not exists saas_consolidation_provider_attempts_scope_idx
  on saas_consolidation_provider_attempts(
    tenant_id, namespace_id, account_epoch, namespace_generation, created_at
  );

create table if not exists saas_consolidation_recovery_receipts (
  recovery_id text primary key,
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  expected_state text not null,
  expected_watermark text not null,
  expected_attempts integer not null,
  expected_consecutive_failures integer not null,
  expected_updated_at bigint not null,
  expected_error_sha256 text not null check (expected_error_sha256 ~ '^[0-9a-f]{64}$'),
  batch_limit integer not null check (batch_limit between 1 and 512),
  observation_limit integer not null check (observation_limit between 1 and 512),
  next_fact_batch_sha256 text not null check (next_fact_batch_sha256 ~ '^[0-9a-f]{64}$'),
  observation_context_sha256 text not null check (observation_context_sha256 ~ '^[0-9a-f]{64}$'),
  prior_error text not null,
  request_hash text not null check (request_hash ~ '^[0-9a-f]{64}$'),
  receipt_hash text not null check (receipt_hash ~ '^[0-9a-f]{64}$'),
  created_at bigint not null,
  check (length(recovery_id) between 1 and 128)
);

create index if not exists saas_consolidation_recovery_scope_idx
  on saas_consolidation_recovery_receipts(
    tenant_id, namespace_id, account_epoch, namespace_generation, created_at
  );

create table if not exists saas_consolidation_vector_outbox (
  batch_id text primary key,
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  from_watermark text not null,
  to_watermark text not null,
  candidate_ids jsonb not null,
  state text not null default 'pending' check (state = 'pending'),
  created_at bigint not null,
  updated_at bigint not null,
  check (length(batch_id) between 1 and 128),
  check (jsonb_typeof(candidate_ids) = 'array')
);

create unique index if not exists saas_consolidation_vector_outbox_scope_pending
  on saas_consolidation_vector_outbox(
    tenant_id, namespace_id, account_epoch, namespace_generation
  ) where state='pending';

grant select, insert on saas_consolidation_provider_attempts to spm_recall_worker;
grant select, insert on saas_consolidation_recovery_receipts to spm_recall_worker;
grant select, insert, update, delete on saas_consolidation_vector_outbox
  to spm_recall_worker;
grant select on saas_consolidation_vector_outbox to spm_api;

alter table saas_observations enable row level security;
alter table saas_observations force row level security;
alter table saas_consolidation_scopes enable row level security;
alter table saas_consolidation_scopes force row level security;
alter table saas_consolidation_provider_attempts enable row level security;
alter table saas_consolidation_provider_attempts force row level security;
alter table saas_consolidation_recovery_receipts enable row level security;
alter table saas_consolidation_recovery_receipts force row level security;
alter table saas_consolidation_vector_outbox enable row level security;
alter table saas_consolidation_vector_outbox force row level security;

drop policy if exists tenant_saas_observations on saas_observations;
create policy tenant_saas_observations on saas_observations
  using (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  )
  with check (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  );

drop policy if exists tenant_saas_consolidation_scopes on saas_consolidation_scopes;
create policy tenant_saas_consolidation_scopes on saas_consolidation_scopes
  using (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  )
  with check (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  );

drop policy if exists worker_saas_consolidation_provider_attempts
  on saas_consolidation_provider_attempts;
create policy worker_saas_consolidation_provider_attempts
  on saas_consolidation_provider_attempts
  using (current_user = 'spm_recall_worker')
  with check (current_user = 'spm_recall_worker');

drop policy if exists worker_saas_consolidation_recovery_receipts
  on saas_consolidation_recovery_receipts;
create policy worker_saas_consolidation_recovery_receipts
  on saas_consolidation_recovery_receipts
  using (current_user = 'spm_recall_worker')
  with check (current_user = 'spm_recall_worker');

drop policy if exists worker_saas_consolidation_vector_outbox
  on saas_consolidation_vector_outbox;
create policy worker_saas_consolidation_vector_outbox
  on saas_consolidation_vector_outbox
  using (
    (tenant_id = current_setting('app.tenant_id', true)
      and namespace_id = current_setting('app.namespace_id', true)
      and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
      and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint)
    or current_user = 'spm_recall_worker'
  )
  with check (current_user = 'spm_recall_worker');

insert into spm_schema_versions(component, version, applied_at)
values ('consolidation', 2, now())
on conflict (component) do update set
  version = greatest(spm_schema_versions.version, excluded.version),
  applied_at = now();
