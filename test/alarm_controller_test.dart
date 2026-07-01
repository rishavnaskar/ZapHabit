import 'package:flutter_test/flutter_test.dart';
import 'package:zaphabit/data/local/outbox_store.dart';
import 'package:zaphabit/data/sync/sync_service.dart';
import 'package:zaphabit/device/gatt_profile.dart';
import 'package:zaphabit/device/pavlok_device.dart';
import 'package:zaphabit/features/alarm/alarm_controller.dart';

class _StubDevice implements PavlokDevice {
  final List<Stimulus> sent = [];

  @override
  String get id => 'stub';
  @override
  String get name => 'Stub';
  @override
  ConnectionStatus get currentStatus => ConnectionStatus.connected;
  @override
  Stream<ConnectionStatus> get status => const Stream.empty();
  @override
  Stream<DeviceTelemetry> get telemetry => const Stream.empty();
  @override
  Future<void> connect() async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> sendStimulus(Stimulus stimulus) async => sent.add(stimulus);
  @override
  void dispose() {}
}

void main() {
  late _StubDevice device;
  late SyncService sync;
  late AlarmController alarm;

  setUp(() {
    device = _StubDevice();
    sync = SyncService(
      device: device,
      reconnected: const Stream.empty(),
      store: InMemoryOutboxStore(),
    );
    alarm = AlarmController(
      sync: sync,
      stepInterval: const Duration(milliseconds: 30),
    );
  });

  tearDown(() {
    alarm.dispose();
    sync.dispose();
  });

  test('escalates beep → vibe → zap and repeats the last rung', () async {
    alarm.arm(DateTime.now()); // rings immediately
    await Future<void>.delayed(const Duration(milliseconds: 110));

    expect(device.sent.length, greaterThanOrEqualTo(4));
    expect(device.sent[0].type, StimulusType.beep);
    expect(device.sent[1].type, StimulusType.vibe);
    expect(device.sent[2].type, StimulusType.zap);
    expect(device.sent[3].type, StimulusType.zap,
        reason: 'last rung repeats until dismissed');
    expect(alarm.current.state, AlarmState.ringing);
    expect(alarm.current.stepIndex, 2, reason: 'step index clamps at the top');
  });

  test('dismiss stops the escalation', () async {
    alarm.arm(DateTime.now());
    await Future<void>.delayed(const Duration(milliseconds: 40));
    alarm.dismiss();
    final sentAtDismiss = device.sent.length;

    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(device.sent.length, sentAtDismiss,
        reason: 'nothing fires after dismissal');
    expect(alarm.current.state, AlarmState.idle);
  });

  test('cancel before ring means it never fires', () async {
    alarm.arm(DateTime.now().add(const Duration(milliseconds: 50)));
    expect(alarm.current.state, AlarmState.armed);
    alarm.cancel();

    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(device.sent, isEmpty);
    expect(alarm.current.state, AlarmState.idle);
  });

  test('re-arming replaces the previous alarm', () async {
    alarm.arm(DateTime.now().add(const Duration(milliseconds: 40)));
    alarm.arm(DateTime.now().add(const Duration(hours: 1)));

    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(device.sent, isEmpty,
        reason: 'first alarm was replaced before it rang');
    expect(alarm.current.state, AlarmState.armed);
  });

  test('dismiss when not ringing is a no-op', () {
    alarm.dismiss();
    expect(alarm.current.state, AlarmState.idle);
  });
}
