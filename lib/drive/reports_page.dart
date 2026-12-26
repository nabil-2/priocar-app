import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design.dart';
import 'drive.dart';
import 'routes_comparison.dart';
import 'handbook.dart';
import 'lanes.dart';
import 'reports.dart';
import 'signals.dart';
import 'stop_causes.dart';

part 'learning_page.dart';
part 'departure_options.dart';
part 'trip_detail.dart';

String _duration(num seconds) {
  final s = seconds.round();
  if (s >= 3600) return '${s ~/ 3600} h ${s % 3600 ~/ 60} min';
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

String _decimal(num value) => value.toStringAsFixed(1).replaceFirst('.', ',');
String _distance(num meters) =>
    meters >= 1000 ? '${_decimal(meters / 1000)} km' : '${meters.round()} m';
String _number(int n) => n.toString().padLeft(2, '0');
String _time(DateTime date) {
  final t = date.toLocal();
  return '${_number(t.hour)}:${_number(t.minute)}';
}

String _date(TripReport trip) {
  const days = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
  final t = trip.departure!.toLocal();
  final start = trip.legacy
      ? '${_number(t.hour)}–${_number(t.hour + 2)} Uhr'
      : _time(t);
  return '${days[t.weekday - 1]}, ${_number(t.day)}.${_number(t.month)}.${t.year} · $start';
}

String _route(TripReport t) {
  if (t.title case final name?) return name;
  if (t.routeKey case final id?) {
    final code = id.padLeft(5, '0');
    return 'Strecke ${code.substring(code.length - 5).toUpperCase()}';
  }
  return t.free ? 'Freie Fahrt' : 'Externe Navigation';
}

class ReportsPage extends StatefulWidget {
  const ReportsPage(this.reports, {super.key});
  final TripReports reports;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  TripReports get reports => widget.reports;
  final _items = <TripReport>[];
  final _scroll = ScrollController();
  bool _loading = false, _error = false;
  int _revision = -1;

  @override
  void initState() {
    super.initState();
    reports.addListener(_changed);
    _scroll.addListener(_scrolling);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      reports.expireIdle();
      _changed();
    });
  }

  @override
  void dispose() {
    reports.removeListener(_changed);
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted ||
        !reports.loaded ||
        _loading ||
        _revision == reports.revision) {
      return;
    }
    final edit = reports.lastEdit;
    if (edit != null &&
        edit.revision == reports.revision &&
        _revision + 1 == edit.revision) {
      setState(() {
        _revision = edit.revision;
        final index = _items.indexWhere((trip) => trip.id == edit.id);
        if (index < 0) return;
        if (edit.removed) {
          _items.removeAt(index);
        } else {
          _items[index].title = edit.title;
        }
      });
      return;
    }
    _fetch(reset: true);
  }

  void _scrolling() {
    if (_scroll.hasClients &&
        _scroll.position.extentAfter < 520 &&
        !_loading &&
        !_error &&
        _items.length < reports.tripCount) {
      _fetch();
    }
  }

  Future<void> _fetch({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _error = false;
      _loading = true;
    });
    final revision = reports.revision;
    try {
      final rows = await reports.history(
        before: reset || _items.isEmpty ? null : _items.last.id,
      );
      if (!mounted) return;
      setState(() {
        _revision = revision;
        if (reset) _items.clear();
        _items.addAll(rows);
        _loading = false;
      });
      _changed();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  Future<void> _finish(BuildContext context) async {
    final trip = reports.current;
    if (trip == null) return;
    final arrived = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Fahrt abschließen?'),
        content: const Text(
          'Dein Rückblick ist in beiden Fällen verfügbar. Bestätige die Ankunft, wenn du dein Ziel auf der geplanten Strecke erreicht hast. Die Navigation läuft weiter.',
        ),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Zurück'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hier beenden'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ankunft bestätigen'),
          ),
        ],
      ),
    );
    if (arrived != null && context.mounted && reports.current == trip) {
      reports.finish(DateTime.now().toUtc(), arrived: arrived);
    }
  }

  Future<void> _clear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Alle Fahrten löschen?'),
        scrollable: true,
        content: const Text(
          'Die Rückblicke auf diesem Gerät werden gelöscht. Gespeicherte Orte und das Ampellernen bleiben erhalten.',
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

  Widget _header(TripReport? current, int count) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (current != null) ...[
        const SectionLabel('Laufende Fahrt'),
        GroupPanel(
          children: [
            _Block([
              Text(
                current.departure == null
                    ? 'Die Messung beginnt beim Losfahren.'
                    : current.route != null
                    ? 'Die Messung endet beim Halt am Ziel.'
                    : 'Schließe die Messung am Ziel ab.',
              ),
              if (current.departure != null)
                FilledButton.tonal(
                  onPressed: () => _finish(context),
                  child: const Text(
                    'Rückblick abschließen',
                    textAlign: TextAlign.center,
                  ),
                ),
            ]),
          ],
        ),
      ],
      const SectionLabel('Auf diesem Gerät'),
      GroupPanel(
        children: [
          SwitchListTile(
            title: const Text('Fahrzeiten lokal speichern'),
            subtitle: Text(
              reports.comparisons
                  ? 'Ohne Zeit- oder Mengenlimit'
                  : 'Frühere Fahrten bleiben erhalten. Nur die letzte neue Fahrt ist bis zum App-Ende sichtbar.',
            ),
            value: reports.comparisons,
            onChanged: reports.loaded ? reports.setComparisons : null,
          ),
          Semantics(
            container: true,
            child: ExpansionTile(
              title: const Text('Speicherung & Löschen'),
              children: [
                SwitchListTile(
                  title: const Text('Fahrkomfort messen'),
                  subtitle: const Text(
                    'Bis zum App-Ende bei sichtbarer App. Benötigt eine feste Handyhalterung. Nur Summen und relative Zeiten im Rückblick.',
                  ),
                  value: reports.motionEnabled,
                  onChanged: reports.setMotionEnabled,
                ),
                const _Block([
                  _Note(
                    'Gespeichert werden Datum, Uhrzeit, Streckenkennung, Fahrzeit, Messwerte und selbst vergebene Namen. Keine GPS-Spur, Zieladressen oder Google-Fahrzeiten. Eine unterbrochene Fahrt kann bis zum letzten Zwischenstand erscheinen.',
                  ),
                ], top: 0),
                if (reports.tripCount > 0 || reports.failed)
                  TextButton.icon(
                    onPressed: () => _clear(context),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Alle Fahrten löschen'),
                  ),
              ],
            ),
          ),
        ],
      ),
      if (reports.failed)
        const Padding(
          padding: EdgeInsets.all(12),
          child: _Note(
            'Mindestens eine Änderung konnte nicht gespeichert oder gelesen werden. Prüfe den freien Speicher.',
            error: true,
          ),
        ),
      SectionLabel(count == 1 ? '1 Fahrt' : '$count Fahrten'),
      if (reports.loaded && count == 0 && !_loading && !_error)
        const GroupPanel(
          children: [
            _Block([
              Icon(Icons.route_outlined, size: 32),
              Text('Dein erster Rückblick', style: _heading),
              _Note(
                'Fahre mit GPS, mit oder ohne Ziel. Nach Abschluss der Fahrt findest du hier deine Zeiten, Halte und die verfügbaren Ampeldaten. Du musst nichts eintragen.',
              ),
            ]),
          ],
        ),
    ],
  );

  Widget _tile(TripReport trip) {
    final motion = trip.motion;
    final label = [
      _route(trip),
      if (motion.meters > 0)
        _distance(motion.meters)
      else if (trip.plannedMeters case final distance?)
        '${_distance(distance)} geplant',
      if (trip.legacy) 'Übernommen',
      if (trip.interrupted || trip.recovered)
        'Mit Lücken'
      else if (trip.detour)
        'Route geändert'
      else if (!trip.arrived && trip.routeKey != null)
        'Vorzeitig beendet',
      if (trip.id == null && !trip.compare) 'Nur jetzt',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GroupPanel(
        children: [
          InkWell(
            onTap: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => TripDetails(reports, trip)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: context.accent.withValues(alpha: .10),
                    child: Icon(
                      trip.routeKey == null
                          ? Icons.explore_outlined
                          : Icons.route_outlined,
                      color: context.accent,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Note(_date(trip)),
                        const SizedBox(height: 3),
                        Text(
                          _duration(trip.elapsed),
                          style: _heading.copyWith(
                            color: context.accent,
                            fontSize: 20,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(label.join(' · ')),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: context.muted),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Fahrtrückblick')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: reports,
        builder: (context, _) {
          final latest = reports.last;
          final extra = latest != null && latest.id == null;
          final count = reports.tripCount + (extra ? 1 : 0);
          final length = _items.length + (extra ? 1 : 0);
          return ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            itemCount: length + 2,
            itemBuilder: (_, index) {
              if (index == 0) return _header(reports.current, count);
              if (index <= length) {
                if (extra && index == 1) return _tile(latest);
                return _tile(_items[index - (extra ? 2 : 1)]);
              }
              if (_loading || !reports.loaded) {
                return const LinearProgressIndicator();
              }
              if (_error || length < count) {
                return TextButton(
                  onPressed: () => _fetch(reset: _error),
                  child: Text(
                    _error ? 'Erneut laden' : 'Weitere Fahrten laden',
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          );
        },
      ),
    ),
  );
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
          style: TextStyle(
            color: context.primaryText,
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
        style: TextStyle(
          fontSize: 23,
          letterSpacing: -.4,
          color: context.accent,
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
      color: error ? context.signalRed : context.muted,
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
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: ExpansionTile(
      key: PageStorageKey(title),
      title: Text(title),
      shape: Border(top: BorderSide(color: context.hairline)),
      collapsedShape: Border(top: BorderSide(color: context.hairline)),
      children: [_Block(children, top: 0)],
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
