import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design.dart';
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
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              if (current != null) ...[
                const SectionLabel('Laufende Fahrt'),
                GroupPanel(
                  children: [
                    _Block([
                      Text(
                        current.departure == null
                            ? 'Die Zeitmessung beginnt beim Losfahren.'
                            : current.route != null
                            ? 'Auf der Standardroute endet die Messung beim Halt am Ziel.'
                            : 'Beende die Messung im Stand, sobald du am Ziel bist.',
                      ),
                      FilledButton.tonal(
                        onPressed: parked() ? () => _finish(context) : null,
                        child: const Text(
                          'Rückblick abschließen',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ]),
                  ],
                ),
              ],
              if (last != null) ...[
                const SectionLabel('Letzte Fahrt'),
                GroupPanel(
                  children: [
                    _Block([
                      _Metric('Gemessene Fahrzeit', _duration(last.elapsed)),
                      if (!last.comparable)
                        _Note(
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
                          _Comparison(
                            'OSRM bei Abfahrt',
                            seconds,
                            last.elapsed,
                          ),
                        if (last.google case final seconds?)
                          _Comparison(
                            'Google Maps',
                            seconds,
                            last.elapsed,
                            manual: last.manual,
                          )
                        else
                          const _Note('Keine Google-Schätzung bei Abfahrt.'),
                        if (last.comparison case final c?) ...[
                          _Comparison(
                            'Median ohne Hinweise · ${c.count} Fahrten',
                            c.median,
                            last.elapsed,
                          ),
                          _Note(
                            'Mittlere Hälfte der Fahrzeiten zwischen ${_duration(c.low)} und ${_duration(c.high)}.',
                          ),
                        ] else if (reports.comparisons)
                          const _Note('Noch keine vergleichbaren Fahrten.'),
                        if (last.google != null ||
                            last.baseline != null ||
                            last.comparison != null)
                          const _Note(
                            'Zeitunterschiede belegen keine Ersparnis durch PrioCar.',
                          ),
                      ],
                    ]),
                    const Divider(),
                    ..._results(last),
                    const Divider(),
                    TextButton(
                      onPressed: reports.clearReport,
                      child: const Text('Rückblick verwerfen'),
                    ),
                  ],
                ),
              ] else if (current == null) ...[
                const SectionLabel('Noch keine Fahrt'),
                const GroupPanel(
                  children: [
                    _Block([
                      Text(
                        'Fahre mit gutem GPS-Empfang los. PrioCar misst auch ohne Ziel. Das Hamburg-Beispiel zählt nicht.',
                      ),
                    ]),
                  ],
                ),
              ],
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: _Note(
                  'Nur der letzte Rückblick bleibt im Arbeitsspeicher, bis die App beendet wird.',
                ),
              ),
              const SectionLabel('Vor der Abfahrt'),
              GroupPanel(
                children: [
                  _Block([
                    if (current?.google == null || current!.manual) ...[
                      const _Note(
                        'Bei externer Navigation kannst du die Google-Schätzung einmalig selbst eintragen.',
                      ),
                      OutlinedButton(
                        onPressed: ready ? () => _manual(context) : null,
                        child: Text(
                          manual == null
                              ? 'Google-Fahrzeit eintragen'
                              : 'Google · ${_duration(manual)} ändern',
                          textAlign: TextAlign.center,
                        ),
                      ),
                      if (!ready)
                        const _Note(
                          'Nur im Stand vor dem Losfahren einstellbar.',
                        ),
                    ] else
                      const Text(
                        'Google-Schätzung übernommen. Der Weg kann abweichen.',
                      ),
                    ?widget.routesComparison,
                  ]),
                ],
              ),
              const SectionLabel('Eigene Vergleichsfahrten'),
              GroupPanel(
                children: [
                  SwitchListTile(
                    title: const Text('Fahrtzeiten lokal speichern'),
                    value: reports.comparisons,
                    onChanged: reports.setComparisons,
                  ),
                  _Block([
                    const _Note(
                      'Bis zu 240 Fahrten auf Standardrouten für höchstens 180 Tage. PrioCar merkt sich Streckenkennung, Tag, Zeitfenster, Verkehr, Dauer, OSRM-Schätzung und ob Ampelhinweise aktiv waren.',
                    ),
                    if (reports.comparisons) ...[
                      const Text('Verkehr bei Abfahrt', style: _heading),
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
                      const _Note(
                        'Ohne Auswahl vor der Abfahrt wird die Fahrt nicht gespeichert.',
                      ),
                    ],
                    if (reports.failed)
                      const _Note(
                        'Speichern oder Laden fehlgeschlagen. Bitte erneut versuchen.',
                        error: true,
                      ),
                  ], top: 0),
                  const _Details('Wann erscheint ein Vergleich?', [
                    _Note(
                      'Fahre dieselbe Strecke mindestens dreimal ohne Ampelhinweise. Aktiviere sie für die Vergleichsfahrt. Tageszeit und Verkehrslage müssen ähnlich sein.',
                    ),
                  ]),
                  if (reports.comparisonCount > 0 || reports.failed)
                    TextButton(
                      onPressed: () => _clear(context),
                      child: Text(
                        'Vergleichsfahrten löschen (${reports.comparisonCount})',
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );

  Iterable<Widget> _results(TripReport trip) sync* {
    final checks = trip.checks;
    final paired = checks.where((c) => c.error != null).toList()
      ..sort((a, b) => b.error!.abs().compareTo(a.error!.abs()));
    final missing = checks.where((c) => c.actual == null).length;
    final noForecast = checks.length - paired.length - missing;
    final known = trip.greenHits + trip.outsideGreen;
    final details = <Widget>[];
    if (paired.isNotEmpty) {
      final hits = paired.where((c) => c.error!.abs() <= 4).length;
      final mean =
          paired.fold<double>(0, (n, c) => n + c.error!.abs()) / paired.length;
      yield _Block([
        const Text('Ampelprognosen', style: _heading),
        Wrap(
          spacing: 24,
          runSpacing: 12,
          children: [
            _Metric('auf 4 s genau', '$hits von ${paired.length}'),
            _Metric('Ø Abweichung', _seconds(mean)),
          ],
        ),
        LinearProgressIndicator(
          value: hits / paired.length,
          minHeight: 6,
          borderRadius: BorderRadius.circular(4),
          backgroundColor: raisedSurface,
          color: accent,
          semanticsLabel: 'Anteil der auf 4 s genauen Prognosen',
        ),
      ]);
      for (final phase in [Phase.green, Phase.amber, Phase.red]) {
        final part = paired.where((c) => c.target == phase);
        if (part.isEmpty) continue;
        final correct = part.where((c) => c.error!.abs() <= 4).length;
        details.add(
          Text('${_label(phase)} · $correct von ${part.length} auf 4 s genau'),
        );
      }
      final worst = paired.first;
      if (worst.error!.abs() > 4) {
        details.add(
          Text(
            'Größte Abweichung bei ${worst.name}\n${worst.target.de} kam ${worst.error!.abs().round()} s ${worst.error! > 0 ? "später" : "früher"}.',
          ),
        );
      }
      details.add(
        const _Note(
          'Pro Wechsel zählt höchstens eine Schätzung je Vorlauf bis 10 s, über 10 bis 30 s und über 30 s.',
        ),
      );
    } else {
      yield const _Block([
        Text('Ampelprognosen', style: _heading),
        _Note('Keine bestätigten Prognosen.'),
      ]);
    }
    if (checks.isNotEmpty) {
      details.add(
        _Note('$noForecast ohne Prognose · $missing ohne spätere Bestätigung'),
      );
    }
    if (known + trip.unknownArrival > 0) {
      details.add(
        Text(
          'Berechnete Ankunft bei gleichem Tempo\n${trip.greenHits} von $known im gemeldeten Grün · ${trip.unknownArrival} offen. Die tatsächliche Überfahrt wird hier nicht bewertet.',
        ),
      );
    }
    if (details.isNotEmpty) yield _Details('Prognosen im Detail', details);
  }
}

const _heading = TextStyle(fontWeight: FontWeight.w600, fontSize: 16);

String _seconds(double s) => '${s.toStringAsFixed(1).replaceFirst(".", ",")} s';

class _Comparison extends StatelessWidget {
  const _Comparison(this.source, this.seconds, this.elapsed, {this.manual});
  final String source;
  final num seconds;
  final int elapsed;
  final bool? manual;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Divider(),
      const SizedBox(height: 12),
      if (manual != null) ...[
        Text(
          source,
          maxLines: 1,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.normal,
          ),
        ),
        _Note(manual! ? 'Bei Abfahrt eingetragen' : 'Schätzung bei Abfahrt'),
      ] else
        _Note(source),
      const SizedBox(height: 4),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        children: [
          Text(_duration(seconds), style: _heading),
          Text(_difference(seconds, elapsed), style: _heading),
        ],
      ),
      if (manual != null)
        const _Note('Google Maps kann einen anderen Weg wählen.'),
    ],
  );
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        value,
        style: const TextStyle(
          fontSize: 23,
          letterSpacing: -.4,
          color: accent,
          fontWeight: FontWeight.w600,
        ),
      ),
      _Note(label),
    ],
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text, {this.error = false});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: error ? signalRed : muted,
      fontSize: 14,
      height: 1.4,
    ),
  );
}

class _Block extends StatelessWidget {
  const _Block(this.children, {this.top = 16});
  final List<Widget> children;
  final double top;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, top, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          children[i],
        ],
      ],
    ),
  );
}

class _Details extends StatelessWidget {
  const _Details(this.title, this.children);
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: PageStorageKey(title),
    title: Text(title),
    shape: const Border(top: BorderSide(color: hairline)),
    collapsedShape: const Border(top: BorderSide(color: hairline)),
    children: [_Block(children, top: 0)],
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
