import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;

import 'drive.dart';
import 'journey_planner.dart';
import 'map.dart' show MapPointPicker, meters;
import 'places.dart' show validEntrance, sameMapPoint;
import 'route.dart';
import 'sheets.dart';

/// Forecast only. The caller still owns its route comparison or commute.
Future<void> showJourneyTools(
  BuildContext context,
  Drive drive,
  LatLng origin,
  List<Place> stops, {
  bool quick = false,
  bool customOrigin = false,
  JourneyDraft? draft,
}) async {
  if (stops.isEmpty || stops.length > 10) return;
  await Navigator.push<JourneyDraft>(
    context,
    MaterialPageRoute(
      builder: (_) => _JourneyPage(
        drive,
        origin,
        draft ?? JourneyDraft(stops.map(JourneyVisit.new).toList()),
        quick: quick,
        customOrigin: customOrigin,
      ),
    ),
  );
}

Future<JourneyDraft?> editJourneyTools(
  BuildContext context,
  Drive drive,
  LatLng origin,
  JourneyDraft draft, {
  required bool customOrigin,
}) => Navigator.push<JourneyDraft>(
  context,
  MaterialPageRoute(
    builder: (_) => _JourneyPage(
      drive,
      origin,
      draft,
      editing: true,
      customOrigin: customOrigin,
    ),
  ),
);

String journeyClock(DateTime at, DateTime today) {
  String two(int value) => value.toString().padLeft(2, '0');
  final day = DateUtils.isSameDay(at, today)
      ? ''
      : '${two(at.day)}.${two(at.month)}. ';
  return '$day${two(at.hour)}:${two(at.minute)}';
}

String detourLabel(double extra) {
  if (extra.abs() < 60) return 'Unter 1 Min. Unterschied';
  return '${extra < 0 ? '−' : '+'}${(extra.abs() / 60).round()} Min.';
}

class MinuteChoice extends StatelessWidget {
  const MinuteChoice(this.label, this.minutes, this.onChanged, {super.key});
  final String label;
  final int minutes;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<int>(
    tooltip: label,
    enabled: onChanged != null,
    onSelected: onChanged,
    initialValue: minutes,
    itemBuilder: (_) => [
      for (final m in [0, 2, 5, 10, 15, 20, 25, 30, 45, 60, 90, 120])
        PopupMenuItem(value: m, child: Text('$m Min.')),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      child: Text(
        '$label · $minutes Min. ▾',
        style: TextStyle(color: context.accent),
      ),
    ),
  );
}

class _JourneyPage extends StatefulWidget {
  const _JourneyPage(
    this.drive,
    this.origin,
    this.draft, {
    this.editing = false,
    this.quick = false,
    this.customOrigin = false,
  });
  final Drive drive;
  final LatLng origin;
  final JourneyDraft draft;
  final bool editing, quick, customOrigin;

  @override
  State<_JourneyPage> createState() => _JourneyState();
}

const _distance = DistanceHaversine(roundResult: false);
const _changed = 'Start oder Optionen geändert. Bitte neu planen.';

class _JourneyState extends State<_JourneyPage> {
  Drive get d => widget.drive;
  late final _original = d.route;
  late final _preferences = d.routePreferences.bits;
  late final _constraints = _routingOptions;
  (bool, bool, bool) get _routingOptions =>
      (d.routing.avoidTunnels, d.routing.sideOfRoad, d.routing.pickup);
  late final _demo = d.demo;
  late final _offline = d.offlineMode;
  late final _visits = List.of(widget.draft.visits);
  late var _extras = widget.draft.extras;
  late var _deadline = widget.draft.deadline;
  late var _cautious = widget.draft.cautious;
  bool _busy = false;
  String? _error;
  DepartureForecast? _forecast;
  String? _source;
  ({List<JourneyVisit> visits, int saved, String source})? _proposal;
  final _lots = <Place>[];
  final _costs = <Place, JourneyExtras>{};
  DetourTimes? _detours;
  String? _parkingSource;
  final _compared = <Place>{};
  final _results = GlobalKey();

  Place get _goal => _visits.last.place;
  LatLng get _address => _goal.addressPoint ?? _goal.point;
  JourneyDraft get _draft => JourneyDraft(
    _visits,
    extras: _extras,
    deadline: _deadline,
    cautious: _cautious,
  );
  bool get _google => !_offline && !_demo && d.routing.enabled;
  bool get _valid =>
      mounted &&
      identical(_original, d.route) &&
      d.routePreferences.bits == _preferences &&
      _constraints == _routingOptions &&
      d.demo == _demo &&
      d.offlineMode == _offline &&
      !d.working &&
      d.visible &&
      (widget.customOrigin ||
          d.canCompare &&
              d.here != null &&
              _distance(widget.origin, d.here!) <= 35);
  bool get _editable => !_busy && _valid && d.canEditWhileParked;

  @override
  void initState() {
    super.initState();
    if (widget.quick) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_editable) _compare();
      });
    }
  }

  bool _current() => _valid && ModalRoute.isCurrentOf(context) == true;

  void _check() {
    if (!_valid || ModalRoute.isCurrentOf(context) != true) {
      throw const RouteException(_changed);
    }
  }

  void _change(VoidCallback edit) {
    if (!_editable) return;
    setState(() {
      edit();
      _forecast = null;
      _proposal = null;
      _detours = null;
      _error = null;
    });
  }

  Future<void> _run(Future<void> Function() task) async {
    if (!_editable) return;
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await task();
      _check();
    } on RouteException catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'Keine Fahrzeit verfügbar. Bitte erneut versuchen.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<LatLng> _points(List<JourneyVisit> visits) => [
    widget.origin,
    for (final visit in visits) visit.place.point,
  ];

  Future<PlannedTrip> _standard(List<JourneyVisit> visits) {
    _check();
    return d.planTrip(
      [for (final visit in visits) visit.place],
      from: widget.origin,
      traffic: false,
      current: _current,
    );
  }

  Future<double?> _seconds(List<JourneyVisit> visits, bool google) async {
    _check();
    if (google) {
      if (!_google) return null;
      return (await d.routing.compute(
        _points(visits),
        current: _current,
      )).firstOrNull?.seconds;
    }
    final plan = await _standard(visits);
    return d.routing.info(plan.route)?.seconds ?? plan.route.seconds;
  }

  Future<void> _compare() => _run(() async {
    final now = d.now.toLocal();
    final draft = _draft;
    _forecast = null;
    if (_deadline != null && !_deadline!.isAfter(now)) {
      throw const RouteException('Bitte einen zukünftigen Termin wählen.');
    }
    if (_google && d.routing.left >= (_deadline == null ? 3 : 5)) {
      _source =
          'Google Maps · Verkehr${_cautious ? ' · vorsichtiges Szenario' : ''}';
      _forecast = await sampleDepartures(draft, now, (departure) async {
        _check();
        if (!_google) return null;
        final trip = (await d.routing.compute(
          _points(_visits),
          departure: departure == now ? null : departure,
          trafficModel: _cautious ? 'PESSIMISTIC' : null,
          current: _current,
        )).firstOrNull;
        if (trip == null) return null;
        return _visits.length == 1 ? [trip.seconds] : trip.legSeconds;
      });
    }
    if (_forecast == null) {
      final plan = await _standard(_visits);
      final city = d.routing.info(plan.route);
      var learned = 0, sampled = 0;
      _forecast = await sampleDepartures(draft, now, (departure) async {
        _check();
        sampled++;
        if (departure == now && city != null && city.google == null) {
          return city.legs(plan.arrivals);
        }
        final range = !_demo ? d.reports.etaRange(plan.route, departure) : null;
        var factor = 1.0;
        if (range != null && range.low >= .5 && range.high <= 2) {
          learned++;
          factor = _cautious ? range.high : (range.low + range.high) / 2;
        }
        return journeyLegs(plan.route, plan.arrivals, factor: factor);
      });
      _source = [
        if (_google) 'Google-Prognose nicht verfügbar',
        plan.route.offline ? 'Offline' : 'PrioCar',
        if (city != null) 'Jetzt · ${city.source}',
        if (learned > 0)
          'Eigene Fahrten für $learned von $sampled Zeiten${_cautious ? ' · oberer Bereich' : ''}',
        if (learned + (city == null ? 0 : 1) < sampled)
          learned == 0 && city == null
              ? 'Streckenzeit ohne Verkehrsprognose'
              : 'Sonst Streckenzeit',
      ].join(' · ');
    }
    if (_forecast == null) {
      throw const RouteException('Für diese Strecke fehlt die Fahrzeit.');
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_results.currentContext case final result?) {
        Scrollable.ensureVisible(
          result,
          duration: const Duration(milliseconds: 220),
        );
      }
    });
  });

  Future<void> _appointment() async {
    final now = d.now.toLocal();
    final initial = _deadline?.isAfter(now) == true
        ? _deadline!
        : now.add(const Duration(hours: 1));
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 30)),
      helpText: 'Ankunftstag',
      cancelText: 'Abbrechen',
      confirmText: 'Weiter',
      fieldLabelText: 'Datum',
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: 'Spätestens ankommen um',
      cancelText: 'Abbrechen',
      confirmText: 'Übernehmen',
      hourLabelText: 'Stunde',
      minuteLabelText: 'Minute',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (!mounted || time == null) return;
    final target = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (!target.isAfter(d.now.toLocal()) || target.hour != time.hour) {
      setState(
        () => _error = 'Bitte eine gültige Uhrzeit in der Zukunft wählen.',
      );
      return;
    }
    _change(() => _deadline = target);
  }

  Future<void> _order() => _run(() async {
    _proposal = null;
    List<JourneyVisit>? next;
    if (_google && d.routing.left >= flexibleGroups(_visits).length + 2) {
      next = await proposeVisitOrder(widget.origin, _visits, (points) async {
        _check();
        if (!_google) return null;
        return (await d.routing.compute(
          points,
          optimize: true,
          current: _current,
        )).firstOrNull?.order;
      });
    }
    final optimized = next != null;
    next ??= await proposeVisitOrder(
      widget.origin,
      _visits,
      (points) async => localVisitOrder(points),
    );
    if (next == null ||
        next.indexed.every((row) => row.$2 == _visits[row.$1])) {
      throw const RouteException('Kein anderer Ablauf vorgeschlagen.');
    }
    var google = optimized;
    double? before, after;
    if (google) {
      before = await _seconds(_visits, true);
      if (before != null) after = await _seconds(next, true);
      google = before != null && after != null;
    }
    if (!google) {
      before = await _seconds(_visits, false);
      after = await _seconds(next, false);
    }
    if (before == null || after == null) {
      throw const RouteException(
        'Die Fahrzeiten lassen sich nicht vergleichen.',
      );
    }
    if (before <= after) {
      throw const RouteException(
        'Kein Zeitgewinn für eine andere Reihenfolge.',
      );
    }
    _proposal = (
      visits: next,
      saved: (before - after).round(),
      source: google ? 'Google Maps' : 'PrioCar',
    );
  });

  Future<void> _findParking() => _run(() async {
    final hits = await d.services.parking(_address);
    _check();
    final nearby =
        hits
            .where(
              (p) =>
                  validEntrance(_goal, p.point) &&
                  p.point != _goal.point &&
                  _distance(_address, p.point) <= 2000,
            )
            .toList()
          ..sort(
            (a, b) => _distance(
              _address,
              a.point,
            ).compareTo(_distance(_address, b.point)),
          );
    final count = _lots.length;
    for (final place in nearby) {
      if (_lots.length == 8) break;
      if (_lots.every((other) => _distance(other.point, place.point) > 25)) {
        _lots.add(place);
      }
    }
    if (_lots.length == count) {
      throw const RouteException(
        'Keine weiteren Parkplätze im Umkreis von 2 km.',
      );
    }
    _detours = null;
  });

  Future<void> _manualParking() async {
    final lot = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => MapPointPicker(d, _goal)),
    );
    if (!_editable || lot == null) return;
    if (!validEntrance(_goal, lot.point) ||
        sameMapPoint(_goal.point, lot.point) ||
        sameMapPoint(_goal.addressPoint ?? _goal.point, lot.point) ||
        _lots.any((other) => sameMapPoint(other.point, lot.point))) {
      setState(() => _error = 'Bitte einen anderen Parkplatz wählen.');
      return;
    }
    setState(() {
      _lots.insert(0, lot);
      _detours = null;
      _error = null;
    });
  }

  JourneyVisit _parkingGoal(Place lot) {
    final visit = _visits.last;
    final pause = visit.basePause ?? visit.minutes;
    final cost = _costs[lot] ?? _extras;
    return JourneyVisit(
      Place(
        _goal.name,
        lot.point,
        originalName: _goal.originalName ?? _goal.name,
        addressPoint: _address,
      ),
      locked: visit.locked,
      basePause: pause,
      minutes: pause + cost.parking + 2 * cost.walking,
      sameWalkBack: true,
    );
  }

  int _lotMinutes(Place p) {
    final extra = _costs[p] ?? _extras;
    return extra.parking + extra.walking;
  }

  bool get _useMatrix =>
      _google &&
      _lots.length > 4 &&
      !d.routing.avoidTunnels &&
      !d.routePreferences.shortest &&
      d.routing.left >= _lots.length + 5;

  Future<void> _rankParking() => _run(() async {
    _detours = null;
    Future<double?> duration(Place? lot, bool google) => _seconds(
      lot == null
          ? _visits
          : [..._visits.take(_visits.length - 1), _parkingGoal(lot)],
      google,
    );
    // The final leg is useful only for preselection. Full trips keep every
    // earlier visit in the ETA, including when the matrix is unavailable.
    var candidates = _lots;
    if (_useMatrix) {
      final start = _visits.length < 2
          ? widget.origin
          : _visits[_visits.length - 2].place.point;
      final times = await d.routing.matrix(start, [
        for (final p in _lots) p.point,
      ], current: _current);
      _check();
      candidates = DetourTimes(0, {
        for (final (i, p) in _lots.indexed)
          if (i < times.length && times[i] != null) p: times[i]!,
      }).ranked(_lots, _lotMinutes);
    }
    _compared
      ..clear()
      ..addAll(candidates.take(4));
    _parkingSource = 'Google Maps';
    if (_google && d.routing.left > _compared.length) {
      _detours = await compareDetours(
        _compared.toList(),
        (p) => duration(p, true),
      );
    }
    if (_detours == null) {
      _parkingSource = 'PrioCar';
      final direct = await duration(null, false);
      if (direct == null || direct <= 0) {
        throw const RouteException('Fahrzeit fehlt.');
      }
      final driving = <Place, double>{};
      for (final lot in _compared) {
        try {
          final time = await duration(lot, false);
          if (time != null && time > 0) driving[lot] = time;
        } on RouteException {
          _check();
        }
      }
      _detours = DetourTimes(direct, driving);
    }
  });

  List<Widget> _appointments() {
    final deadline = _deadline;
    return [
      GroupPanel(
        children: [
          ListTile(
            leading: const Icon(Icons.event_outlined),
            title: Text(
              deadline == null
                  ? 'Ankunft festlegen'
                  : 'Bis ${journeyClock(deadline, d.now.toLocal())} Uhr',
            ),
            subtitle: Text(
              deadline == null
                  ? 'Für einen Termin rückwärts planen'
                  : 'Termin ändern',
            ),
            onTap: _editable ? _appointment : null,
            trailing: deadline == null
                ? null
                : IconButton(
                    tooltip: 'Termin entfernen',
                    icon: const Icon(Icons.close),
                    onPressed: _editable
                        ? () => _change(() => _deadline = null)
                        : null,
                  ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Wrap(
              children: [
                MinuteChoice(
                  'Parken',
                  _extras.parking,
                  !_editable
                      ? null
                      : (v) => _change(
                          () => _extras = (
                            parking: v,
                            walking: _extras.walking,
                            reserve: _extras.reserve,
                          ),
                        ),
                ),
                MinuteChoice(
                  'Fußweg',
                  _extras.walking,
                  !_editable
                      ? null
                      : (v) => _change(
                          () => _extras = (
                            parking: _extras.parking,
                            walking: v,
                            reserve: _extras.reserve,
                          ),
                        ),
                ),
                if (deadline != null)
                  MinuteChoice(
                    'Puffer',
                    _extras.reserve,
                    !_editable
                        ? null
                        : (v) => _change(
                            () => _extras = (
                              parking: _extras.parking,
                              walking: _extras.walking,
                              reserve: v,
                            ),
                          ),
                  ),
              ],
            ),
          ),
          SwitchListTile(
            title: const Text('Vorsichtig planen'),
            subtitle: Text(
              _google
                  ? 'Möglicher Verlauf bei ungünstigem Verkehr'
                  : 'Oberer Zeitwert aus eigenen Fahrten, falls vorhanden',
            ),
            value: _cautious,
            onChanged: _editable ? (v) => _change(() => _cautious = v) : null,
          ),
        ],
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _editable ? _compare : null,
        icon: const Icon(Icons.departure_board_outlined),
        label: Text(
          _forecast == null ? 'Abfahrten vergleichen' : 'Zeiten aktualisieren',
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          _google
              ? 'Jetzt, +15 und +30 Min. · ${deadline == null ? '3' : 'bis zu 5'} Anfragen an Google Maps. Start und Ziele werden übermittelt. Bei Ausfall rechnet PrioCar.'
              : 'Jetzt, +15 und +30 Min. · ${_offline ? 'Offlinekarte' : d.routePreferences.router} und passende frühere Fahrten.',
          style: TextStyle(color: context.muted),
        ),
      ),
    ];
  }

  Widget _times(DepartureForecast forecast) {
    final now = d.now.toLocal();
    final latest = forecast.latest;
    final first = forecast.slots.first;
    final missed =
        latest == null ||
        latest.departure.add(const Duration(minutes: 1)).isBefore(now);
    final withStops = _visits.length > 1;
    return Column(
      key: _results,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Abfahrt und Ankunft'),
        GroupPanel(
          children: [
            if (_deadline != null)
              ListTile(
                leading: Icon(
                  missed ? Icons.warning_amber : Icons.alarm_on,
                  color: missed ? context.gold : context.signalGreen,
                ),
                title: Text(
                  missed
                      ? 'Termin gefährdet'
                      : 'Bis ${journeyClock(latest.departure, now)} Uhr losfahren',
                ),
                subtitle: Text(
                  missed
                      ? (latest == null
                            ? 'Keine geprüfte Zeit reicht inklusive Puffer.'
                            : 'Bitte Zeiten aktualisieren.')
                      : 'Letzte geprüfte Abfahrt mit ${_extras.reserve} Min. Puffer',
                ),
              ),
            for (final slot in forecast.slots) ...[
              if (slot != first || _deadline != null) const Divider(),
              ListTile(
                title: Text(
                  '${journeyClock(slot.departure, now)} → ${journeyClock(slot.ready, now)} Uhr',
                ),
                subtitle: Text(
                  [
                    '${(slot.driving.inSeconds / 60).ceil()} Min. Fahrt',
                    if (slot == forecast.earliest) 'Früheste Ankunft',
                    if (slot == forecast.shortest &&
                        forecast.slots.any((s) => s.driving != slot.driving))
                      'Kürzeste Fahrzeit',
                    if (!forecast.fits(slot)) 'Zu spät mit Puffer',
                  ].join(' · '),
                ),
              ),
              if (withStops || slot.ready != slot.arrivals.last)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(
                    [
                      for (final (i, visit) in _visits.indexed)
                        '${journeyClock(slot.arrivals[i], now)}  ${visit.place.name}${i < _visits.length - 1 && visit.minutes > 0 ? ' · ${visit.minutes} Min. Aufenthalt' : ''}',
                      if (slot.ready != slot.arrivals.last)
                        '+ ${_extras.parking + _extras.walking} Min. Parken und Fußweg',
                    ].join('\n'),
                  ),
                ),
            ],
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Stand ${journeyClock(first.departure, now)} · $_source'
            '${withStops ? ' · Aufenthalte zur Fahrtzeit addiert' : ''}',
            style: TextStyle(color: context.muted),
          ),
        ),
      ],
    );
  }

  List<Widget> _stops() => [
    const SectionLabel('Aufenthalte und Reihenfolge'),
    GroupPanel(
      children: [
        for (final (i, visit) in _visits.take(_visits.length - 1).indexed)
          ListTile(
            title: Text('${i + 1}. ${visit.place.name}'),
            subtitle: Align(
              alignment: Alignment.centerLeft,
              child: MinuteChoice(
                'Aufenthalt',
                visit.minutes,
                !_editable
                    ? null
                    : (v) => _change(() => _visits[i] = visit.edit(minutes: v)),
              ),
            ),
            trailing: widget.editing
                ? IconButton(
                    tooltip: visit.locked
                        ? 'Position freigeben'
                        : 'Position festlegen',
                    icon: Icon(visit.locked ? Icons.lock : Icons.lock_open),
                    onPressed: !_editable
                        ? null
                        : () => _change(
                            () =>
                                _visits[i] = visit.edit(locked: !visit.locked),
                          ),
                  )
                : null,
          ),
        ListTile(
          title: Text('Ziel · ${_goal.name}'),
          trailing: const Icon(Icons.flag_outlined),
        ),
      ],
    ),
    if (_visits.length > 2 && widget.editing) ...[
      const SizedBox(height: 8),
      const Text(
        'Fixierte Stopps und das Ziel bleiben an ihrer Position. Nur die Stopps dazwischen können wechseln.',
      ),
      OutlinedButton.icon(
        icon: const Icon(Icons.swap_vert),
        onPressed: _editable && flexibleGroups(_visits).isNotEmpty
            ? _order
            : null,
        label: const Text('Reihenfolge prüfen'),
      ),
      if (_proposal case final offer?)
        GroupPanel(
          children: [
            ListTile(
              title: Text(
                '${offer.saved < 60 ? 'Unter 1' : (offer.saved / 60).round()} Min. schneller · ${offer.source}',
              ),
              subtitle: Text(
                [
                  for (final (i, v) in offer.visits.indexed)
                    '${i + 1}. ${v.place.name}${v.locked ? ' · fix' : ''}',
                ].join('\n'),
              ),
            ),
            FilledButton(
              onPressed: _editable ? () => _accept(offer.visits) : null,
              child: const Text('Reihenfolge übernehmen'),
            ),
          ],
        ),
    ],
  ];

  void _accept(List<JourneyVisit> visits, [JourneyExtras? extras]) {
    if (!_editable ||
        !widget.editing ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final cost = extras ?? _extras;
    final original = widget.draft;
    final result = List.of(visits);
    if (result.isNotEmpty &&
        original.visits.isNotEmpty &&
        identical(result.last.identity, original.visits.last.identity) &&
        cost != original.extras) {
      result.last = result.last.adjustAccess(original.extras, cost);
    }
    Navigator.pop(
      context,
      JourneyDraft(
        result,
        extras: cost,
        deadline: _deadline,
        cautious: _cautious,
      ),
    );
  }

  Widget _parking() {
    final detours = _detours;
    final lots = detours?.ranked(_lots, _lotMinutes) ?? _lots;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      leading: const Icon(Icons.local_parking),
      title: const Text('Parken am Ziel'),
      subtitle: const Text('Anfahrt, Parkplatzsuche und Fußweg'),
      children: [
        const Text(
          'Zufahrt vorab prüfen. Hier schätzt du die Gehzeit je Richtung und die Suche selbst. Hamburger Tarife und Fußwege findest du unter „Route ansehen“ bei „Parken am Ziel“.',
        ),
        if (_lots.length < 8) ...[
          if (!_offline) ...[
            OutlinedButton(
              onPressed: _editable ? _findParking : null,
              child: const Text('Parkplätze suchen'),
            ),
            Text(
              'Gerundeter Zielpunkt an Photon · © OpenStreetMap contributors',
              style: TextStyle(color: context.muted),
            ),
          ],
          TextButton.icon(
            icon: const Icon(Icons.add_location_alt_outlined),
            onPressed: _editable ? _manualParking : null,
            label: const Text('Auf Karte wählen'),
          ),
        ],
        if (_lots.isNotEmpty) ...[
          Text(
            [
              if (_useMatrix)
                'Vorauswahl über Google Maps · ${_lots.length} einzeln berechnete Matrixziele.'
              else if (_lots.length > 4)
                'Vorauswahl nach Nähe, eigene Punkte zuerst.',
              'Bis zu vier vollständige Fahrten und die direkte Fahrt mit ${_google
                  ? 'Google Maps'
                  : _offline
                  ? 'der Offlinekarte'
                  : d.routePreferences.router}.',
            ].join(' '),
            style: TextStyle(color: context.muted),
          ),
          FilledButton(
            onPressed: _editable ? _rankParking : null,
            child: const Text('Gesamtzeit vergleichen'),
          ),
          if (detours != null)
            Text(
              '$_parkingSource · Unterschied zur direkten Fahrt mit allen Zwischenstopps, ohne Parkplatzsuche am ursprünglichen Ziel.',
            ),
          for (final lot in lots)
            _lot(lot, detours?.extra(lot, _lotMinutes(lot))),
        ],
      ],
    );
  }

  Widget _lot(Place lot, double? extra) {
    final cost = _costs[lot] ?? _extras;
    final driving = _detours?.driving[lot];
    final dwell = _visits
        .take(_visits.length - 1)
        .fold(0, (v, s) => v + s.minutes);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: GroupPanel(
        children: [
          ListTile(
            title: Text(lot.name),
            subtitle: Text(
              [
                '${meters(_distance(lot.point, _address))} Luftlinie',
                if (extra != null && driving != null)
                  '${(driving / 60).ceil() + dwell + cost.parking + cost.walking} Min. gesamt · ${detourLabel(extra)}'
                else if (_detours != null)
                  _compared.contains(lot)
                      ? 'Fahrzeit unbekannt'
                      : 'Nicht in der Vorauswahl',
              ].join('\n'),
            ),
            trailing: IconButton(
              tooltip: 'Parkplatz entfernen',
              icon: const Icon(Icons.close),
              onPressed: !_editable
                  ? null
                  : () => setState(() {
                      _lots.remove(lot);
                      _costs.remove(lot);
                    }),
            ),
          ),
          Wrap(
            children: [
              MinuteChoice(
                'Parken',
                cost.parking,
                !_editable
                    ? null
                    : (v) => setState(
                        () => _costs[lot] = (
                          parking: v,
                          walking: cost.walking,
                          reserve: _extras.reserve,
                        ),
                      ),
              ),
              MinuteChoice(
                'Fußweg',
                cost.walking,
                !_editable
                    ? null
                    : (v) => setState(
                        () => _costs[lot] = (
                          parking: cost.parking,
                          walking: v,
                          reserve: _extras.reserve,
                        ),
                      ),
              ),
            ],
          ),
          if (widget.editing)
            TextButton(
              onPressed: !_editable
                  ? null
                  : () => _accept(
                      [..._visits.take(_visits.length - 1), _parkingGoal(lot)],
                      (
                        parking: cost.parking,
                        walking: cost.walking,
                        reserve: _extras.reserve,
                      ),
                    ),
              child: const Text('Als Einfahrt übernehmen'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Abfahrt planen')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) => Column(
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (!d.canEditWhileParked)
              const Text('Zum Bearbeiten bitte anhalten.'),
            if (!_valid || _error != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    !_valid ? _changed : _error!,
                    style: TextStyle(color: context.gold),
                  ),
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  Text(
                    _goal.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  ..._appointments(),
                  if (_valid && _forecast != null) _times(_forecast!),
                  if (_visits.length > 1) ..._stops(),
                  if (!_goal.fuelStop &&
                      !_goal.chargingStop &&
                      !d.restChecks.contains(_goal))
                    _parking(),
                  if (widget.editing)
                    OutlinedButton(
                      onPressed: !_editable ? null : () => _accept(_visits),
                      child: const Text('Zeiten und Fixierungen übernehmen'),
                    )
                  else
                    const Text(
                      'Vorschau · Für Änderungen an den Stopps „Route planen“ öffnen.',
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
