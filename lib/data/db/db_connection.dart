import 'package:drift/drift.dart';

import 'db_connection_stub.dart'
    if (dart.library.io) 'db_connection_native.dart'
    if (dart.library.js_interop) 'db_connection_web.dart' as impl;

/// Opens the persistent Drift SQLite executor for the current platform:
/// - Android / iOS / desktop (`dart.library.io`): `NativeDatabase`
/// - Web / iPhone 16 Safari PWA (`dart.library.js_interop`): `WasmDatabase` (OPFS/IndexedDB)
QueryExecutor openNaivesConnection({
  String? dbPathOverride,
  int targetSchemaVersion = 4,
}) =>
    impl.openNaivesConnection(
      dbPathOverride: dbPathOverride,
      targetSchemaVersion: targetSchemaVersion,
    );

/// Opens an isolated in-memory Drift executor (for unit/widget tests).
QueryExecutor openNaivesInMemoryConnection() =>
    impl.openNaivesInMemoryConnection();
