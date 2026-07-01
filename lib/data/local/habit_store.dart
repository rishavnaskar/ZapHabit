import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../models/habit.dart';
import 'app_database.dart';

/// Persistence boundary for habits and their daily check-ins.
abstract class HabitStore {
  Future<List<Habit>> habits();
  Future<void> addHabit(Habit habit);

  /// All winning days for a habit, as [dayKey]s.
  Future<Set<int>> doneDays(String habitId);

  /// Record today's outcome. [done] false removes the win (undo).
  Future<void> setDone(String habitId, int day, bool done);

  /// Seed demo data on first launch so streaks/trends aren't empty.
  Future<void> seedIfEmpty();
}

class SqfliteHabitStore implements HabitStore {
  Future<Database> get _db => openAppDatabase();

  @override
  Future<List<Habit>> habits() async {
    final rows = await (await _db).query('habits', orderBy: 'created_at ASC');
    return rows.map(Habit.fromMap).toList();
  }

  @override
  Future<void> addHabit(Habit habit) async {
    await (await _db).insert('habits', habit.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<Set<int>> doneDays(String habitId) async {
    final rows = await (await _db).query('checkins',
        columns: ['day'],
        where: 'habit_id = ? AND done = 1',
        whereArgs: [habitId]);
    return rows.map((r) => r['day']! as int).toSet();
  }

  @override
  Future<void> setDone(String habitId, int day, bool done) async {
    final db = await _db;
    if (done) {
      await db.insert('checkins',
          {'habit_id': habitId, 'day': day, 'done': 1},
          conflictAlgorithm: ConflictAlgorithm.replace);
    } else {
      await db.delete('checkins',
          where: 'habit_id = ? AND day = ?', whereArgs: [habitId, day]);
    }
  }

  @override
  Future<void> seedIfEmpty() async {
    final db = await _db;
    final count = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM habits')) ??
        0;
    if (count > 0) return;
    final today = dayKey(DateTime.now());
    for (final seed in demoHabits(today)) {
      await addHabit(seed.habit);
      final batch = db.batch();
      for (final day in seed.doneDays) {
        batch.insert('checkins',
            {'habit_id': seed.habit.id, 'day': day, 'done': 1},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    }
  }
}

class InMemoryHabitStore implements HabitStore {
  final List<Habit> _habits = [];
  final Map<String, Set<int>> _done = {};

  @override
  Future<List<Habit>> habits() async => List.of(_habits);

  @override
  Future<void> addHabit(Habit habit) async => _habits.add(habit);

  @override
  Future<Set<int>> doneDays(String habitId) async =>
      Set.of(_done[habitId] ?? const {});

  @override
  Future<void> setDone(String habitId, int day, bool done) async {
    final days = _done.putIfAbsent(habitId, () => {});
    done ? days.add(day) : days.remove(day);
  }

  @override
  Future<void> seedIfEmpty() async {
    if (_habits.isNotEmpty) return;
    final today = dayKey(DateTime.now());
    for (final seed in demoHabits(today)) {
      _habits.add(seed.habit);
      _done[seed.habit.id] = Set.of(seed.doneDays);
    }
  }
}

class SeededHabit {
  const SeededHabit(this.habit, this.doneDays);
  final Habit habit;
  final Set<int> doneDays;
}

/// Three demo habits with ~5 weeks of plausible history. Deterministic seed so
/// every fresh install demos identically.
List<SeededHabit> demoHabits(int today) {
  final random = Random(42);

  Set<int> history(double hitRate, {int days = 35, int hotStreak = 0}) {
    final result = <int>{};
    // Guaranteed streak leading into today, so "current streak" reads well.
    for (var d = today - hotStreak + 1; d <= today; d++) {
      if (hotStreak > 0) result.add(d);
    }
    for (var d = today - days + 1; d <= today - hotStreak; d++) {
      if (random.nextDouble() < hitRate) result.add(d);
    }
    return result;
  }

  final created = DateTime.now().subtract(const Duration(days: 35));
  return [
    SeededHabit(
      Habit(
          id: 'habit-wake',
          name: 'Wake up by 6:30',
          kind: HabitKind.build,
          emoji: '⏰',
          createdAt: created),
      history(0.7, hotStreak: 9),
    ),
    SeededHabit(
      Habit(
          id: 'habit-scroll',
          name: 'No doomscrolling after 11pm',
          kind: HabitKind.breakBad,
          emoji: '📵',
          createdAt: created),
      history(0.55, hotStreak: 3),
    ),
    SeededHabit(
      Habit(
          id: 'habit-gym',
          name: 'Morning workout',
          kind: HabitKind.build,
          emoji: '💪',
          createdAt: created),
      history(0.6, hotStreak: 5),
    ),
  ];
}
