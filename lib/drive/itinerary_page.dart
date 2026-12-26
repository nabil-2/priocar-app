import 'package:flutter/material.dart';

import 'city_visit.dart';
import 'drive.dart';
import 'energy_page.dart';
import 'fuel_search.dart';
import 'handbook.dart';
import 'journey_planner.dart';
import 'journey_tools.dart';
import 'map.dart' show MapPointPicker, meters;
import 'rest_search.dart';
import 'route.dart';
import 'route_preview.dart';
import 'sheets.dart';
import 'visit_tools.dart';

class ItineraryPage extends StatefulWidget {
  const ItineraryPage(
    this.drive,
    this.initialStops, {
    super.key,
    this.onCompare,
    this.onGps,
  });
  final Drive drive;
  final List<Place> initialStops;
  final Future<PlannedTrip?> Function(BuildContext, JourneyDraft)? onCompare;
  final VoidCallback? onGps;

  @override
  State<ItineraryPage> createState() => _ItineraryPageState();
}

enum _Edit { map, up, down, remove }

enum _Action { start, edit, add, compare }

class _ItineraryPageState extends State<ItineraryPage> {
  Drive get d => widget.drive;
  late final _visits = widget.initialStops.map(JourneyVisit.new).toList();
  // Parking and walking belong to the final visit. The reserve still
  // applies to the whole journey, even after reversing the endpoints.
  final _atDestination = Expando<JourneyExtras>();
  int _reserve = 0;
  JourneyExtras get _extras {
    final end = _visits.lastOrNull;
    final costs = end == null ? null : _atDestination[end.identity];
    return (
      parking: costs?.parking ?? 0,
      walking: costs?.walking ?? 0,
      reserve: _reserve,
    );
  }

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
  RestChecks get _restStops => d.restChecks;
  bool get _renewRest => _visits.any((v) => _restStops.unverified(v.place));
  bool get _restAtEnd =>
      _visits.isNotEmpty && _restStops.contains(_visits.last.place);
  JourneyVisit? _start;
  Place? get _origin => _start?.place;
  String get _from =>
      _origin?.name ?? (d.demo ? 'Hamburg-Beispiel' : 'Aktueller Standort');
  int? _revision;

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
            if (mounted) _edit(() => _start = null);
          },
          seed: _origin,
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (_restStops.contains(result)) {
      setState(() => _error = 'Rastplätze nur als Zwischenstopp einfügen.');
      return;
    }
    _edit(() => _start = JourneyVisit(result));
  }

  void _swap() {
    if (_busy || _visits.isEmpty || _visits.length > 9 || _restAtEnd) return;
    // The destination is a point in space. Never let a GPS update
    // move it after the driver reverses the endpoints.
    final old =
        _start ??
        (d.readyForRoute && d.here != null
            ? JourneyVisit(
                Place(
                  d.demo ? 'Hamburg-Beispiel' : 'Standort beim Tausch',
                  d.here!,
                ),
              )
            : null);
    if (old == null) return;
    _edit(() {
      _start = _visits.last;
      _visits.last = old;
    });
  }

  bool _canPreview(PlannedTrip plan) =>
      _revision == d.routing.revision &&
      (_origin == null
          ? d.canStartPlan(plan)
          : plan.origin == _origin!.point &&
                plan.preferences.bits == d.routePreferences.bits &&
                plan.demo == d.demo &&
                (!d.offlineMode || plan.route.offline));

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

  Future<void> _fuel() async {
    if (_busy || _visits.isEmpty || _visits.length >= 9) return;
    final choice = await chooseFuel(
      context,
      d,
      stops: [for (final visit in _visits) visit.place],
      from: _origin?.point,
    );
    if (!mounted || choice == null) return;
    _edit(() => _visits.insert(choice.index, JourneyVisit(choice.place)));
  }

  Future<void> _rest() async {
    if (_busy || _visits.isEmpty || _visits.length >= 9 || _renewRest) return;
    final stops = [for (final visit in _visits) visit.place];
    final remaining = d.remainingStops;
    final sameTrip =
        _origin == null &&
        d.route != null &&
        remaining.length == stops.length &&
        stops.asMap().entries.every(
          (v) => identical(v.value, remaining[v.key]),
        );
    final trip = await chooseRest(
      context,
      d,
      stops,
      from: _origin?.point,
      navigating: sameTrip,
    );
    if (!mounted || trip == null) return;
    setState(() {
      final place = trip.plan.stops[trip.index];
      _visits.insert(trip.index, JourneyVisit(place));
      _plan = trip.plan;
      _revision = d.routing.revision;
      _error = null;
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
      if (_visits.isNotEmpty) {
        _atDestination[_visits.last.identity] = next.extras;
      }
      _reserve = next.extras.reserve;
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
        Navigator.pop(context, _restStops.verify(result));
      } else {
        _error = 'Standort oder Optionen geändert. Bitte neu planen.';
      }
    } on RouteException catch (error) {
      _error = error.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview({bool startNow = false}) async {
    if (_busy ||
        _visits.isEmpty ||
        _visits.length > _capacity ||
        (startNow && !d.readyForRoute)) {
      return;
    }
    _Action? action;
    VisitChange? replacement;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final previous = _plan;
      final revision = d.routing.revision;
      final candidate = previous != null && _canPreview(previous)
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
      final plan = _restStops.verify(candidate);
      _revision = revision;
      if (!_canPreview(plan)) {
        _plan = null;
        throw const RouteException(
          'Standort oder Optionen geändert. Bitte neu planen.',
        );
      }
      _plan = plan;
      action = startNow
          ? _Action.start
          : await Navigator.push<_Action>(
              context,
              MaterialPageRoute(
                builder: (_) => _Preview(
                  d,
                  plan,
                  _draft,
                  from: _from,
                  onVisit: (value) => replacement = value,
                  revision: revision,
                  allowCompare: _origin == null && widget.onCompare != null,
                  onGps: widget.onGps,
                ),
              ),
            );
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      if (!_canPreview(plan)) {
        _plan = null;
        _error = 'Standort oder Optionen geändert. Bitte neu planen.';
      } else if (replacement case final change?) {
        final i = change.index;
        if (i < 0 ||
            i >= _visits.length ||
            change.plan.stops.length != _visits.length ||
            !identical(plan, _plan) ||
            !d.parked) {
          throw const RouteException('Besuch geändert. Bitte neu planen.');
        }
        final old = _visits[i];
        if (_restStops.contains(old.place) ||
            old.place.fuelStop ||
            !_canPreview(change.plan)) {
          throw const RouteException(
            'Geprüfte Rast oder Fahrt geändert. Bitte neu planen.',
          );
        }
        final checked = _restStops.verify(change.plan);
        final visit = JourneyVisit(
          checked.stops[i],
          minutes: change.minutes,
          basePause: change.basePause,
          locked: old.locked,
        );
        // At the last stop the appointment concerns the door, not
        // unplugging and walking back to the car.
        _atDestination[visit.identity] = (
          parking: change.parking,
          walking: change.walking,
          reserve: _reserve,
        );
        _visits[i] = visit;
        _plan = checked;
      } else if (action == _Action.start) {
        if (d.canStartPlan(plan)) {
          Navigator.pop(context, plan);
        } else {
          _error = 'Zum Starten ist ein aktueller Standort nötig.';
        }
      }
    } on RouteException catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'Route nicht verfügbar. Bitte erneut versuchen.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
    if (action == _Action.add) {
      await _choose(_visits.length - 1);
    } else if (action == _Action.compare && d.canCompare) {
      await _compare();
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
        dense: true,
        titleTextStyle: Theme.of(context).textTheme.titleMedium,
        subtitleTextStyle: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: context.muted),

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
            if (_restStops.unverified(visit.place))
              RestChecks.renew
            else if (_restStops.contains(visit.place) &&
                (_plan?.preserveGeometry != true || !_canPreview(_plan!)))
              'Zufahrt wird erneut geprüft',
            if (visit.place.chargingStop) 'Ladestopp',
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
    dense: true,
    minLeadingWidth: 28,
    horizontalTitleGap: 8,
    leading: Icon(
      _visits.isEmpty ? Icons.location_on_outlined : Icons.add,
      color: context.accent,
    ),
    title: Text(label, style: TextStyle(color: context.accent)),
    onTap: _busy ? null : () => _choose(at),
    trailing: IconButton(
      tooltip: '$label auf der Karte',
      onPressed: _busy ? null : () => _choose(at, map: true),
      icon: const Icon(Icons.map_outlined),
    ),
  );

  Widget _startRow() => ListenableBuilder(
    listenable: d,
    builder: (context, _) => ListTile(
      contentPadding: const EdgeInsetsDirectional.only(start: 12),
      dense: true,
      titleTextStyle: Theme.of(context).textTheme.titleMedium,
      subtitleTextStyle: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: context.muted),
      minLeadingWidth: 28,
      horizontalTitleGap: 8,
      leading: Icon(
        _origin == null ? Icons.my_location : Icons.trip_origin,
        color: context.accent,
      ),
      title: Text(_from, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        _origin?.name == 'Kartenpunkt'
            ? 'Start · ${_coordinates(_origin!)}'
            : d.readyForRoute || _origin != null
            ? 'Start'
            : d.location,
      ),
      onTap: _busy ? null : _selectOrigin,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_visits.isNotEmpty && _visits.length <= 9)
            IconButton(
              tooltip: 'Start und Ziel tauschen',
              icon: const Icon(Icons.swap_vert_rounded),
              onPressed:
                  _busy || _restAtEnd || (_origin == null && !d.readyForRoute)
                  ? null
                  : _swap,
            ),
          IconButton(
            tooltip: 'Startpunkt wählen',
            icon: const Icon(Icons.edit_location_alt_outlined),
            onPressed: _busy ? null : _selectOrigin,
          ),
        ],
      ),
    ),
  );

  Widget _tools() => ListenableBuilder(
    listenable: d,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_visits.isNotEmpty && _visits.length <= _capacity)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            dense: true,
            minLeadingWidth: 28,
            horizontalTitleGap: 8,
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
            trailing: const Icon(Icons.chevron_right),
            onTap:
                _busy ||
                    _renewRest ||
                    d.working ||
                    (_origin == null && !d.canCompare)
                ? null
                : _timing,
          ),
        if (_origin == null &&
            widget.onCompare != null &&
            _visits.isNotEmpty &&
            _visits.length <= _capacity)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            dense: true,
            minLeadingWidth: 28,
            horizontalTitleGap: 8,
            leading: const Icon(Icons.alt_route_rounded),
            title: const Text('Routen vergleichen'),
            trailing: const Icon(Icons.chevron_right),
            onTap: !_busy && !_renewRest && d.canCompare ? _compare : null,
          ),
        if (!d.readyForRoute && !d.demo && widget.onGps != null)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            dense: true,
            minLeadingWidth: 28,
            horizontalTitleGap: 8,
            leading: Icon(Icons.location_searching, color: context.accent),
            title: Text(
              d.needsSettings || d.needsService
                  ? 'Einstellungen öffnen'
                  : 'Standort verwenden',
            ),
            subtitle: const Text(
              'Zum Losfahren wird dein Standort benötigt. Für die Vorschau kannst du den Start selbst wählen.',
            ),
            onTap: _busy ? null : widget.onGps,
          ),
        if (_origin != null && d.readyForRoute)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            dense: true,
            minLeadingWidth: 28,
            horizontalTitleGap: 8,
            leading: Icon(Icons.my_location, color: context.accent),
            title: const Text('Ab aktuellem Standort planen'),
            subtitle: const Text(
              'Sonst führt dich PrioCar bei Bedarf erst zum gewählten Start.',
            ),
            onTap: _busy ? null : () => _edit(() => _start = null),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(
            children: [
              Icon(
                Icons.directions_car_outlined,
                size: 18,
                color: context.muted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  d.routePreferences.summary,
                  style: TextStyle(color: context.muted, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _editor({required bool wide}) => ReorderableListView.builder(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
    buildDefaultDragHandles: false,
    itemCount: _visits.length,
    onReorder: (from, to) => _move(from, to > from ? to - 1 : to),
    itemBuilder: (_, i) => _row(i),
    header: Material(
      color: context.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: _startRow(),
    ),
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: context.surface,
          borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (_visits.length < 9) ...[
                if (_visits.isNotEmpty) ...[
                  const Divider(height: 1, indent: 48, endIndent: 12),
                  _add('Zwischenstopp hinzufügen', _visits.length - 1),
                  if (!d.demo)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.local_gas_station_outlined,
                        color: context.accent,
                      ),
                      title: const Text('Tankstopp hinzufügen'),
                      onTap: _busy || _renewRest ? null : _fuel,
                    ),
                  if (!d.demo)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.local_cafe_outlined,
                        color: context.accent,
                      ),
                      title: const Text('Rastplatz suchen'),
                      onTap: _busy || _renewRest ? null : _rest,
                    ),
                ],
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
            ],
          ),
        ),
        if (!wide) ...[const SizedBox(height: 10), _tools()],
      ],
    ),
  );

  Widget _actions() => ListenableBuilder(
    listenable: d,
    builder: (context, _) {
      final ready =
          !_busy &&
          !_renewRest &&
          _visits.isNotEmpty &&
          _visits.length <= _capacity &&
          !d.working;
      final direct = ready && d.readyForRoute;
      final canPreview = direct || (ready && _origin != null);
      return Material(
        color: context.surface,
        elevation: 3,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_busy)
                const SizedBox(
                  height: 48,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 12),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Route wird berechnet …'),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: canPreview ? () => _preview() : null,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(0, 48),
                        ),
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Route ansehen'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: direct
                            ? () => _preview(startNow: true)
                            : null,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(0, 48),
                        ),
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.navigation_rounded, size: 20),
                              SizedBox(width: 8),
                              Text('Starten'),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('Route planen'),
      ),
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
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 640 && box.maxWidth > box.maxHeight;
          final controls = Column(
            children: [
              Expanded(
                child: wide
                    ? ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        children: [_tools()],
                      )
                    : _editor(wide: false),
              ),
              if (_error case final message?)
                Semantics(
                  liveRegion: true,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: box.maxHeight * .28),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        message,
                        style: TextStyle(color: context.gold),
                      ),
                    ),
                  ),
                ),
              _actions(),
            ],
          );
          if (!wide) return controls;
          return Row(
            children: [
              Expanded(flex: 6, child: _editor(wide: true)),
              Expanded(flex: 5, child: controls),
            ],
          );
        },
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
  const _Preview(
    this.drive,
    this.plan,
    this.draft, {
    required this.from,
    required this.revision,
    required this.allowCompare,
    required this.onVisit,
    this.onGps,
  });
  final String from;
  final int revision;
  final bool allowCompare;
  final ValueChanged<VisitChange> onVisit;
  final VoidCallback? onGps;
  final Drive drive;
  final PlannedTrip plan;
  final JourneyDraft draft;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: drive,
    builder: (context, _) {
      final valid =
          revision == drive.routing.revision && drive.canStartPlan(plan);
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
        from: from,
        onEdit: () => Navigator.pop(context, _Action.edit),
        onAdd: plan.stops.length < 9
            ? () => Navigator.pop(context, _Action.add)
            : null,
        onCompare: allowCompare && drive.canCompare
            ? () => Navigator.pop(context, _Action.compare)
            : null,
        routes: [plan.route],
        origin: plan.origin,
        customOrigin: plan.customOrigin,
        draft: draft,
        stops: plan.stops,
        startIcon: valid ? Icons.navigation_rounded : Icons.edit_outlined,
        startLabel: !valid
            ? 'Zurück zur Planung'
            : approach
            ? 'Mit Anfahrt starten'
            : 'Starten',
        onStart: () =>
            Navigator.pop(context, valid ? _Action.start : _Action.edit),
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
                      : plan.customOrigin && !valid
                      ? 'Vorschau ab gewähltem Start'
                      : !valid
                      ? 'Bitte neu planen'
                      : times != null
                      ? 'Ankunft ca. ${journeyClock(times.ready, now)} Uhr'
                            '${times.ready != times.arrivals.last
                                ? ' · bis zur Tür'
                                : plan.route.offline
                                ? ' · offline'
                                : plan.stops.length > 1
                                ? (plan.stops.length == 2 ? ' · 1 Stopp' : ' · ${plan.stops.length - 1} Stopps')
                                : ''}'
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
          if (!drive.demo &&
              !plan.demo &&
              (!drive.offlineMode || plan.route.offline) &&
              (valid ||
                  (plan.customOrigin &&
                      revision == drive.routing.revision &&
                      plan.preferences.bits == drive.routePreferences.bits)))
            OutlinedButton.icon(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      EnergyPage(drive, plan, draft, revision: revision),
                ),
              ),
              icon: const Icon(Icons.battery_charging_full_outlined),
              label: const Text('Hin- und Rückweg prüfen'),
            ),
          if (!drive.demo &&
              !plan.demo &&
              !drive.offlineMode &&
              !plan.route.offline)
            VisitTools(CityVisit(drive, plan, draft, revision), (change) {
              onVisit(change);
              Navigator.pop(context, _Action.edit);
            }),
          if (approach)
            const Text(
              'Die Zeit und die Strecke gelten ab dem gewählten Start. Beim Starten berechnet PrioCar die Anfahrt von deinem Standort. Alle Stopps bleiben erhalten.',
            ),
          if (plan.customOrigin && !drive.readyForRoute)
            const Text(
              'Vorschau ab gewähltem Start. Zum Starten ist ein aktueller Standort nötig.',
            ),
          if (!drive.demo && !drive.readyForRoute && onGps != null)
            TextButton.icon(
              onPressed: onGps,
              icon: const Icon(Icons.my_location),
              label: Text(
                drive.needsSettings || drive.needsService
                    ? 'Einstellungen öffnen'
                    : 'Standort verwenden',
              ),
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
