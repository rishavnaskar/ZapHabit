import 'package:flutter/material.dart';

import 'core/theme.dart';
import 'features/shell/home_shell.dart';

class ZapHabitApp extends StatelessWidget {
  const ZapHabitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ZapHabit',
      debugShowCheckedModeBanner: false,
      theme: ZapTheme.light(),
      darkTheme: ZapTheme.dark(),
      themeMode: ThemeMode.dark,
      home: const HomeShell(),
    );
  }
}
