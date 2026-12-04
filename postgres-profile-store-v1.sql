-- T10 profile store v1 - PostgreSQL implementation (D-037/D-038/D-039).
--
-- The profile library is a physically distinct table set inside the existing data
-- plane, not a second storage engine: same cluster, same RLS model, same backup.
-- Isolation is expressed by these tables having no cross-reads with the hot /
-- association stores (D-036): a profile chain only references profile rows.
--
-- Apply as a trusted migration role (SUPERUSER or BYPASSRLS), like the other
-- data-plane migrations. The application role gets DML only.
do $$
begin
  if not exists (select 1 from pg_roles where rolname = current_user
                  and (rolsuper or rolbypassrls)) then
    raise exception 'profile store migration requires a trusted RLS-bypass owner';
  end if;
end $$;

create table if not exists public.saas_profile_schema_version (
  facility text primary key,
  version integer not null check (version > 0),
  pinned_at timestamptz not null default statement_timestamp()
);

insert into public.saas_profile_schema_version (facility, version)
values ('profile', 1)
on conflict (facility) do nothing;

-- Content. Immutable once written: a value change is a new row plus a supersedes
-- link, which is how the chain keeps its history (spec 4).
create table if not exists public.saas_profile_records (
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  principal_id text not null,
  record_id text not null,
  predicate text not null check (length(predicate) between 1 and 64),
  family text not null check (family in ('identity_state', 'preference', 'intent', 'habit')),
  value_text text not null check (octet_length(value_text) between 1 and 65536),
  value_sha256 text not null check (value_sha256 ~ '^[0-9a-f]{64}$'),
  source_revision_id text not null,
  admitted_by text not null check (admitted_by in ('mechanical', 'lane_llm')),
  valid_from timestamptz not null,
  valid_until timestamptz,
  sealed boolean not null default false,
  created_at timestamptz not null default statement_timestamp(),
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, principal_id, record_id),
  check (valid_until is null or valid_until > valid_from)
);

-- Relations. Six kinds, closed inside the profile library (D-036): both ends of a
-- link must be profile records in the same scope. The composite FKs enforce it.
create table if not exists public.saas_profile_links (
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  principal_id text not null,
  link_id text not null,
  from_record_id text not null,
  to_record_id text not null,
  relation_kind text not null check (relation_kind in
    ('supersedes', 'supports', 'corrects', 'retracts', 'revives', 'sequence')),
  chain_seq bigint not null check (chain_seq >= 0),
  head_flag boolean not null default false,
  sealed boolean not null default false,
  created_at timestamptz not null default statement_timestamp(),
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, principal_id, link_id),
  foreign key (tenant_id, namespace_id, account_epoch, namespace_generation, principal_id, from_record_id)
    references public.saas_profile_records (tenant_id, namespace_id, account_epoch, namespace_generation, principal_id, record_id),
  foreign key (tenant_id, namespace_id, account_epoch, namespace_generation, principal_id, to_record_id)
    references public.saas_profile_records (tenant_id, namespace_id, account_epoch, namespace_generation, principal_id, record_id),
  check (from_record_id <> to_record_id)
);

-- Admission events. Append-only: the ledger a re-classification replays from.
-- A record has at most one outgoing head link, so a chain has exactly one head
-- without ever updating a record row (records are immutable by trigger).
create unique index if not exists saas_profile_links_one_head_per_source
  on public.saas_profile_links
    (tenant_id, namespace_id, account_epoch, namespace_generation, principal_id, from_record_id)
  where head_flag;

create table if not exists public.saas_profile_admission_events (
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  principal_id text not null,
  event_id text not null,
  assertion_ref text not null,
  verdict text not null check (verdict in ('admit', 'reject', 'lane_llm', 'reclassify')),
  rule_id text not null,
  recorded_at timestamptz not null default statement_timestamp(),
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, principal_id, event_id)
);

-- Tombstones. Deleting a profile assertion must not let the same content come
-- back through admission; the value hash is what makes that check mechanical.
create table if not exists public.saas_profile_tombstones (
  tenant_id text not null,
  namespace_id text not null,
  account_epoch bigint not null check (account_epoch > 0),
  namespace_generation bigint not null check (namespace_generation > 0),
  principal_id text not null,
  record_id text not null,
  value_sha256 text not null check (value_sha256 ~ '^[0-9a-f]{64}$'),
  purged_at timestamptz not null default statement_timestamp(),
  primary key (tenant_id, namespace_id, account_epoch, namespace_generation, principal_id, record_id),
  unique (tenant_id, namespace_id, account_epoch, namespace_generation, principal_id, value_sha256)
);

-- Append-only enforcement: a trigger, because RLS scopes rows, not statements.
-- The verdict list gains purge: deleting a profile assertion is an event like
-- any other, and the ledger must be able to replay it.
do $$
begin
  alter table public.saas_profile_admission_events
    drop constraint if exists saas_profile_admission_events_verdict_check;
  alter table public.saas_profile_admission_events
    add constraint saas_profile_admission_events_verdict_check
    check (verdict in ('admit', 'reject', 'lane_llm', 'reclassify', 'purge'));
end $$;

create or replace function public.saas_profile_reject_mutation() returns trigger
language plpgsql as $$
begin
  -- Name the table that actually fired: both tables share this function, and a
  -- message that always says "admission_events" misleads the first time someone
  -- tries to update a profile record.
  raise exception '% is append-only', tg_table_name using errcode = 'restrict_violation';
end $$;

drop trigger if exists saas_profile_admission_events_append_only on public.saas_profile_admission_events;
create trigger saas_profile_admission_events_append_only
  before update or delete on public.saas_profile_admission_events
  for each row execute function public.saas_profile_reject_mutation();

drop trigger if exists saas_profile_records_append_only on public.saas_profile_records;
create trigger saas_profile_records_append_only
  before update or delete on public.saas_profile_records
  for each row execute function public.saas_profile_reject_mutation();

-- Tenant scoping. Same settings the rest of the data plane uses.
do $$
declare t text;
begin
  foreach t in array array['saas_profile_records', 'saas_profile_links', 'saas_profile_admission_events', 'saas_profile_tombstones']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_tenant_scope', t);
    execute format($f$
      create policy %I on public.%I using (
        tenant_id = current_setting('app.tenant_id', true)
        and namespace_id = current_setting('app.namespace_id', true)
        and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
        and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint
      ) with check (
        tenant_id = current_setting('app.tenant_id', true)
        and namespace_id = current_setting('app.namespace_id', true)
        and account_epoch = nullif(current_setting('app.account_epoch', true), '')::bigint
        and namespace_generation = nullif(current_setting('app.namespace_generation', true), '')::bigint
      )$f$, t || '_tenant_scope', t);
  end loop;
end $$;
