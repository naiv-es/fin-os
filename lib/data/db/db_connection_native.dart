import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

const String _defaultDbFileName = 'fin_os_v1.db';

QueryExecutor openNaivesInMemoryConnection() {
  return NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA foreign_keys = ON');
    },
  );
}

QueryExecutor openNaivesConnection({
  String? dbPathOverride,
  int targetSchemaVersion = 4,
}) {
  if (dbPathOverride == ':memory:') {
    return openNaivesInMemoryConnection();
  }

  return LazyDatabase(() async {
    final dbPath = dbPathOverride ?? await _resolveNativeDbPath();
    final dbFile = File(dbPath);
    if (!await dbFile.parent.exists()) {
      await dbFile.parent.create(recursive: true);
    }

    await _snapshotBeforeUpgradeIfNeeded(
      dbPath: dbPath,
      targetSchemaVersion: targetSchemaVersion,
    );

    void configureNative(Database rawDb) {
      rawDb.execute('PRAGMA foreign_keys = ON');
      rawDb.execute('PRAGMA journal_mode = WAL');
    }

    // Use synchronous NativeDatabase when tests pass an explicit path so
    // temp-dir cleanup and teardown never race a background isolate.
    if (dbPathOverride != null) {
      return NativeDatabase(dbFile, setup: configureNative);
    }
    return NativeDatabase.createInBackground(dbFile, setup: configureNative);
  });
}

Future<String> _resolveNativeDbPath() async {
  final appDocs = await getApplicationDocumentsDirectory();
  if (Platform.isAndroid) {
    // Preserve exact v3.0.0 sqflite location (`<app_data>/databases/fin_os_v1.db`)
    // so existing Xiaomi 15T installs migrate seamlessly in place.
    try {
      final databasesDir = Directory(p.join(appDocs.parent.path, 'databases'));
      if (!await databasesDir.exists()) {
        await databasesDir.create(recursive: true);
      }
      return p.join(databasesDir.path, _defaultDbFileName);
    } catch (_) {
      return p.join(appDocs.path, _defaultDbFileName);
    }
  }
  return p.join(appDocs.path, _defaultDbFileName);
}

/// Copies the existing SQLite file to `<path>.pre_v{3|4}_backup_<ts>.db`
/// whenever `PRAGMA user_version` is positive and older than [targetSchemaVersion].
Future<String?> _snapshotBeforeUpgradeIfNeeded({
  required String dbPath,
  required int targetSchemaVersion,
}) async {
  final file = File(dbPath);
  if (!await file.exists()) return null;

  var existingVersion = 0;
  var hasV5FixedAssets = false;
  Database? probe;
  try {
    probe = sqlite3.open(dbPath, mode: OpenMode.readOnly);
    final rows = probe.select('PRAGMA user_version');
    if (rows.isNotEmpty) {
      existingVersion = (rows.first.columnAt(0) as num?)?.toInt() ?? 0;
    }
    if (existingVersion == 4) {
      final tblRows = probe.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'fixed_assets'",
      );
      hasV5FixedAssets = tblRows.isNotEmpty;
    }
  } catch (_) {
    existingVersion = 0;
  } finally {
    probe?.close();
  }

  if (existingVersion > 0 && existingVersion < targetSchemaVersion) {
    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final tag = existingVersion < 3 ? 'pre_v3_backup' : 'pre_v4_backup';
    final backupPath = '$dbPath.${tag}_$ts.db';
    await file.copy(backupPath);
    return backupPath;
  }
  if (existingVersion == 4 && !hasV5FixedAssets) {
    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final backupPath = '$dbPath.pre_v5_backup_$ts.db';
    await file.copy(backupPath);
    return backupPath;
  }
  return null;
}
