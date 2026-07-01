import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../device/gatt_profile.dart';
import '../../state/providers.dart';
import '../shell/home_shell.dart';
import 'alarm_controller.dart';

/// The Shock Clock: an alarm that escalates beep → vibe → zap until you're up.
class AlarmScreen extends ConsumerWidget {
  const AlarmScreen({super.key});

  Future<void> _pickTime(BuildContext context, WidgetRef ref) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 6, minute: 30),
    );
    if (picked == null || !context.mounted) return;
    final now = DateTime.now();
    var fireAt =
        DateTime(now.year, now.month, now.day, picked.hour, picked.minute);
    if (fireAt.isBefore(now)) fireAt = fireAt.add(const Duration(days: 1));
    ref.read(alarmControllerProvider).arm(fireAt);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(alarmProvider).value ??
        const AlarmSnapshot(state: AlarmState.idle);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Shock Clock'),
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
          const SectionHeader('Wake-up alarm'),
          switch (snapshot.state) {
            AlarmState.idle => _IdleCard(
                onPick: () => _pickTime(context, ref),
                onDemo: () => ref
                    .read(alarmControllerProvider)
                    .arm(DateTime.now().add(const Duration(seconds: 5))),
              ),
            AlarmState.armed => _ArmedCard(
                fireAt: snapshot.fireAt!,
                onCancel: () => ref.read(alarmControllerProvider).cancel(),
              ),
            AlarmState.ringing => _RingingCard(
                stepIndex: snapshot.stepIndex,
                onDismiss: () {
                  ref.read(alarmControllerProvider).dismiss();
                  showZapSnack(context, "You're up. Streak intact.",
                      icon: Icons.wb_sunny, color: ZapTheme.progress);
                },
              ),
          },
          const SectionHeader('How it escalates'),
          const _LadderExplainer(),
          const SizedBox(height: 6),
          const Text(
            'In-session scheduling for this demo; production wake-ups use '
            'AlarmManager with the ladder mirrored on the wearable, so the '
            'alarm still fires when the phone is asleep or the link is down.',
            style: TextStyle(fontSize: 11.5, color: ZapTheme.textTertiary),
          ),
        ],
      ),
    );
  }
}

class _IdleCard extends StatelessWidget {
  const _IdleCard({required this.onPick, required this.onDemo});
  final VoidCallback onPick;
  final VoidCallback onDemo;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            const Text('No alarm set',
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: ZapTheme.textPrimary)),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: onPick,
                    icon: const Icon(Icons.alarm_add, size: 18),
                    label: const Text('Set alarm'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onDemo,
                    icon: const Icon(Icons.play_arrow, size: 18),
                    label: const Text('Demo: ring in 5s'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ArmedCard extends StatelessWidget {
  const _ArmedCard({required this.fireAt, required this.onCancel});
  final DateTime fireAt;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            Text(DateFormat('HH:mm').format(fireAt),
                style: const TextStyle(
                        fontSize: 44,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                        color: ZapTheme.textPrimary)
                    .merge(ZapTheme.tabularNumbers)),
            Text('Armed · ${DateFormat('EEE d MMM').format(fireAt)}',
                style: const TextStyle(
                    fontSize: 13, color: ZapTheme.textSecondary)),
            const SizedBox(height: 14),
            OutlinedButton(onPressed: onCancel, child: const Text('Cancel')),
          ],
        ),
      ),
    );
  }
}

class _RingingCard extends StatelessWidget {
  const _RingingCard({required this.stepIndex, required this.onDismiss});
  final int stepIndex;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: ZapTheme.seed.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            const Text('WAKE UP',
                style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                    color: ZapTheme.seed)),
            const SizedBox(height: 16),
            for (final (i, step) in defaultEscalation.indexed) ...[
              _LadderRung(
                step: step,
                stepNumber: i,
                active: i == stepIndex,
                passed: i < stepIndex,
              ),
              if (i < defaultEscalation.length - 1) const SizedBox(height: 8),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onDismiss,
                style: FilledButton.styleFrom(
                    backgroundColor: ZapTheme.seed,
                    padding: const EdgeInsets.symmetric(vertical: 16)),
                child: const Text("I'M UP",
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LadderRung extends StatelessWidget {
  const _LadderRung({
    required this.step,
    required this.stepNumber,
    required this.active,
    required this.passed,
  });

  final EscalationStep step;
  final int stepNumber;
  final bool active;
  final bool passed;

  @override
  Widget build(BuildContext context) {
    final color = active
        ? ZapTheme.seed
        : passed
            ? ZapTheme.textSecondary
            : ZapTheme.textTertiary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: active ? ZapTheme.seed.withValues(alpha: 0.12) : ZapTheme.cardHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: active ? ZapTheme.seed.withValues(alpha: 0.4) : ZapTheme.hairline),
      ),
      child: Row(
        children: [
          Icon(
            switch (step.stimulus.type) {
              _ when passed => Icons.check,
              StimulusType.beep => Icons.volume_up,
              StimulusType.vibe => Icons.vibration,
              StimulusType.zap => Icons.bolt,
            },
            size: 18,
            color: color,
          ),
          const SizedBox(width: 10),
          Text(step.label,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: color)),
          const Spacer(),
          if (active)
            const Text('NOW',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                    color: ZapTheme.seed)),
        ],
      ),
    );
  }
}

class _LadderExplainer extends StatelessWidget {
  const _LadderExplainer();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          children: [
            for (final (i, step) in defaultEscalation.indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                child: Row(
                  children: [
                    Text('${i + 1}',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: ZapTheme.textTertiary)),
                    const SizedBox(width: 12),
                    Icon(
                      switch (step.stimulus.type) {
                        StimulusType.beep => Icons.volume_up,
                        StimulusType.vibe => Icons.vibration,
                        StimulusType.zap => Icons.bolt,
                      },
                      size: 16,
                      color: step.stimulus.type == StimulusType.zap
                          ? ZapTheme.seed
                          : ZapTheme.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Text(step.label,
                        style: const TextStyle(
                            fontSize: 13.5, color: ZapTheme.textPrimary)),
                    const Spacer(),
                    Text('+${i * 10}s',
                        style: const TextStyle(
                                fontSize: 12, color: ZapTheme.textTertiary)
                            .merge(ZapTheme.tabularNumbers)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
