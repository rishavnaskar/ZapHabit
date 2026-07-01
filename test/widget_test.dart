import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaphabit/app.dart';
import 'package:zaphabit/data/local/habit_store.dart';
import 'package:zaphabit/data/local/outbox_store.dart';
import 'package:zaphabit/data/local/trigger_store.dart';
import 'package:zaphabit/state/providers.dart';

void main() {
  Widget app() => ProviderScope(
        // In-memory stores — sqflite has no platform plugin under `flutter test`.
        overrides: [
          outboxStoreProvider.overrideWithValue(InMemoryOutboxStore()),
          habitStoreProvider.overrideWithValue(InMemoryHabitStore()),
          triggerStoreProvider.overrideWithValue(InMemoryTriggerStore()),
        ],
        child: const ZapHabitApp(),
      );

  testWidgets('boots to Habits home with seeded habits and a connection pill',
      (tester) async {
    await tester.pumpWidget(app());
    await tester.pump(); // post-frame: engines boot
    await tester.pump(const Duration(seconds: 1)); // connect + seed settle

    expect(find.text('ZapHabit'), findsOneWidget);
    expect(find.text('Wake up by 6:30'), findsOneWidget);
    expect(find.text('No doomscrolling after 11pm'), findsOneWidget);
    expect(find.text('Morning workout'), findsOneWidget);
    // Connection pill reflects the auto-connected simulator.
    expect(find.text('Connected'), findsOneWidget);
  });

  testWidgets('all four tabs render', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // NOTE: bounded pumps, not pumpAndSettle — the device screen's radar-ping
    // animation repeats forever, so the tree never "settles".
    await tester.tap(find.text('Triggers'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Open Instagram'), findsOneWidget);

    await tester.tap(find.text('Alarm'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('No alarm set'), findsOneWidget);
    expect(find.text('Demo: ring in 5s'), findsOneWidget);

    await tester.tap(find.text('Device'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Hold to zap'), findsOneWidget);
    expect(find.text('SIMULATOR'), findsOneWidget);
  });
}
