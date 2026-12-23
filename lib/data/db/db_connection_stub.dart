import 'package:drift/drift.dart';

QueryExecutor openNaivesConnection({
  String? dbPathOverride,
  int targetSchemaVersion = 4,
}) {
  throw UnsupportedError(
    'No Drift database executor implementation available for this platform.',
  );
}

QueryExecutor openNaivesInMemoryConnection() {
  throw UnsupportedError(
    'No in-memory Drift executor implementation available for this platform.',
  );
}
