import '../../device/gatt_profile.dart';

/// An aversion rule: when a distracting app opens, fire a stimulus.
///
/// This is Pavlok's core loop — punish the habit at the exact moment it
/// happens, not in a review screen hours later.
class TriggerRule {
  const TriggerRule({
    required this.id,
    required this.appPackage,
    required this.appName,
    required this.stimulus,
    required this.intensity,
    required this.enabled,
    required this.createdAt,
  });

  final String id;
  final String appPackage;
  final String appName;
  final StimulusType stimulus;
  final int intensity;
  final bool enabled;
  final DateTime createdAt;

  TriggerRule copyWith({bool? enabled, StimulusType? stimulus, int? intensity}) =>
      TriggerRule(
        id: id,
        appPackage: appPackage,
        appName: appName,
        stimulus: stimulus ?? this.stimulus,
        intensity: intensity ?? this.intensity,
        enabled: enabled ?? this.enabled,
        createdAt: createdAt,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'app_package': appPackage,
        'app_name': appName,
        'stimulus': stimulus.index,
        'intensity': intensity,
        'enabled': enabled ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory TriggerRule.fromMap(Map<String, Object?> m) => TriggerRule(
        id: m['id']! as String,
        appPackage: m['app_package']! as String,
        appName: m['app_name']! as String,
        stimulus: StimulusType.values[m['stimulus']! as int],
        intensity: m['intensity']! as int,
        enabled: (m['enabled']! as int) == 1,
        createdAt:
            DateTime.fromMillisecondsSinceEpoch(m['created_at']! as int),
      );
}

/// A rule that fired: kept for the on-screen activity feed.
class TriggerFiring {
  const TriggerFiring({
    required this.rule,
    required this.at,
    required this.queued,
  });

  final TriggerRule rule;
  final DateTime at;

  /// True when the device was offline and the stimulus went to the outbox.
  final bool queued;
}
