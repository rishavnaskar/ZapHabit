import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zaphabit/device/connection_manager.dart';
import 'package:zaphabit/device/gatt_profile.dart';
import 'package:zaphabit/device/pavlok_device.dart';

/// A fully controllable device so the reconnection state machine can be tested
/// deterministically, with no timers or hardware.
class FakePavlokDevice implements PavlokDevice {
  final StreamController<ConnectionStatus> _statusCtrl =
      StreamController<ConnectionStatus>.broadcast();
  ConnectionStatus _status = ConnectionStatus.disconnected;

  /// Number of upcoming [connect] calls that should fail (out of range).
  int failNext = 0;
  int connectCalls = 0;

  @override
  String get id => 'fake';
  @override
  String get name => 'Fake';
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
    connectCalls++;
    _emit(ConnectionStatus.connecting);
    await Future<void>.microtask(() {});
    if (failNext > 0) {
      failNext--;
      // Per contract: throw without emitting `disconnected`.
      throw const DeviceDisconnectedException('out of range');
    }
    _emit(ConnectionStatus.connected);
  }

  @override
  Future<void> disconnect() async => _emit(ConnectionStatus.disconnected);

  @override
  Future<void> sendStimulus(Stimulus stimulus) async {
    if (_status != ConnectionStatus.connected) {
      throw const DeviceDisconnectedException();
    }
  }

  /// Simulate an unexpected loss of an established link.
  void emitSpontaneousDrop() => _emit(ConnectionStatus.disconnected);

  @override
  void dispose() => _statusCtrl.close();
}

void main() {
  ConnectionManager build(FakePavlokDevice device) => ConnectionManager(
        device,
        baseBackoff: const Duration(milliseconds: 1),
        maxBackoff: const Duration(milliseconds: 4),
      );

  test('start() connects and fires onConnected once', () async {
    final device = FakePavlokDevice();
    final manager = build(device);
    addTearDown(manager.dispose);

    final connected = <void>[];
    manager.onConnected.listen(connected.add);

    await manager.start();
    await pumpEventQueue();

    expect(manager.status, ConnectionStatus.connected);
    expect(connected, hasLength(1));
  });

  test('auto-reconnects after an unexpected drop', () async {
    final device = FakePavlokDevice();
    final manager = build(device);
    addTearDown(manager.dispose);

    final connected = <void>[];
    manager.onConnected.listen(connected.add);

    await manager.start();
    await pumpEventQueue();
    expect(manager.status, ConnectionStatus.connected);

    device.emitSpontaneousDrop();
    // Allow the back-off timer (≤4ms) to fire and reconnect.
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(manager.status, ConnectionStatus.connected);
    expect(connected, hasLength(2),
        reason: 'onConnected should fire again after recovery');
  });

  test('backs off across multiple failed attempts, then recovers', () async {
    final device = FakePavlokDevice()..failNext = 3;
    final manager = build(device);
    addTearDown(manager.dispose);

    await manager.start();
    // 1 initial + 3 failures then success = at least 4 connect() calls.
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(device.connectCalls, greaterThanOrEqualTo(4));
    expect(manager.status, ConnectionStatus.connected);
  });

  test('stop() halts reconnection and stays disconnected', () async {
    final device = FakePavlokDevice();
    final manager = build(device);
    addTearDown(manager.dispose);

    await manager.start();
    await pumpEventQueue();
    await manager.stop();

    final callsAfterStop = device.connectCalls;
    device.emitSpontaneousDrop();
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(manager.status, ConnectionStatus.disconnected);
    expect(device.connectCalls, callsAfterStop,
        reason: 'no reconnect attempts after an intentional stop');
  });
}
