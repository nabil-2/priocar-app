import 'package:flutter/material.dart';

import 'drive.dart';
import 'handbook.dart';
import 'journey_planner.dart';
import 'journey_tools.dart';
import 'map.dart' show MapPointPicker, meters;
import 'route.dart';
import 'route_preview.dart';
import 'sheets.dart';

class ItineraryPage extends StatefulWidget {
  const ItineraryPage(
    this.drive,
    this.initialStops, {
    super.key,
    this.onCompare,
  });
  final Drive drive;
  final List<Place> initialStops;
  final Future<PlannedTrip?> Function(BuildContext, JourneyDraft)? onCompare;

  @override
  State<ItineraryPage> createState() => _ItineraryPageState();
}

enum _Edit { map, up, down, remove }

class _ItineraryPageState extends State<ItineraryPage> {
  Drive get d => widget.drive;
  late final _visits = widget.initialStops.map(JourneyVisit.new).toList();
  JourneyExtras _extras = noExtras;
  DateTime? _deadline;
  bool _cautious = false;
  JourneyDraft get _draft => JourneyDraft(
    _visits,
    extras: _extras,
    deadline: _deadline,
    cautious: _cautious,
  );
  bool _busy = false;
  String? _error;
  PlannedTrip? _plan;
  Place? _origin;

  // A resumed trip can include a separate driving leg to the chosen
  // origin plus the original nine visits. Preserve all of them.
  int get _capacity => _origin == null ? 10 : 9;

  Future<void> _selectOrigin() async {
    if (_busy) return;
    final result = await Navigator.push<Place>(
      context,
      MaterialPageRoute(
        builder: (_) => SearchPage(
          d,
          onUseLocation: () {
            if (mounted) _edit(() => _origin = null);
          },
          seed: _origin,
        ),
      ),
    );
    if (mounted && result != null) _edit(() => _origin = result);
  }

  bool _canPreview(PlannedTrip plan) => _origin == null
      ? d.canStartPlan(plan)
      : plan.origin == _origin!.point &&
            plan.preferences.bits == d.routePreferences.bits &&
            plan.demo == d.demo &&
            (!d.offlineMode || plan.route.offline);

  void _edit([VoidCallback? action]) {
    if (_busy) return;
    setState(() {
      action?.call();
      _plan = null;
      _error = null;
    });
  }

  void _move(int from, int to) {
    if (from != to && to >= 0 && to < _visits.length) {
      _edit(() => _visits.insert(to, _visits.removeAt(from)));
    }
  }

  Future<void> _choose(int at, {bool replace = false, bool map = false}) async {
    if (_busy || !replace && _visits.length >= 9) return;
    final result = await Navigator.push<Place>(
      context,
      MaterialPageRoute(
        builder: (_) => map
            ? MapPointPicker(
                d,
                replace ? _visits[at].place : _visits.lastOrNull?.place,
              )
            : SearchPage(d),
      ),
    );
    if (!mounted || result == null) return;
    _edit(() {
      if (replace) _visits.removeAt(at);
      _visits.insert(at, JourneyVisit(result));
    });
  }

  Future<void> _options() async {
    final before = d.routing.revision;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => RouteOptionsPage(d)),
    );
    if (mounted && d.routing.revision != before) _edit();
  }

  Future<void> _timing() async {
    final start = _origin?.point ?? d.here;
    if (_busy || start == null || _visits.isEmpty) return;
    final next = await editJourneyTools(
      context,
      d,
      start,
      _draft,
      customOrigin: _origin != null,
    );
    if (!mounted || next == null || ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    _edit(() {
      _visits
        ..clear()
        ..addAll(next.visits);
      _extras = next.extras;
      _deadline = next.deadline;
      _cautious = next.cautious;
    });
  }

  Future<void> _compare() async {
    final compare = widget.onCompare;
    if (compare == null ||
        _busy ||
        _visits.isEmpty ||
        _visits.length > _capacity) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await compare(context, _draft);
      if (!mounted ||
          ModalRoute.isCurrentOf(context) != true ||
          result == null) {
        return;
      }
      if (d.canStartPlan(result)) {
        Navigator.pop(context, result);
      } else {
        _error = 'Standort oder Optionen geändert. Bitte neu planen.';
      }
    } on RouteException catch (error) {
      _error = error.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview() async {
    if (_busy || _visits.isEmpty || _visits.length > _capacity) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final previous = _plan;
      final plan = previous != null && _canPreview(previous)
          ? previous
          : await d.planTrip(
              [for (final visit in _visits) visit.place],
              from: _origin?.point,
              current: () =>
                  mounted &&
                  ModalRoute.isCurrentOf(context) == true &&
                  (_origin != null || d.readyForRoute),
            );
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      if (!_canPreview(plan)) {
        throw const RouteException(
          'Standort oder Optionen geändert. Bitte neu planen.',
        );
      }
      _plan = plan;
      final start = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => _Preview(d, plan, _draft)),
      );
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      if (!_canPreview(plan)) {
        _plan = null;
        _error = 'Standort oder Optionen geändert. Bitte neu planen.';
      } else if (start == true && d.canStartPlan(plan)) {
        Navigator.pop(context, plan);
      }
    } on RouteException catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'Route nicht verfügbar. Bitte erneut versuchen.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _coordinates(Place place) =>
      '${place.point.latitude.toStringAsFixed(5)}, ${place.point.longitude.toStringAsFixed(5)}';

  Widget _row(int i) {
    final visit = _visits[i];
    final last = i == _visits.length - 1;
    return Material(
      key: ObjectKey(visit),
      color: context.surface,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 12),
        horizontalTitleGap: 8,
        minLeadingWidth: 28,
        leading: _Number(i, last),
        title: Text(
          visit.place.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          [
            last ? 'Ziel' : 'Stopp ${i + 1}',
            if (!last && visit.locked) 'fix',
            if (!last && visit.minutes > 0) '${visit.minutes} Min.',
            if (visit.place.addressPoint != null)
              'Einfahrt · ${_coordinates(visit.place)}',
            if (visit.place.name == 'Kartenpunkt') _coordinates(visit.place),
          ].join(' · '),
        ),
        onTap: _busy ? null : () => _choose(i, replace: true),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PopupMenuButton<_Edit>(
              enabled: !_busy,
              tooltip: 'Stopp ${i + 1} bearbeiten',
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: _Edit.map,
                  child: Text('Auf Karte wählen'),
                ),
                if (i > 0)
                  const PopupMenuItem(
                    value: _Edit.up,
                    child: Text('Nach oben'),
                  ),
                if (!last)
                  const PopupMenuItem(
                    value: _Edit.down,
                    child: Text('Nach unten'),
                  ),
                const PopupMenuItem(
                  value: _Edit.remove,
                  child: Text('Entfernen'),
                ),
              ],
              onSelected: (action) {
                switch (action) {
                  case _Edit.map:
                    _choose(i, replace: true, map: true);
                  case _Edit.up:
                    _move(i, i - 1);
                  case _Edit.down:
                    _move(i, i + 1);
                  case _Edit.remove:
                    _edit(() => _visits.removeAt(i));
                }
              },
            ),
            if (_visits.length > 1)
              ReorderableDragStartListener(
                index: i,
                enabled: !_busy,
                child: SizedBox.square(
                  dimension: 48,
                  child: Icon(
                    Icons.drag_handle,
                    color: context.muted,
                    semanticLabel: 'Stopp ${i + 1} verschieben',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _add(String label, int at) => ListTile(
    contentPadding: const EdgeInsetsDirectional.only(start: 12),
    leading: Icon(Icons.add, color: context.accent),
    title: Text(label, style: TextStyle(color: context.accent)),
    onTap: _busy ? null : () => _choose(at),
    trailing: IconButton(
      tooltip: '$label auf der Karte',
      onPressed: _busy ? null : () => _choose(at, map: true),
      icon: const Icon(Icons.map_outlined),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Route planen'),
      actions: [
        const ChapterButton(Chapter.planning),
        IconButton(
          tooltip: 'Routenoptionen',
          onPressed: _busy ? null : _options,
          icon: const Icon(Icons.tune),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              buildDefaultDragHandles: false,
              itemCount: _visits.length,
              onReorder: (from, to) => _move(from, to > from ? to - 1 : to),
              itemBuilder: (_, i) => _row(i),
              header: ListenableBuilder(
                listenable: d,
                builder: (context, _) => ListTile(
                  leading: Icon(
                    _origin == null ? Icons.my_location : Icons.trip_origin,
                    color: context.accent,
                  ),
                  title: Text(
                    _origin?.name ??
                        (d.demo ? 'Hamburg-Beispiel' : 'Aktueller Standort'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    _origin?.name == 'Kartenpunkt'
                        ? 'Start · ${_coordinates(_origin!)}'
                        : d.readyForRoute || _origin != null
                        ? d.routePreferences.summary
                        : d.location,
                  ),
                  onTap: _busy ? null : _selectOrigin,
                  trailing: IconButton(
                    tooltip: 'Startpunkt wählen',
                    icon: const Icon(Icons.edit_location_alt_outlined),
                    onPressed: _busy ? null : _selectOrigin,
                  ),
                ),
              ),
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_visits.length < 9) ...[
                    if (_visits.isNotEmpty)
                      _add('Zwischenstopp hinzufügen', _visits.length - 1),
                    _add(
                      _visits.isEmpty ? 'Ziel wählen' : 'Ziel anhängen',
                      _visits.length,
                    ),
                  ] else if (_visits.length > 9)
                    ListTile(
                      title: Text(
                        _origin == null
                            ? 'Die Anfahrt zum gewählten Start ist als Stopp enthalten.'
                            : 'Für eine weitere Anfahrt einen Stopp entfernen oder den aktuellen Standort als Start wählen.',
                      ),
                    )
                  else
                    const ListTile(
                      title: Text('Maximal 9 Ziele einschließlich Endziel.'),
                    ),
                  if (_visits.isNotEmpty && _visits.length <= _capacity)
                    ListenableBuilder(
                      listenable: d,
                      builder: (context, _) => ListTile(
                        contentPadding: const EdgeInsetsDirectional.only(
                          start: 12,
                        ),
                        leading: const Icon(Icons.departure_board_outlined),
                        title: const Text('Abfahrt planen'),
                        subtitle: Text(
                          [
                            if (_deadline case final target?)
                              'Termin ${journeyClock(target, d.now.toLocal())} Uhr',
                            if (_visits.length > 1) 'Aufenthalte',
                            if (_visits.length > 2) 'Reihenfolge',
                            'Parken und Fußweg',
                          ].join(' · '),
                        ),
                        onTap:
                            _busy ||
                                d.working ||
                                (_origin == null && !d.canCompare)
                            ? null
                            : _timing,
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error case final message?)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        message,
                        style: TextStyle(color: context.gold),
                      ),
                    ),
                  ),
                ListenableBuilder(
                  listenable: d,
                  builder: (context, _) => FilledButton.icon(
                    onPressed:
                        _busy ||
                            _visits.isEmpty ||
                            _visits.length > _capacity ||
                            (!d.readyForRoute && _origin == null) ||
                            d.working
                        ? null
                        : _preview,
                    icon: _busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.route_outlined),
                    label: Text(
                      _busy ? 'Route wird berechnet …' : 'Route ansehen',
                    ),
                  ),
                ),
                if (_origin == null &&
                    widget.onCompare != null &&
                    _visits.isNotEmpty &&
                    _visits.length <= _capacity)
                  ListenableBuilder(
                    listenable: d,
                    builder: (context, _) => TextButton.icon(
                      onPressed: !_busy && d.canCompare ? _compare : null,
                      icon: const Icon(Icons.alt_route_rounded),
                      label: const Text('Routen vergleichen'),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Number extends StatelessWidget {
  const _Number(this.index, this.goal);
  final int index;
  final bool goal;

  @override
  Widget build(BuildContext context) => goal
      ? Icon(Icons.location_on_rounded, color: context.signalRed, size: 28)
      : CircleAvatar(radius: 14, child: FittedBox(child: Text('${index + 1}')));
}

String _legLabel(PlannedTrip plan, List<double>? legs, [int? i]) {
  final start = i == null || i == 0 ? 0.0 : plan.arrivals[i - 1];
  final end = i == null ? plan.route.totalMeters : plan.arrivals[i];
  final distance = meters(end - start);
  if (legs == null) return distance;
  final duration = i == null ? legs.reduce((a, b) => a + b) : legs[i];
  if (duration <= 0) return distance;
  final mins = (duration / 60).ceil();
  final time = [
    if (mins >= 60) '${mins ~/ 60} Std.',
    if (mins % 60 != 0) '${mins % 60} Min.',
  ].join(' ');
  return '$time · $distance';
}

class _Preview extends StatelessWidget {
  const _Preview(this.drive, this.plan, this.draft);
  final Drive drive;
  final PlannedTrip plan;
  final JourneyDraft draft;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: drive,
    builder: (context, _) {
      final valid = drive.canStartPlan(plan);
      final approach = valid && drive.needsApproach(plan);
      final now = drive.now.toLocal();
      final traffic = drive.routing.info(plan.route);
      final legs =
          traffic?.legs(plan.arrivals) ??
          journeyLegs(plan.route, plan.arrivals);
      final times = legs == null
          ? null
          : JourneySlot.fromLegs(draft, now, legs);
      return RoutePreview(
        drive: drive,
        routes: [plan.route],
        origin: plan.origin,
        customOrigin: plan.customOrigin,
        draft: draft,
        stops: plan.stops,
        startLabel: !valid
            ? 'Zurück zur Planung'
            : approach
            ? 'Mit Anfahrt starten'
            : 'Starten',
        onStart: () => Navigator.pop(context, valid),
        compact: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _legLabel(plan, legs),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  approach
                      ? 'Geplante Strecke ohne Anfahrt'
                      : plan.stops.length > 1
                      ? '1. ${plan.stops.first.name} · ${_legLabel(plan, legs, 0)}'
                      : plan.customOrigin && !valid
                      ? 'Vorschau ab gewähltem Start'
                      : plan.route.offline
                      ? 'Offline · reine Fahrzeit'
                      : 'Direkt zum Ziel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.muted),
                ),
              ),
            ),
          ],
        ),
        details: [
          if (approach)
            const Text(
              'Die Zeit und die Strecke gelten ab dem gewählten Start. Beim Starten berechnet PrioCar die Anfahrt von deinem Standort. Alle Stopps bleiben erhalten.',
            ),
          if (plan.customOrigin && !valid)
            const Text(
              'Vorschau ab gewähltem Start. Zum Starten ist ein aktueller Standort nötig.',
            ),
          if (times != null &&
              (times.ready.difference(now) > times.driving ||
                  draft.deadline != null)) ...[
            Text(
              'Ankunft ca. ${journeyClock(times.ready, now)} Uhr · bei Abfahrt jetzt'
              '${times.ready == times.arrivals.last ? '' : ' inkl. Parken und Fußweg'}',
              style: TextStyle(color: context.muted),
            ),
            if (draft.deadline case final target?)
              if (times.ready
                  .add(Duration(minutes: draft.extras.reserve))
                  .isAfter(target))
                Text(
                  'Termin mit Puffer gefährdet.',
                  style: TextStyle(color: context.gold),
                ),
          ],
          Column(
            children: [
              for (final (i, stop) in plan.stops.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _Number(i, i == plan.stops.length - 1),
                  title: Text(
                    stop.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_legLabel(plan, legs, i)),
                      if (times != null)
                        Text(
                          [
                            'ca. ${journeyClock(times.arrivals[i], now)} Uhr',
                            if (i < plan.stops.length - 1 &&
                                draft.visits[i].minutes > 0)
                              '${draft.visits[i].minutes} Min. Aufenthalt',
                          ].join(' · '),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
}
