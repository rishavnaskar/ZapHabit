// Named constructor params can't be private initializing formals (`this._x`).
// ignore_for_file: prefer_initializing_formals

/// Whether a habit is something to build up or break down. Both are tracked
/// the same way — a day is a "win" when the user did the build habit or
/// stayed clean of the break habit.
enum HabitKind { build, breakBad }

class Habit {
  const Habit({
    required this.id,
    required this.name,
    required this.kind,
    required this.emoji,
    required this.createdAt,
  });

  final String id;
  final String name;
  final HabitKind kind;
  final String emoji;
  final DateTime createdAt;

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'kind': kind.index,
        'emoji': emoji,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory Habit.fromMap(Map<String, Object?> m) => Habit(
        id: m['id']! as String,
        name: m['name']! as String,
        kind: HabitKind.values[m['kind']! as int],
        emoji: m['emoji']! as String,
        createdAt:
            DateTime.fromMillisecondsSinceEpoch(m['created_at']! as int),
      );
}

/// Calendar days are stored as an integer key (days since epoch, local time),
/// which makes streak math set arithmetic instead of DateTime comparisons.
int dayKey(DateTime t) {
  final local = DateTime(t.year, t.month, t.day);
  return local.difference(DateTime(1970)).inDays;
}

/// A habit plus its check-in history, with derived streak stats.
class HabitWithStats {
  HabitWithStats({required this.habit, required Set<int> doneDays, required int today})
      : _doneDays = doneDays,
        _today = today;

  final Habit habit;
  final Set<int> _doneDays;
  final int _today;

  bool get doneToday => _doneDays.contains(_today);

  /// Consecutive wins ending today (or yesterday, if today isn't checked yet —
  /// an unchecked today shouldn't read as a broken streak).
  int get currentStreak {
    var day = doneToday ? _today : _today - 1;
    var streak = 0;
    while (_doneDays.contains(day)) {
      streak++;
      day--;
    }
    return streak;
  }

  int get bestStreak {
    if (_doneDays.isEmpty) return 0;
    final sorted = _doneDays.toList()..sort();
    var best = 1, run = 1;
    for (var i = 1; i < sorted.length; i++) {
      run = sorted[i] == sorted[i - 1] + 1 ? run + 1 : 1;
      if (run > best) best = run;
    }
    return best;
  }

  /// Win/loss for each of the last [days] days, oldest first. Used for the
  /// trend chart on Home.
  List<bool> lastDays(int days) => [
        for (var d = _today - days + 1; d <= _today; d++) _doneDays.contains(d),
      ];

  /// Success ratio over the last [days] days, 0..1.
  double successRate(int days) {
    final wins = lastDays(days).where((w) => w).length;
    return wins / days;
  }
}
