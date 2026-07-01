import 'package:flutter/material.dart';

import 'theme.dart';

/// Uppercase micro-header above each section — the one typographic move that
/// restructures the page scan (design review #7).
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 10),
      child: Row(
        children: [
          Text(title.toUpperCase(), style: ZapTheme.sectionHeader),
          if (trailing != null) ...[const Spacer(), trailing!],
        ],
      ),
    );
  }
}

/// Floating snackbar with a leading icon, so queued-vs-delivered lands
/// without reading the text.
void showZapSnack(
  BuildContext context,
  String message, {
  IconData icon = Icons.check_circle,
  Color color = ZapTheme.good,
}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    duration: const Duration(milliseconds: 1400),
    content: Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
      ],
    ),
  ));
}
