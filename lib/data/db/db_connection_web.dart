import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:flutter/foundation.dart';

QueryExecutor openNaivesConnection({
  String? dbPathOverride,
  int targetSchemaVersion = 4,
}) {
  final name = (dbPathOverride == null || dbPathOverride == ':memory:')
      ? 'naives_accountant_v4'
      : dbPathOverride.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
  return _openWasm(databaseName: name);
}

QueryExecutor openNaivesInMemoryConnection() {
  return _openWasm(databaseName: 'naives_accountant_mem');
}

QueryExecutor _openWasm({required String databaseName}) {
  return DatabaseConnection.delayed(
    Future(() async {
      final result = await WasmDatabase.open(
        databaseName: databaseName,
        sqlite3Uri: Uri.parse('sqlite3.wasm'),
        driftWorkerUri: Uri.parse('drift_worker.js'),
      );
      if (result.missingFeatures.isNotEmpty) {
        debugPrint(
          'Drift Web using ${result.chosenImplementation} '
          '(missing features: ${result.missingFeatures})',
        );
      }
      return result.resolvedExecutor;
    }),
  );
}
