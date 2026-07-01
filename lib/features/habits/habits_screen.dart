import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models/habit.dart';
import '../../data/sync/sync_service.dart';
import '../../device/gatt_profile.dart';
import '../../state/providers.dart';
import '../shell/home_shell.dart';

/// Home: your habits, their streaks, and the two honest buttons — "Done" and
/// "I slipped". A slip fires a real consequence through the same offline-first
/// pipeline as everything else.
class HabitsScreen extends ConsumerWidget {
  const HabitsScreen({super.key});

  Future<void> _checkIn(WidgetRef ref, HabitWithStats h) async {
    await ref
        .read(habitStoreProvider)
        .setDone(h.habit.id, dayKey(DateTime.now()), !h.doneToday);
    ref.invalidate(habitsProvider);
  }

  Future<void> _slip(BuildContext context, WidgetRef ref) async {
    final outcome = await ref
        .read(syncServiceProvider)
        .dispatch(const Stimulus(StimulusType.zap, intensity: 40));
    if (!context.mounted) return;
    final queued = outcome == DispatchOutcome.queued;
    showZapSnack(
      context,
      queued
          ? 'Zap saved — the consequence still arrives when you reconnect'
          : 'Zap delivered. Back on track.',
      icon: queued ? Icons.schedule : Icons.bolt,
      color: queued ? ZapTheme.degraded : ZapTheme.seed,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habits = ref.watch(habitsProvider).value ?? const <HabitWithStats>[];
    final bestStreak = habits.isEmpty
        ? 0
        : habits.map((h) => h.currentStreak).reduce((a, b) => a > b ? a : b);

    return Scaffold(
      appBar: AppBar(
        title: const Text('ZapHabit'),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: Center(child: ConnectionPill()),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          if (habits.isNotEmpty) _SummaryRow(habits: habits, best: bestStreak),
          const SectionHeader('Your habits'),
          for (final h in habits) ...[
            _HabitCard(
              stats: h,
              onDone: () => _checkIn(ref, h),
              onSlip: () => _slip(context, ref),
            ),
            const SizedBox(height: 10),
          ],
          if (habits.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.habits, required this.best});
  final List<HabitWithStats> habits;
  final int best;

  @override
  Widget build(BuildContext context) {
    final doneToday = habits.where((h) => h.doneToday).length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
        child: Row(
          children: [
            _Stat(value: '$doneToday/${habits.length}', label: 'done today'),
            _Stat(value: '🔥 $best', label: 'best live streak'),
            _Stat(
                value:
                    '${(habits.map((h) => h.successRate(14)).reduce((a, b) => a + b) / habits.length * 100).round()}%',
                label: 'last 14 days'),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(value,
              style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: ZapTheme.textPrimary)
                  .merge(ZapTheme.tabularNumbers)),
          const SizedBox(height: 2),
          Text(label,
              style:
                  const TextStyle(fontSize: 11.5, color: ZapTheme.textTertiary)),
        ],
      ),
    );
  }
}

class _HabitCard extends StatelessWidget {
  const _HabitCard({
    required this.stats,
    required this.onDone,
    required this.onSlip,
  });

  final HabitWithStats stats;
  final VoidCallback onDone;
  final VoidCallback onSlip;

  @override
  Widget build(BuildContext context) {
    final habit = stats.habit;
    final done = stats.doneToday;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ZapTheme.cardHigh,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(habit.emoji,
                      style: const TextStyle(fontSize: 20)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(habit.name,
                          style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: ZapTheme.textPrimary)),
                      const SizedBox(height: 2),
                      Text(
                        '🔥 ${stats.currentStreak} day streak · best ${stats.bestStreak}',
                        style: const TextStyle(
                            fontSize: 12, color: ZapTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _TrendRow(days: stats.lastDays(14)),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: done
                      ? OutlinedButton.icon(
                          onPressed: onDone,
                          icon: const Icon(Icons.check, size: 18,
                              color: ZapTheme.good),
                          label: const Text('Done today',
                              style: TextStyle(color: ZapTheme.good)),
                        )
                      : FilledButton.tonalIcon(
                          onPressed: onDone,
                          icon: const Icon(Icons.check, size: 18),
                          label: const Text('Done today'),
                        ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onSlip,
                  child: const Text('I slipped',
                      style: TextStyle(
                          color: ZapTheme.textSecondary, fontSize: 13)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 14 little squares — the honest recent record.
class _TrendRow extends StatelessWidget {
  const _TrendRow({required this.days});
  final List<bool> days;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final win in days) ...[
          Expanded(
            child: Container(
              height: 6,
              margin: const EdgeInsets.only(right: 3),
              decoration: BoxDecoration(
                color: win
                    ? ZapTheme.good.withValues(alpha: 0.75)
                    : ZapTheme.hairlineStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
