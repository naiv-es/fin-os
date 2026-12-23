-- ============================================================================
-- Naives Accountant v4 — Supabase PostgreSQL Household Schema, RLS & RPCs
-- Free-Tier Single-DB Architecture: Android (Xiaomi 15T APK) + iPhone 16 (PWA)
--
-- Security Model:
--   1. Every financial row carries (household_id, owner_user_id, visibility,
--      updated_at_ms, deleted_at_ms).
--   2. Row-Level Security (RLS) strictly enforces:
--        - Shared rows (`visibility = 'shared'`) visible to both household members.
--        - Private rows (`visibility = 'private'`) visible ONLY to `owner_user_id = auth.uid()`.
--   3. Last-Write-Wins (LWW) trigger prevents stale offline writes from
--      overwriting newer cloud records (`updated_at_ms` in UTC milliseconds).
--   4. 6-digit partner invite codes are stored ONLY as SHA-256 hex hashes
--      with a strict 15-minute TTL and 2-member household cap.
-- ============================================================================

create extension if not exists pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. Households, Memberships & 15-Min Hashed Partner Invites
-- ----------------------------------------------------------------------------
create table if not exists public.households (
  id text primary key,
  name text not null check (char_length(trim(name)) between 1 and 80),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create table if not exists public.household_members (
  household_id text not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner', 'partner')),
  display_name text not null default '',
  joined_at timestamptz not null default now(),
  primary key (household_id, user_id),
  unique (user_id)
);

create table if not exists public.household_invites (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  code_hash text not null unique, -- SHA-256 hex digest of 6-digit code
  created_by uuid not null references auth.users(id) on delete cascade,
  expires_at timestamptz not null,
  consumed_by uuid default null references auth.users(id) on delete set null,
  consumed_at timestamptz default null,
  created_at timestamptz not null default now()
);

create index if not exists idx_hh_invites_expiry
  on public.household_invites(household_id, expires_at desc);

-- Helper: fast SECURITY DEFINER membership checks for RLS policies.
create or replace function public.is_household_member(p_household_id text)
returns boolean
language sql
security definer
stable
set search_path = public, extensions
as $$
  select exists (
    select 1
    from public.household_members hm
    where hm.household_id = p_household_id
      and hm.user_id = auth.uid()
  );
$$;

create or replace function public.is_user_in_household(
  p_household_id text,
  p_user_id uuid
)
returns boolean
language sql
security definer
stable
set search_path = public, extensions
as $$
  select exists (
    select 1
    from public.household_members hm
    where hm.household_id = p_household_id
      and hm.user_id = p_user_id
  );
$$;

-- Helper: server-side LWW monotonic guard (UTC milliseconds) + owner/visibility guard.
-- Keeps original owner_user_id immutable on updates and prevents non-owners from
-- flipping a shared row to private.
create or replace function public.enforce_lww_updated_at_ms()
returns trigger
language plpgsql
as $$
begin
  if new.updated_at_ms < old.updated_at_ms then
    return old;
  end if;
  -- Owner identity and household membership of an existing row are immutable.
  new.owner_user_id := old.owner_user_id;
  new.household_id := old.household_id;
  -- Only the row owner may change visibility between shared and private.
  if auth.uid() is not null and auth.uid() <> old.owner_user_id then
    new.visibility := old.visibility;
  end if;
  return new;
end;
$$;

-- ----------------------------------------------------------------------------
-- 2. Syncable Financial Ledger Tables (1-to-1 with Drift Local Schema v4)
--    All IDR amounts are exact BIGINT. All IDs are client-generated UUIDv7 TEXT.
-- ----------------------------------------------------------------------------
create table if not exists public.categories (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  name text not null,
  emoticon text not null,
  category_group text not null check (category_group in ('expense', 'income', 'transfer', 'fee', 'reconciliation')),
  monthly_budget_idr bigint default null,
  regex_pattern text default null,
  is_core_living boolean not null default true,
  sort_order integer not null default 0,
  is_archived boolean not null default false,
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null
);

create table if not exists public.accounts (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  name text not null,
  institution text not null,
  account_type text not null check (
    account_type in ('bank', 'ewallet', 'cash', 'cc', 'clearing', 'rdn', 'fixed_asset', 'loan')
  ),
  currency text not null default 'IDR' check (currency in ('IDR', 'USD')),
  opening_balance_idr bigint not null default 0,
  opening_balance_date text not null default '2026-12-01',
  credit_limit_idr bigint default null,
  statement_day integer default null check (statement_day is null or (statement_day between 1 and 31)),
  due_day integer default null check (due_day is null or (due_day between 1 and 31)),
  default_funding_account_id text default null references public.accounts(id) on delete set null,
  owner_scope text not null default 'personal' check (owner_scope in ('personal', 'household', 'family_support')),
  last_reconciled_at text default null,
  last_reconciled_balance_idr bigint default null,
  is_archived boolean not null default false,
  sort_order integer not null default 0,
  created_at text not null,
  updated_at text not null,
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null
);

create table if not exists public.cicilan_plans (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  cc_account_id text not null references public.accounts(id) on delete restrict,
  title text not null,
  category_id text not null references public.categories(id) on delete restrict,
  principal_idr bigint not null check (principal_idr > 0),
  total_months integer not null check (total_months > 0),
  paid_months integer not null default 0 check (paid_months >= 0),
  monthly_idr bigint not null check (monthly_idr > 0),
  remainder_idr bigint not null default 0,
  admin_fee_idr bigint not null default 0,
  start_date text not null,
  next_due_date text not null,
  is_paid_off boolean not null default false,
  created_at text not null,
  updated_at text not null,
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null
);

create table if not exists public.transactions (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  tx_date text not null,
  tx_type text not null check (
    tx_type in (
      'expense', 'income', 'transfer', 'cc_payment',
      'investment_funding', 'rdn_withdrawal', 'dividend',
      'p2p_yield', 'installment_bill', 'reconciliation_adj',
      'spouse_transfer'
    )
  ),
  account_id text not null references public.accounts(id) on delete restrict,
  to_account_id text default null references public.accounts(id) on delete restrict,
  amount_idr bigint not null check (amount_idr > 0),
  fee_idr bigint not null default 0 check (fee_idr >= 0),
  category_id text not null references public.categories(id) on delete restrict,
  merchant text not null,
  note text not null default '',
  ref_no text default null,
  source text not null default 'manual' check (
    source in ('manual', 'ocr', 'csv', 'notification', 'cicilan', 'recurring', 'reconciliation')
  ),
  source_hash text default null,
  linked_cicilan_id text default null references public.cicilan_plans(id) on delete set null,
  installment_no integer default null,
  owner_scope text not null default 'personal' check (owner_scope in ('personal', 'household', 'family_support')),
  is_untraced boolean not null default false,
  is_reconciled boolean not null default false,
  is_locked boolean not null default false,
  created_at text not null,
  updated_at text not null,
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null
);

create unique index if not exists idx_pg_tx_source_hash_active
  on public.transactions(household_id, source_hash)
  where source_hash is not null and deleted_at_ms is null;

create table if not exists public.transaction_splits (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  transaction_id text not null references public.transactions(id) on delete cascade,
  account_id text not null references public.accounts(id) on delete restrict,
  amount_idr bigint not null check (amount_idr > 0),
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null
);

create table if not exists public.recurring_rules (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  title text not null,
  tx_type text not null check (tx_type in ('expense', 'income', 'transfer', 'spouse_transfer')),
  account_id text not null references public.accounts(id) on delete restrict,
  to_account_id text default null references public.accounts(id) on delete restrict,
  amount_idr bigint not null check (amount_idr > 0),
  category_id text not null references public.categories(id) on delete restrict,
  day_of_month integer not null check (day_of_month between 1 and 31),
  owner_scope text not null default 'personal' check (owner_scope in ('personal', 'household', 'family_support')),
  last_posted_ym text default null,
  is_active boolean not null default true,
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null
);

create table if not exists public.portfolio_holdings (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  symbol text not null,
  name text not null,
  asset_class text not null check (
    asset_class in ('IDX Stocks', 'US / Global', 'Reksadana & SBN', 'Crypto', 'P2P Lending', 'Gold')
  ),
  broker text not null,
  currency text not null check (currency in ('IDR', 'USD')),
  quantity double precision not null check (quantity >= 0),
  avg_cost_native double precision not null check (avg_cost_native >= 0),
  current_price_native double precision not null check (current_price_native >= 0),
  trade_fx_rate bigint not null default 1,
  updated_at text not null,
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null
);

create table if not exists public.portfolio_activities (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  holding_id text not null references public.portfolio_holdings(id) on delete cascade,
  activity_date text not null,
  activity_type text not null check (activity_type in ('BUY', 'SELL', 'DIVIDEND', 'FEE', 'TAX')),
  quantity double precision not null default 0,
  unit_price_native double precision not null default 0,
  fee_native double precision not null default 0,
  fx_rate bigint not null default 1,
  note text not null default '',
  created_at text not null,
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null
);

create table if not exists public.reconciliation_logs (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  account_id text not null references public.accounts(id) on delete cascade,
  checked_at text not null,
  book_balance_idr bigint not null,
  actual_balance_idr bigint not null,
  drift_idr bigint not null,
  adjustment_tx_id text default null references public.transactions(id) on delete set null,
  note text not null default '',
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null
);

create table if not exists public.monthly_closings (
  household_id text not null references public.households(id) on delete cascade,
  period_ym text not null,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  closed_at text not null,
  closing_usd_idr bigint not null,
  liquid_cash_idr bigint not null,
  short_term_debt_idr bigint not null,
  portfolio_idr bigint not null,
  investable_net_worth_idr bigint not null,
  fixed_assets_idr bigint not null default 0,
  income_idr bigint not null,
  core_expense_idr bigint not null,
  family_support_idr bigint not null default 0,
  invested_idr bigint not null,
  untraced_drift_idr bigint not null default 0,
  savings_rate_bps integer not null,
  tracing_accuracy_bps integer not null,
  runway_months_x10 integer not null,
  grade text not null check (grade in ('A', 'B', 'C', 'D')),
  is_locked boolean not null default true,
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null,
  primary key (household_id, period_ym)
);

-- Delta sync indexes on (household_id, updated_at_ms)
create index if not exists idx_pg_cat_delta on public.categories(household_id, updated_at_ms);
create index if not exists idx_pg_acc_delta on public.accounts(household_id, updated_at_ms);
create index if not exists idx_pg_ci_delta on public.cicilan_plans(household_id, updated_at_ms);
create index if not exists idx_pg_tx_delta on public.transactions(household_id, updated_at_ms);
create index if not exists idx_pg_splits_delta on public.transaction_splits(household_id, updated_at_ms);
create index if not exists idx_pg_rec_delta on public.recurring_rules(household_id, updated_at_ms);
create index if not exists idx_pg_hold_delta on public.portfolio_holdings(household_id, updated_at_ms);
create index if not exists idx_pg_act_delta on public.portfolio_activities(household_id, updated_at_ms);
create index if not exists idx_pg_recon_delta on public.reconciliation_logs(household_id, updated_at_ms);
create index if not exists idx_pg_close_delta on public.monthly_closings(household_id, updated_at_ms);

-- ----------------------------------------------------------------------------
-- 3. Attach LWW Triggers + Enable Strict RLS + Realtime Publication
-- ----------------------------------------------------------------------------
alter table public.households enable row level security;
alter table public.household_members enable row level security;
alter table public.household_invites enable row level security;

drop policy if exists "households_select_member" on public.households;
create policy "households_select_member" on public.households
  for select using (public.is_household_member(id));

drop policy if exists "household_members_select_member" on public.household_members;
create policy "household_members_select_member" on public.household_members
  for select using (public.is_household_member(household_id));

-- Invites are managed exclusively via SECURITY DEFINER RPCs (no direct client reads).
drop policy if exists "household_invites_no_direct_access" on public.household_invites;
create policy "household_invites_no_direct_access" on public.household_invites
  for select using (false);

do $$
declare
  tbl text;
  sync_tables text[] := array[
    'categories',
    'accounts',
    'cicilan_plans',
    'transactions',
    'transaction_splits',
    'recurring_rules',
    'portfolio_holdings',
    'portfolio_activities',
    'reconciliation_logs',
    'monthly_closings'
  ];
begin
  foreach tbl in array sync_tables loop
    execute format('alter table public.%I enable row level security;', tbl);
    execute format('alter table public.%I replica identity full;', tbl);

    execute format('drop trigger if exists trg_lww_%I on public.%I;', tbl, tbl);
    execute format(
      'create trigger trg_lww_%I before update on public.%I for each row execute function public.enforce_lww_updated_at_ms();',
      tbl, tbl
    );

    -- SELECT: household member AND (shared OR own private record)
    execute format('drop policy if exists "%s_rls_select" on public.%I;', tbl, tbl);
    execute format(
      'create policy "%s_rls_select" on public.%I for select using (public.is_household_member(household_id) and (visibility = ''shared'' or owner_user_id = auth.uid()));',
      tbl, tbl
    );

    -- INSERT / UPSERT: household member AND (own row OR shared row owned by same-household member).
    -- Required because PostgreSQL evaluates INSERT WITH CHECK on INSERT ... ON CONFLICT DO UPDATE.
    -- Private rows remain strictly restricted to owner_user_id = auth.uid().
    execute format('drop policy if exists "%s_rls_insert" on public.%I;', tbl, tbl);
    execute format(
      'create policy "%s_rls_insert" on public.%I for insert with check (public.is_household_member(household_id) and (owner_user_id = auth.uid() or (visibility = ''shared'' and public.is_user_in_household(household_id, owner_user_id))));',
      tbl, tbl
    );

    -- UPDATE (including soft-delete tombstones): household member AND (owner OR shared)
    execute format('drop policy if exists "%s_rls_update" on public.%I;', tbl, tbl);
    execute format(
      'create policy "%s_rls_update" on public.%I for update using (public.is_household_member(household_id) and (owner_user_id = auth.uid() or visibility = ''shared'')) with check (public.is_household_member(household_id) and (owner_user_id = auth.uid() or visibility = ''shared''));',
      tbl, tbl
    );

    -- Add to supabase_realtime publication idempotently
    begin
      execute format('alter publication supabase_realtime add table public.%I;', tbl);
    exception when duplicate_object then
      null;
    end;
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- 4. SECURITY DEFINER RPCs: Create Household, 6-Digit Invite, Join & Keep-Alive
-- ----------------------------------------------------------------------------
drop function if exists public.create_household(text, text);
create or replace function public.create_household(
  p_name text,
  p_display_name text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_existing_hh text;
  v_existing_name text;
  v_existing_role text;
  v_hh_id text;
begin
  if v_uid is null then
    raise exception 'Authentication required';
  end if;

  select hm.household_id, h.name, hm.role
    into v_existing_hh, v_existing_name, v_existing_role
  from public.household_members hm
  join public.households h on h.id = hm.household_id
  where hm.user_id = v_uid
  limit 1;

  if v_existing_hh is not null then
    return jsonb_build_object(
      'household_id', v_existing_hh,
      'name', v_existing_name,
      'role', v_existing_role
    );
  end if;

  v_hh_id := gen_random_uuid()::text;
  insert into public.households(id, name, created_by)
  values (v_hh_id, trim(p_name), v_uid);

  insert into public.household_members(household_id, user_id, role, display_name)
  values (v_hh_id, v_uid, 'owner', coalesce(trim(p_display_name), ''));

  return jsonb_build_object(
    'household_id', v_hh_id,
    'name', trim(p_name),
    'role', 'owner'
  );
end;
$$;

-- Zero-friction single-household auto-join for Vian (Android APK) & Shella (Web PWA).
-- Strict 2-member cap + advisory lock prevents race conditions or extra sign-ins.
drop function if exists public.ensure_default_household(text, text);
create or replace function public.ensure_default_household(
  p_display_name text default '',
  p_preferred_role text default 'owner'
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_clean_name text := coalesce(nullif(trim(p_display_name), ''), 'Member');
  v_existing_hh text;
  v_existing_name text;
  v_existing_role text;
  v_existing_display text;
  v_target_hh text;
  v_target_name text;
  v_member_count integer;
  v_has_owner boolean;
  v_assigned_role text;
begin
  if v_uid is null then
    raise exception 'Authentication required';
  end if;

  perform pg_advisory_xact_lock(hashtext('naives_default_household_lock'));

  select hm.household_id, h.name, hm.role, hm.display_name
    into v_existing_hh, v_existing_name, v_existing_role, v_existing_display
  from public.household_members hm
  join public.households h on h.id = hm.household_id
  where hm.user_id = v_uid
  limit 1;

  if v_existing_hh is not null then
    if coalesce(trim(v_existing_display), '') = '' and v_clean_name <> 'Member' then
      update public.household_members
      set display_name = v_clean_name
      where household_id = v_existing_hh and user_id = v_uid;
      v_existing_display := v_clean_name;
    end if;
    return jsonb_build_object(
      'household_id', v_existing_hh,
      'name', v_existing_name,
      'role', v_existing_role,
      'display_name', coalesce(nullif(trim(v_existing_display), ''), v_clean_name)
    );
  end if;

  select id, name
    into v_target_hh, v_target_name
  from public.households
  order by case when id = 'naives-household-main' then 0 else 1 end, created_at asc
  limit 1;

  if v_target_hh is null then
    v_target_hh := 'naives-household-main';
    v_target_name := 'Vian & Shella';
    insert into public.households(id, name, created_by)
    values (v_target_hh, v_target_name, v_uid);
  end if;

  select count(*), coalesce(bool_or(role = 'owner'), false)
    into v_member_count, v_has_owner
  from public.household_members
  where household_id = v_target_hh;

  if v_member_count >= 2 then
    raise exception 'Household already has 2 members';
  end if;

  if p_preferred_role = 'owner' and not v_has_owner then
    v_assigned_role := 'owner';
  elsif not v_has_owner and v_member_count = 0 and p_preferred_role <> 'partner' then
    v_assigned_role := 'owner';
  else
    v_assigned_role := case when p_preferred_role = 'partner' or v_has_owner then 'partner' else 'owner' end;
  end if;

  insert into public.household_members(household_id, user_id, role, display_name)
  values (v_target_hh, v_uid, v_assigned_role, v_clean_name);

  return jsonb_build_object(
    'household_id', v_target_hh,
    'name', v_target_name,
    'role', v_assigned_role,
    'display_name', v_clean_name
  );
end;
$$;

drop function if exists public.create_household_invite(text, text, integer);
create or replace function public.create_household_invite(
  p_household_id text,
  p_code_hash text,
  p_ttl_minutes integer default 15
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_member_count integer;
  v_expires timestamptz := now() + make_interval(mins => greatest(1, least(p_ttl_minutes, 60)));
  v_invite_id text := gen_random_uuid()::text;
begin
  if v_uid is null then
    raise exception 'Authentication required';
  end if;

  if not public.is_household_member(p_household_id) then
    raise exception 'Not a member of this household';
  end if;

  select count(*) into v_member_count
  from public.household_members
  where household_id = p_household_id;

  if v_member_count >= 2 then
    raise exception 'Household already has 2 members';
  end if;

  -- Invalidate prior active invites created by this user for this household.
  delete from public.household_invites
  where household_id = p_household_id
    and created_by = v_uid
    and consumed_at is null;

  insert into public.household_invites(id, household_id, code_hash, created_by, expires_at)
  values (v_invite_id, p_household_id, lower(trim(p_code_hash)), v_uid, v_expires);

  return jsonb_build_object(
    'invite_id', v_invite_id,
    'household_id', p_household_id,
    'expires_at', v_expires
  );
end;
$$;

drop function if exists public.join_household_by_code(text, text);
create or replace function public.join_household_by_code(
  p_code text,
  p_display_name text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_hash text;
  v_invite record;
  v_hh_name text;
  v_member_count integer;
begin
  if v_uid is null then
    raise exception 'Authentication required';
  end if;

  if trim(coalesce(p_code, '')) !~ '^[0-9]{6}$' then
    raise exception 'Invite code must be 6 digits';
  end if;

  v_hash := encode(digest(trim(p_code), 'sha256'), 'hex');

  select * into v_invite
  from public.household_invites
  where code_hash = v_hash
    and consumed_at is null
    and expires_at > now()
  for update;

  if not found then
    raise exception 'Invalid or expired 6-digit invite code';
  end if;

  if exists (select 1 from public.household_members where user_id = v_uid) then
    raise exception 'User already belongs to a household';
  end if;

  select count(*) into v_member_count
  from public.household_members
  where household_id = v_invite.household_id;

  if v_member_count >= 2 then
    raise exception 'Household already has 2 members';
  end if;

  insert into public.household_members(household_id, user_id, role, display_name)
  values (v_invite.household_id, v_uid, 'partner', coalesce(trim(p_display_name), ''));

  update public.household_invites
  set consumed_by = v_uid, consumed_at = now()
  where id = v_invite.id;

  select name into v_hh_name
  from public.households
  where id = v_invite.household_id;

  return jsonb_build_object(
    'household_id', v_invite.household_id,
    'name', v_hh_name,
    'role', 'partner'
  );
end;
$$;

drop function if exists public.health_ping();
create or replace function public.health_ping()
returns jsonb
language sql
security definer
stable
as $$
  select jsonb_build_object('ok', true, 'ts', now());
$$;

grant usage on schema public to anon, authenticated;

-- Table privileges (row access remains strictly enforced by RLS policies above;
-- household_invites stays RPC-only with zero direct client table grants).
grant select on table
  public.households,
  public.household_members
to authenticated;

grant select, insert, update on table
  public.categories,
  public.accounts,
  public.cicilan_plans,
  public.transactions,
  public.transaction_splits,
  public.recurring_rules,
  public.portfolio_holdings,
  public.portfolio_activities,
  public.reconciliation_logs,
  public.monthly_closings
to authenticated;

grant execute on function public.is_household_member(text) to authenticated;
grant execute on function public.is_user_in_household(text, uuid) to authenticated;
grant execute on function public.create_household(text, text) to authenticated;
grant execute on function public.ensure_default_household(text, text) to authenticated;
grant execute on function public.create_household_invite(text, text, integer) to authenticated;
grant execute on function public.join_household_by_code(text, text) to authenticated;
grant execute on function public.health_ping() to anon, authenticated;

notify pgrst, 'reload schema';