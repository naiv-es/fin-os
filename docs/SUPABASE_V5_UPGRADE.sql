-- ============================================================================
-- Naives Accountant v5.1–v5.4 — Consolidated Idempotent Supabase SQL Upgrade
-- Safe to run on ANY live v4.5 Household DB (zero DROP TABLE, zero data loss).
-- Run this ONCE in Supabase Dashboard -> SQL Editor.
--
-- Adds:
--   1. New syncable tables (TEXT UUIDv7 PKs, v4.5 server-cursor + author-audit
--      columns, REPLICA IDENTITY FULL, LWW/stamp triggers, strict RLS, Realtime):
--        - public.fixed_assets     (Vehicle, Tech & Gear, Property, Valuables, Home)
--        - public.loan_payables    (Auto/Bike/Mortgage/Personal/Other + maturity_tier)
--        - public.savings_goals    (Sinking Funds & Virtual Envelopes)
--   2. Additive columns & CHECK upgrades on existing tables:
--        - accounts: is_in_cash_pool (one-time backfill on bank/ewallet/cash), is_pool_master
--        - categories: is_essential
--        - transactions: payment_source_tag, linked_loan_id, principal_idr,
--          interest_idr, linked_asset_id, tx_type (+ 'loan_payment', 'asset_purchase')
--        - transaction_splits: category_id
--        - portfolio_holdings: rdn_account_id, last_price_updated_at, asset_class (+ Deposito/Reksadana/SBN / Obligasi)
--        - portfolio_activities: tax_native, linked_tx_id, activity_type (+ 'SPLIT')
--   3. RPC upgrades:
--        - public.reset_household_ledger(text) (FK-safe wipe incl. 3 new tables)
--        - public.health_ping() (adds schema_version: 56 for rolling APK/PWA upgrades)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. New Syncable Tables (created BEFORE transactions FKs reference them)
-- ----------------------------------------------------------------------------
create table if not exists public.fixed_assets (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  name text not null,
  asset_category text not null check (
    asset_category in ('vehicle', 'tech_gear', 'property', 'valuables', 'home')
  ),
  purchase_date text not null,
  purchase_price_idr bigint not null default 0 check (purchase_price_idr >= 0),
  current_value_idr bigint not null default 0 check (current_value_idr >= 0),
  depreciation_rate_bps integer not null default 0 check (depreciation_rate_bps between 0 and 10000),
  spt_code text default null,
  note text not null default '',
  is_archived boolean not null default false,
  created_at text not null,
  updated_at text not null,
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null,
  server_updated_at_ms bigint not null default floor(extract(epoch from clock_timestamp()) * 1000)::bigint,
  sync_seq bigint not null default nextval('public.household_sync_seq'),
  created_by_user_id uuid default null references auth.users(id) on delete set null,
  created_by_name text not null default '',
  updated_by_user_id uuid default null references auth.users(id) on delete set null,
  updated_by_name text not null default ''
);

create table if not exists public.loan_payables (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  name text not null,
  lender text not null default '',
  loan_type text not null check (
    loan_type in ('auto_loan', 'bike_loan', 'mortgage', 'personal_payable', 'other_payable')
  ),
  maturity_tier text not null default 'long_term' check (
    maturity_tier in ('short_term', 'long_term')
  ),
  initial_principal_idr bigint not null check (initial_principal_idr > 0),
  monthly_payment_idr bigint not null default 0 check (monthly_payment_idr >= 0),
  interest_rate_bps integer not null default 0 check (interest_rate_bps >= 0),
  total_months integer not null default 12 check (total_months > 0),
  due_day integer default null check (due_day is null or (due_day between 1 and 31)),
  start_date text not null,
  linked_asset_id text default null references public.fixed_assets(id) on delete set null,
  note text not null default '',
  is_paid_off boolean not null default false,
  created_at text not null,
  updated_at text not null,
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null,
  server_updated_at_ms bigint not null default floor(extract(epoch from clock_timestamp()) * 1000)::bigint,
  sync_seq bigint not null default nextval('public.household_sync_seq'),
  created_by_user_id uuid default null references auth.users(id) on delete set null,
  created_by_name text not null default '',
  updated_by_user_id uuid default null references auth.users(id) on delete set null,
  updated_by_name text not null default ''
);

create table if not exists public.savings_goals (
  id text primary key,
  household_id text not null references public.households(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  visibility text not null default 'shared' check (visibility in ('shared', 'private')),
  name text not null,
  emoticon text not null default '🎯',
  target_idr bigint not null check (target_idr > 0),
  current_saved_idr bigint not null default 0 check (current_saved_idr >= 0),
  monthly_auto_idr bigint not null default 0 check (monthly_auto_idr >= 0),
  target_date text default null,
  linked_account_id text default null references public.accounts(id) on delete set null,
  note text not null default '',
  is_archived boolean not null default false,
  created_at text not null,
  updated_at text not null,
  updated_at_ms bigint not null,
  deleted_at_ms bigint default null,
  server_updated_at_ms bigint not null default floor(extract(epoch from clock_timestamp()) * 1000)::bigint,
  sync_seq bigint not null default nextval('public.household_sync_seq'),
  created_by_user_id uuid default null references auth.users(id) on delete set null,
  created_by_name text not null default '',
  updated_by_user_id uuid default null references auth.users(id) on delete set null,
  updated_by_name text not null default ''
);

-- ----------------------------------------------------------------------------
-- 2. Additive Columns & CHECK Constraint Upgrades on Existing Tables
-- ----------------------------------------------------------------------------
do $$
declare
  v_had_pool_col boolean;
  v_con_name text;
begin
  -- accounts: one-time backfill so re-running never overwrites user opt-outs
  select exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'accounts'
      and column_name = 'is_in_cash_pool'
  ) into v_had_pool_col;

  alter table public.accounts
    add column if not exists is_in_cash_pool boolean not null default false;
  alter table public.accounts
    add column if not exists is_pool_master boolean not null default false;

  if not v_had_pool_col then
    update public.accounts
    set is_in_cash_pool = true
    where account_type in ('bank', 'ewallet', 'cash');
  end if;

  -- categories
  alter table public.categories
    add column if not exists is_essential boolean not null default true;

  -- transactions
  alter table public.transactions
    add column if not exists payment_source_tag text default null;
  alter table public.transactions
    add column if not exists linked_loan_id text default null references public.loan_payables(id) on delete set null;
  alter table public.transactions
    add column if not exists principal_idr bigint not null default 0;
  alter table public.transactions
    add column if not exists interest_idr bigint not null default 0;
  alter table public.transactions
    add column if not exists linked_asset_id text default null references public.fixed_assets(id) on delete set null;

  -- non-negative principal/interest check constraints (idempotent)
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.transactions'::regclass
      and conname = 'transactions_principal_idr_check'
  ) then
    alter table public.transactions
      add constraint transactions_principal_idr_check check (principal_idr >= 0);
  end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.transactions'::regclass
      and conname = 'transactions_interest_idr_check'
  ) then
    alter table public.transactions
      add constraint transactions_interest_idr_check check (interest_idr >= 0);
  end if;

  -- dynamically replace transactions.tx_type CHECK constraint
  for v_con_name in
    select c.conname
    from pg_constraint c
    where c.conrelid = 'public.transactions'::regclass
      and c.contype = 'c'
      and pg_get_constraintdef(c.oid) ilike '%tx_type%'
  loop
    execute format('alter table public.transactions drop constraint if exists %I', v_con_name);
  end loop;
  alter table public.transactions
    add constraint transactions_tx_type_check check (
      tx_type in (
        'expense', 'income', 'transfer', 'cc_payment',
        'investment_funding', 'rdn_withdrawal', 'dividend',
        'p2p_yield', 'installment_bill', 'reconciliation_adj',
        'spouse_transfer', 'loan_payment', 'asset_purchase'
      )
    );

  -- transaction_splits
  alter table public.transaction_splits
    add column if not exists category_id text default null references public.categories(id) on delete restrict;

  -- portfolio_holdings
  alter table public.portfolio_holdings
    add column if not exists rdn_account_id text default null references public.accounts(id) on delete set null;
  alter table public.portfolio_holdings
    add column if not exists last_price_updated_at text default null;

  -- portfolio_activities
  alter table public.portfolio_activities
    add column if not exists tax_native double precision not null default 0;
  alter table public.portfolio_activities
    add column if not exists linked_tx_id text default null references public.transactions(id) on delete set null;

  -- dynamically replace portfolio_activities.activity_type CHECK constraint
  for v_con_name in
    select c.conname
    from pg_constraint c
    where c.conrelid = 'public.portfolio_activities'::regclass
      and c.contype = 'c'
      and pg_get_constraintdef(c.oid) ilike '%activity_type%'
  loop
    execute format('alter table public.portfolio_activities drop constraint if exists %I', v_con_name);
  end loop;
  alter table public.portfolio_activities
    add constraint portfolio_activities_activity_type_check check (
      activity_type in ('BUY', 'SELL', 'DIVIDEND', 'FEE', 'TAX', 'SPLIT')
    );

  for v_con_name in
    select c.conname
    from pg_constraint c
    where c.conrelid = 'public.portfolio_holdings'::regclass
      and c.contype = 'c'
      and pg_get_constraintdef(c.oid) ilike '%asset_class%'
  loop
    execute format('alter table public.portfolio_holdings drop constraint if exists %I', v_con_name);
  end loop;
  alter table public.portfolio_holdings
    add constraint portfolio_holdings_asset_class_check check (
      asset_class in (
        'IDX Stocks',
        'US / Global',
        'Reksadana & SBN',
        'Reksadana',
        'SBN / Obligasi',
        'Deposito',
        'Crypto',
        'P2P Lending',
        'Gold'
      )
    );
end $$;

-- ----------------------------------------------------------------------------
-- 3. Indexes, Triggers, RLS, Realtime & Authenticated Grants (New v5 Tables)
-- ----------------------------------------------------------------------------
create index if not exists idx_pg_fixed_assets_server_delta
  on public.fixed_assets(household_id, server_updated_at_ms, sync_seq);
create index if not exists idx_pg_loan_payables_server_delta
  on public.loan_payables(household_id, server_updated_at_ms, sync_seq);
create index if not exists idx_pg_savings_goals_server_delta
  on public.savings_goals(household_id, server_updated_at_ms, sync_seq);

create index if not exists idx_pg_fixed_assets_delta
  on public.fixed_assets(household_id, updated_at_ms);
create index if not exists idx_pg_loan_payables_delta
  on public.loan_payables(household_id, updated_at_ms);
create index if not exists idx_pg_savings_goals_delta
  on public.savings_goals(household_id, updated_at_ms);

create index if not exists idx_pg_tx_linked_loan
  on public.transactions(household_id, linked_loan_id)
  where linked_loan_id is not null;
create index if not exists idx_pg_tx_linked_asset
  on public.transactions(household_id, linked_asset_id)
  where linked_asset_id is not null;
create index if not exists idx_pg_loans_linked_asset
  on public.loan_payables(household_id, linked_asset_id)
  where linked_asset_id is not null;

do $$
declare
  tbl text;
  new_tables text[] := array[
    'fixed_assets',
    'loan_payables',
    'savings_goals'
  ];
begin
  foreach tbl in array new_tables loop
    execute format('alter table public.%I enable row level security;', tbl);
    execute format('alter table public.%I replica identity full;', tbl);

    execute format('drop trigger if exists trg_stamp_ins_%I on public.%I;', tbl, tbl);
    execute format(
      'create trigger trg_stamp_ins_%I before insert on public.%I for each row execute function public.stamp_sync_metadata_on_insert();',
      tbl, tbl
    );

    execute format('drop trigger if exists trg_lww_%I on public.%I;', tbl, tbl);
    execute format(
      'create trigger trg_lww_%I before update on public.%I for each row execute function public.enforce_lww_updated_at_ms();',
      tbl, tbl
    );

    execute format('drop policy if exists "%s_rls_select" on public.%I;', tbl, tbl);
    execute format(
      'create policy "%s_rls_select" on public.%I for select using (public.is_household_member(household_id) and (visibility = ''shared'' or owner_user_id = auth.uid()));',
      tbl, tbl
    );

    execute format('drop policy if exists "%s_rls_insert" on public.%I;', tbl, tbl);
    execute format(
      'create policy "%s_rls_insert" on public.%I for insert with check (public.is_household_member(household_id) and (owner_user_id = auth.uid() or (visibility = ''shared'' and public.is_user_in_household(household_id, owner_user_id))));',
      tbl, tbl
    );

    execute format('drop policy if exists "%s_rls_update" on public.%I;', tbl, tbl);
    execute format(
      'create policy "%s_rls_update" on public.%I for update using (public.is_household_member(household_id) and (owner_user_id = auth.uid() or visibility = ''shared'')) with check (public.is_household_member(household_id) and (owner_user_id = auth.uid() or visibility = ''shared''));',
      tbl, tbl
    );

    begin
      execute format('alter publication supabase_realtime add table public.%I;', tbl);
    exception when duplicate_object then
      null;
    end;
  end loop;
end $$;

-- Enforce strict owner-only INSERT/UPDATE on all 11 owned ledger/asset/loan/goal
-- tables, while keeping collaborative `categories` and `monthly_closings` editable
-- (including INSERT ... ON CONFLICT DO UPDATE) by shared household members.
do $$
declare
  tbl text;
  all_sync_tables text[] := array[
    'categories',
    'accounts',
    'fixed_assets',
    'loan_payables',
    'savings_goals',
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
  foreach tbl in array all_sync_tables loop
    execute format('drop policy if exists "%s_rls_insert" on public.%I;', tbl, tbl);
    if tbl in ('categories', 'monthly_closings') then
      execute format(
        'create policy "%s_rls_insert" on public.%I for insert with check (public.is_household_member(household_id) and (owner_user_id = auth.uid() or (visibility = ''shared'' and public.is_user_in_household(household_id, owner_user_id))));',
        tbl, tbl
      );
    else
      execute format(
        'create policy "%s_rls_insert" on public.%I for insert with check (public.is_household_member(household_id) and owner_user_id = auth.uid());',
        tbl, tbl
      );
    end if;

    execute format('drop policy if exists "%s_rls_update" on public.%I;', tbl, tbl);
    if tbl in ('categories', 'monthly_closings') then
      execute format(
        'create policy "%s_rls_update" on public.%I for update using (public.is_household_member(household_id) and (owner_user_id = auth.uid() or visibility = ''shared'')) with check (public.is_household_member(household_id) and (owner_user_id = auth.uid() or visibility = ''shared''));',
        tbl, tbl
      );
    else
      execute format(
        'create policy "%s_rls_update" on public.%I for update using (public.is_household_member(household_id) and owner_user_id = auth.uid()) with check (public.is_household_member(household_id) and owner_user_id = auth.uid());',
        tbl, tbl
      );
    end if;
  end loop;
end $$;

-- Strictly SELECT, INSERT, UPDATE only (soft-delete tombstones; zero client DELETE grant)
grant select, insert, update on table
  public.fixed_assets,
  public.loan_payables,
  public.savings_goals
to authenticated;

-- ----------------------------------------------------------------------------
-- 4. RPC Upgrades (reset_household_ledger + health_ping schema_version = 56)
-- ----------------------------------------------------------------------------
drop function if exists public.reset_household_ledger(text);
create or replace function public.reset_household_ledger(
  p_household_id text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_new_epoch bigint;
  v_server_ms bigint := floor(extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  if v_uid is null then
    raise exception 'Authentication required';
  end if;

  if not public.is_household_member(p_household_id) then
    raise exception 'Not a member of this household';
  end if;

  perform pg_advisory_xact_lock(hashtext('naives_reset_' || p_household_id));

  -- FK-safe topological deletion order
  delete from public.reconciliation_logs where household_id = p_household_id;
  delete from public.portfolio_activities where household_id = p_household_id;
  delete from public.portfolio_holdings where household_id = p_household_id;
  delete from public.transaction_splits where household_id = p_household_id;
  delete from public.recurring_rules where household_id = p_household_id;
  delete from public.transactions where household_id = p_household_id;
  delete from public.cicilan_plans where household_id = p_household_id;
  delete from public.savings_goals where household_id = p_household_id;
  delete from public.loan_payables where household_id = p_household_id;
  delete from public.fixed_assets where household_id = p_household_id;
  delete from public.monthly_closings where household_id = p_household_id;
  update public.accounts set default_funding_account_id = null where household_id = p_household_id;
  delete from public.accounts where household_id = p_household_id;
  delete from public.categories where household_id = p_household_id;

  update public.households
  set ledger_epoch = ledger_epoch + 1
  where id = p_household_id
  returning ledger_epoch into v_new_epoch;

  return jsonb_build_object(
    'ok', true,
    'household_id', p_household_id,
    'ledger_epoch', coalesce(v_new_epoch, 1),
    'server_now_ms', v_server_ms
  );
end;
$$;

drop function if exists public.health_ping();
create or replace function public.health_ping()
returns jsonb
language sql
security definer
stable
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'ok', true,
    'ts', now(),
    'server_now_ms', floor(extract(epoch from clock_timestamp()) * 1000)::bigint,
    'schema_version', 56
  );
$$;

grant execute on function public.reset_household_ledger(text) to authenticated;
grant execute on function public.health_ping() to anon, authenticated;

notify pgrst, 'reload schema';
