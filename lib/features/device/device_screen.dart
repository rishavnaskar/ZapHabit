import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/status_ui.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models/outbox_entry.dart';
import '../../data/sync/sync_service.dart';
import '../../device/connection_manager.dart';
import '../../device/gatt_profile.dart';
import '../../device/mock_pavlok_device.dart';
import '../../device/pavlok_device.dart';
import '../../state/providers.dart';

/// The reliability showcase: link health, live recovery (with the back-off
/// made visible), manual stimuli, and the durable delivery queue.
class DeviceScreen extends ConsumerStatefulWidget {
  const DeviceScreen({super.key});

  @override
  ConsumerState<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends ConsumerState<DeviceScreen> {
  double _intensity = 60;

  Future<void> _fire(StimulusType type) async {
    final outcome = await ref
        .read(syncServiceProvider)
        .dispatch(Stimulus(type, intensity: _intensity.round()));
    if (!mounted) return;
    final queued = outcome == DispatchOutcome.queued;
    showZapSnack(
      context,
      queued
          ? '${_label(type)} saved — will deliver when reconnected'
          : '${_label(type)} delivered',
      icon: queued ? Icons.schedule : Icons.check_circle,
      color: queued ? ZapTheme.degraded : ZapTheme.good,
    );
  }

  String _label(StimulusType t) => switch (t) {
        StimulusType.beep => 'Beep',
        StimulusType.vibe => 'Vibe',
        StimulusType.zap => 'Zap',
      };

  void _openDemoSheet() {
    final device = ref.read(pavlokDeviceProvider);
    if (device is! MockPavlokDevice) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: ZapTheme.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetContext) => _DemoSheet(device: device),
    ).then((_) {
      if (mounted) setState(() {}); // reflect chaos badge state
    });
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(connectionStatusProvider).value ??
        ConnectionStatus.disconnected;
    final device = ref.watch(pavlokDeviceProvider);
    final chaos = device is MockPavlokDevice && device.chaosMode;
    final connected = status == ConnectionStatus.connected;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Device'),
        actions: [
          if (chaos) ...[
            const _Badge(text: 'CHAOS', color: ZapTheme.degraded),
            const SizedBox(width: 8),
          ],
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: _openDemoSheet,
                child: const _Badge(text: 'SIMULATOR'),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          const SizedBox(height: 8),
          _StatusCard(status: status, deviceName: device.name),
          const SectionHeader('Stimuli'),
          _StimulusTiles(onFire: _fire, connected: connected),
          const SizedBox(height: 10),
          _IntensityRow(
            value: _intensity,
            onChanged: (v) => setState(() => _intensity = v),
          ),
          if (!connected) ...[
            const SizedBox(height: 8),
            const _OfflineNotice(),
          ],
          SectionHeader('Delivery queue', trailing: _QueueInfoButton()),
          const _DeliveryQueueCard(),
          const SectionHeader('Connection history'),
          const _HistoryCard(),
        ],
      ),
    );
  }
}

// ─── Badges ────────────────────────────────────────────────────────────────

class _Badge extends StatelessWidget {
  const _Badge({required this.text, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? ZapTheme.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ZapTheme.hairlineStrong),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 6, color: color ?? ZapTheme.good),
          const SizedBox(width: 5),
          Text(text,
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: c)),
        ],
      ),
    );
  }
}

// ─── Status card ───────────────────────────────────────────────────────────

class _StatusCard extends ConsumerWidget {
  const _StatusCard({required this.status, required this.deviceName});

  final ConnectionStatus status;
  final String deviceName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = StatusUi.color(status);
    final telemetry = ref.watch(telemetryProvider).value;
    final retry = ref.watch(retryStateProvider);
    final connected = status == ConnectionStatus.connected;
    final manager = ref.read(connectionManagerProvider);

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: color.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _RadarDot(color: color, active: !connected),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(StatusUi.label(status),
                      style: TextStyle(
                          color: color,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5)),
                ),
                Icon(StatusUi.icon(status), color: color),
              ],
            ),
            const SizedBox(height: 2),
            Text(deviceName,
                style: const TextStyle(
                    fontSize: 13, color: ZapTheme.textSecondary)),
            const SizedBox(height: 14),
            if (status == ConnectionStatus.reconnecting && retry != null)
              _RetryView(retry: retry)
            else
              _TelemetryRow(connected: connected, telemetry: telemetry),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => status == ConnectionStatus.disconnected
                    ? manager.start()
                    : manager.stop(),
                child: Text(
                  status == ConnectionStatus.disconnected
                      ? 'Connect'
                      : 'Disconnect',
                  style: const TextStyle(
                      fontSize: 13, color: ZapTheme.textSecondary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TelemetryRow extends StatelessWidget {
  const _TelemetryRow({required this.connected, required this.telemetry});
  final bool connected;
  final DeviceTelemetry? telemetry;

  @override
  Widget build(BuildContext context) {
    if (!connected || telemetry == null) {
      return const Text('No telemetry — device link is down',
          style: TextStyle(fontSize: 12, color: ZapTheme.textTertiary));
    }
    final t = telemetry!;
    return Row(
      children: [
        _Metric(
            icon: Icons.battery_full,
            label: 'Battery',
            value: '${t.batteryPercent}%'),
        const SizedBox(width: 28),
        _Metric(
            icon: Icons.wifi,
            label: 'Signal',
            value: '${StatusUi.signalBars(t.rssi)}/4 · ${t.rssi} dBm'),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: ZapTheme.textSecondary),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(
                    fontSize: 11, color: ZapTheme.textTertiary)),
            Text(value,
                style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: ZapTheme.textPrimary)
                    .merge(ZapTheme.tabularNumbers)),
          ],
        ),
      ],
    );
  }
}

/// The hero moment: the exponential back-off, visible. Attempt count, a live
/// countdown to the next try, and the past delays so the doubling is obvious.
class _RetryView extends StatelessWidget {
  const _RetryView({required this.retry});
  final RetryState retry;

  @override
  Widget build(BuildContext context) {
    final remaining = retry.firesAt.difference(DateTime.now());
    final fraction = retry.delay.inMilliseconds == 0
        ? 0.0
        : (remaining.inMilliseconds / retry.delay.inMilliseconds)
            .clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Attempt ${retry.attempt} · retrying in '
          '${(retry.delay.inMilliseconds / 1000).toStringAsFixed(1)}s',
          style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: ZapTheme.degraded)
              .merge(ZapTheme.tabularNumbers),
        ),
        const SizedBox(height: 8),
        TweenAnimationBuilder<double>(
          key: ValueKey(retry.firesAt),
          tween: Tween(begin: fraction, end: 0),
          duration: remaining.isNegative ? Duration.zero : remaining,
          builder: (_, value, _) => ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 4,
              backgroundColor: ZapTheme.cardHigh,
              color: ZapTheme.degraded,
            ),
          ),
        ),
        if (retry.pastDelaysMs.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            children: [
              const Text('Backed off:',
                  style:
                      TextStyle(fontSize: 11, color: ZapTheme.textTertiary)),
              for (final ms in retry.pastDelaysMs)
                Text('${ms}ms',
                    style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: ZapTheme.textSecondary)
                        .merge(ZapTheme.tabularNumbers)),
            ],
          ),
        ],
      ],
    );
  }
}

class _RadarDot extends StatefulWidget {
  const _RadarDot({required this.color, required this.active});
  final Color color;
  final bool active;

  @override
  State<_RadarDot> createState() => _RadarDotState();
}

class _RadarDotState extends State<_RadarDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Fixed footprint so the pulse never shifts the layout; the ping is a
    // second circle expanding and fading behind a static dot.
    return SizedBox(
      width: 18,
      height: 18,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Stack(
          alignment: Alignment.center,
          children: [
            if (widget.active)
              Opacity(
                opacity: (1 - _c.value) * 0.5,
                child: Transform.scale(
                  scale: 1 + _c.value * 0.8,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                        color: widget.color, shape: BoxShape.circle),
                  ),
                ),
              ),
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: widget.color,
                shape: BoxShape.circle,
                boxShadow: widget.active
                    ? null
                    : [
                        BoxShadow(
                            color: widget.color.withValues(alpha: 0.55),
                            blurRadius: 10)
                      ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Stimulus tiles ────────────────────────────────────────────────────────

class _StimulusTiles extends StatelessWidget {
  const _StimulusTiles({required this.onFire, required this.connected});
  final void Function(StimulusType) onFire;
  final bool connected;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
            child: _Tile(
                icon: Icons.volume_up,
                label: 'Beep',
                queueBadge: !connected,
                onTap: () => onFire(StimulusType.beep))),
        const SizedBox(width: 10),
        Expanded(
            child: _Tile(
                icon: Icons.vibration,
                label: 'Vibe',
                queueBadge: !connected,
                onTap: () => onFire(StimulusType.vibe))),
        const SizedBox(width: 10),
        Expanded(
            child: _ZapTile(
                queueBadge: !connected,
                onHold: () => onFire(StimulusType.zap))),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.queueBadge = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool queueBadge;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: ZapTheme.cardHigh,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          height: 76,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ZapTheme.hairline),
          ),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 26, color: const Color(0xFFC9CDD8)),
                    const SizedBox(height: 5),
                    Text(label,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFC9CDD8))),
                  ],
                ),
              ),
              if (queueBadge)
                const Positioned(
                  top: 6,
                  right: 6,
                  child:
                      Icon(Icons.schedule, size: 13, color: ZapTheme.degraded),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The one saturated-red, glowing element on screen — and the one that needs
/// friction: zap fires on **hold**, not tap (it's an electric shock, not a
/// like button).
class _ZapTile extends StatefulWidget {
  const _ZapTile({required this.onHold, this.queueBadge = false});
  final VoidCallback onHold;
  final bool queueBadge;

  @override
  State<_ZapTile> createState() => _ZapTileState();
}

class _ZapTileState extends State<_ZapTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  @override
  void initState() {
    super.initState();
    _fill.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onHold();
        _fill.reset();
      }
    });
  }

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _fill.forward(),
      onTapUp: (_) => _fill.reverse(),
      onTapCancel: () => _fill.reverse(),
      child: Container(
        height: 76,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
            colors: [ZapTheme.seed, ZapTheme.zapOrange],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: const [
            BoxShadow(
                color: Color(0x59FF4438), blurRadius: 24, offset: Offset(0, 6)),
          ],
        ),
        child: Stack(
          children: [
            // Hold-progress veil filling bottom-up.
            AnimatedBuilder(
              animation: _fill,
              builder: (_, _) => Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  heightFactor: _fill.value,
                  widthFactor: 1,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ),
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.bolt, size: 26, color: Colors.white),
                  const SizedBox(height: 5),
                  Text(
                    _fill.isAnimating ? 'Hold…' : 'Hold to zap',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white),
                  ),
                ],
              ),
            ),
            if (widget.queueBadge)
              const Positioned(
                top: 6,
                right: 6,
                child: Icon(Icons.schedule, size: 13, color: Colors.white),
              ),
          ],
        ),
      ),
    );
  }
}

class _IntensityRow extends StatelessWidget {
  const _IntensityRow({required this.value, required this.onChanged});
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Text('Intensity',
            style: TextStyle(fontSize: 12.5, color: ZapTheme.textSecondary)),
        Expanded(
          child: Slider(
            value: value,
            min: 10,
            max: 100,
            divisions: 18,
            activeColor: ZapTheme.seed,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 42,
          child: Text('${value.round()}%',
              textAlign: TextAlign.end,
              style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: ZapTheme.textPrimary)
                  .merge(ZapTheme.tabularNumbers)),
        ),
      ],
    );
  }
}

class _OfflineNotice extends StatelessWidget {
  const _OfflineNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: ZapTheme.degraded.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Row(
        children: [
          Icon(Icons.cloud_off, size: 15, color: ZapTheme.degraded),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Offline — stimuli will queue and deliver on reconnect',
              style: TextStyle(fontSize: 12, color: ZapTheme.degraded),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Delivery queue ────────────────────────────────────────────────────────

class _QueueInfoButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: ZapTheme.card,
          title: const Text('Why do queued stimuli expire?',
              style: TextStyle(fontSize: 16)),
          content: const Text(
            'Stimuli older than 60 seconds are never delivered late. A '
            'punishment that arrives after the moment has passed just teaches '
            'you to distrust the device.',
            style: TextStyle(fontSize: 13.5, color: ZapTheme.textSecondary),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Got it')),
          ],
        ),
      ),
      child:
          const Icon(Icons.info_outline, size: 16, color: ZapTheme.textTertiary),
    );
  }
}

class _DeliveryQueueCard extends ConsumerWidget {
  const _DeliveryQueueCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(outboxProvider).value ?? const <OutboxEntry>[];
    final pending =
        entries.where((e) => e.status == OutboxStatus.pending).length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('Fired while offline — delivers on reconnect',
                    style: TextStyle(
                        fontSize: 12, color: ZapTheme.textTertiary)),
                const Spacer(),
                _PendingBadge(count: pending),
              ],
            ),
            const SizedBox(height: 6),
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Queue is empty.',
                    style: TextStyle(
                        fontSize: 12.5, color: ZapTheme.textSecondary)),
              )
            else
              ...entries.take(4).map((e) => _QueueRow(e)),
          ],
        ),
      ),
    );
  }
}

class _PendingBadge extends StatelessWidget {
  const _PendingBadge({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final has = count > 0;
    final color = has ? ZapTheme.degraded : ZapTheme.good;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        has ? '$count waiting' : 'all delivered',
        style: TextStyle(
            color: color, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow(this.entry);
  final OutboxEntry entry;

  ({Color color, String label}) get _state {
    switch (entry.status) {
      case OutboxStatus.delivered:
        return (
          color: ZapTheme.good,
          label: entry.deliveredAt == null
              ? 'delivered'
              : 'delivered ${DateFormat('HH:mm:ss').format(entry.deliveredAt!)}'
        );
      case OutboxStatus.pending:
        return (color: ZapTheme.degraded, label: 'waiting');
      case OutboxStatus.expired:
        return (color: ZapTheme.idle, label: 'expired — too stale to deliver');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    final name = switch (entry.type) {
      StimulusType.beep => 'Beep',
      StimulusType.vibe => 'Vibe',
      StimulusType.zap => 'Zap',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(Icons.circle, size: 8, color: s.color),
          const SizedBox(width: 10),
          Text('$name · ${entry.intensity}%',
              style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ZapTheme.textPrimary)
                  .merge(ZapTheme.tabularNumbers)),
          const Spacer(),
          Flexible(
            child: Text(s.label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: s.color)),
          ),
        ],
      ),
    );
  }
}

// ─── Connection history ────────────────────────────────────────────────────

class _HistoryCard extends ConsumerWidget {
  const _HistoryCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(connectionLogProvider).value ?? const [];
    if (entries.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Waiting for the first connection…',
              style: TextStyle(fontSize: 12.5, color: ZapTheme.textSecondary)),
        ),
      );
    }
    return Card(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 300),
        child: ListView.builder(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 6),
          itemCount: entries.length,
          itemBuilder: (_, i) => _HistoryRow(entries[i]),
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow(this.entry);
  final ConnectionLogEntry entry;

  Color get _dotColor => switch (entry.level) {
        LogLevel.success => ZapTheme.good,
        LogLevel.warn => ZapTheme.degraded,
        LogLevel.error => ZapTheme.errorRed,
        LogLevel.info => ZapTheme.idle,
      };

  @override
  Widget build(BuildContext context) {
    final isError = entry.level == LogLevel.error;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Icon(Icons.circle, size: 8, color: _dotColor),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              entry.message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: isError ? const Color(0xFFFF9B94) : ZapTheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(DateFormat('HH:mm:ss').format(entry.time),
              style: const TextStyle(
                      fontSize: 11, color: ZapTheme.textTertiary)
                  .merge(ZapTheme.tabularNumbers)),
        ],
      ),
    );
  }
}

// ─── Demo sheet ────────────────────────────────────────────────────────────

/// All test-harness controls live here, behind the SIMULATOR badge — the
/// product surface stays clean, and every induced failure is deliberate.
class _DemoSheet extends StatefulWidget {
  const _DemoSheet({required this.device});
  final MockPavlokDevice device;

  @override
  State<_DemoSheet> createState() => _DemoSheetState();
}

class _DemoSheetState extends State<_DemoSheet> {
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.science_outlined,
                    size: 20, color: ZapTheme.progress),
                SizedBox(width: 10),
                Text('Demo controls',
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: ZapTheme.textPrimary)),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Induce the failures this app exists to survive.',
              style: TextStyle(fontSize: 12.5, color: ZapTheme.textSecondary),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link_off, color: ZapTheme.textSecondary),
              title: const Text('Drop link now',
                  style: TextStyle(fontSize: 14.5)),
              subtitle: const Text('Instant disconnect; reconnect succeeds',
                  style:
                      TextStyle(fontSize: 12, color: ZapTheme.textTertiary)),
              onTap: () {
                widget.device.forceDrop();
                Navigator.of(context).pop();
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.wifi_off, color: ZapTheme.textSecondary),
              title: const Text('Go out of range for 6s',
                  style: TextStyle(fontSize: 14.5)),
              subtitle: const Text(
                  'Several attempts fail — watch the back-off grow',
                  style:
                      TextStyle(fontSize: 12, color: ZapTheme.textTertiary)),
              onTap: () {
                widget.device.forceDrop(outOfRange: const Duration(seconds: 6));
                Navigator.of(context).pop();
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary:
                  const Icon(Icons.casino, color: ZapTheme.textSecondary),
              title: const Text('Random drops (chaos mode)',
                  style: TextStyle(fontSize: 14.5)),
              subtitle: const Text(
                  'Simulates real-world BLE flakiness every 20–45s',
                  style:
                      TextStyle(fontSize: 12, color: ZapTheme.textTertiary)),
              value: widget.device.chaosMode,
              onChanged: (v) => setState(() => widget.device.chaosMode = v),
            ),
          ],
        ),
      ),
    );
  }
}
