-- ============================================================================
-- Naives Accountant — Clean Start-From-Zero SQL Reset Script
-- Run this in Supabase SQL Editor AFTER running docs/SUPABASE_HOUSEHOLD_V4.sql
--
-- What this does:
--   1. Deletes ALL dummy/test rows across all 10 financial ledger tables.
--   2. Increments `households.ledger_epoch` so EVERY device (Xiaomi 15T APK
--      and iPhone 16 / Desktop Web PWA) automatically wipes its old cached
--      dummy rows on next sync instead of re-uploading them to Supabase.
--   3. Preserves your Supabase Auth accounts (`auth.users`) and household
--      memberships (`households`, `household_members`) so you don't need
--      to recreate logins.
-- ============================================================================

begin;

delete from public.reconciliation_logs;
delete from public.portfolio_activities;
delete from public.portfolio_holdings;
delete from public.transaction_splits;
delete from public.recurring_rules;
delete from public.transactions;
delete from public.cicilan_plans;
delete from public.monthly_closings;
update public.accounts set default_funding_account_id = null;
delete from public.accounts;
delete from public.categories;

update public.households
set ledger_epoch = ledger_epoch + 1;

commit;

-- Verify: every financial table should return 0 rows, and inspect which email
-- is bound to Vian (owner) vs Shella (partner).
select 'categories' as tbl, count(*) as rows from public.categories
union all select 'accounts', count(*) from public.accounts
union all select 'cicilan_plans', count(*) from public.cicilan_plans
union all select 'transactions', count(*) from public.transactions
union all select 'transaction_splits', count(*) from public.transaction_splits
union all select 'recurring_rules', count(*) from public.recurring_rules
union all select 'portfolio_holdings', count(*) from public.portfolio_holdings
union all select 'portfolio_activities', count(*) from public.portfolio_activities
union all select 'reconciliation_logs', count(*) from public.reconciliation_logs
union all select 'monthly_closings', count(*) from public.monthly_closings;

select hm.household_id, hm.role, hm.display_name, u.email, h.ledger_epoch
from public.household_members hm
join auth.users u on u.id = hm.user_id
join public.households h on h.id = hm.household_id
order by hm.role desc;

-- OPTIONAL: Uncomment ONLY if you want to clear household role mappings and
-- re-bind Vian (Android APK) and Shella (Web PWA) from scratch too.
-- delete from public.household_invites;
-- delete from public.household_members;
-- delete from public.households;
