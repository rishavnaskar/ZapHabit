import 'package:flutter_test/flutter_test.dart';
import 'package:zaphabit/data/local/outbox_store.dart';
import 'package:zaphabit/data/local/trigger_store.dart';
import 'package:zaphabit/data/models/trigger_rule.dart';
import 'package:zaphabit/data/sync/sync_service.dart';
import 'package:zaphabit/device/gatt_profile.dart';
import 'package:zaphabit/device/pavlok_device.dart';
import 'package:zaphabit/features/triggers/app_event_source.dart';
import 'package:zaphabit/features/triggers/trigger_engine.dart';

class _StubDevice implements PavlokDevice {
  ConnectionStatus _status = ConnectionStatus.connected;
  final List<Stimulus> sent = [];

  void setConnected(bool v) =>
      _status = v ? ConnectionStatus.connected : ConnectionStatus.disconnected;

  @override
  String get id => 'stub';
  @override
  String get name => 'Stub';
  @override
  ConnectionStatus get currentStatus => _status;
  @override
  Stream<ConnectionStatus> get status => const Stream.empty();
  @override
  Stream<DeviceTelemetry> get telemetry => const Stream.empty();
  @override
  Future<void> connect() async => _status = ConnectionStatus.connected;
  @override
  Future<void> disconnect() async => _status = ConnectionStatus.disconnected;
  @override
  Future<void> sendStimulus(Stimulus stimulus) async {
    if (_status != ConnectionStatus.connected) {
      throw const DeviceDisconnectedException();
    }
    sent.add(stimulus);
  }

  @override
  void dispose() {}
}

void main() {
  late _StubDevice device;
  late SimulatedAppEventSource source;
  late InMemoryTriggerStore store;
  late SyncService sync;
  late TriggerEngine engine;

  TriggerRule rule({String pkg = 'com.instagram.android', bool enabled = true}) =>
      TriggerRule(
        id: 'r-$pkg',
        appPackage: pkg,
        appName: 'Instagram',
        stimulus: StimulusType.zap,
        intensity: 40,
        enabled: enabled,
        createdAt: DateTime(2026),
      );

  setUp(() {
    device = _StubDevice();
    source = SimulatedAppEventSource();
    store = InMemoryTriggerStore();
    sync = SyncService(
      device: device,
      reconnected: const Stream.empty(),
      store: InMemoryOutboxStore(),
    );
    engine = TriggerEngine(source: source, store: store, sync: sync);
    engine.start();
  });

  tearDown(() {
    engine.dispose();
    source.dispose();
    sync.dispose();
  });

  test('fires the matching rule when the app opens', () async {
    await store.upsert(rule());
    source.simulateOpen('com.instagram.android', 'Instagram');
    await pumpEventQueue();

    expect(device.sent, hasLength(1));
    expect(device.sent.single.type, StimulusType.zap);
    expect(device.sent.single.intensity, 40);
    expect(engine.recent.single.queued, isFalse);
  });

  test('ignores disabled rules and non-matching packages', () async {
    await store.upsert(rule(enabled: false));
    source.simulateOpen('com.instagram.android', 'Instagram');
    source.simulateOpen('com.spotify.music', 'Spotify');
    await pumpEventQueue();

    expect(device.sent, isEmpty);
    expect(engine.recent, isEmpty);
  });

  test('cooldown stops rapid re-fires of the same rule', () async {
    await store.upsert(rule());
    source.simulateOpen('com.instagram.android', 'Instagram');
    await pumpEventQueue();
    source.simulateOpen('com.instagram.android', 'Instagram');
    await pumpEventQueue();

    expect(device.sent, hasLength(1), reason: 'second open is inside cooldown');
  });

  test('queues the stimulus when the device is offline', () async {
    await store.upsert(rule());
    device.setConnected(false);
    source.simulateOpen('com.instagram.android', 'Instagram');
    await pumpEventQueue();

    expect(device.sent, isEmpty);
    expect(engine.recent.single.queued, isTrue);
    expect(await sync.pendingCount(), 1);
  });
}
