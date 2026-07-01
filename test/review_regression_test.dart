// Regression tests for the race conditions found in code review. Each test
// pins one specific failure scenario; if a refactor reintroduces the race,
// the test name says exactly what broke.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zaphabit/data/local/outbox_store.dart';
import 'package:zaphabit/data/models/outbox_entry.dart';
import 'package:zaphabit/data/sync/sync_service.dart';
import 'package:zaphabit/device/connection_manager.dart';
import 'package:zaphabit/device/gatt_profile.dart';
import 'package:zaphabit/device/pavlok_device.dart';

/// Device whose connect/send operations can be gated by the test, so races
/// are exercised deterministically instead of with wall-clock sleeps.
class _GatedDevice implements PavlokDevice {
  final StreamController<ConnectionStatus> _statusCtrl =
      StreamController<ConnectionStatus>.broadcast();
  ConnectionStatus _status = ConnectionStatus.disconnected;

  /// When set, connect() waits on this before completing.
  Completer<void>? connectGate;

  /// When set, every sendStimulus() waits on the next completer in the list.
  final List<Completer<void>> sendGates = [];
  int _sendGateIndex = 0;

  final List<Stimulus> sent = [];
  int disconnectCalls = 0;
  bool failSends = false;

  void setConnected(bool v) =>
      _status = v ? ConnectionStatus.connected : ConnectionStatus.disconnected;

  @override
  String get id => 'gated';
  @override
  String get name => 'Gated';
  @override
  ConnectionStatus get currentStatus => _status;
  @override
  Stream<ConnectionStatus> get status => _statusCtrl.stream;
  @override
  Stream<DeviceTelemetry> get telemetry => const Stream.empty();

  void _emit(ConnectionStatus s) {
    _status = s;
    _statusCtrl.add(s);
  }

  @override
  Future<void> connect() async {
    _emit(ConnectionStatus.connecting);
    final gate = connectGate;
    if (gate != null) await gate.future;
    _emit(ConnectionStatus.connected);
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
    _emit(ConnectionStatus.disconnected);
  }

  @override
  Future<void> sendStimulus(Stimulus stimulus) async {
    if (_status != ConnectionStatus.connected || failSends) {
      throw const DeviceDisconnectedException();
    }
    if (_sendGateIndex < sendGates.length) {
      await sendGates[_sendGateIndex++].future;
    }
    sent.add(stimulus);
  }

  @override
  void dispose() => _statusCtrl.close();
}

void main() {
  group('SyncService', () {
    test('concurrent flush() calls never double-deliver a stimulus', () async {
      final device = _GatedDevice()..setConnected(true);
      final store = InMemoryOutboxStore();
      final sync = SyncService(
        device: device,
        reconnected: const Stream.empty(),
        store: store,
      );
      addTearDown(sync.dispose);

      // Two commands already queued (as if fired offline).
      for (var i = 0; i < 2; i++) {
        await store.add(OutboxEntry(
          id: 'e$i',
          type: StimulusType.zap,
          intensity: 50,
          createdAt: DateTime.now(),
        ));
      }

      // Gate the first delivery so flush #1 is mid-drain when #2 arrives.
      final gate = Completer<void>();
      device.sendGates.add(gate);

      final flush1 = sync.flush();
      final flush2 = sync.flush(); // must chain, not interleave
      gate.complete();
      await Future.wait([flush1, flush2]);

      expect(device.sent, hasLength(2),
          reason: 'each queued stimulus delivers exactly once');
      expect(await sync.pendingCount(), 0);
    });

    test('dispatch persists before sending — a send failure cannot lose data',
        () async {
      final device = _GatedDevice()
        ..setConnected(true)
        ..failSends = true; // claims connected, but every write fails
      final sync = SyncService(
        device: device,
        reconnected: const Stream.empty(),
        store: InMemoryOutboxStore(),
      );
      addTearDown(sync.dispose);

      final outcome = await sync.dispatch(const Stimulus(StimulusType.zap));

      expect(outcome, DispatchOutcome.queued);
      final entry = (await sync.recent()).single;
      expect(entry.status, OutboxStatus.pending);
      expect(entry.attempts, 1);
      expect(entry.lastError, isNotNull);
    });

    test('start() flushes an existing backlog when already connected',
        () async {
      final device = _GatedDevice()..setConnected(true);
      final store = InMemoryOutboxStore();
      await store.add(OutboxEntry(
        id: 'persisted',
        type: StimulusType.vibe,
        intensity: 70,
        createdAt: DateTime.now(),
      ));

      final sync = SyncService(
        device: device,
        reconnected: const Stream.empty(),
        store: store,
      );
      addTearDown(sync.dispose);
      sync.start();
      await pumpEventQueue();

      expect(device.sent, hasLength(1),
          reason: 'backlog from a previous run must not wait for a reconnect');
    });
  });

  group('ConnectionManager', () {
    test('stop() during an in-flight connect does not revive the link',
        () async {
      final device = _GatedDevice();
      final gate = Completer<void>();
      device.connectGate = gate;
      final manager = ConnectionManager(device);
      addTearDown(manager.dispose);

      var connectedEvents = 0;
      manager.onConnected.listen((_) => connectedEvents++);

      unawaited(manager.start()); // connect now blocked on the gate
      await pumpEventQueue();
      await manager.stop(); // user says stop while handshake is mid-flight

      gate.complete(); // handshake "succeeds" afterwards
      await pumpEventQueue();

      expect(manager.status, ConnectionStatus.disconnected,
          reason: 'a stopped manager must not flip back to connected');
      expect(connectedEvents, 0,
          reason: 'onConnected firing here would flush queued zaps post-stop');
      expect(device.disconnectCalls, greaterThanOrEqualTo(1),
          reason: 'the zombie session gets torn down');
    });
  });

  group('OutboxStore FIFO', () {
    test('same-millisecond entries keep insertion order', () async {
      final store = InMemoryOutboxStore();
      final now = DateTime.now();
      for (var i = 0; i < 5; i++) {
        await store.add(OutboxEntry(
          id: 'e$i',
          type: StimulusType.beep,
          intensity: 10 + i,
          createdAt: now, // identical timestamps
        ));
      }
      final pending = await store.pending();
      expect(pending.map((e) => e.id).toList(),
          ['e0', 'e1', 'e2', 'e3', 'e4']);
    });
  });
}
