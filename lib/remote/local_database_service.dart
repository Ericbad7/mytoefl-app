import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/remote/local/sqlite/full_test_table.dart';
import 'package:toefl/remote/local/sqlite/mini_test_table.dart';

class LocalDatabaseService {
  Database? _database;

  Future<Database> get database async {
    if (_database != null) {
      return _database!;
    }

    final path = await fullPath;
    _database = await openDatabase(
      path,
      version: 11,
      onCreate: create,
      onUpgrade: upgrade,
    );
    return _database!;
  }

  Future<void> create(Database database, int version) async {
    await FullTestTable().createTable(database);
    await MiniTestTable().createTable(database);
    await StudyRepository.createTables(database);
    await ResourceRepository.createTables(database);
    await IntelligenceRepository.createTables(database);
  }

  Future<void> upgrade(Database database, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await StudyRepository.createTables(database);
    }
    if (oldVersion < 3) {
      await StudyRepository.migrateV2ToV3(database);
    }
    if (oldVersion < 4) {
      await StudyRepository.createTables(database);
    }
    if (oldVersion < 6) {
      await ResourceRepository.createTables(database);
    }
    if (oldVersion < 7) {
      await IntelligenceRepository.createTables(database);
    }
    if (oldVersion < 8) {
      await StudyRepository.migrateV7ToV8CoachConversations(database);
    }
    if (oldVersion < 9) {
      await StudyRepository.migrateV8ToV9VocabSrs(database);
    }
    if (oldVersion < 10) {
      await StudyRepository.migrateV9ToV10Phase4(database);
    }
    if (oldVersion < 11) {
      await StudyRepository.migrateV10ToV11Ranker(database);
    }
  }

  Future<void> close() async {
    await _database?.close();
  }

  Future<String> get fullPath async {
    const name = 'toefl.db';
    final path = await getDatabasesPath();

    return join(path, name);
  }
}
