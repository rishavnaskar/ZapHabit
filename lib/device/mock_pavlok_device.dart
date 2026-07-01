// Named constructor params can't be private initializing formals (`this._x`).
// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:math';

import 'gatt_profile.dart';
import 'pavlok_device.dart';

/// In-app simulator that stands in for real hardware.
///
/// It faithfully reproduces the failure modes users actually complain about in
/// the Pavlok app reviews — spontaneous drops, out-of-range windows that take
/// several attempts to recover, battery drain, RSSI jitter — so the entire
/// reliability layer and UI can be built and demoed with no device attached.
/// At runtime it is a drop-in for `BlePavlokDevice` behind [PavlokDevice].
class MockPavlokDevice implements PavlokDevice {
  MockPavlokDevice({bool chaosMode = false}) : _chaosMode = chaosMode;

  final Random _random = Random();
  final StreamController<ConnectionStatus> _statusCtrl =
      StreamController<ConnectionStatus>.broadcast();
  final StreamController<DeviceTelemetry> _telemetryCtrl =
      StreamController<DeviceTelemetry>.broadcast();

  ConnectionStatus _status = ConnectionStatus.disconnected;
  Timer? _telemetryTimer;
  Timer? _spontaneousDropTimer;

  /// Increments on every connect/disconnect so an in-flight [connect] can
  /// detect it was superseded (e.g. the user hit disconnect mid-handshake)
  /// and abort instead of "succeeding" into a dead session.
  int _generation = 0;

  /// While `now` is before this instant, [connect] fails — modelling a device
  /// that is powered off or out of Bluetooth range.
  DateTime _outOfRangeUntil = DateTime.fromMillisecondsSinceEpoch(0);

  bool _chaosMode;

  int _battery = 82;
  int _rssi = -55;

  /// Chaos mode: when on, the simulator drops the link at random 20–45s
  /// intervals to reproduce real-world BLE flakiness. Off by default so the
  /// link is only ever lost when the demo deliberately loses it.
  bool get chaosMode => _chaosMode;
  set chaosMode(bool value) {
    _chaosMode = value;
    if (value && _status == ConnectionStatus.connected) {
      _scheduleSpontaneousDrop();
    } else if (!value) {
      _spontaneousDropTimer?.cancel();
    }
  }

  @override
  String get id => 'mock-pavlok-3';

  @override
  String get name => 'Pavlok 3 (Simulator)';

  @override
  ConnectionStatus get currentStatus => _status;

  @override
  Stream<ConnectionStatus> get status => _statusCtrl.stream;

  @override
  Stream<DeviceTelemetry> get telemetry => _telemetryCtrl.stream;

  void _emit(ConnectionStatus s) {
    _status = s;
    if (!_statusCtrl.isClosed) _statusCtrl.add(s);
  }

  @override
  Future<void> connect() async {
    final generation = ++_generation;
    _emit(ConnectionStatus.connecting);
    // Model scan + GATT handshake latency.
    await Future<void>.delayed(Duration(milliseconds: 300 + _random.nextInt(400)));

    // Superseded mid-handshake (disconnect() or a newer connect() ran):
    // abort without emitting — this attempt no longer owns the link state.
    if (generation != _generation) {
      throw const DeviceDisconnectedException('Connection attempt superseded');
    }

    if (DateTime.now().isBefore(_outOfRangeUntil)) {
      // Contract: a failed connect throws WITHOUT emitting `disconnected` — the
      // link never reached `connected`, so only the caller's catch handles the
      // retry. Emitting here too would double-schedule the back-off. The field
      // still resets so currentStatus doesn't report a stale `connecting`.
      _status = ConnectionStatus.disconnected;
      throw const DeviceDisconnectedException('Device out of range');
    }

    _emit(ConnectionStatus.connected);
    _startTelemetry();
    if (_chaosMode) _scheduleSpontaneousDrop();
  }

  @override
  Future<void> disconnect() async {
    _generation++;
    _spontaneousDropTimer?.cancel();
    _telemetryTimer?.cancel();
    _emit(ConnectionStatus.disconnected);
  }

  @override
  Future<void> sendStimulus(Stimulus stimulus) async {
    if (_status != ConnectionStatus.connected) {
      throw const DeviceDisconnectedException();
    }
    // Model the round-trip of writing the stimulus characteristic.
    await Future<void>.delayed(const Duration(milliseconds: 120));
    // Reflect the actuation back on telemetry so the UI shows the device react.
    _telemetryCtrl.add(_snapshot(buttonPressed: true));
  }

  /// Demo hook: force a disconnect. Pass [outOfRange] to keep [connect]
  /// failing for that window, so [ConnectionManager] visibly backs off across
  /// several attempts before recovering.
  void forceDrop({Duration outOfRange = Duration.zero}) {
    _generation++;
    _outOfRangeUntil = DateTime.now().add(outOfRange);
    _spontaneousDropTimer?.cancel();
    _telemetryTimer?.cancel();
    _emit(ConnectionStatus.disconnected);
  }

  void _scheduleSpontaneousDrop() {
    _spontaneousDropTimer?.cancel();
    // A real-world-style drop 20–45s in, so reconnection is observable.
    final delay = Duration(seconds: 20 + _random.nextInt(25));
    _spontaneousDropTimer = Timer(delay, () {
      if (_status == ConnectionStatus.connected) {
        _generation++;
        _emit(ConnectionStatus.disconnected);
      }
    });
  }

  void _startTelemetry() {
    _telemetryTimer?.cancel();
    _telemetryCtrl.add(_snapshot());
    _telemetryTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_status != ConnectionStatus.connected) return;
      // Slow battery drain + RSSI jitter around -55 dBm.
      if (_random.nextInt(10) == 0 && _battery > 0) _battery--;
      _rssi = (-55 + _random.nextInt(15) - 7).clamp(-90, -35);
      _telemetryCtrl.add(_snapshot());
    });
  }

  DeviceTelemetry _snapshot({bool buttonPressed = false}) => DeviceTelemetry(
        batteryPercent: _battery,
        rssi: _rssi,
        buttonPressed: buttonPressed,
      );

  @override
  void dispose() {
    _spontaneousDropTimer?.cancel();
    _telemetryTimer?.cancel();
    _statusCtrl.close();
    _telemetryCtrl.close();
  }
}
