import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:mitlist/storage/app_database.dart';

/// The app's database, empty and in memory.
AppDatabase memoryDb() => AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
