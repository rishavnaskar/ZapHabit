import 'package:sqflite/sqflite.dart';

import '../models/outbox_entry.dart';
import 'app_database.dart';

/// Persistence boundary for the command outbox. Kept as an interface so the
/// sync engine can be unit-tested against [InMemoryOutboxStore] with no
/// platform channels, and run against SQLite in the app.
abstract class OutboxStore {
  Future<void> add(OutboxEntry entry);
  Future<void> update(OutboxEntry entry);

  /// All entries still awaiting delivery, oldest first (FIFO).
  Future<List<OutboxEntry>> pending();

  /// Recent entries across all states, newest first, for the history view.
  Future<List<OutboxEntry>> recent({int limit = 50});
}

/// SQLite-backed store. Opens lazily so provider wiring stays synchronous.
class SqfliteOutboxStore implements OutboxStore {
  Future<Database> get _database => openAppDatabase();

  @override
  Future<void> add(OutboxEntry entry) async {
    final db = await _database;
    await db.insert('outbox', entry.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> update(OutboxEntry entry) async {
    final db = await _database;
    await db.update('outbox', entry.toMap(),
        where: 'id = ?', whereArgs: [entry.id]);
  }

  @override
  Future<List<OutboxEntry>> pending() async {
    final db = await _database;
    // rowid tiebreaker: two commands created in the same millisecond (easy
    // for programmatic callers like the trigger engine) must still deliver
    // in insertion order.
    final rows = await db.query('outbox',
        where: 'status = ?',
        whereArgs: [OutboxStatus.pending.index],
        orderBy: 'created_at ASC, rowid ASC');
    return rows.map(OutboxEntry.fromMap).toList();
  }

  @override
  Future<List<OutboxEntry>> recent({int limit = 50}) async {
    final db = await _database;
    final rows = await db.query('outbox',
        orderBy: 'created_at DESC', limit: limit);
    return rows.map(OutboxEntry.fromMap).toList();
  }
}

/// In-memory store for tests (and a safe fallback before the DB opens).
class InMemoryOutboxStore implements OutboxStore {
  final Map<String, OutboxEntry> _entries = {};
  final Map<String, int> _insertionOrder = {};
  int _seq = 0;

  @override
  Future<void> add(OutboxEntry entry) async {
    _entries[entry.id] = entry;
    _insertionOrder[entry.id] = _seq++;
  }

  @override
  Future<void> update(OutboxEntry entry) async => _entries[entry.id] = entry;

  @override
  Future<List<OutboxEntry>> pending() async {
    // Insertion-order tiebreaker mirrors the SQL store's `rowid ASC`, keeping
    // FIFO stable for same-millisecond commands (List.sort is unstable).
    final list = _entries.values
        .where((e) => e.status == OutboxStatus.pending)
        .toList()
      ..sort((a, b) {
        final byTime = a.createdAt.compareTo(b.createdAt);
        if (byTime != 0) return byTime;
        return _insertionOrder[a.id]!.compareTo(_insertionOrder[b.id]!);
      });
    return list;
  }

  @override
  Future<List<OutboxEntry>> recent({int limit = 50}) async {
    final list = _entries.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list.take(limit).toList();
  }
}
