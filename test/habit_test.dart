import 'package:flutter_test/flutter_test.dart';
import 'package:zaphabit/data/local/habit_store.dart';
import 'package:zaphabit/data/models/habit.dart';

Habit _habit() => Habit(
      id: 'h1',
      name: 'Test',
      kind: HabitKind.build,
      emoji: '✅',
      createdAt: DateTime(2026, 1, 1),
    );

void main() {
  group('streak math', () {
    const today = 20000; // arbitrary dayKey

    HabitWithStats stats(Set<int> done) =>
        HabitWithStats(habit: _habit(), doneDays: done, today: today);

    test('counts consecutive days ending today', () {
      final s = stats({today, today - 1, today - 2, today - 5});
      expect(s.currentStreak, 3);
      expect(s.doneToday, isTrue);
    });

    test('unchecked today falls back to yesterday without breaking streak', () {
      final s = stats({today - 1, today - 2});
      expect(s.currentStreak, 2);
      expect(s.doneToday, isFalse);
    });

    test('zero streak when yesterday and today are both missed', () {
      final s = stats({today - 3, today - 4});
      expect(s.currentStreak, 0);
    });

    test('best streak finds the longest historical run', () {
      final s = stats({today, today - 4, today - 5, today - 6, today - 7});
      expect(s.currentStreak, 1);
      expect(s.bestStreak, 4);
    });

    test('lastDays returns oldest-first window', () {
      final s = stats({today, today - 2});
      expect(s.lastDays(3), [true, false, true]);
      expect(s.successRate(3), closeTo(2 / 3, 0.001));
    });
  });

  group('InMemoryHabitStore', () {
    test('setDone toggles a day on and off', () async {
      final store = InMemoryHabitStore();
      await store.addHabit(_habit());
      await store.setDone('h1', 100, true);
      expect(await store.doneDays('h1'), {100});
      await store.setDone('h1', 100, false);
      expect(await store.doneDays('h1'), isEmpty);
    });

    test('seedIfEmpty seeds exactly once and is deterministic', () async {
      final store = InMemoryHabitStore();
      await store.seedIfEmpty();
      final habits = await store.habits();
      expect(habits, hasLength(3));
      final firstDays = await store.doneDays(habits.first.id);
      expect(firstDays, isNotEmpty);

      await store.seedIfEmpty(); // second call is a no-op
      expect(await store.habits(), hasLength(3));

      // Deterministic across stores (fixed Random seed).
      final store2 = InMemoryHabitStore();
      await store2.seedIfEmpty();
      expect(await store2.doneDays(habits.first.id), firstDays);
    });

    test('seeded habits all have a current streak going', () async {
      final store = InMemoryHabitStore();
      await store.seedIfEmpty();
      final today = dayKey(DateTime.now());
      for (final habit in await store.habits()) {
        final s = HabitWithStats(
          habit: habit,
          doneDays: await store.doneDays(habit.id),
          today: today,
        );
        expect(s.currentStreak, greaterThan(0),
            reason: '${habit.name} should demo with a live streak');
      }
    });
  });
}
