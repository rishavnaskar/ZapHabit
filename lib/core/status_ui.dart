import 'package:flutter/material.dart';

import '../device/pavlok_device.dart';

/// Presentation helpers for [ConnectionStatus] — colour, label and icon — kept
/// in one place so every screen renders the link state consistently.
class StatusUi {
  StatusUi._();

  static Color color(ConnectionStatus s) {
    switch (s) {
      case ConnectionStatus.connected:
        return const Color(0xFF35C759);
      case ConnectionStatus.connecting:
      case ConnectionStatus.scanning:
        return const Color(0xFFFFC24B);
      case ConnectionStatus.reconnecting:
        return const Color(0xFFFF8A3D);
      case ConnectionStatus.disconnected:
        return const Color(0xFF8A8A8E);
    }
  }

  static String label(ConnectionStatus s) {
    switch (s) {
      case ConnectionStatus.connected:
        return 'Connected';
      case ConnectionStatus.connecting:
        return 'Connecting…';
      case ConnectionStatus.scanning:
        return 'Scanning…';
      case ConnectionStatus.reconnecting:
        return 'Reconnecting…';
      case ConnectionStatus.disconnected:
        return 'Disconnected';
    }
  }

  static IconData icon(ConnectionStatus s) {
    switch (s) {
      case ConnectionStatus.connected:
        return Icons.bluetooth_connected;
      case ConnectionStatus.connecting:
      case ConnectionStatus.scanning:
        return Icons.bluetooth_searching;
      case ConnectionStatus.reconnecting:
        return Icons.sync;
      case ConnectionStatus.disconnected:
        return Icons.bluetooth_disabled;
    }
  }

  /// Maps RSSI (dBm) to a 0–4 bar strength.
  static int signalBars(int rssi) {
    if (rssi >= -55) return 4;
    if (rssi >= -65) return 3;
    if (rssi >= -75) return 2;
    if (rssi >= -85) return 1;
    return 0;
  }
}
