import 'dart:async';
import 'dart:math';

import 'pavlok_device.dart';

enum LogLevel { info, warn, success, error }

/// One line in the live reliability log surfaced in the UI.
class ConnectionLogEntry {
  ConnectionLogEntry(this.message, this.level, this.time);
  final String message;
  final LogLevel level;
  final DateTime time;
}

/// Live view of an in-flight recovery, so the UI can show the back-off
/// happening ("Attempt 3 · retrying in 0.7s") instead of burying the app's
/// best behaviour in log lines.
class RetryState {
  const RetryState({
    required this.attempt,
    required this.delay,
    required this.firesAt,
    required this.pastDelaysMs,
  });

  /// The attempt number about to run (1-based).
  final int attempt;

  /// Back-off delay before that attempt.
  final Duration delay;
  final DateTime firesAt;

  /// Delays already waited this recovery, oldest first — charting these makes
  /// the exponential shape literally visible.
  final List<int> pastDelaysMs;
}

/// Wraps a raw [PavlokDevice] and guarantees the link stays up.
///
/// This is the core of the product. The single most common complaint in the
/// real Pavlok reviews is "it won't stay connected / won't reconnect / I lose
/// my data." The manager owns a small state machine: it remembers whether the
/// user *wants* to be connected, and whenever the underlying link drops
/// unexpectedly it retries with **exponential back-off + full jitter** until it
/// recovers — while emitting a human-readable log so the behaviour is visible
/// and, crucially, testable.
class ConnectionManager {
  ConnectionManager(
    this._device, {
    this.baseBackoff = const Duration(milliseconds: 500),
    this.maxBackoff = const Duration(seconds: 15),
    this.backoffFactor = 2.0,
  }) {
    _deviceSub = _device.status.listen(_onDeviceStatus);
  }

  final PavlokDevice _device;
  final Duration baseBackoff;
  final Duration maxBackoff;
  final double backoffFactor;

  final Random _random = Random();
  final StreamController<ConnectionStatus> _statusCtrl =
      StreamController<ConnectionStatus>.broadcast();
  final StreamController<ConnectionLogEntry> _logCtrl =
      StreamController<ConnectionLogEntry>.broadcast();
  final StreamController<void> _reconnectedCtrl =
      StreamController<void>.broadcast();

  StreamSubscription<ConnectionStatus>? _deviceSub;
  Timer? _retryTimer;
  int _attempt = 0;
  bool _wantConnected = false;
  ConnectionStatus _status = ConnectionStatus.disconnected;
  RetryState? _retry;
  final List<int> _pastDelaysMs = [];

  final List<ConnectionLogEntry> _history = [];

  /// Newest-first log history (bounded).
  List<ConnectionLogEntry> get history => List.unmodifiable(_history);

  ConnectionStatus get status => _status;
  Stream<ConnectionStatus> get statusStream => _statusCtrl.stream;
  Stream<ConnectionLogEntry> get logStream => _logCtrl.stream;

  /// Non-null while a recovery is in flight.
  RetryState? get retry => _retry;

  /// Fires every time the link (re)establishes. The sync engine listens here
  /// to flush any stimuli/events queued while offline.
  Stream<void> get onConnected => _reconnectedCtrl.stream;

  /// User intent: keep this link up, reconnecting as needed.
  Future<void> start() async {
    if (_wantConnected) return;
    _wantConnected = true;
    _attempt = 0;
    _log('Connecting to ${_device.name}…', LogLevel.info);
    await _tryConnect();
  }

  /// User intent: tear the link down and stop retrying.
  Future<void> stop() async {
    _wantConnected = false;
    _retryTimer?.cancel();
    _attempt = 0;
    _clearRetry();
    await _device.disconnect();
    _log('Disconnected (by you)', LogLevel.info);
  }

  bool _attemptInFlight = false;

  Future<void> _tryConnect() async {
    if (!_wantConnected || _attemptInFlight) return;
    _attemptInFlight = true;
    _retryTimer?.cancel();
    _setStatus(_attempt == 0
        ? ConnectionStatus.connecting
        : ConnectionStatus.reconnecting);
    try {
      await _device.connect();
      // Success is confirmed via the device's own `connected` event in
      // [_onDeviceStatus], keeping a single source of truth for the link state.
    } catch (e) {
      // Product voice, not a stack trace: exceptions are humanized before
      // they reach the on-screen history.
      final reason = e is DeviceDisconnectedException
          ? e.message.toLowerCase()
          : "couldn't reach device";
      _log('Attempt ${_attempt + 1} failed — $reason', LogLevel.error);
      _scheduleRetry();
    } finally {
      _attemptInFlight = false;
    }
  }

  void _scheduleRetry() {
    if (!_wantConnected) return;
    // Cancel any timer already armed (e.g. by a disconnect event racing this
    // attempt's failure) — exactly one retry timer may ever be live.
    _retryTimer?.cancel();
    if (_retry != null) _pastDelaysMs.add(_retry!.delay.inMilliseconds);
    _attempt++;
    final delay = _backoffFor(_attempt);
    _retry = RetryState(
      attempt: _attempt + 1,
      delay: delay,
      firesAt: DateTime.now().add(delay),
      pastDelaysMs: List.unmodifiable(_pastDelaysMs),
    );
    _setStatus(ConnectionStatus.reconnecting);
    _log(
      'Retrying in ${delay.inMilliseconds}ms (attempt ${_attempt + 1})',
      LogLevel.warn,
    );
    _retryTimer = Timer(delay, _tryConnect);
  }

  void _clearRetry() {
    _retry = null;
    _pastDelaysMs.clear();
  }

  /// Exponential back-off with *full jitter*: delay ∈ [base/2, min(cap, base·f^n)].
  /// Jitter avoids a thundering-herd of synchronized retries and is the
  /// standard AWS-recommended strategy.
  Duration _backoffFor(int attempt) {
    final expMs =
        baseBackoff.inMilliseconds * pow(backoffFactor, attempt - 1);
    final cappedMs = min(expMs, maxBackoff.inMilliseconds.toDouble());
    final jittered = _random.nextDouble() * cappedMs;
    return Duration(
      milliseconds: max(baseBackoff.inMilliseconds ~/ 2, jittered.round()),
    );
  }

  void _onDeviceStatus(ConnectionStatus s) {
    switch (s) {
      case ConnectionStatus.connected:
        if (!_wantConnected) {
          // A connect that was in flight when the user hit disconnect has
          // "succeeded" into a session nobody wants — tear it down instead of
          // silently reviving the link (and flushing queued stimuli) after an
          // explicit stop.
          unawaited(_device.disconnect());
          return;
        }
        if (_status == ConnectionStatus.connected) return; // duplicate event
        _retryTimer?.cancel();
        final wasRecovering = _attempt > 0;
        _attempt = 0;
        _clearRetry();
        _setStatus(ConnectionStatus.connected);
        _log(wasRecovering ? 'Reconnected ✓' : 'Connected ✓', LogLevel.success);
        if (!_reconnectedCtrl.isClosed) _reconnectedCtrl.add(null);
      case ConnectionStatus.disconnected:
        if (_wantConnected) {
          _log('Unexpected disconnect — recovering…', LogLevel.warn);
          _scheduleRetry();
        } else {
          _setStatus(ConnectionStatus.disconnected);
        }
      case ConnectionStatus.scanning:
      case ConnectionStatus.connecting:
      case ConnectionStatus.reconnecting:
        // Transient raw states are represented by the manager itself.
        break;
    }
  }

  void _setStatus(ConnectionStatus s) {
    _status = s;
    if (!_statusCtrl.isClosed) _statusCtrl.add(s);
  }

  void _log(String message, LogLevel level) {
    final entry = ConnectionLogEntry(message, level, DateTime.now());
    _history.insert(0, entry);
    if (_history.length > 200) _history.removeLast();
    if (!_logCtrl.isClosed) _logCtrl.add(entry);
  }

  void dispose() {
    // Stop the state machine before closing streams: an in-flight connect can
    // still fail (or succeed) after this point, and its callbacks must find a
    // manager that no longer wants the link — not closed controllers.
    _wantConnected = false;
    _retryTimer?.cancel();
    _deviceSub?.cancel();
    _statusCtrl.close();
    _logCtrl.close();
    _reconnectedCtrl.close();
  }
}
