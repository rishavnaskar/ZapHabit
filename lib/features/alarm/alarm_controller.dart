// Named constructor params can't be private initializing formals (`this._x`).
// ignore_for_file: prefer_initializing_formals
import 'dart:async';

import '../../data/sync/sync_service.dart';
import '../../device/gatt_profile.dart';

enum AlarmState { idle, armed, ringing }

/// One rung of the wake-up ladder.
class EscalationStep {
  const EscalationStep(this.stimulus, this.label);
  final Stimulus stimulus;
  final String label;
}

/// The Shock Clock ladder: polite, then insistent, then non-negotiable.
/// The last rung repeats until the alarm is dismissed.
const defaultEscalation = [
  EscalationStep(Stimulus(StimulusType.beep, intensity: 70), 'Gentle beep'),
  EscalationStep(Stimulus(StimulusType.vibe, intensity: 85), 'Strong vibration'),
  EscalationStep(Stimulus(StimulusType.zap, intensity: 50), 'Zap — get up!'),
];

/// Point-in-time view of the alarm for the UI.
class AlarmSnapshot {
  const AlarmSnapshot({
    required this.state,
    this.fireAt,
    this.stepIndex = -1,
  });

  final AlarmState state;
  final DateTime? fireAt;

  /// Index into the escalation ladder while ringing (-1 otherwise). Clamped to
  /// the last rung once the ladder tops out.
  final int stepIndex;
}

/// Session-scoped escalating alarm.
///
/// Runs the escalation through [SyncService] like every other stimulus, so
/// even the alarm participates in the offline-durability story. Scheduling
/// survives only while the app runs — production wake-ups belong to
/// `AlarmManager`/`UNNotification` + on-device alarm state, which is exactly
/// how the real Shock Clock keeps ringing when the phone is asleep (documented
/// as future work in the README).
class AlarmController {
  AlarmController({
    required SyncService sync,
    this.escalation = defaultEscalation,
    this.stepInterval = const Duration(seconds: 10),
  }) : _sync = sync;

  final SyncService _sync;
  final List<EscalationStep> escalation;

  /// Gap between rungs of the ladder. Short by design so a demo (and a test)
  /// can show the full beep→vibe→zap arc in seconds.
  final Duration stepInterval;

  final StreamController<AlarmSnapshot> _snapshots =
      StreamController<AlarmSnapshot>.broadcast();

  AlarmSnapshot _current = const AlarmSnapshot(state: AlarmState.idle);
  Timer? _armTimer;
  Timer? _stepTimer;
  int _step = -1;

  AlarmSnapshot get current => _current;
  Stream<AlarmSnapshot> get snapshots => _snapshots.stream;

  /// Arm the alarm for [fireAt]. Re-arming replaces any existing alarm.
  void arm(DateTime fireAt) {
    _stopTimers();
    _emit(AlarmSnapshot(state: AlarmState.armed, fireAt: fireAt));
    final delay = fireAt.difference(DateTime.now());
    _armTimer = Timer(delay.isNegative ? Duration.zero : delay, _ring);
  }

  /// Cancel an armed alarm (before it rings).
  void cancel() {
    _stopTimers();
    _emit(const AlarmSnapshot(state: AlarmState.idle));
  }

  /// Dismiss a ringing alarm — the user is up.
  void dismiss() {
    if (_current.state != AlarmState.ringing) return;
    _stopTimers();
    _emit(const AlarmSnapshot(state: AlarmState.idle));
  }

  void _ring() {
    _step = -1;
    _nextStep();
    _stepTimer = Timer.periodic(stepInterval, (_) => _nextStep());
  }

  void _nextStep() {
    // Climb the ladder, then repeat the last rung until dismissed.
    _step = (_step + 1).clamp(0, escalation.length - 1);
    _emit(AlarmSnapshot(
      state: AlarmState.ringing,
      fireAt: _current.fireAt,
      stepIndex: _step,
    ));
    // Fire-and-forget: delivery (or queueing) is the sync engine's problem.
    unawaited(_sync.dispatch(escalation[_step].stimulus));
  }

  void _emit(AlarmSnapshot s) {
    _current = s;
    _snapshots.add(s);
  }

  void _stopTimers() {
    _armTimer?.cancel();
    _stepTimer?.cancel();
    _armTimer = null;
    _stepTimer = null;
    _step = -1;
  }

  void dispose() {
    _stopTimers();
    _snapshots.close();
  }
}
