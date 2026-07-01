import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

void main() {
  // Required before touching platform channels (sqflite) during startup.
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: ZapHabitApp()));
}
