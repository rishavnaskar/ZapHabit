import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/habit_store.dart';
import '../data/local/outbox_store.dart';
import '../data/local/trigger_store.dart';
import '../data/models/habit.dart';
import '../data/models/outbox_entry.dart';
import '../data/models/trigger_rule.dart';
import '../data/sync/sync_service.dart';
import '../device/connection_manager.dart';
import '../device/mock_pavlok_device.dart';
import '../device/pavlok_device.dart';
import '../features/alarm/alarm_controller.dart';
import '../features/triggers/app_event_source.dart';
import '../features/triggers/trigger_engine.dart';

// ─── Device & link ──────────────────────────────────────────────────────────

/// The active device driver.
///
/// Today this is the in-app [MockPavlokDevice]. Swapping to real hardware is a
/// one-line change here (`BlePavlokDevice()`) — everything downstream depends
/// only on [PavlokDevice].
final pavlokDeviceProvider = Provider<PavlokDevice>((ref) {
  final device = MockPavlokDevice();
  ref.onDispose(device.dispose);
  return device;
});

/// Owns the reconnection state machine over the active device.
final connectionManagerProvider = Provider<ConnectionManager>((ref) {
  final manager = ConnectionManager(ref.watch(pavlokDeviceProvider));
  ref.onDispose(manager.dispose);
  return manager;
});

/// Effective link status. Seeds with the current value so late subscribers
/// (new screens, hot reload) don't sit in loading and misreport the link.
final connectionStatusProvider = StreamProvider<ConnectionStatus>((ref) async* {
  final manager = ref.watch(connectionManagerProvider);
  yield manager.status;
  yield* manager.statusStream;
});

/// Live view of an in-flight recovery (attempt, back-off delay, countdown),
/// refreshed on every status transition.
final retryStateProvider = Provider<RetryState?>((ref) {
  ref.watch(connectionStatusProvider);
  return ref.watch(connectionManagerProvider).retry;
});

/// Live device telemetry (battery, signal, button).
final telemetryProvider = StreamProvider<DeviceTelemetry>((ref) {
  return ref.watch(pavlokDeviceProvider).telemetry;
});

/// The reliability log, newest-first. Re-emits the full history on each entry
/// so the list view stays in sync with a single subscription.
final connectionLogProvider =
    StreamProvider<List<ConnectionLogEntry>>((ref) async* {
  final manager = ref.watch(connectionManagerProvider);
  yield manager.history;
  await for (final _ in manager.logStream) {
    yield manager.history;
  }
});

// ─── Offline-first delivery ────────────────────────────────────────────────

/// Durable command outbox (SQLite in the app).
final outboxStoreProvider = Provider<OutboxStore>((ref) => SqfliteOutboxStore());

/// Offline-first delivery engine. Flushes the outbox on every reconnect.
final syncServiceProvider = Provider<SyncService>((ref) {
  final service = SyncService(
    device: ref.watch(pavlokDeviceProvider),
    reconnected: ref.watch(connectionManagerProvider).onConnected,
    store: ref.watch(outboxStoreProvider),
  );
  service.start();
  ref.onDispose(service.dispose);
  return service;
});

/// Recent outbox entries (newest first). Subscribes to changes *before* the
/// initial read so an update landing in that gap is never dropped.
final outboxProvider = StreamProvider<List<OutboxEntry>>((ref) async* {
  final service = ref.watch(syncServiceProvider);
  final changes = StreamIterator<void>(service.changes);
  try {
    yield await service.recent();
    while (await changes.moveNext()) {
      yield await service.recent();
    }
  } finally {
    await changes.cancel();
  }
});

// ─── Habits ────────────────────────────────────────────────────────────────

final habitStoreProvider = Provider<HabitStore>((ref) => SqfliteHabitStore());

/// All habits with their stats. Invalidate to refresh after a check-in.
final habitsProvider = FutureProvider<List<HabitWithStats>>((ref) async {
  final store = ref.watch(habitStoreProvider);
  await store.seedIfEmpty();
  final today = dayKey(DateTime.now());
  return [
    for (final habit in await store.habits())
      HabitWithStats(
        habit: habit,
        doneDays: await store.doneDays(habit.id),
        today: today,
      ),
  ];
});

// ─── Aversion triggers ─────────────────────────────────────────────────────

final triggerStoreProvider =
    Provider<TriggerStore>((ref) => SqfliteTriggerStore());

/// Demo source of "app was opened" events; the trigger screen injects
/// simulated opens through this.
final appEventSourceProvider = Provider<SimulatedAppEventSource>((ref) {
  final source = SimulatedAppEventSource();
  ref.onDispose(source.dispose);
  return source;
});

final triggerEngineProvider = Provider<TriggerEngine>((ref) {
  final engine = TriggerEngine(
    source: ref.watch(appEventSourceProvider),
    store: ref.watch(triggerStoreProvider),
    sync: ref.watch(syncServiceProvider),
  );
  engine.start();
  ref.onDispose(engine.dispose);
  return engine;
});

/// All trigger rules. Invalidate to refresh after an edit.
final triggerRulesProvider = FutureProvider<List<TriggerRule>>((ref) async {
  final store = ref.watch(triggerStoreProvider);
  await store.seedIfEmpty();
  return store.rules();
});

/// Newest-first feed of trigger firings for the activity list.
final triggerFiringsProvider =
    StreamProvider<List<TriggerFiring>>((ref) async* {
  final engine = ref.watch(triggerEngineProvider);
  yield engine.recent;
  await for (final _ in engine.firings) {
    yield engine.recent;
  }
});

// ─── Alarm ─────────────────────────────────────────────────────────────────

final alarmControllerProvider = Provider<AlarmController>((ref) {
  final controller = AlarmController(sync: ref.watch(syncServiceProvider));
  ref.onDispose(controller.dispose);
  return controller;
});

final alarmProvider = StreamProvider<AlarmSnapshot>((ref) async* {
  final controller = ref.watch(alarmControllerProvider);
  yield controller.current;
  yield* controller.snapshots;
});
