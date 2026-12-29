-- ============================================================================
-- Naives Accountant — Supabase v5.8 Portfolio Taxonomy Upgrade (schema v56)
-- ============================================================================
-- Purpose:
--   Idempotently widens `public.portfolio_holdings.asset_class` CHECK
--   constraint to add:
--     - 'Deposito'        (SPT Coretax 014)
--     - 'Reksadana'       (SPT Coretax 036)
--     - 'SBN / Obligasi'  (SPT Coretax 037)
--   while preserving legacy 'Reksadana & SBN' (SPT 021) and all existing rows
--   with ZERO destructive changes or table drops.
--
-- Safe to re-run multiple times in Supabase SQL Editor.
-- ============================================================================

do $$
declare
  v_con_name text;
begin
  for v_con_name in
    select c.conname
    from pg_constraint c
    where c.conrelid = 'public.portfolio_holdings'::regclass
      and c.contype = 'c'
      and pg_get_constraintdef(c.oid) ilike '%asset_class%'
  loop
    execute format(
      'alter table public.portfolio_holdings drop constraint if exists %I',
      v_con_name
    );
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

grant execute on function public.health_ping() to anon, authenticated;

notify pgrst, 'reload schema';
