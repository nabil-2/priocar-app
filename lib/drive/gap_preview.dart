import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'drive.dart';
import 'network_gaps.dart';
import 'route.dart';
import 'route_check.dart';

typedef OfflinePlan = ({
  List<PackageChoice> selected,
  int ready,
  int running,
  int skipped,
  bool wifi,
  List<Map> old,
});
typedef GapAction = Future<Map?> Function(String, Map);

Future<OfflinePlan> planPackages(
  List<Corridor> areas,
  int budget,
  DateTime at,
  GapAction request,
) async {
  final status = await request('status', {});
  if (status == null || status['areas'] is! List || status['free'] is! int) {
    throw const FormatException();
  }
  final saved = (status['areas'] as List).whereType<Map>().toList();
  bool pending(Map data) =>
      const {'queued', 'downloading', 'waiting'}.contains(data['state']);
  int ready = 0, running = 0, skipped = 0;
  final options = <PackageChoice>[];
  int available = (status['free'] as int) - 32000000;
  for (final entry in saved.where(pending)) {
    available -= entry['total'] is int ? entry['total'] as int : 0;
  }
  for (final area in areas) {
    final existing = saved.where((r) => containsBox(r, area.box));
    if (existing.any((r) => r['updated'] is int && r['updated'] > 0)) {
      ready++;
      continue;
    }
    if (existing.any(pending)) {
      running++;
      continue;
    }
    final estimate = await request('estimate', bounds(area.box));
    if (estimate == null ||
        estimate['valid'] != true ||
        estimate['roads'] is! int ||
        estimate['tiles'] is! int) {
      skipped++;
      continue;
    }
    final tiles = estimate['tiles'] as int, roads = estimate['roads'] as int;
    if (tiles <= 0 || roads < 0) {
      skipped++;
      continue;
    }
    // Additional room for dense tile data, indices and graph variation.
    final bytes = tiles * 2 + (roads * 1.1).ceil() + 2000000;
    options.add((area: area, bytes: bytes));
  }
  final selected = choosePackages(options, math.min(available, budget));
  final cutoff = at.subtract(const Duration(days: 90)).millisecondsSinceEpoch;
  return (
    selected: selected,
    ready: ready,
    running: running,
    skipped: skipped + options.length - selected.length,
    wifi: status['wifi'] == true,
    old: [
      for (final item in saved)
        if (item['corridorLimit'] is int &&
            item['corridorLimit'] > 0 &&
            item['updated'] is int &&
            item['updated'] > 0 &&
            item['updated'] <= cutoff &&
            item['state'] == 'ready' &&
            item['id'] is String &&
            item['name'] is String &&
            !areas.any((area) => containsBox(item, area.box)))
          item,
    ],
  );
}

class GapPreview extends StatefulWidget {
  const GapPreview(this.drive, this.route, {super.key});
  final Drive drive;
  final DriveRoute route;
  @override
  State<GapPreview> createState() => _GapState();
}

class _GapState extends State<GapPreview> {
  int budget = 500, epoch = 0;
  bool sending = false;
  bool get allowed =>
      mounted &&
      widget.drive.visible &&
      widget.drive.parked &&
      !widget.drive.demo;
  bool current(DriveRoute route, int token) =>
      allowed && route == widget.route && token == epoch;
  void report(String text) {
    if (mounted) {
      setState(() {
        epoch++;
        sending = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> queue(OfflinePlan plan) async {
    if (!allowed || sending || !plan.wifi) return;
    final route = widget.route, token = epoch;
    setState(() => sending = true);
    var count = 0;
    try {
      for (final item in plan.selected) {
        if (!current(route, token)) break;
        final id = await gapChannel.invokeMethod<String>('download', {
          ...bounds(item.area.box),
          'name': 'Streckenpaket ab km ${item.area.km}',
          'corridorLimit': item.bytes,
        });
        if (id == null || id.isEmpty) break;
        count++;
      }
    } catch (_) {
      /* Keep any areas already queued. */
    }
    report(
      '$count von ${plan.selected.length} vorgemerkt. Fortschritt unter Offlinekarten prüfen.',
    );
  }

  Future<void> remove(Map old) async {
    if (!allowed || sending) return;
    final route = widget.route, token = epoch;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Streckenpaket löschen?'),
        content: Text(
          '„${old["name"]}“ ist über 90 Tage alt. Andere Fahrten könnten es noch benötigen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Behalten'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (confirmed != true || !current(route, token) || sending) return;
    setState(() => sending = true);
    try {
      await gapChannel.invokeMethod<void>('removeCorridor', {'id': old['id']});
      report('Streckenpaket entfernt.');
    } catch (_) {
      report('Paket konnte nicht entfernt werden.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.drive, history = d.networkDiary;
    if (d.demo) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) => RouteCheck<OfflinePlan>(
        drive: d,
        route: widget.route,
        localOnly: true,
        title: 'Netzlücken & Offlinekarten',
        icon: Icons.signal_cellular_alt,
        disclosure:
            'Prüft lokal Start, Ziel und häufige Verbindungsfehler der ersten 300 km. Die laufende Route bleibt verfügbar. Für neue Wege brauchst du durchgängige Offlinekarten. Live-Daten laufen weiter ab.',
        selection: (budget, epoch, history.revision),
        controls: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Netzlücken lokal merken'),
              subtitle: Text(
                'Bei Fahrten je Gebiet etwa 1–2 km, nur Summen und letzter Messtag. Abschalten löscht die Statistik. ${history.length} Gebiete.',
              ),
              value: history.enabled,
              onChanged: sending ? null : history.configure,
            ),
            DropdownButton<int>(
              value: budget,
              isExpanded: true,
              items: [
                for (final size in [100, 500, 1000, 1500])
                  DropdownMenuItem(
                    value: size,
                    child: Text('Für neue Pakete · $size MB'),
                  ),
              ],
              onChanged: sending
                  ? null
                  : (v) {
                      if (v != null) setState(() => budget = v);
                    },
            ),
          ],
        ),
        query: (_) async {
          final at = d.now;
          return planPackages(
            corridors(widget.route, history, at),
            budget * 1000000,
            at,
            (action, args) => gapChannel.invokeMapMethod(action, args),
          );
        },
        describe: (plan, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${plan.ready} gespeichert · ${plan.running} in Arbeit · ${plan.skipped} außerhalb des Budgets oder nicht verfügbar',
            ),
            for (final entry in plan.selected)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Ab km ${entry.area.km} · bis ${(entry.bytes / 1000000).ceil()} MB',
                ),
                subtitle: Text(
                  entry.area.count > 0
                      ? '${entry.area.failures} von ${entry.area.count} Zeitfenstern mit Fehlern'
                      : 'Vorsorge für Start oder Ziel',
                ),
              ),
            if (plan.selected.isNotEmpty) ...[
              const Text(
                'OpenFreeMap und BRouter erhalten Gebietsanfragen. Nur über ein ungetaktetes Netz. Das Budget umfasst Reserven.',
              ),
              if (!plan.wifi) const Text('Warte auf ein ungetaktetes Netz.'),
              TextButton.icon(
                icon: const Icon(Icons.download_outlined),
                label: const Text('Streckenpakete laden'),
                onPressed: sending || !plan.wifi ? null : () => queue(plan),
              ),
            ],
            for (final old in plan.old.take(3))
              TextButton(
                onPressed: sending ? null : () => remove(old),
                child: Text('Älteres Paket prüfen · ${old["name"]}'),
              ),
          ],
        ),
      ),
    );
  }
}
