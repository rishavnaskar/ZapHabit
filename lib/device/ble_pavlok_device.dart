import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'gatt_profile.dart';
import 'pavlok_device.dart';

/// Real-Bluetooth implementation of [PavlokDevice], built on flutter_blue_plus.
///
/// Speaks the GATT contract in [GattProfile] — the same service the reference
/// ESP32 firmware (see `hardware/`) advertises — so swapping the app from the
/// in-app simulator to physical hardware is a one-line change in
/// `pavlokDeviceProvider`. All reconnection policy lives in
/// [ConnectionManager]; this driver deliberately does nothing clever: it
/// scans, connects, wires the two characteristics, and reports raw link state.
///
/// Per the [PavlokDevice.connect] contract, a failed connect throws without
/// emitting `disconnected`; only the unexpected loss of an *established* link
/// emits `disconnected` (which is what arms the manager's auto-reconnect).
class BlePavlokDevice implements PavlokDevice {
  BlePavlokDevice({this.scanTimeout = const Duration(seconds: 10)});

  final Duration scanTimeout;

  final StreamController<ConnectionStatus> _statusCtrl =
      StreamController<ConnectionStatus>.broadcast();
  final StreamController<DeviceTelemetry> _telemetryCtrl =
      StreamController<DeviceTelemetry>.broadcast();

  BluetoothDevice? _device;
  BluetoothCharacteristic? _stimulusChar;
  StreamSubscription<BluetoothConnectionState>? _connectionSub;
  StreamSubscription<List<int>>? _telemetrySub;
  ConnectionStatus _status = ConnectionStatus.disconnected;
  bool _established = false;

  @override
  String get id => _device?.remoteId.str ?? 'ble-unpaired';

  @override
  String get name =>
      _device?.platformName.isNotEmpty == true ? _device!.platformName : 'Pavlok';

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
    try {
      final device = _device ?? await _scan();
      _emit(ConnectionStatus.connecting);
      // License.nonprofit: personal / portfolio use per the FBP license.
      await device.connect(
          license: License.nonprofit, timeout: const Duration(seconds: 8));
      await _wireGatt(device);
      _device = device;
      _established = true;
      _emit(ConnectionStatus.connected);
      _watchLink(device);
    } on Exception {
      // Contract: no `disconnected` emission on a failed connect — the field
      // resets, the caller's catch owns the retry.
      _established = false;
      _status = ConnectionStatus.disconnected;
      rethrow;
    }
  }

  Future<BluetoothDevice> _scan() async {
    _emit(ConnectionStatus.scanning);
    final found = Completer<BluetoothDevice>();
    final sub = FlutterBluePlus.scanResults.listen((results) {
      for (final r in results) {
        final name = r.device.platformName;
        if (name.startsWith(GattProfile.advertisedNamePrefix) &&
            !found.isCompleted) {
          found.complete(r.device);
        }
      }
    });
    try {
      await FlutterBluePlus.startScan(
        withServices: [Guid(GattProfile.serviceUuid)],
        timeout: scanTimeout,
      );
      return await found.future.timeout(scanTimeout,
          onTimeout: () =>
              throw const DeviceDisconnectedException('No Pavlok found in range'));
    } finally {
      await FlutterBluePlus.stopScan();
      await sub.cancel();
    }
  }

  Future<void> _wireGatt(BluetoothDevice device) async {
    final services = await device.discoverServices();
    final service = services.firstWhere(
      (s) => s.uuid == Guid(GattProfile.serviceUuid),
      orElse: () =>
          throw const DeviceDisconnectedException('Pavlok service missing'),
    );

    _stimulusChar = service.characteristics.firstWhere(
      (c) => c.uuid == Guid(GattProfile.stimulusCharUuid),
      orElse: () =>
          throw const DeviceDisconnectedException('Stimulus characteristic missing'),
    );

    final telemetryChar = service.characteristics.firstWhere(
      (c) => c.uuid == Guid(GattProfile.telemetryCharUuid),
      orElse: () =>
          throw const DeviceDisconnectedException('Telemetry characteristic missing'),
    );
    await telemetryChar.setNotifyValue(true);
    await _telemetrySub?.cancel();
    _telemetrySub = telemetryChar.onValueReceived.listen(_onTelemetryBytes);
  }

  /// Wire format (see firmware): [battery 0-100, rssi as signed byte, button 0/1].
  void _onTelemetryBytes(List<int> bytes) {
    if (bytes.length < 3 || _telemetryCtrl.isClosed) return;
    _telemetryCtrl.add(DeviceTelemetry(
      batteryPercent: bytes[0].clamp(0, 100),
      rssi: bytes[1] > 127 ? bytes[1] - 256 : bytes[1],
      buttonPressed: bytes[2] == 1,
    ));
  }

  void _watchLink(BluetoothDevice device) {
    _connectionSub?.cancel();
    _connectionSub = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected && _established) {
        // Unexpected loss of an established link — this is the event that
        // arms ConnectionManager's back-off recovery.
        _established = false;
        _emit(ConnectionStatus.disconnected);
      }
    });
  }

  @override
  Future<void> disconnect() async {
    _established = false;
    await _connectionSub?.cancel();
    _connectionSub = null;
    await _device?.disconnect();
    _emit(ConnectionStatus.disconnected);
  }

  @override
  Future<void> sendStimulus(Stimulus stimulus) async {
    final char = _stimulusChar;
    if (_status != ConnectionStatus.connected || char == null) {
      throw const DeviceDisconnectedException();
    }
    try {
      await char.write(stimulus.toBytes(), withoutResponse: false);
    } on Exception catch (e) {
      throw DeviceDisconnectedException('Write failed: $e');
    }
  }

  @override
  void dispose() {
    _connectionSub?.cancel();
    _telemetrySub?.cancel();
    _device?.disconnect();
    _statusCtrl.close();
    _telemetryCtrl.close();
  }
}
