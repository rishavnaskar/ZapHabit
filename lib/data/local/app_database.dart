import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Single SQLite database shared by every store in the app.
///
/// One schema, one migration history — stores receive the open [Database]
/// rather than each owning a file, so adding a table is one migration here
/// instead of a new connection per feature.
Future<Database>? _dbFuture;

Future<Database> openAppDatabase() {
  return _dbFuture ??= _open();
}

Future<Database> _open() async {
  final dir = await getDatabasesPath();
  return openDatabase(
    p.join(dir, 'zaphabit.db'),
    version: 2,
    onCreate: (db, version) async {
      await _createOutbox(db);
      await _createHabits(db);
      await _createTriggers(db);
    },
    onUpgrade: (db, oldVersion, newVersion) async {
      if (oldVersion < 2) {
        await _createHabits(db);
        await _createTriggers(db);
      }
    },
  );
}

Future<void> _createOutbox(Database db) async {
  await db.execute('''
    CREATE TABLE outbox(
      id TEXT PRIMARY KEY,
      type INTEGER NOT NULL,
      intensity INTEGER NOT NULL,
      created_at INTEGER NOT NULL,
      status INTEGER NOT NULL,
      attempts INTEGER NOT NULL,
      delivered_at INTEGER,
      last_error TEXT
    )
  ''');
  await db
      .execute('CREATE INDEX idx_outbox_status ON outbox(status, created_at)');
}

Future<void> _createHabits(Database db) async {
  await db.execute('''
    CREATE TABLE habits(
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      kind INTEGER NOT NULL,
      emoji TEXT NOT NULL,
      created_at INTEGER NOT NULL
    )
  ''');
  await db.execute('''
    CREATE TABLE checkins(
      habit_id TEXT NOT NULL,
      day INTEGER NOT NULL,
      done INTEGER NOT NULL,
      PRIMARY KEY(habit_id, day)
    )
  ''');
}

Future<void> _createTriggers(Database db) async {
  await db.execute('''
    CREATE TABLE trigger_rules(
      id TEXT PRIMARY KEY,
      app_package TEXT NOT NULL,
      app_name TEXT NOT NULL,
      stimulus INTEGER NOT NULL,
      intensity INTEGER NOT NULL,
      enabled INTEGER NOT NULL,
      created_at INTEGER NOT NULL
    )
  ''');
}
