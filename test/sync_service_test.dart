import 'package:flutter_test/flutter_test.dart';
import 'package:zaphabit/data/local/outbox_store.dart';
import 'package:zaphabit/data/models/outbox_entry.dart';
import 'package:zaphabit/data/sync/sync_service.dart';
import 'package:zaphabit/device/gatt_profile.dart';
import 'package:zaphabit/device/pavlok_device.dart';

/// Minimal device whose connectedness is set directly by the test.
class _StubDevice implements PavlokDevice {
  ConnectionStatus _status = ConnectionStatus.disconnected;
  int sent = 0;

  void setConnected(bool v) =>
      _status = v ? ConnectionStatus.connected : ConnectionStatus.disconnected;

  @override
  String get id => 'stub';
  @override
  String get name => 'Stub';
  @override
  ConnectionStatus get currentStatus => _status;
  @override
  Stream<ConnectionStatus> get status => Stream<ConnectionStatus>.empty();
  @override
  Stream<DeviceTelemetry> get telemetry => Stream<DeviceTelemetry>.empty();
  @override
  Future<void> connect() async => _status = ConnectionStatus.connected;
  @override
  Future<void> disconnect() async => _status = ConnectionStatus.disconnected;
  @override
  Future<void> sendStimulus(Stimulus stimulus) async {
    if (_status != ConnectionStatus.connected) {
      throw const DeviceDisconnectedException();
    }
    sent++;
  }

  @override
  void dispose() {}
}

void main() {
  SyncService build(_StubDevice d, OutboxStore store,
          {Duration ttl = const Duration(seconds: 60)}) =>
      SyncService(
        device: d,
        reconnected: Stream<void>.empty(),
        store: store,
        ttl: ttl,
      );

  test('delivers immediately when connected', () async {
    final device = _StubDevice()..setConnected(true);
    final sync = build(device, InMemoryOutboxStore());

    final outcome =
        await sync.dispatch(const Stimulus(StimulusType.zap, intensity: 60));

    expect(outcome, DispatchOutcome.delivered);
    expect(device.sent, 1);
    expect(await sync.pendingCount(), 0);
  });

  test('queues when the link is down', () async {
    final device = _StubDevice(); // disconnected
    final sync = build(device, InMemoryOutboxStore());

    final outcome = await sync.dispatch(const Stimulus(StimulusType.zap));

    expect(outcome, DispatchOutcome.queued);
    expect(device.sent, 0);
    expect(await sync.pendingCount(), 1);
  });

  test('flush delivers everything queued while offline', () async {
    final device = _StubDevice();
    final sync = build(device, InMemoryOutboxStore());

    await sync.dispatch(const Stimulus(StimulusType.beep));
    await sync.dispatch(const Stimulus(StimulusType.vibe));
    expect(await sync.pendingCount(), 2);

    device.setConnected(true);
    await sync.flush();

    expect(device.sent, 2);
    expect(await sync.pendingCount(), 0);
    final recent = await sync.recent();
    expect(recent.every((e) => e.status == OutboxStatus.delivered), isTrue);
  });

  test('expires stale commands instead of firing them late', () async {
    final device = _StubDevice()..setConnected(true);
    final store = InMemoryOutboxStore();
    final sync = build(device, store, ttl: const Duration(seconds: 1));

    // A command created 5 minutes ago — well past its TTL.
    await store.add(OutboxEntry(
      id: 'stale',
      type: StimulusType.zap,
      intensity: 60,
      createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
    ));

    await sync.flush();

    expect(device.sent, 0,
        reason: 'a stale aversive stimulus must never fire late');
    final recent = await sync.recent();
    expect(recent.single.status, OutboxStatus.expired);
  });
}
