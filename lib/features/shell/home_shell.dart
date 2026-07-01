import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/status_ui.dart';
import '../../device/pavlok_device.dart';
import '../../state/providers.dart';
import '../alarm/alarm_screen.dart';
import '../device/device_screen.dart';
import '../habits/habits_screen.dart';
import '../triggers/triggers_screen.dart';

/// Root scaffold: bottom navigation over the four product areas.
///
/// Habits is home — the product leads with why it exists, and the device
/// plumbing lives one tab away (like every wearable companion app).
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => HomeShellState();
}

class HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Boot the engines once the tree is up: managed link, offline sync
      // (started inside its provider), and the trigger engine.
      ref.read(connectionManagerProvider).start();
      ref.read(triggerEngineProvider);
    });
  }

  void goToTab(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          HabitsScreen(),
          TriggersScreen(),
          AlarmScreen(),
          DeviceScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: goToTab,
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.local_fire_department_outlined),
              selectedIcon: Icon(Icons.local_fire_department),
              label: 'Habits'),
          NavigationDestination(
              icon: Icon(Icons.flash_on_outlined),
              selectedIcon: Icon(Icons.flash_on),
              label: 'Triggers'),
          NavigationDestination(
              icon: Icon(Icons.alarm_outlined),
              selectedIcon: Icon(Icons.alarm),
              label: 'Alarm'),
          NavigationDestination(
              icon: Icon(Icons.watch_outlined),
              selectedIcon: Icon(Icons.watch),
              label: 'Device'),
        ],
      ),
    );
  }
}

/// Compact link-state pill for app bars. Tapping it jumps to the Device tab,
/// so the connection is visible (and reachable) from anywhere.
class ConnectionPill extends ConsumerWidget {
  const ConnectionPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(connectionStatusProvider).value ??
        ConnectionStatus.disconnected;
    final color = StatusUi.color(status);
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () =>
          context.findAncestorStateOfType<HomeShellState>()?.goToTab(3),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 8, color: color),
            const SizedBox(width: 6),
            Text(
              StatusUi.label(status),
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
