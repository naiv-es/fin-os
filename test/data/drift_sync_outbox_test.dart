import 'dart:convert';
import 'dart:io';

import 'package:fin_os/data/db/naives_drift_database.dart';
import 'package:fin_os/data/naives_backup_crypto.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/uuid_v7.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite3_raw;

void main() {
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
  );

  group('Sub-Phase 4A — UUIDv7 Generator', () {
    test('generates valid, unique, monotonically ordered UUIDv7 values within same ms', () {
      const fixedMs = 1766379600000;
      final ids = List<String>.generate(
        1000,
        (_) => UuidV7.generate(timestampMs: fixedMs),
      );
      expect(ids.toSet().length, 1000);
      for (var i = 0; i < ids.length; i++) {
        expect(UuidV7.isValid(ids[i]), isTrue, reason: ids[i]);
        expect(UuidV7.extractTimestampMs(ids[i]), fixedMs);
        if (i > 0) {
          expect(
            ids[i].compareTo(ids[i - 1]),
            greaterThan(0),
            reason: 'UUIDv7 must sort strictly ascending inside same ms',
          );
        }
      }
      expect(UuidV7.isValid('tx_123456'), isFalse);
      expect(UuidV7.extractTimestampMs('not-a-uuid'), isNull);
    });
  });

  group('Sub-Phase 4A — Drift v4 Architecture & v3 -> v4 Migration', () {
    test('lib/data/ has ZERO package:sqflite/ imports', () {
      final dataDir = Directory('lib/data');
      expect(dataDir.existsSync(), isTrue);
      final dartFiles = dataDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      for (final file in dartFiles) {
        final content = file.readAsStringSync();
        expect(
          content.contains('package:sqflite/'),
          isFalse,
          reason: '${file.path} must not import package:sqflite/',
        );
      }
    });

    test('v3 -> v4 migration creates pre_v4 backup, preserves rows, adds sync cols & pending_ops', () async {
      final tmpDir = await Directory.systemTemp.createTemp('naives_v3_to_v4_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final dbPath = p.join(tmpDir.path, 'fin_os_v1.db');
      final raw = sqlite3_raw.sqlite3.open(dbPath);
      raw.execute('''
        CREATE TABLE app_settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
        CREATE TABLE accounts (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          institution TEXT NOT NULL,
          account_type TEXT NOT NULL,
          currency TEXT NOT NULL DEFAULT 'IDR',
          opening_balance_idr INTEGER NOT NULL DEFAULT 0,
          opening_balance_date TEXT NOT NULL DEFAULT '2026-12-01',
          credit_limit_idr INTEGER DEFAULT NULL,
          statement_day INTEGER DEFAULT NULL,
          due_day INTEGER DEFAULT NULL,
          default_funding_account_id TEXT DEFAULT NULL,
          owner_scope TEXT NOT NULL DEFAULT 'personal',
          last_reconciled_at TEXT DEFAULT NULL,
          last_reconciled_balance_idr INTEGER DEFAULT NULL,
          is_archived INTEGER NOT NULL DEFAULT 0,
          sort_order INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
        CREATE TABLE categories (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          emoticon TEXT NOT NULL,
          category_group TEXT NOT NULL,
          monthly_budget_idr INTEGER DEFAULT NULL,
          regex_pattern TEXT DEFAULT NULL,
          is_core_living INTEGER NOT NULL DEFAULT 1,
          sort_order INTEGER NOT NULL DEFAULT 0,
          is_archived INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE cicilan_plans (
          id TEXT PRIMARY KEY,
          cc_account_id TEXT NOT NULL,
          title TEXT NOT NULL,
          category_id TEXT NOT NULL,
          principal_idr INTEGER NOT NULL,
          total_months INTEGER NOT NULL,
          paid_months INTEGER NOT NULL DEFAULT 0,
          monthly_idr INTEGER NOT NULL,
          remainder_idr INTEGER NOT NULL DEFAULT 0,
          admin_fee_idr INTEGER NOT NULL DEFAULT 0,
          start_date TEXT NOT NULL,
          next_due_date TEXT NOT NULL,
          is_paid_off INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
        CREATE TABLE transactions (
          id TEXT PRIMARY KEY,
          tx_date TEXT NOT NULL,
          tx_type TEXT NOT NULL,
          account_id TEXT NOT NULL,
          to_account_id TEXT DEFAULT NULL,
          amount_idr INTEGER NOT NULL,
          fee_idr INTEGER NOT NULL DEFAULT 0,
          category_id TEXT NOT NULL,
          merchant TEXT NOT NULL,
          note TEXT DEFAULT '',
          ref_no TEXT DEFAULT NULL,
          source TEXT NOT NULL DEFAULT 'manual',
          source_hash TEXT DEFAULT NULL UNIQUE,
          linked_cicilan_id TEXT DEFAULT NULL,
          installment_no INTEGER DEFAULT NULL,
          owner_scope TEXT NOT NULL DEFAULT 'personal',
          is_untraced INTEGER NOT NULL DEFAULT 0,
          is_reconciled INTEGER NOT NULL DEFAULT 0,
          is_locked INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
        CREATE TABLE transaction_splits (
          id TEXT PRIMARY KEY,
          transaction_id TEXT NOT NULL,
          account_id TEXT NOT NULL,
          amount_idr INTEGER NOT NULL
        );
        CREATE TABLE recurring_rules (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          tx_type TEXT NOT NULL,
          account_id TEXT NOT NULL,
          to_account_id TEXT DEFAULT NULL,
          amount_idr INTEGER NOT NULL,
          category_id TEXT NOT NULL,
          day_of_month INTEGER NOT NULL,
          owner_scope TEXT NOT NULL DEFAULT 'personal',
          last_posted_ym TEXT DEFAULT NULL,
          is_active INTEGER NOT NULL DEFAULT 1
        );
        CREATE TABLE portfolio_holdings (
          id TEXT PRIMARY KEY,
          symbol TEXT NOT NULL,
          name TEXT NOT NULL,
          asset_class TEXT NOT NULL,
          broker TEXT NOT NULL,
          currency TEXT NOT NULL,
          quantity REAL NOT NULL,
          avg_cost_native REAL NOT NULL,
          current_price_native REAL NOT NULL,
          trade_fx_rate INTEGER NOT NULL DEFAULT 1,
          updated_at TEXT NOT NULL
        );
        CREATE TABLE portfolio_activities (
          id TEXT PRIMARY KEY,
          holding_id TEXT NOT NULL,
          activity_date TEXT NOT NULL,
          activity_type TEXT NOT NULL,
          quantity REAL NOT NULL DEFAULT 0,
          unit_price_native REAL NOT NULL DEFAULT 0,
          fee_native REAL NOT NULL DEFAULT 0,
          fx_rate INTEGER NOT NULL DEFAULT 1,
          note TEXT DEFAULT '',
          created_at TEXT NOT NULL
        );
        CREATE TABLE pending_captures (
          id TEXT PRIMARY KEY,
          captured_at TEXT NOT NULL,
          source_package TEXT NOT NULL,
          raw_title TEXT NOT NULL,
          raw_body TEXT NOT NULL,
          parsed_date TEXT NOT NULL,
          parsed_amount_idr INTEGER NOT NULL,
          parsed_merchant TEXT NOT NULL,
          suggested_account_id TEXT DEFAULT NULL,
          suggested_category_id TEXT DEFAULT NULL,
          extracted_ref_no TEXT DEFAULT NULL,
          dedupe_key TEXT NOT NULL UNIQUE,
          status TEXT NOT NULL DEFAULT 'pending'
        );
        CREATE TABLE reconciliation_logs (
          id TEXT PRIMARY KEY,
          account_id TEXT NOT NULL,
          checked_at TEXT NOT NULL,
          book_balance_idr INTEGER NOT NULL,
          actual_balance_idr INTEGER NOT NULL,
          drift_idr INTEGER NOT NULL,
          adjustment_tx_id TEXT DEFAULT NULL,
          note TEXT DEFAULT ''
        );
        CREATE TABLE monthly_closings (
          period_ym TEXT PRIMARY KEY,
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
          savings_rate_bps INTEGER NOT NULL,
          tracing_accuracy_bps INTEGER NOT NULL,
          runway_months_x10 INTEGER NOT NULL,
          grade TEXT NOT NULL,
          is_locked INTEGER NOT NULL DEFAULT 1
        );
      ''');
      raw.execute(
        "INSERT INTO app_settings VALUES ('usd_idr', '16150', '2026-12-01T00:00:00+07:00')",
      );
      raw.execute(
        "INSERT INTO accounts VALUES ('krom', 'Krom Utama', 'Krom', 'bank', 'IDR', 10000000, '2026-12-01', NULL, NULL, NULL, NULL, 'personal', NULL, NULL, 0, 1, '2026-12-01T00:00:00+07:00', '2026-12-01T00:00:00+07:00')",
      );
      raw.execute(
        "INSERT INTO categories VALUES ('coffee', 'Coffee', '☕', 'expense', 500000, NULL, 1, 1, 0)",
      );
      raw.execute(
        "INSERT INTO transactions VALUES ('t_v3', '2026-12-10', 'expense', 'krom', NULL, 32000, 0, 'coffee', 'Fore Coffee', '', NULL, 'manual', NULL, NULL, NULL, 'personal', 0, 0, 0, '2026-12-10T09:00:00+07:00', '2026-12-10T09:00:00+07:00')",
      );
      raw.execute(
        "INSERT INTO portfolio_holdings VALUES ('bbca', 'BBCA.JK', 'BCA', 'IDX Stocks', 'Stockbit', 'IDR', 100, 9500, 10200, 1, '2026-12-10T09:00:00+07:00')",
      );
      raw.execute('PRAGMA user_version = 3');
      raw.close();

      final repo = NaivesRepository(dbPathOverride: dbPath, clock: fixedClock);
      await repo.init();

      final backupFiles = tmpDir
          .listSync()
          .whereType<File>()
          .where((f) => p.basename(f.path).contains('.pre_v4_backup_'))
          .toList();
      expect(backupFiles.length, 1);

      final verRows = await repo.rawQuery('PRAGMA user_version');
      expect((verRows.first.values.first as num).toInt(), 4);

      final pendingTable = await repo.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'pending_ops'",
      );
      expect(pendingTable, isNotEmpty);

      final snap = (await repo.loadSnapshot())!;
      expect(snap.settings.usdIdr, 16150);
      expect(snap.accounts.length, 1);
      expect(snap.transactions.length, 1);
      expect(snap.holdings.length, 1);

      final tx = snap.transactions.first;
      expect(tx.id, 't_v3');
      expect(tx.visibility, RecordVisibility.shared);
      expect(tx.updatedAtMs, greaterThan(0));
      expect(tx.deletedAtMs, isNull);

      // Every syncable table must have all 5 sync metadata columns.
      for (final table in NaivesDriftDatabase.syncableTables) {
        final cols = (await repo.rawQuery('PRAGMA table_info($table)'))
            .map((r) => r['name'] as String)
            .toSet();
        expect(
          cols.containsAll([
            'household_id',
            'owner_user_id',
            'visibility',
            'updated_at_ms',
            'deleted_at_ms',
          ]),
          isTrue,
          reason: '$table missing required v4 sync columns',
        );
      }

      await repo.close();
    });
  });

  group('Sub-Phase 4A — Offline Local-Only CRUD, Tombstones & pending_ops FIFO Outbox', () {
    late NaivesRepository repo;

    setUp(() async {
      repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      await repo.loadOrSeed(includeDemoData: true);
    });

    tearDown(() async {
      await repo.close();
    });

    test('Unsigned-in local-only CRUD enqueues FIFO pending_ops & supports soft-delete Undo', () async {
      // Initial seed must NOT pollute pending_ops.
      expect(await repo.countPendingOps(), 0);
      expect(repo.householdId, isNull);
      expect(repo.ownerUserId, isNull);

      final nowTs = fixedClock.nowIsoTimestamp();
      final txId = UuidV7.generate();
      final sp1Id = UuidV7.generate();
      final sp2Id = UuidV7.generate();

      // 1. Insert private split-tender tx
      final tx = LedgerTransaction(
        id: txId,
        txDate: '2026-12-22',
        txType: TxType.expense,
        accountId: 'gopay',
        amountIdr: 50000,
        categoryId: 'coffee',
        merchant: 'Tuku Private Gift',
        createdAt: nowTs,
        updatedAt: nowTs,
        visibility: RecordVisibility.private,
        householdId: 'hh_demo',
        ownerUserId: 'usr_a',
        splits: [
          TransactionSplit(
            id: sp1Id,
            transactionId: txId,
            accountId: 'gopay',
            amountIdr: 30000,
            visibility: RecordVisibility.private,
          ),
          TransactionSplit(
            id: sp2Id,
            transactionId: txId,
            accountId: 'cash',
            amountIdr: 20000,
            visibility: RecordVisibility.private,
          ),
        ],
      );
      await repo.upsertTransaction(tx);

      // Verify visibility & sync identity round-trip
      final afterInsert = (await repo.loadSnapshot())!;
      final savedTx = afterInsert.transactions.firstWhere((t) => t.id == txId);
      expect(savedTx.visibility, RecordVisibility.private);
      expect(savedTx.householdId, 'hh_demo');
      expect(savedTx.ownerUserId, 'usr_a');
      expect(savedTx.updatedAtMs, greaterThan(0));
      expect(savedTx.splits.length, 2);

      // Verify backup crypto preserves v4 sync metadata
      final enc = await NaivesBackupCrypto.encryptSnapshot(afterInsert, 'Pass123!');
      final dec = await NaivesBackupCrypto.decryptSnapshot(enc, 'Pass123!');
      final decTx = dec.transactions.firstWhere((t) => t.id == txId);
      expect(decTx.visibility, RecordVisibility.private);
      expect(decTx.householdId, 'hh_demo');
      expect(decTx.ownerUserId, 'usr_a');

      // 2. Soft-delete creates tombstone in DB, hides from loadSnapshot, queues delete op
      await repo.deleteTransaction(txId);
      final afterDel = (await repo.loadSnapshot())!;
      expect(afterDel.transactions.any((t) => t.id == txId), isFalse);

      final rawRow = await repo.rawQuery(
        'SELECT deleted_at_ms FROM transactions WHERE id = ?',
        [txId],
      );
      expect(rawRow.length, 1);
      expect(rawRow.first['deleted_at_ms'], isNotNull);

      // 3. 5-second Undo resurrects row & clears deleted_at_ms
      await repo.upsertTransaction(savedTx);
      final afterUndo = (await repo.loadSnapshot())!;
      final resurrected = afterUndo.transactions.firstWhere((t) => t.id == txId);
      expect(resurrected.deletedAtMs, isNull);
      expect(resurrected.updatedAtMs, greaterThan(savedTx.updatedAtMs));

      // Verify FIFO pending_ops order (tx upsert -> tx delete -> 2 split tombstones -> tx upsert)
      final ops = await repo.loadPendingOps();
      expect(ops.length, 5);
      final txOps = ops.where((o) => o.entityTable == 'transactions').toList();
      final splitDeleteOps = ops
          .where((o) =>
              o.entityTable == 'transaction_splits' &&
              o.opType == PendingOpType.delete)
          .toList();
      expect(txOps.length, 3);
      expect(splitDeleteOps.length, 2);
      expect(txOps.map((o) => o.opType).toList(), [
        PendingOpType.upsert,
        PendingOpType.delete,
        PendingOpType.upsert,
      ]);
      for (final op in txOps) {
        expect(UuidV7.isValid(op.opId), isTrue);
        expect(op.entityId, txId);
      }
      expect(txOps[0].createdAtMs, lessThanOrEqualTo(txOps[1].createdAtMs));
      expect(txOps[1].createdAtMs, lessThanOrEqualTo(txOps[2].createdAtMs));
      final payload0 = jsonDecode(txOps[0].payloadJson) as Map<String, dynamic>;
      expect((payload0['splits'] as List).length, 2);

      // 4. Outbox lifecycle transitions
      await repo.markPendingOpStatus(ops[0].opId, PendingOpStatus.inFlight);
      await repo.markPendingOpStatus(
        ops[0].opId,
        PendingOpStatus.failed,
        lastError: 'offline',
        incrementRetry: true,
      );
      final afterFail = (await repo.loadPendingOps(status: PendingOpStatus.failed));
      expect(afterFail.length, 1);
      expect(afterFail.first.retryCount, 1);
      expect(afterFail.first.lastError, 'offline');

      await repo.markPendingOpStatus(ops[0].opId, PendingOpStatus.synced);
      await repo.deleteSyncedOps();
      expect(await repo.loadPendingOps(), hasLength(4));
    });

    test('Atomic cicilan post & undo enqueues matching UUIDv7 transaction and plan ops', () async {
      final posted = (await repo.postCicilanInstallment(cicilanId: 'c1'))!;
      expect(UuidV7.isValid(posted.id), isTrue);
      await repo.undoCicilanInstallment('c1');

      final ops = await repo.loadPendingOps();
      expect(ops.map((o) => '${o.entityTable}:${o.opType.dbValue}').toList(), [
        'transactions:upsert',
        'cicilan_plans:upsert',
        'transactions:delete',
        'cicilan_plans:upsert',
      ]);
    });
  });
}
