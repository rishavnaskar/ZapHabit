import '../../device/gatt_profile.dart';

/// Delivery state of a queued device command.
enum OutboxStatus {
  /// Waiting for a live link to be delivered.
  pending,

  /// Successfully written to the device.
  delivered,

  /// Dropped without delivery because it outlived its TTL — we deliberately do
  /// not fire a *stale* aversive stimulus minutes after the fact.
  expired,
}

/// A durable, replayable device command.
///
/// Every stimulus the app issues is recorded here first, so nothing is lost if
/// the link is down when the user (or an alarm/trigger) fires it. This is the
/// data-durability half of the reliability story — the direct answer to the
/// "it loses my data when it disconnects" complaint.
class OutboxEntry {
  OutboxEntry({
    required this.id,
    required this.type,
    required this.intensity,
    required this.createdAt,
    this.status = OutboxStatus.pending,
    this.attempts = 0,
    this.deliveredAt,
    this.lastError,
  });

  final String id;
  final StimulusType type;
  final int intensity;
  final DateTime createdAt;
  final OutboxStatus status;
  final int attempts;
  final DateTime? deliveredAt;
  final String? lastError;

  Stimulus get stimulus => Stimulus(type, intensity: intensity);

  OutboxEntry copyWith({
    OutboxStatus? status,
    int? attempts,
    DateTime? deliveredAt,
    String? lastError,
  }) =>
      OutboxEntry(
        id: id,
        type: type,
        intensity: intensity,
        createdAt: createdAt,
        status: status ?? this.status,
        attempts: attempts ?? this.attempts,
        deliveredAt: deliveredAt ?? this.deliveredAt,
        lastError: lastError ?? this.lastError,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'type': type.index,
        'intensity': intensity,
        'created_at': createdAt.millisecondsSinceEpoch,
        'status': status.index,
        'attempts': attempts,
        'delivered_at': deliveredAt?.millisecondsSinceEpoch,
        'last_error': lastError,
      };

  factory OutboxEntry.fromMap(Map<String, Object?> m) => OutboxEntry(
        id: m['id']! as String,
        type: StimulusType.values[m['type']! as int],
        intensity: m['intensity']! as int,
        createdAt:
            DateTime.fromMillisecondsSinceEpoch(m['created_at']! as int),
        status: OutboxStatus.values[m['status']! as int],
        attempts: m['attempts']! as int,
        deliveredAt: m['delivered_at'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(m['delivered_at']! as int),
        lastError: m['last_error'] as String?,
      );
}
