import 'dart:io' show Platform;

import 'package:drift/drift.dart';
import 'package:flutter/widgets.dart';

/// Multiplies a test's time budgets on a build machine, which is slower and
/// shared: there they catch what got many times slower. What is counted
/// (builds, statements, rows) holds the same everywhere.
final int slowMachine = Platform.environment['CI'] == 'true' ? 5 : 1;

/// Counts every widget rebuild while [start]ed, by widget type. Reads
/// Flutter's debug hook, so it works in widget tests (debug mode) only.
class BuildCounter {
  final Map<String, int> byType = {};
  int total = 0;

  void start() {
    byType.clear();
    total = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      total++;
      final type = element.widget.runtimeType.toString();
      byType[type] = (byType[type] ?? 0) + 1;
    };
  }

  void stop() => debugOnRebuildDirtyWidget = null;

  int of(String type) => byType[type] ?? 0;

  /// The [n] most rebuilt widget types, for a report line.
  String top([int n = 8]) {
    final entries = byType.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(n).map((e) => '${e.key}=${e.value}').join(' ');
  }
}

/// The selects [counter] saw whose plan scans a whole table (no index),
/// each with its plan. Plan shape does not depend on the rows present.
Future<List<String>> explainScans(
    QueryExecutor executor, QueryCounter counter) async {
  final out = <String>[];
  for (final entry in counter.selectsSeen.entries.toList()) {
    final rows = await executor.runSelect(
        'EXPLAIN QUERY PLAN ${entry.key}', entry.value);
    final plan = rows.map((r) => r['detail']).join(' | ');
    if (RegExp(r'\bSCAN\b').hasMatch(plan) && !plan.contains('USING')) {
      out.add('${entry.key.replaceAll(RegExp(r'\s+'), ' ')}\n    => $plan');
    }
  }
  return out;
}

/// Counts the statements a Drift database runs, by kind.
class QueryCounter extends QueryInterceptor {
  final List<String> statements = [];

  /// Rows the selects returned since [reset].
  int rowsRead = 0;

  /// Microseconds spent in statements since [reset], each statement's time
  /// added to its first 90 characters.
  final Map<String, int> micros = {};

  Future<T> _timed<T>(String statement, Future<T> Function() run) async {
    final watch = Stopwatch()..start();
    final result = await run();
    final key = statement.replaceAll(RegExp(r'\s+'), ' ').trim();
    final short = key.length > 90 ? key.substring(0, 90) : key;
    micros[short] = (micros[short] ?? 0) + watch.elapsedMicroseconds;
    return result;
  }

  /// The statements that took longest in total.
  String slowest([int n = 6]) {
    final entries = micros.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(n).map((e) => '  ${e.value} us  ${e.key}').join('\n');
  }

  /// Every select with its arguments, kept across [reset] for [explainScans].
  final Map<String, List<Object?>> selectsSeen = {};

  void reset() {
    statements.clear();
    micros.clear();
    rowsRead = 0;
  }

  int get selects => statements
      .where((s) => s.trimLeft().toUpperCase().startsWith('SELECT'))
      .length;
  int get writes => statements.length - selects;

  @override
  Future<List<Map<String, Object?>>> runSelect(
      QueryExecutor executor, String statement, List<Object?> args) {
    statements.add(statement);
    if (!statement.startsWith('EXPLAIN')) selectsSeen[statement] = args;
    return _timed(statement, () async {
      final rows = await super.runSelect(executor, statement, args);
      rowsRead += rows.length;
      return rows;
    });
  }

  @override
  Future<int> runInsert(
      QueryExecutor executor, String statement, List<Object?> args) {
    statements.add(statement);
    return _timed(statement, () => super.runInsert(executor, statement, args));
  }

  @override
  Future<int> runUpdate(
      QueryExecutor executor, String statement, List<Object?> args) {
    statements.add(statement);
    return _timed(statement, () => super.runUpdate(executor, statement, args));
  }

  @override
  Future<int> runDelete(
      QueryExecutor executor, String statement, List<Object?> args) {
    statements.add(statement);
    return _timed(statement, () => super.runDelete(executor, statement, args));
  }

  @override
  Future<void> runCustom(
      QueryExecutor executor, String statement, List<Object?> args) {
    statements.add(statement);
    return _timed(statement, () => super.runCustom(executor, statement, args));
  }

  @override
  Future<void> runBatched(
      QueryExecutor executor, BatchedStatements statements) {
    this.statements.addAll(statements.statements);
    return _timed('batch', () => super.runBatched(executor, statements));
  }

  /// Statements grouped by their first 70 characters, most frequent first.
  String top([int n = 10]) {
    final counts = <String, int>{};
    for (final s in statements) {
      final key = s.replaceAll(RegExp(r'\s+'), ' ').trim();
      final short = key.length > 90 ? key.substring(0, 90) : key;
      counts[short] = (counts[short] ?? 0) + 1;
    }
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(n).map((e) => '  ${e.value}x ${e.key}').join('\n');
  }
}
