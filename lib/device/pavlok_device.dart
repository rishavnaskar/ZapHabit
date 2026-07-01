import 'gatt_profile.dart';

/// Lifecycle of the link between the app and a Pavlok-style device.
///
/// A [PavlokDevice] only ever reports the *raw* link states
/// (`disconnected`, `scanning`, `connecting`, `connected`). The
/// `reconnecting` state is owned by [ConnectionManager], which layers
/// retry/back-off on top of the raw device.
enum ConnectionStatus {
  disconnected,
  scanning,
  connecting,
  connected,

  /// Link was lost unexpectedly; the manager is backing off and retrying.
  reconnecting,
}

/// Telemetry pushed by the device over its notify characteristic.
class DeviceTelemetry {
  const DeviceTelemetry({
    required this.batteryPercent,
    required this.rssi,
    this.buttonPressed = false,
  });

  final int batteryPercent;

  /// Signal strength in dBm. Closer to 0 is stronger (e.g. -45 is great, -85 poor).
  final int rssi;

  /// True on the tick where the device's physical button was pressed.
  final bool buttonPressed;
}

/// Thrown when a stimulus is requested but the link is down, so callers can
/// queue it for delivery on reconnect instead of silently dropping it.
class DeviceDisconnectedException implements Exception {
  const DeviceDisconnectedException([this.message = 'Device not connected']);
  final String message;
  @override
  String toString() => 'DeviceDisconnectedException: $message';
}

/// Driver abstraction over a physical Pavlok.
///
/// Two implementations exist: [MockPavlokDevice] (an in-app simulator that
/// reproduces real-world failure modes) and [BlePavlokDevice] (real
/// Bluetooth). Everything above this interface — the reliability layer, the
/// offline sync engine, and the entire UI — is identical whether or not
/// hardware is present. That is what lets the hard problem (a rock-solid link)
/// be built and demoed with zero hardware.
abstract class PavlokDevice {
  /// Stable identifier for this device (BLE id, or a fixed id for the mock).
  String get id;

  /// Human-readable name shown in the UI.
  String get name;

  /// The current raw link state.
  ConnectionStatus get currentStatus;

  /// Raw link-state transitions.
  Stream<ConnectionStatus> get status;

  /// Telemetry notifications from the device.
  Stream<DeviceTelemetry> get telemetry;

  /// Establish a link. Completes once connected, or throws on failure
  /// (e.g. the device is out of range).
  ///
  /// Contract: on failure this throws and does **not** emit a `disconnected`
  /// status — the link never reached `connected`, so retry is the caller's
  /// responsibility. A `disconnected` event is reserved for *unexpected* loss
  /// of an established link, which is what triggers auto-reconnect.
  Future<void> connect();

  /// Tear down the link intentionally.
  Future<void> disconnect();

  /// Deliver a stimulus. Throws [DeviceDisconnectedException] if the link is
  /// down, so the caller can enqueue it for retry.
  Future<void> sendStimulus(Stimulus stimulus);

  /// Release all resources (timers, streams, BLE handles).
  void dispose();
}
