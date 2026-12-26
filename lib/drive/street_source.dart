import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'drive.dart';

class SourceLink extends StatelessWidget {
  const SourceLink(this.drive, this.label, this.url, {super.key});
  final Drive drive;
  final String label, url;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () async {
      if (!drive.visible || !drive.parked || !drive.routing.useCity) return;
      try {
        if (await launchUrl(Uri.parse(url))) return;
      } catch (_) {}
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Quelle nicht erreichbar.')),
        );
      }
    },
    child: Text(label),
  );
}
