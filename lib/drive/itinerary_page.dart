import 'package:flutter/material.dart';

import 'drive.dart';
import 'map.dart' show RoadMap, meters;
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
  final Future<PlannedTrip?> Function(BuildContext, List<Place>)? onCompare;

  @override
  State<ItineraryPage> createState() => _ItineraryPageState();
}

enum _Edit { map, up, down, remove }

// A route can revisit the same destination. Key individual visits, not pins.
class _Visit {
  _Visit(this.place);
  final Place place;
}

class _ItineraryPageState extends State<ItineraryPage> {
  Drive get d => widget.drive;
  late final _visits = widget.initialStops.map(_Visit.new).toList();
  bool _busy = false;
  String? _error;
  PlannedTrip? _plan;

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
            ? _PickPoint(
                d,
                replace ? _visits[at].place : _visits.lastOrNull?.place,
              )
            : SearchPage(d),
      ),
    );
    if (!mounted || result == null) return;
    _edit(() {
      if (replace) _visits.removeAt(at);
      _visits.insert(at, _Visit(result));
    });
  }

  Future<void> _options() async {
    final before = d.routePreferences.bits;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => RouteOptionsPage(d)),
    );
    if (mounted && d.routePreferences.bits != before) _edit();
  }

  Future<void> _compare() async {
    final compare = widget.onCompare;
    if (compare == null || _busy || _visits.isEmpty || _visits.length > 9) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await compare(context, [
        for (final visit in _visits) visit.place,
      ]);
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
    if (_busy || _visits.isEmpty || _visits.length > 9) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final previous = _plan;
      final plan = previous != null && d.canStartPlan(previous)
          ? previous
          : await d.planTrip([for (final visit in _visits) visit.place]);
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      if (!d.canStartPlan(plan)) {
        throw const RouteException(
          'Standort oder Optionen geändert. Bitte neu planen.',
        );
      }
      _plan = plan;
      final start = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => _Preview(d, plan)),
      );
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      if (!d.canStartPlan(plan)) {
        _plan = null;
        _error = 'Standort oder Optionen geändert. Bitte neu planen.';
      } else if (start == true) {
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
            if (visit.place.name == 'Kartenpunkt')
              '${visit.place.point.latitude.toStringAsFixed(5)}, ${visit.place.point.longitude.toStringAsFixed(5)}',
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
                  leading: Icon(Icons.my_location, color: context.accent),
                  title: Text(
                    d.demo ? 'Hamburg-Beispiel' : 'Aktueller Standort',
                  ),
                  subtitle: Text(
                    d.readyForRoute ? d.routePreferences.summary : d.location,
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
                  ] else
                    const ListTile(
                      title: Text('Maximal 9 Ziele einschließlich Endziel.'),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                    child: ListenableBuilder(
                      listenable: d,
                      builder: (context, _) => Text(
                        d.offlineMode
                            ? 'Die Route wird auf dem Gerät berechnet.'
                            : 'Für die Vorschau gehen Start und alle Ziele an ${d.routePreferences.router} von FOSSGIS. Beim Starten wird die Route nicht erneut angefragt.',
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: context.muted),
                      ),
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
                            _visits.length > 9 ||
                            !d.readyForRoute ||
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
                if (widget.onCompare != null &&
                    _visits.isNotEmpty &&
                    _visits.length <= 9)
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

class _PickPoint extends StatefulWidget {
  const _PickPoint(this.drive, this.seed);
  final Drive drive;
  final Place? seed;
  @override
  State<_PickPoint> createState() => _PickPointState();
}

class _PickPointState extends State<_PickPoint> {
  Place? point;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Auf Karte wählen')),
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: RoadMap(
              widget.drive,
              (value) => setState(() => point = value),
              pending: point ?? widget.seed,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(
              onPressed: point == null
                  ? null
                  : () => Navigator.pop(context, point),
              child: Text(
                point == null ? 'Punkt gedrückt halten' : 'Punkt übernehmen',
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

String _legLabel(PlannedTrip plan, [int? i]) {
  final start = i == null || i == 0 ? 0.0 : plan.arrivals[i - 1];
  final end = i == null ? plan.route.totalMeters : plan.arrivals[i];
  final distance = meters(end - start);
  final a = plan.route.secondsAt(start), b = plan.route.secondsAt(end);
  if (a == null || b == null || b <= a) return distance;
  final mins = ((b - a) / 60).ceil();
  final time = [
    if (mins >= 60) '${mins ~/ 60} Std.',
    if (mins % 60 != 0) '${mins % 60} Min.',
  ].join(' ');
  return '$time · $distance';
}

class _Preview extends StatelessWidget {
  const _Preview(this.drive, this.plan);
  final Drive drive;
  final PlannedTrip plan;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: drive,
    builder: (context, _) {
      final valid = drive.canStartPlan(plan);
      return RoutePreview(
        drive: drive,
        routes: [plan.route],
        origin: plan.origin,
        stops: plan.stops,
        startLabel: valid ? 'Starten' : 'Zurück zur Planung',
        onStart: () => Navigator.pop(context, valid),
        compact: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _legLabel(plan),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  plan.stops.length > 1
                      ? '1. ${plan.stops.first.name} · ${_legLabel(plan, 0)}'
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
          if (plan.stops.length > 1)
            Text(
              'Ohne Aufenthalt an den Stopps',
              style: TextStyle(color: context.muted),
            ),
          for (final (i, stop) in plan.stops.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _Number(i, i == plan.stops.length - 1),
              title: Text(
                stop.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(_legLabel(plan, i)),
            ),
        ],
      );
    },
  );
}
