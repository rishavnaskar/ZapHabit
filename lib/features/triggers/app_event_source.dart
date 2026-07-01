import 'dart:async';

/// A foreground-app change on the phone.
class AppOpenEvent {
  const AppOpenEvent(this.packageName, this.appName);
  final String packageName;
  final String appName;
}

/// Source of "an app was just opened" events.
///
/// On real Android this is a small poller over `UsageStatsManager`
/// (requires the PACKAGE_USAGE_STATS special permission); iOS does not expose
/// foreground-app info to third parties at all, which is why stimulus control
/// there ships via Screen Time / Shortcuts instead. Both product constraints
/// are documented in the README; the demo uses [SimulatedAppEventSource] so
/// the full rule → stimulus → outbox loop is exercisable on any device.
abstract class AppEventSource {
  Stream<AppOpenEvent> get events;
  void dispose();
}

/// Demo source: app opens are injected from the UI ("Open Instagram" demo
/// buttons) rather than read from the OS.
class SimulatedAppEventSource implements AppEventSource {
  final StreamController<AppOpenEvent> _ctrl =
      StreamController<AppOpenEvent>.broadcast();

  @override
  Stream<AppOpenEvent> get events => _ctrl.stream;

  void simulateOpen(String packageName, String appName) {
    _ctrl.add(AppOpenEvent(packageName, appName));
  }

  @override
  void dispose() {
    _ctrl.close();
  }
}
