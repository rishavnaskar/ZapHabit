// Named constructor params can't be private initializing formals (`this._x`),
// so the explicit field assignments in the constructor below are intentional.
// ignore_for_file: prefer_initializing_formals
import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../device/gatt_profile.dart';
import '../../device/pavlok_device.dart';
import '../local/outbox_store.dart';
import '../models/outbox_entry.dart';

/// Outcome of a [SyncService.dispatch] call.
enum DispatchOutcome { delivered, queued }

/// Offline-first delivery of device commands.
///
/// Every stimulus goes through here. If the link is up it's written straight to
/// the device; if it's down it's persisted to the [OutboxStore] and delivered
/// automatically the next time [reconnected] fires. Commands that outlive [ttl]
/// are expired rather than delivered late — you don't want to be zapped for a
/// craving you already resisted five minutes ago.
class SyncService {
  SyncService({
    required PavlokDevice device,
    required Stream<void> reconnected,
    required OutboxStore store,
    this.ttl = const Duration(seconds: 60),
    Uuid? uuid,
  })  : _device = device,
        _reconnected = reconnected,
        _store = store,
        _uuid = uuid ?? const Uuid();

  final PavlokDevice _device;
  final Stream<void> _reconnected;
  final OutboxStore _store;
  final Duration ttl;
  final Uuid _uuid;

  StreamSubscription<void>? _reconnectSub;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  Future<void> _flushChain = Future<void>.value();

  /// Fires whenever the outbox changes, so the UI can refresh.
  Stream<void> get changes => _changes.stream;

  /// Begin flushing the queue on every reconnect. Also flushes immediately if
  /// the link is already up, so a backlog persisted from a previous run
  /// doesn't wait for the *next* reconnect.
  void start() {
    _reconnectSub = _reconnected.listen((_) => flush());
    if (_device.currentStatus == ConnectionStatus.connected) {
      unawaited(flush());
    }
  }

  /// Issue a stimulus. Delivers immediately if connected, otherwise queues it.
  ///
  /// Write-ahead: the command is persisted as pending *before* any delivery is
  /// attempted, so no failure mode — disconnect race, GATT write error, app
  /// death mid-send — can lose it. That ordering is the durability guarantee.
  Future<DispatchOutcome> dispatch(Stimulus stimulus) async {
    final entry = OutboxEntry(
      id: _uuid.v4(),
      type: stimulus.type,
      intensity: stimulus.intensity,
      createdAt: DateTime.now(),
    );
    await _store.add(entry);
    _notifyChanged();

    if (_device.currentStatus == ConnectionStatus.connected) {
      try {
        await _device.sendStimulus(stimulus);
        await _store.update(entry.copyWith(
            status: OutboxStatus.delivered,
            attempts: 1,
            deliveredAt: DateTime.now()));
        _notifyChanged();
        return DispatchOutcome.delivered;
      } on Exception catch (e) {
        // Disconnect race or a driver-level write error — either way the
        // entry is already durable; record the attempt and leave it queued.
        await _store.update(
            entry.copyWith(attempts: 1, lastError: e.toString()));
        _notifyChanged();
      }
    }
    return DispatchOutcome.queued;
  }

  /// Attempt to deliver every pending command, oldest first.
  ///
  /// Serialized: concurrent calls (e.g. two rapid reconnects) chain instead of
  /// interleaving — otherwise both could read the same pending entry before
  /// either marks it delivered, and the user gets zapped twice.
  Future<void> flush() {
    return _flushChain = _flushChain.then((_) => _drain());
  }

  Future<void> _drain() async {
    final items = await _store.pending();
    var changed = false;

    for (final entry in items) {
      if (DateTime.now().difference(entry.createdAt) > ttl) {
        await _store.update(entry.copyWith(status: OutboxStatus.expired));
        changed = true;
        continue;
      }
      try {
        await _device.sendStimulus(entry.stimulus);
        await _store.update(entry.copyWith(
          status: OutboxStatus.delivered,
          attempts: entry.attempts + 1,
          deliveredAt: DateTime.now(),
        ));
        changed = true;
      } on Exception catch (e) {
        // Link dropped (or write failed) mid-flush; leave it pending for the
        // next attempt.
        await _store.update(entry.copyWith(
            attempts: entry.attempts + 1, lastError: e.toString()));
        changed = true;
        break;
      }
    }

    if (changed) _notifyChanged();
  }

  void _notifyChanged() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<List<OutboxEntry>> recent() => _store.recent();

  Future<int> pendingCount() async => (await _store.pending()).length;

  void dispose() {
    _reconnectSub?.cancel();
    _changes.close();
  }
}
