import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'lanes.dart';
import 'signals.dart';

String _key(String s) => s
    .toLowerCase()
    .replaceAll('ß', 'ss')
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue');

/// The directory is local. A manual sample reads just the requested group
/// without changing GPS, the active route, or the live driving display.
class CoveragePage extends StatefulWidget {
  const CoveragePage(this.catalog, {super.key, this.sample = hamburgHistory});
  final LaneCatalog catalog;
  final Future<History> Function(http.Client, int) sample;

  @override
  State<CoveragePage> createState() => _CoverageState();
}

class _CoverageState extends State<CoveragePage> {
  final groups = <String, Map<String, Lane>>{};
  final regions = <String, int>{};
  final client = http.Client();
  String? selected;
  String search = '';

  @override
  void initState() {
    super.initState();
    for (final lane in widget.catalog.lanes) {
      final mapping = groups.putIfAbsent(lane.junction, () => {});
      if (mapping.isEmpty) {
        regions.update(
          widget.catalog.areaOf(lane),
          (n) => n + 1,
          ifAbsent: () => 1,
        );
      }
      mapping.putIfAbsent(lane.group, () => lane);
    }
  }

  @override
  void dispose() {
    client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    final results =
        groups.values.where((group) {
            final lane = group.values.first;
            final region = catalog.areaOf(lane);
            return (selected == null || selected == region) &&
                _key('$region ${lane.name} ${lane.junction}').contains(search);
          }).toList()
          ..sort((a, b) => a.values.first.name.compareTo(b.values.first.name));
    return Scaffold(
      appBar: AppBar(title: const Text('Live-Ampeln')),
      body: SafeArea(
        child: ListView.builder(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          itemCount: results.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${groups.length} Kreuzungen im Katalog',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Hamburg liefert die Schaltzeiten. In den Nachbarstädten sind nur einzelne Grenzkreuzungen erfasst. Meldungen können ausfallen.',
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    onChanged: (value) =>
                        setState(() => search = _key(value.trim())),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Stadt, Straße oder Nummer',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final entry in regions.entries)
                        FilterChip(
                          label: Text('${entry.key} · ${entry.value}'),
                          selected: selected == entry.key,
                          onSelected: (on) =>
                              setState(() => selected = on ? entry.key : null),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    results.isEmpty
                        ? 'Keine Kreuzung im Katalog gefunden.'
                        : 'Kreuzung aufklappen und eine Signalgruppe einmalig abrufen.',
                  ),
                  const SizedBox(height: 8),
                ],
              );
            }
            final group = results[index - 1], lane = group.values.first;
            final area = catalog.areaOf(lane);
            return ExpansionTile(
              key: ValueKey(lane.junction),
              tilePadding: EdgeInsets.zero,
              title: Text(lane.name.replaceAll('/', ' / ')),
              subtitle: Text('$area · Nr. ${lane.junction}'),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final item in group.values)
                  _Sample(
                    item,
                    () => widget.sample(client, item.stream),
                    key: ValueKey(item.stream),
                  ),
                const Text(
                  'Momentaufnahme für die Planung. Die Anzeige an der Kreuzung hat Vorrang.',
                ),
                const SizedBox(height: 12),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Sample extends StatefulWidget {
  const _Sample(this.lane, this.load, {super.key});
  final Lane lane;
  final Future<History> Function() load;
  @override
  State<_Sample> createState() => _SampleState();
}

class _SampleState extends State<_Sample> {
  bool loading = false;
  String? result;

  Future<void> check() async {
    if (loading) return;
    setState(() {
      loading = true;
      result = null;
    });
    String text;
    try {
      final history = await widget.load();
      final last = history.last;
      final at = last.when.toLocal().toString().substring(11, 19);
      text = history.fresh(history.checked)
          ? '${last.phase.de} um $at'
          : 'Letzte Meldung zu alt';
    } catch (_) {
      text = 'Abruf fehlgeschlagen';
    }
    if (!mounted) return;
    setState(() {
      loading = false;
      result = text;
    });
  }

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text('Gruppe ${widget.lane.group}'),
    subtitle: Text(result ?? 'Datenstrom ${widget.lane.stream}'),
    trailing: TextButton(
      onPressed: loading ? null : check,
      child: Text(loading ? 'Lädt …' : 'Abrufen'),
    ),
  );
}
