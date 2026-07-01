import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models/trigger_rule.dart';
import '../../device/gatt_profile.dart';
import '../../state/providers.dart';
import '../shell/home_shell.dart';

/// Stimulus control: punish the habit the moment it happens. Open a
/// distracting app → the configured stimulus fires, or queues if the wearable
/// is out of range (and expires rather than arriving late).
class TriggersScreen extends ConsumerWidget {
  const TriggersScreen({super.key});

  Future<void> _toggleRule(WidgetRef ref, TriggerRule rule, bool on) async {
    await ref.read(triggerStoreProvider).upsert(rule.copyWith(enabled: on));
    ref.invalidate(triggerRulesProvider);
  }

  void _simulateOpen(BuildContext context, WidgetRef ref, TriggerRule rule) {
    final engine = ref.read(triggerEngineProvider);
    final cooldown = engine.cooldownRemaining(rule.id);
    if (cooldown != null) {
      showZapSnack(
        context,
        '${rule.appName} rule is cooling down — ready in ${cooldown.inSeconds}s',
        icon: Icons.hourglass_bottom,
        color: ZapTheme.progress,
      );
      return;
    }
    if (!rule.enabled) {
      showZapSnack(context, '${rule.appName} rule is switched off',
          icon: Icons.toggle_off, color: ZapTheme.idle);
      return;
    }
    ref
        .read(appEventSourceProvider)
        .simulateOpen(rule.appPackage, rule.appName);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(triggerRulesProvider).value ?? const <TriggerRule>[];
    final firings =
        ref.watch(triggerFiringsProvider).value ?? const <TriggerFiring>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Triggers'),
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
          const SectionHeader('When an app opens'),
          Card(
            child: Column(
              children: [
                for (final (i, rule) in rules.indexed) ...[
                  if (i > 0)
                    const Divider(height: 1, color: ZapTheme.hairline),
                  _RuleRow(
                    rule: rule,
                    onToggle: (on) => _toggleRule(ref, rule, on),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Real app detection uses Android\'s usage-access permission; iOS '
            'routes through Screen Time. This demo injects the events below.',
            style: TextStyle(fontSize: 11.5, color: ZapTheme.textTertiary),
          ),
          const SectionHeader('Simulate an app open'),
          Row(
            children: [
              for (final rule in rules) ...[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _simulateOpen(context, ref, rule),
                    child: Text('Open ${rule.appName}',
                        style: const TextStyle(fontSize: 12.5)),
                  ),
                ),
                if (rule != rules.last) const SizedBox(width: 8),
              ],
            ],
          ),
          const SectionHeader('Recent activity'),
          if (firings.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Nothing yet. Simulate an app open above — the configured '
                  'stimulus fires instantly, or queues if the device is offline.',
                  style:
                      TextStyle(fontSize: 12.5, color: ZapTheme.textSecondary),
                ),
              ),
            )
          else
            Card(
              child: Column(
                children: [
                  for (final (i, f) in firings.take(6).indexed) ...[
                    if (i > 0)
                      const Divider(height: 1, color: ZapTheme.hairline),
                    _FiringRow(f),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _RuleRow extends StatelessWidget {
  const _RuleRow({required this.rule, required this.onToggle});
  final TriggerRule rule;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: ZapTheme.cardHigh,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(rule.appName.characters.first,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: ZapTheme.textPrimary)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(rule.appName,
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: rule.enabled
                            ? ZapTheme.textPrimary
                            : ZapTheme.textTertiary)),
                const SizedBox(height: 2),
                _StimulusChip(rule: rule),
              ],
            ),
          ),
          Switch(value: rule.enabled, onChanged: onToggle),
        ],
      ),
    );
  }
}

class _StimulusChip extends StatelessWidget {
  const _StimulusChip({required this.rule});
  final TriggerRule rule;

  @override
  Widget build(BuildContext context) {
    final isZap = rule.stimulus == StimulusType.zap;
    final color = isZap ? ZapTheme.seed : ZapTheme.textSecondary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          switch (rule.stimulus) {
            StimulusType.beep => Icons.volume_up,
            StimulusType.vibe => Icons.vibration,
            StimulusType.zap => Icons.bolt,
          },
          size: 13,
          color: color,
        ),
        const SizedBox(width: 3),
        Text(
          '${rule.stimulus.name.toUpperCase()} ${rule.intensity}%',
          style: TextStyle(
              fontSize: 11, fontWeight: FontWeight.w700, color: color),
        ),
      ],
    );
  }
}

class _FiringRow extends StatelessWidget {
  const _FiringRow(this.firing);
  final TriggerFiring firing;

  @override
  Widget build(BuildContext context) {
    final f = firing;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: [
          Icon(f.queued ? Icons.schedule : Icons.bolt,
              size: 15, color: f.queued ? ZapTheme.degraded : ZapTheme.seed),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${f.rule.appName} → ${f.rule.stimulus.name} ${f.rule.intensity}%'
              '${f.queued ? ' (queued for reconnect)' : ''}',
              style: const TextStyle(
                  fontSize: 12.5, color: ZapTheme.textPrimary),
            ),
          ),
          Text(DateFormat('HH:mm:ss').format(f.at),
              style: const TextStyle(
                      fontSize: 11, color: ZapTheme.textTertiary)
                  .merge(ZapTheme.tabularNumbers)),
        ],
      ),
    );
  }
}
