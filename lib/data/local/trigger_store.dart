import 'package:sqflite/sqflite.dart';

import '../../device/gatt_profile.dart';
import '../models/trigger_rule.dart';
import 'app_database.dart';

/// Persistence boundary for aversion trigger rules.
abstract class TriggerStore {
  Future<List<TriggerRule>> rules();
  Future<void> upsert(TriggerRule rule);
  Future<void> seedIfEmpty();
}

class SqfliteTriggerStore implements TriggerStore {
  Future<Database> get _db => openAppDatabase();

  @override
  Future<List<TriggerRule>> rules() async {
    final rows =
        await (await _db).query('trigger_rules', orderBy: 'created_at ASC');
    return rows.map(TriggerRule.fromMap).toList();
  }

  @override
  Future<void> upsert(TriggerRule rule) async {
    await (await _db).insert('trigger_rules', rule.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> seedIfEmpty() async {
    final db = await _db;
    final count = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM trigger_rules')) ??
        0;
    if (count > 0) return;
    for (final rule in demoTriggerRules()) {
      await upsert(rule);
    }
  }
}

class InMemoryTriggerStore implements TriggerStore {
  final Map<String, TriggerRule> _rules = {};

  @override
  Future<List<TriggerRule>> rules() async {
    final list = _rules.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  @override
  Future<void> upsert(TriggerRule rule) async => _rules[rule.id] = rule;

  @override
  Future<void> seedIfEmpty() async {
    if (_rules.isNotEmpty) return;
    for (final rule in demoTriggerRules()) {
      _rules[rule.id] = rule;
    }
  }
}

List<TriggerRule> demoTriggerRules() {
  final created = DateTime(2026, 1, 1);
  return [
    TriggerRule(
      id: 'trigger-instagram',
      appPackage: 'com.instagram.android',
      appName: 'Instagram',
      stimulus: StimulusType.zap,
      intensity: 40,
      enabled: true,
      createdAt: created,
    ),
    TriggerRule(
      id: 'trigger-tiktok',
      appPackage: 'com.zhiliaoapp.musically',
      appName: 'TikTok',
      stimulus: StimulusType.vibe,
      intensity: 70,
      enabled: true,
      createdAt: created.add(const Duration(minutes: 1)),
    ),
    TriggerRule(
      id: 'trigger-x',
      appPackage: 'com.twitter.android',
      appName: 'X',
      stimulus: StimulusType.beep,
      intensity: 60,
      enabled: false,
      createdAt: created.add(const Duration(minutes: 2)),
    ),
  ];
}
