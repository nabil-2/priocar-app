import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'lanes.dart';
import 'reports.dart';
import 'signals.dart';

part 'learning_page.dart';

String _duration(num seconds) {
  final s = seconds.round();
  if (s < 60) return '$s s';
  final minutes = s ~/ 60;
  if (s % 60 == 0) return '$minutes min';
  return '$minutes min ${s % 60} s';
}

String _difference(num reference, int actual) {
  final delta = reference.round() - actual;
  if (delta == 0) return 'Gleich lang';
  return '${_duration(delta.abs())} ${delta > 0 ? "kürzer" : "länger"}';
}

String _label(Phase phase) => switch (phase) {
  Phase.green => 'Grünbeginn',
  Phase.amber => 'Gelbbeginn',
  _ => 'Rotbeginn',
};

class ReportsPage extends StatefulWidget {
  const ReportsPage(
    this.reports, {
    required this.parked,
    this.routesComparison,
    super.key,
  });
  final TripReports reports;
  final bool Function() parked;
  final Widget? routesComparison;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  TripReports get reports => widget.reports;
  bool parked() => widget.parked();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) reports.expireIdle();
    });
  }

  Future<void> _manual(BuildContext context) async {
    if (!parked()) return;
    final trip = reports.current;
    final minutes = await showDialog<int>(
      context: context,
      builder: (_) => _Minutes(reports.manualSeconds),
    );
    if (!context.mounted ||
        !parked() ||
        minutes == null ||
        reports.current != trip) {
      return;
    }
    reports.setManual(minutes == 0 ? null : minutes * 60.0);
  }

  Future<void> _finish(BuildContext context) async {
    final trip = reports.current;
    if (trip == null || !parked()) return;
    final arrived = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Fahrt abschließen?'),
        content: const Text(
          'Für den Zeitvergleich nur die Ankunft auf derselben Strecke ohne Umweg und Zwischenstopp bestätigen. Dies beendet nur die Messung.',
        ),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Zurück'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Ohne Zeitvergleich'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ankunft bestätigen'),
          ),
        ],
      ),
    );
    if (arrived != null &&
        context.mounted &&
        parked() &&
        reports.current == trip) {
      reports.finish(DateTime.now().toUtc(), arrived: arrived);
    }
  }

  Future<void> _clear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Vergleichsfahrten löschen?'),
        scrollable: true,
        content: const Text(
          'Alle gespeicherten Fahrtzeiten werden entfernt. Gespeicherte Orte bleiben erhalten.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) reports.clearComparisons();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Fahrtrückblick')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: reports,
        builder: (context, _) {
          final last = reports.last, current = reports.current;
          final ready = parked() && current?.departure == null;
          final manual = reports.manualSeconds;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
            children: [
              if (current != null)
                _Card('Laufende Fahrt', [
                  Text(
                    current.departure == null
                        ? 'Die Zeitmessung beginnt beim Losfahren.'
                        : 'An der Standardroute erkennt PrioCar die Ankunft bei einem Halt am Ziel. Bei freier Fahrt oder externer Navigation bitte im Stand abschließen.',
                  ),
                  FilledButton.tonal(
                    onPressed: parked() ? () => _finish(context) : null,
                    child: const Text('Rückblick abschließen'),
                  ),
                ]),
              if (last != null) ...[
                _Card('Letzte Fahrt', [
                  Text(
                    _duration(last.elapsed),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  if (!last.comparable)
                    Text(
                      last.detour
                          ? 'Route geändert · kein Zeitvergleich'
                          : last.extraStop
                          ? 'Längerer Halt · kein Zeitvergleich'
                          : last.interrupted
                          ? 'Messung unterbrochen · kein Zeitvergleich'
                          : 'Ankunft unbestätigt · kein Zeitvergleich',
                    )
                  else ...[
                    if (last.baseline case final seconds?)
                      Text(
                        'OSRM bei Abfahrt · ${_duration(seconds)}\n${_difference(seconds, last.elapsed)}',
                      ),
                    if (last.google case final seconds?) ...[
                      const Text(
                        'Google Maps',
                        maxLines: 1,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.normal,
                        ),
                      ),
                      Text(
                        'Schätzung bei Abfahrt${last.manual ? " (eingetragen)" : ""} · ${_duration(seconds)}\n${_difference(seconds, last.elapsed)}',
                      ),
                      const Text('Google Maps kann einen anderen Weg wählen.'),
                    ],
                    if (last.google == null)
                      const Text('Keine Google-Schätzung bei Abfahrt.'),
                    if (last.comparison case final c?)
                      Text(
                        'Ohne Hinweise · ${c.count} ähnliche Fahrten\nMedian ${_duration(c.median)} · mittlere Hälfte ${_duration(c.low)} bis ${_duration(c.high)}\n${_difference(c.median, last.elapsed)}',
                      )
                    else if (reports.comparisons)
                      const Text('Noch keine Vergleichsbasis'),
                    const Text(
                      'Ein Zeitunterschied allein belegt keine Ersparnis durch PrioCar.',
                    ),
                  ],
                ]),
                _Card('Ampelprognosen', [
                  ..._results(context, last),
                  TextButton(
                    onPressed: reports.clearReport,
                    child: const Text('Rückblick verwerfen'),
                  ),
                ]),
              ] else if (current == null)
                const _Card('Noch keine Fahrt', [
                  Text(
                    'Der Rückblick beginnt bei Bewegung mit genauer GPS-Position, auch ohne Ziel. Das Hamburg-Beispiel zählt nicht.',
                  ),
                ]),
              const Text(
                'Nur der letzte Rückblick bleibt im Arbeitsspeicher. Er verschwindet beim Beenden des App-Prozesses.',
              ),
              _Card('Vor der Abfahrt', [
                ?widget.routesComparison,
                const Text(
                  'Google Maps gibt bei externer Navigation keine Dauer zurück. Du kannst sie einmalig für die nächste Fahrt eintragen.',
                ),
                OutlinedButton(
                  onPressed:
                      ready && (current?.google == null || current!.manual)
                      ? () => _manual(context)
                      : null,
                  child: Text(
                    manual == null
                        ? 'Google-Fahrzeit eintragen'
                        : 'Google · ${_duration(manual)} ändern',
                  ),
                ),
                if (!ready)
                  const Text('Nur im Stand vor dem Losfahren einstellbar.'),
              ]),
              _Card('Eigene Vergleichsfahrten', [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Fahrtzeiten lokal speichern'),
                  subtitle: const Text(
                    'Für Standardrouten speichert PrioCar bis zu 240 Fahrten für höchstens 180 Tage. Gespeichert werden Streckenkennung, Tag, Zeitfenster, Verkehr, Dauer, OSRM-Schätzung und ob die Ampelhinweise aktiv waren.',
                  ),
                  value: reports.comparisons,
                  onChanged: reports.setComparisons,
                ),
                if (reports.comparisons) ...[
                  const Text(
                    'Verkehr vor der Abfahrt wählen. Ohne Auswahl wird diese Fahrt nicht gespeichert.',
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final t in TrafficLoad.values)
                        ChoiceChip(
                          label: Text(t.label),
                          selected: reports.traffic == t,
                          onSelected: ready
                              ? (on) => reports.setTraffic(on ? t : null)
                              : null,
                        ),
                    ],
                  ),
                  const Text(
                    'Zum Vergleichen die Ampelhinweise bei einigen Fahrten ausschalten. Ab drei ähnlichen Fahrten ohne Hinweise erscheint ein Vergleich für dieselbe Strecke bei ähnlicher Tageszeit und Verkehrslage.',
                  ),
                ],
                if (reports.failed)
                  const Text(
                    'Speichern oder Laden fehlgeschlagen. Bitte erneut versuchen.',
                  ),
                if (reports.comparisonCount > 0 || reports.failed)
                  TextButton(
                    onPressed: () => _clear(context),
                    child: Text(
                      'Vergleichsfahrten löschen (${reports.comparisonCount})',
                    ),
                  ),
              ]),
            ],
          );
        },
      ),
    ),
  );

  Iterable<Widget> _results(BuildContext context, TripReport trip) sync* {
    final checks = trip.checks;
    final paired = checks.where((c) => c.error != null).toList()
      ..sort((a, b) => b.error!.abs().compareTo(a.error!.abs()));
    final missing = checks.where((c) => c.actual == null).length;
    final noForecast = checks.length - paired.length - missing;
    if (paired.isNotEmpty) {
      final hits = paired.where((c) => c.error!.abs() <= 4).length;
      final mean =
          paired.fold<double>(0, (n, c) => n + c.error!.abs()) / paired.length;
      yield Text(
        '$hits von ${paired.length} auf 4 s genau',
        style: Theme.of(context).textTheme.titleLarge,
      );
      yield Text(
        'Mittlere Abweichung ${mean.toStringAsFixed(1).replaceFirst(".", ",")} s',
      );
      for (final phase in [Phase.green, Phase.amber, Phase.red]) {
        final part = paired.where((c) => c.target == phase);
        if (part.isEmpty) continue;
        final correct = part.where((c) => c.error!.abs() <= 4).length;
        yield Text(
          '${_label(phase)} · $correct von ${part.length} auf 4 s genau',
        );
      }
      final worst = paired.first;
      if (worst.error!.abs() > 4) {
        yield Text(
          '${worst.name}\n${worst.target.de} kam ${worst.error!.abs().round()} s ${worst.error! > 0 ? "später" : "früher"}.',
        );
      }
      yield const Text(
        'Pro Wechsel zählt höchstens eine Schätzung je Vorlauf bis 10 s, bis 30 s und darüber.',
      );
    } else {
      yield const Text('Keine bestätigten Prognosen.');
    }
    yield Text('$noForecast ohne Prognose · $missing ohne spätere Bestätigung');
    final known = trip.greenHits + trip.outsideGreen;
    if (known + trip.unknownArrival > 0) {
      yield Text(
        'Ankunft bei gleichem Tempo · ${trip.greenHits} von $known im gemeldeten Grün · ${trip.unknownArrival} offen. Dies bewertet die Rechnung, nicht die tatsächliche Überfahrt.',
      );
    }
  }
}

class _Card extends StatelessWidget {
  const _Card(this.title, this.children);
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.symmetric(vertical: 8),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          for (final child in children)
            Padding(padding: const EdgeInsets.only(top: 10), child: child),
        ],
      ),
    ),
  );
}

class _Minutes extends StatefulWidget {
  const _Minutes(this.seconds);
  final double? seconds;
  @override
  State<_Minutes> createState() => _MinutesState();
}

class _MinutesState extends State<_Minutes> {
  late final text = TextEditingController(
    text: widget.seconds == null
        ? ''
        : (widget.seconds! / 60).round().toString(),
  );
  String? error;
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Google-Fahrzeit'),
    scrollable: true,
    content: TextField(
      controller: text,
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: 'Minuten bei Abfahrt',
        errorText: error,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      if (widget.seconds != null)
        TextButton(
          onPressed: () => Navigator.pop(context, 0),
          child: const Text('Entfernen'),
        ),
      FilledButton(
        onPressed: () {
          final value = int.tryParse(text.text);
          if (value == null || value < 1 || value > 1440) {
            setState(() => error = '1 bis 1440 Minuten');
          } else {
            Navigator.pop(context, value);
          }
        },
        child: const Text('Übernehmen'),
      ),
    ],
  );
}
