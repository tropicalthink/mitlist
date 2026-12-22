import 'package:drift/drift.dart';

/// Only a browser opens the database this way.
QueryExecutor openWebDatabase(String name) =>
    throw UnsupportedError('openWebDatabase is for the web');
