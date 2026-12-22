-- ============================================================================
-- Naives Accountant — SQLite v3 Production Schema (Local-First Flutter APK)
-- All IDR amounts stored as exact INTEGER (zero floating-point drift).
-- All USD amounts stored as exact INTEGER cents (usd_cents) + trade_fx_rate.
-- All dates stored as ISO-8601 strings (YYYY-MM-DD / YYYY-MM-DDTHH:MM:SS+07:00).
-- ============================================================================

PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;

-- 1. Metadata & Settings (Key-Value for USD/IDR FX, FIRE Target, Theme, HyperOS check)
CREATE TABLE IF NOT EXISTS app_settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

-- 2. Accounts (Banks, E-Wallets, Cash, Credit Cards, Flip Clearing, RDN/RDL, Fixed Assets)
CREATE TABLE IF NOT EXISTS accounts (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  institution TEXT NOT NULL,
  account_type TEXT NOT NULL CHECK (
    account_type IN ('bank', 'ewallet', 'cash', 'cc', 'clearing', 'rdn', 'fixed_asset', 'loan')
  ),
  currency TEXT NOT NULL DEFAULT 'IDR' CHECK (currency IN ('IDR', 'USD')),
  opening_balance_idr INTEGER NOT NULL DEFAULT 0,
  opening_balance_date TEXT NOT NULL DEFAULT '2026-12-01', -- Transactions strictly before this date do NOT mutate current balance
  credit_limit_idr INTEGER DEFAULT NULL,
  statement_day INTEGER DEFAULT NULL CHECK (statement_day IS NULL OR (statement_day BETWEEN 1 AND 31)),
  due_day INTEGER DEFAULT NULL CHECK (due_day IS NULL OR (due_day BETWEEN 1 AND 31)),
  default_funding_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL,
  owner_scope TEXT NOT NULL DEFAULT 'personal' CHECK (owner_scope IN ('personal', 'household', 'family_support')),
  last_reconciled_at TEXT DEFAULT NULL,
  last_reconciled_balance_idr INTEGER DEFAULT NULL,
  is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

-- 3. Categories & Auto-Categorization Rules
CREATE TABLE IF NOT EXISTS categories (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  emoticon TEXT NOT NULL,
  category_group TEXT NOT NULL CHECK (category_group IN ('expense', 'income', 'transfer', 'fee', 'reconciliation')),
  monthly_budget_idr INTEGER DEFAULT NULL,
  regex_pattern TEXT DEFAULT NULL,
  is_core_living INTEGER NOT NULL DEFAULT 1 CHECK (is_core_living IN (0, 1)), -- 0 for family_support/spouse transfers
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1))
);

-- 4. Installment Plans (Cicilan 0% / Fixed Monthly)
CREATE TABLE IF NOT EXISTS cicilan_plans (
  id TEXT PRIMARY KEY,
  cc_account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
  title TEXT NOT NULL,
  category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
  principal_idr INTEGER NOT NULL CHECK (principal_idr > 0),
  total_months INTEGER NOT NULL CHECK (total_months > 0),
  paid_months INTEGER NOT NULL DEFAULT 0 CHECK (paid_months >= 0),
  monthly_idr INTEGER NOT NULL CHECK (monthly_idr > 0),
  remainder_idr INTEGER NOT NULL DEFAULT 0, -- Absorbs rounding remainder on final installment
  admin_fee_idr INTEGER NOT NULL DEFAULT 0,
  start_date TEXT NOT NULL,
  next_due_date TEXT NOT NULL,
  is_paid_off INTEGER NOT NULL DEFAULT 0 CHECK (is_paid_off IN (0, 1)),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

-- 5. Ledger Transactions (Balanced Two-Leg Postings + Atomic Cicilan Link + Dedupe Hash)
CREATE TABLE IF NOT EXISTS transactions (
  id TEXT PRIMARY KEY,
  tx_date TEXT NOT NULL, -- Strict ISO YYYY-MM-DD (Asia/Jakarta WIB)
  tx_type TEXT NOT NULL CHECK (
    tx_type IN (
      'expense', 'income', 'transfer', 'cc_payment',
      'investment_funding', 'rdn_withdrawal', 'dividend',
      'p2p_yield', 'installment_bill', 'reconciliation_adj'
    )
  ),
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
  to_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
  amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
  fee_idr INTEGER NOT NULL DEFAULT 0 CHECK (fee_idr >= 0),
  category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
  merchant TEXT NOT NULL,
  note TEXT DEFAULT '',
  ref_no TEXT DEFAULT NULL,
  source TEXT NOT NULL DEFAULT 'manual' CHECK (
    source IN ('manual', 'ocr', 'csv', 'notification', 'cicilan', 'recurring', 'reconciliation')
  ),
  source_hash TEXT DEFAULT NULL UNIQUE, -- Deterministic SHA-256 dedupe key (NULL allowed for manual non-imported)
  linked_cicilan_id TEXT DEFAULT NULL REFERENCES cicilan_plans(id) ON DELETE SET NULL,
  installment_no INTEGER DEFAULT NULL,
  owner_scope TEXT NOT NULL DEFAULT 'personal' CHECK (owner_scope IN ('personal', 'household', 'family_support')),
  is_untraced INTEGER NOT NULL DEFAULT 0 CHECK (is_untraced IN (0, 1)), -- Feeds Tracing Accuracy %
  is_reconciled INTEGER NOT NULL DEFAULT 0 CHECK (is_reconciled IN (0, 1)),
  is_locked INTEGER NOT NULL DEFAULT 0 CHECK (is_locked IN (0, 1)), -- Locked after Monthly Close
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_tx_date ON transactions(tx_date DESC);
CREATE INDEX IF NOT EXISTS idx_tx_account ON transactions(account_id, tx_date);
CREATE INDEX IF NOT EXISTS idx_tx_to_account ON transactions(to_account_id, tx_date);
CREATE INDEX IF NOT EXISTS idx_tx_cicilan ON transactions(linked_cicilan_id, installment_no);
CREATE INDEX IF NOT EXISTS idx_tx_ref ON transactions(ref_no);

-- 6. Split-Tender Funding Legs (e.g., Google Play Balance Rp 3.330 + ShopeePay Rp 339.660)
CREATE TABLE IF NOT EXISTS transaction_splits (
  id TEXT PRIMARY KEY,
  transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
  amount_idr INTEGER NOT NULL CHECK (amount_idr > 0)
);
CREATE INDEX IF NOT EXISTS idx_splits_tx ON transaction_splits(transaction_id);

-- 7. Recurring Bills & Templates (IndiHome Own/Parents, Telkomsel, Google AI Pro, Fit Hub)
CREATE TABLE IF NOT EXISTS recurring_rules (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  tx_type TEXT NOT NULL CHECK (tx_type IN ('expense', 'income', 'transfer')),
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
  to_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
  amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
  category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
  day_of_month INTEGER NOT NULL CHECK (day_of_month BETWEEN 1 AND 31),
  owner_scope TEXT NOT NULL DEFAULT 'personal' CHECK (owner_scope IN ('personal', 'household', 'family_support')),
  last_posted_ym TEXT DEFAULT NULL, -- YYYY-MM
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1))
);

-- 8. Portfolio Holdings (Frozen Trade-Date FX Cost Basis for True Market vs FX P&L)
CREATE TABLE IF NOT EXISTS portfolio_holdings (
  id TEXT PRIMARY KEY,
  symbol TEXT NOT NULL,
  name TEXT NOT NULL,
  asset_class TEXT NOT NULL CHECK (
    asset_class IN ('IDX Stocks', 'US / Global', 'Reksadana & SBN', 'Crypto', 'P2P Lending', 'Gold')
  ),
  broker TEXT NOT NULL,
  currency TEXT NOT NULL CHECK (currency IN ('IDR', 'USD')),
  quantity REAL NOT NULL CHECK (quantity >= 0),
  avg_cost_native REAL NOT NULL CHECK (avg_cost_native >= 0),
  current_price_native REAL NOT NULL CHECK (current_price_native >= 0),
  trade_fx_rate INTEGER NOT NULL DEFAULT 1, -- Frozen IDR/USD rate at weighted purchase time (1 for IDR)
  updated_at TEXT NOT NULL
);

-- 9. Portfolio Activities (BUY, SELL, DIVIDEND, FEE, TAX)
CREATE TABLE IF NOT EXISTS portfolio_activities (
  id TEXT PRIMARY KEY,
  holding_id TEXT NOT NULL REFERENCES portfolio_holdings(id) ON DELETE CASCADE,
  activity_date TEXT NOT NULL,
  activity_type TEXT NOT NULL CHECK (activity_type IN ('BUY', 'SELL', 'DIVIDEND', 'FEE', 'TAX')),
  quantity REAL NOT NULL DEFAULT 0,
  unit_price_native REAL NOT NULL DEFAULT 0,
  fee_native REAL NOT NULL DEFAULT 0,
  fx_rate INTEGER NOT NULL DEFAULT 1,
  note TEXT DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_port_act_holding ON portfolio_activities(holding_id, activity_date DESC);

-- 10. Pending Captures Queue (Opt-In NotificationListener + OCR Drafts — Never Auto-Posts)
CREATE TABLE IF NOT EXISTS pending_captures (
  id TEXT PRIMARY KEY,
  captured_at TEXT NOT NULL,
  source_package TEXT NOT NULL, -- e.g. id.co.bri.brimo, com.bca.mybca.omni.android, id.krom.android
  raw_title TEXT NOT NULL,
  raw_body TEXT NOT NULL,
  parsed_date TEXT NOT NULL,
  parsed_amount_idr INTEGER NOT NULL,
  parsed_merchant TEXT NOT NULL,
  suggested_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL,
  suggested_category_id TEXT DEFAULT NULL REFERENCES categories(id) ON DELETE SET NULL,
  extracted_ref_no TEXT DEFAULT NULL,
  dedupe_key TEXT NOT NULL UNIQUE, -- Merges BRImo QRIS + KK BRI twin alerts via (last6(ref), amt, date)
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'dismissed'))
);

-- 11. Balance Reconciliation Checkpoints (Audit Trail of Every Bank Checkpoint)
CREATE TABLE IF NOT EXISTS reconciliation_logs (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  checked_at TEXT NOT NULL,
  book_balance_idr INTEGER NOT NULL,
  actual_balance_idr INTEGER NOT NULL,
  drift_idr INTEGER NOT NULL, -- actual - book
  adjustment_tx_id TEXT DEFAULT NULL REFERENCES transactions(id) ON DELETE SET NULL,
  note TEXT DEFAULT ''
);

-- 12. Immutable Monthly Closings & Evaluation Scorecards (Also Feeds Net Worth Sparkline & SPT Export)
CREATE TABLE IF NOT EXISTS monthly_closings (
  period_ym TEXT PRIMARY KEY, -- YYYY-MM
  closed_at TEXT NOT NULL,
  closing_usd_idr INTEGER NOT NULL,
  liquid_cash_idr INTEGER NOT NULL,
  short_term_debt_idr INTEGER NOT NULL,
  portfolio_idr INTEGER NOT NULL,
  investable_net_worth_idr INTEGER NOT NULL,
  fixed_assets_idr INTEGER NOT NULL DEFAULT 0,
  income_idr INTEGER NOT NULL,
  core_expense_idr INTEGER NOT NULL,
  family_support_idr INTEGER NOT NULL DEFAULT 0,
  invested_idr INTEGER NOT NULL,
  untraced_drift_idr INTEGER NOT NULL DEFAULT 0,
  savings_rate_bps INTEGER NOT NULL, -- Basis points (e.g. 5420 = 54.20%)
  tracing_accuracy_bps INTEGER NOT NULL, -- Basis points (e.g. 9940 = 99.40%)
  runway_months_x10 INTEGER NOT NULL, -- Tenths of months (e.g. 64 = 6.4 months)
  grade TEXT NOT NULL CHECK (grade IN ('A', 'B', 'C', 'D')),
  is_locked INTEGER NOT NULL DEFAULT 1 CHECK (is_locked IN (0, 1))
);
