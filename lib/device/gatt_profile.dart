/// The BLE GATT contract shared between the app and a Pavlok-style device.
///
/// These UUIDs are the single source of truth for the wire protocol. The
/// reference ESP32 firmware (see `hardware/`) advertises the same service and
/// characteristics, so the real [BlePavlokDevice] driver talks to physical
/// hardware without a single code change.
class GattProfile {
  GattProfile._();

  /// Primary service exposing stimulus control + telemetry.
  static const String serviceUuid = '0000fe60-0000-1000-8000-00805f9b34fb';

  /// Write characteristic: app -> device stimulus commands.
  static const String stimulusCharUuid = '0000fe61-0000-1000-8000-00805f9b34fb';

  /// Notify characteristic: device -> app telemetry (battery, button, motion).
  static const String telemetryCharUuid = '0000fe62-0000-1000-8000-00805f9b34fb';

  /// Advertised name prefix used to identify our devices during a scan.
  static const String advertisedNamePrefix = 'Pavlok';
}

/// The three stimuli a Pavlok can deliver, in ascending intensity.
enum StimulusType { beep, vibe, zap }

/// A single stimulus command. [intensity] is a percentage (1..100) of the
/// device maximum for that stimulus type.
class Stimulus {
  const Stimulus(this.type, {this.intensity = 50});

  final StimulusType type;
  final int intensity;

  /// Wire encoding written to [GattProfile.stimulusCharUuid].
  /// Byte 0 = stimulus opcode, byte 1 = clamped intensity.
  List<int> toBytes() => [type.index, intensity.clamp(1, 100)];

  @override
  String toString() => '${type.name} @ $intensity%';
}
