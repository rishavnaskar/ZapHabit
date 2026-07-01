// Named constructor params can't be private initializing formals (`this._x`),
// so the explicit field assignments in the constructor are intentional.
// ignore_for_file: prefer_initializing_formals
import 'dart:async';

import '../../data/local/trigger_store.dart';
import '../../data/models/trigger_rule.dart';
import '../../data/sync/sync_service.dart';
import '../../device/gatt_profile.dart';
import 'app_event_source.dart';

/// Matches app-open events against the user's aversion rules and fires the
/// configured stimulus through the offline-first [SyncService].
///
/// Because delivery goes through the sync engine, a trigger that fires while
/// the wearable is out of range is queued durably — and, thanks to the outbox
/// TTL, silently expired rather than delivered late. The punishment either
/// lands in the moment or not at all.
class TriggerEngine {
  TriggerEngine({
    required AppEventSource source,
    required TriggerStore store,
    required SyncService sync,
    this.cooldown = const Duration(minutes: 2),
  })  : _source = source,
        _store = store,
        _sync = sync;

  final AppEventSource _source;
  final TriggerStore _store;
  final SyncService _sync;

  /// Minimum gap between firings of the same rule, so rapid app-switching
  /// doesn't machine-gun the user with zaps.
  final Duration cooldown;

  final Map<String, DateTime> _lastFired = {};
  final List<TriggerFiring> _recent = [];
  final StreamController<TriggerFiring> _firings =
      StreamController<TriggerFiring>.broadcast();
  StreamSubscription<AppOpenEvent>? _sub;

  /// Newest-first feed of rules that fired.
  List<TriggerFiring> get recent => List.unmodifiable(_recent);
  Stream<TriggerFiring> get firings => _firings.stream;

  /// Time left before [ruleId] may fire again, or null if it's ready now.
  Duration? cooldownRemaining(String ruleId) {
    final last = _lastFired[ruleId];
    if (last == null) return null;
    final remaining = cooldown - DateTime.now().difference(last);
    return remaining.isNegative ? null : remaining;
  }

  void start() {
    _sub ??= _source.events.listen(_onAppOpen);
  }

  Future<void> _onAppOpen(AppOpenEvent event) async {
    final rules = await _store.rules();
    for (final rule in rules) {
      if (!rule.enabled || rule.appPackage != event.packageName) continue;

      final last = _lastFired[rule.id];
      final now = DateTime.now();
      if (last != null && now.difference(last) < cooldown) continue;
      _lastFired[rule.id] = now;

      final outcome = await _sync
          .dispatch(Stimulus(rule.stimulus, intensity: rule.intensity));
      final firing = TriggerFiring(
        rule: rule,
        at: now,
        queued: outcome == DispatchOutcome.queued,
      );
      _recent.insert(0, firing);
      if (_recent.length > 50) _recent.removeLast();
      _firings.add(firing);
    }
  }

  void dispose() {
    _sub?.cancel();
    _firings.close();
  }
}
