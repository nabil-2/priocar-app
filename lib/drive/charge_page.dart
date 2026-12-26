import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'charge_plan.dart';
import 'charge_ports.dart';
import 'charge_register.dart';
import 'charge_register_page.dart';
import 'city_controls.dart';
import 'city_visit.dart';
import 'municipal_data.dart';
import 'route.dart';

class ChargePage extends StatefulWidget {
  const ChargePage(
    this.session, {
    super.key,
    this.load = chargePorts,
    this.lookup,
    this.local = false,
  });
  final RegisterLookup? lookup;
  final bool local;
  final CityVisit session;
  final Future<List<ChargePort>> Function(
    LatLng point, {
    required bool Function() current,
  })
  load;
  @override
  State<ChargePage> createState() => _ChargePageState();
}

typedef _Offer = ({
  ChargeResult result,
  VisitRoads roads,
  int pause,
  int beforeWalk,
  DateTime checked,
});

class _ChargePageState extends State<ChargePage> {
  CityVisit get s => widget.session;
  int _index = 0;
  bool _busy = false, _free = false;
  String? _error, _plug;
  List<ChargePort>? _ports;
  double _maxWalk = 0, _minPower = 0;
  int? _budget;
  final _offers = <ChargePort, _Offer>{};
  ({ChargePort port, RegisterChoice choice})? _selected;

  bool _allowed() => mounted && (widget.local ? s.canBrowse : s.available);

  List<HamburgReading> get _readings => [
    for (final p in _ports ?? const <ChargePort>[])
      if (hamburgEvse(p.streamName) case final id?) (evse: id, port: p),
  ];

  void _select(RegisterChoice choice) {
    if (!_current() || !s.canReplace(_index) || _busy) return;
    final live = choice.hamburg;
    if (live != null && !live.free(DateTime.now())) {
      setState(() => _error = 'Freimeldung abgelaufen. Erneut prüfen.');
      return;
    }
    final port = ChargePort(
      live?.id ?? choice.portNumber,
      Place(choice.address, choice.point),
      choice.connector,
      live?.status ?? 'UNKNOWN',
      live?.observed,
      nearbyDistance(choice.point, s.door(_index)),
    );
    setState(() {
      _offers.remove(_selected?.port);
      _error = null;
      _selected = (port: port, choice: choice);
    });
  }

  late final _timer = Timer.periodic(const Duration(seconds: 30), (_) {
    if (mounted) setState(() {});
  });
  @override
  void initState() {
    super.initState();
    _timer;
    final eligible = [
      for (var i = 0; i < s.draft.visits.length; i++)
        if (s.canReplace(i)) i,
    ];
    if (eligible.isNotEmpty) {
      _index = eligible.firstWhere(
        (i) => s.draft.visits[i].minutes > 0,
        orElse: () => eligible.first,
      );
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  bool _current() =>
      !widget.local &&
      mounted &&
      s.available &&
      ModalRoute.isCurrentOf(context) == true;
  void _clear() {
    _offers.clear();
    _selected = null;
    _minPower = _maxWalk = 0;
    _budget = null;
    _error = null;
    _ports = null;
    _plug = null;
  }

  Future<void> _search() async {
    if (!_current() || _busy || !s.canReplace(_index)) return;
    setState(() {
      _clear();
      _busy = true;
    });
    try {
      if (!await s.online(_current)) {
        if (_current()) _error = 'Offline. Die Stadt wurde nicht abgefragt.';
        return;
      }
      final rows = await widget.load(s.door(_index), current: _current);
      if (_current()) _ports = rows;
    } catch (_) {
      if (_current()) _error = 'Ladepunkte derzeit nicht verfügbar.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check(ChargePort port, RegisterChoice? choice) async {
    if (_busy || port.occupied(DateTime.now()) || !_current()) return;
    final original = s.draft.visits[_index];
    final plan = await showDialog<ChargePlan>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: s.drive,
        builder: (_, _) => s.available
            ? _Conditions(
                port,
                original.basePause ?? original.minutes,
                s,
                choice,
              )
            : AlertDialog(
                title: const Text('Ladepause'),
                content: Text(
                  s.drive.parked
                      ? 'Fahrt geändert. Bitte Planung neu öffnen.'
                      : 'Zum Bearbeiten bitte anhalten.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Schließen'),
                  ),
                ],
              ),
      ),
    );
    if (!_current() || plan == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _offers.remove(port);
    });
    try {
      final entry = Place(
        port.place.name,
        port.place.point,
        chargingStop: true,
      );
      final roads = await s.roads(_index, entry, entry.point, _current);
      if (!_current()) return;
      final result = plan.estimate(
        detourSeconds: math.max(0, roads.extraSeconds),
        walkSeconds: (roads.there.seconds + roads.back.seconds).ceil(),
      );
      _offers[port] = (
        result: result,
        roads: roads,
        pause: plan.pause,
        beforeWalk: plan.wait + plan.setup,
        checked: DateTime.now(),
      );
    } on RouteException catch (e) {
      if (_current()) _error = e.message;
    } catch (_) {
      if (_current()) _error = 'Ladepause konnte nicht berechnet werden.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _show(ChargePort port, DateTime now) {
    if ((_plug != null && port.connector != _plug) ||
        (_free && !port.free(now))) {
      return false;
    }
    final offer = _offers[port];
    if (offer == null || !freshReport(offer.checked, now, 15)) {
      return _minPower == 0 && _budget == null && _maxWalk == 0;
    }
    final r = offer.result;
    if (r.peakKw < _minPower ||
        _maxWalk > 0 &&
            (offer.roads.there.meters > _maxWalk ||
                offer.roads.back.meters > _maxWalk)) {
      return false;
    }
    return _budget == null ||
        r.energyCents != null &&
            r.blockCents != null &&
            r.energyCents! + r.blockCents! <= _budget!;
  }

  Future<void> _use(
    ChargePort port,
    _Offer offer, {
    required bool unconfirmed,
  }) async {
    bool valid() =>
        !_busy &&
        _current() &&
        identical(offer.roads.plan, _offers[port]?.roads.plan) &&
        freshReport(offer.checked, DateTime.now(), 15) &&
        (unconfirmed
            ? identical(_selected?.port, port) &&
                  _selected?.choice.hamburg == null &&
                  port.status == 'UNKNOWN'
            : port.free(DateTime.now()));
    if (!valid()) return;
    if (unconfirmed) {
      final consent = await showDialog<bool>(
        context: context,
        builder: (context) => ListenableBuilder(
          listenable: s.drive,
          builder: (_, _) => AlertDialog(
            title: const Text('Ohne Live-Status einplanen?'),
            content: Text(
              s.available
                  ? 'Für diesen Ladepunkt gibt es keine aktuelle Auskunft. Ob er funktioniert und frei ist, bleibt offen. Bitte beim Betreiber prüfen und eine Ausweichmöglichkeit vorsehen.'
                  : 'Fahrt geändert oder in Bewegung. Bitte später neu prüfen.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Abbrechen'),
              ),
              if (s.available)
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Trotzdem einplanen'),
                ),
            ],
          ),
        ),
      );
      if (!mounted || consent != true || !valid()) return;
    }
    if (!await s.online(valid) || !mounted || !valid()) return;
    Navigator.pop<VisitChange>(context, (
      plan: offer.roads.plan,
      index: _index,
      minutes: (offer.result.visitSeconds / 60).ceil(),
      basePause: offer.pause,
      parking: offer.beforeWalk,
      walking: offer.roads.there.minutes,
    ));
  }

  Widget _port(ChargePort p, DateTime now, [RegisterChoice? choice]) {
    final offer = _offers[p];
    final unconfirmed = choice != null && choice.hamburg == null;
    final result = offer?.result;
    final valid = offer != null && freshReport(offer.checked, now, 15);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(p.place.name, style: Theme.of(context).textTheme.titleMedium),
            if (choice == null)
              Text(
                '${p.connector} · Anschluss ${p.id} · Luftlinie ${p.meters.round()} m',
              )
            else ...[
              Text(
                'Einrichtung ${choice.stationId} · Ladepunkt ${choice.portNumber} · ${p.connector} · Luftlinie ${p.meters.round()} m',
              ),
              Text(
                'Stecker ${compactNumber(choice.portKw)} kW · Zuteilung angenommen ${compactNumber(choice.assumedKw)} kW',
              ),
            ],
            if (unconfirmed)
              const Text('Verfügbarkeit unbekannt. Keine Reservierung.')
            else ...[
              Text('${p.availability(now)} · ${reportStamp(p.observed)}'),
              if (!p.free(now) && !p.occupied(now))
                const Text('Keine aktuelle Freimeldung. Nur Rechenbeispiel.'),
            ],
            if (result != null && valid) ...[
              VisitSummary(offer.roads),
              Text(
                'Bis ${compactNumber(result.peakKw)} kW · nach ${offer.pause} Min. Pause ca. ${compactNumber(result.afterPause)} %',
              ),
              Text(
                'Bis zum Ladeziel ${compactNumber(result.minutes)} Min. Ladezeit · ${compactNumber(result.gridKwh)} kWh aus dem Netz',
              ),
              Text(
                'Anschlussdauer ${compactNumber(result.pluggedMinutes)} Min. · Aufenthalt ${(result.visitSeconds / 60).ceil()} Min.',
              ),
              Text(
                'Mehrzeit inkl. Umweg und Fußwegen ${(result.extraSeconds / 60).ceil()} Min.',
              ),
              Text(
                'Strom ${euros(result.energyCents)} · Blockierung ${euros(result.blockCents)}',
              ),
              Text('Eigene Angaben · ${reportStamp(offer.checked)}'),
              if (p.free(now) || unconfirmed)
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _use(p, offer, unconfirmed: unconfirmed),
                  child: Text(
                    unconfirmed
                        ? 'Ohne Live-Status einplanen'
                        : 'Zum Laden dort parken',
                  ),
                ),
            ] else if (offer != null)
              const Text('Angaben abgelaufen. Erneut prüfen.'),
            if (!p.occupied(now))
              OutlinedButton(
                onPressed: _busy ? null : () => _check(p, choice),
                child: const Text('Tarif, Leistung und Wege prüfen'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.local ? 'Ladepunkte offline ansehen' : 'Ladepause prüfen',
      ),
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: s.drive,
        builder: (context, _) {
          if (!s.drive.parked) {
            return const Text('Zum Bearbeiten bitte anhalten.');
          }
          if (!_allowed()) {
            return const Text('Fahrt geändert oder offline. Bitte neu öffnen.');
          }
          if (!widget.local && !s.canReplace(_index)) {
            return const Text(
              'Bitte zuerst einen Besuch ohne Tank- oder Raststopp hinzufügen.',
            );
          }
          final now = DateTime.now();
          final shown = _ports?.where((p) => _show(p, now)).toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (s.weather?.ambient(now) case final air?)
                Text(
                  'Außentemperatur ${compactNumber(air)} °C. Leistung für den Akku separat prüfen.',
                ),
              const Text('Geplanter Besuch'),
              DropdownButton<int>(
                isExpanded: true,
                value: _index,
                items: [
                  for (final (i, p) in s.plan.stops.indexed)
                    DropdownMenuItem(
                      value: i,
                      enabled: widget.local || s.canReplace(i),
                      child: Text(p.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (v) => setState(() {
                        _index = v!;
                        _clear();
                      }),
              ),
              ChargeRegisterButton(
                point: s.door(_index),
                enabled: !_busy,
                guard: (changes: s.drive, valid: _allowed),
                lookup: widget.lookup,
                hamburg: _readings,
                onSelected: widget.local ? null : _select,
              ),
              if (widget.local)
                const Text(
                  'Nur das lokale Verzeichnis. Ladewege und Live-Status benötigen eine Online-Route.',
                )
              else ...[
                const Text(
                  'Das Register bleibt auf dem Gerät. Bei „Wege berechnen“ gehen Fahrtpunkte und Ladeort an den Routendienst, Fußwege an FOSSGIS.',
                ),
                if (_selected case final selected?)
                  _port(selected.port, now, selected.choice),
                const SizedBox(height: 12),
                const Text('Live-Status in Hamburg'),
                const Text(
                  '„Ladepunkte suchen“ schickt das gerundete Suchgebiet an Hamburg. Öffne danach das Register, um zugeordnete Meldungen zu sehen.',
                ),
                FilledButton(
                  onPressed: _busy ? null : _search,
                  child: const Text('Ladepunkte suchen'),
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null) Text(_error!),
                if (_ports != null) ...[
                  const Text(
                    'Freie und Hansestadt Hamburg · SensorThings · dl-de/by-2-0 · bis zu 100 Anschlüsse im Umkreis von 1 km. Frei bedeutet eine Meldung der letzten fünf Minuten. Keine Reservierung.',
                  ),
                  const Text(
                    'Leistung und Preise beim Anbieter nachsehen. Die Filter unten beziehen sich auf selbst geprüfte Angebote.',
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      FilterChip(
                        label: const Text('Frei gemeldet'),
                        selected: _free,
                        onSelected: (v) => setState(() => _free = v),
                      ),
                      for (final plug
                          in _ports!.map((p) => p.connector).toSet())
                        FilterChip(
                          label: Text(plug),
                          selected: _plug == plug,
                          onSelected: (v) =>
                              setState(() => _plug = v ? plug : null),
                        ),
                    ],
                  ),
                  if (_ports!.any(_offers.containsKey) ||
                      _minPower != 0 ||
                      _maxWalk != 0 ||
                      _budget != null) ...[
                    DropdownButton<double>(
                      isExpanded: true,
                      value: _minPower,
                      items: [
                        for (final n in [0.0, 11.0, 22.0, 50.0, 100.0])
                          DropdownMenuItem(
                            value: n,
                            child: Text(
                              n == 0
                                  ? 'Alle Leistungen'
                                  : 'Mindestens ${n.round()} kW',
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _minPower = v!),
                    ),
                    DropdownButton<int>(
                      isExpanded: true,
                      value: _budget ?? 0,
                      items: [
                        for (final n in [0, 500, 1000, 2000, 5000])
                          DropdownMenuItem(
                            value: n,
                            child: Text(
                              n == 0
                                  ? 'Alle Tarife'
                                  : 'Strom und Blockierung bis ${euros(n)}',
                            ),
                          ),
                      ],
                      onChanged: (v) =>
                          setState(() => _budget = v == 0 ? null : v),
                    ),
                    DropdownButton<double>(
                      isExpanded: true,
                      value: _maxWalk,
                      items: [
                        for (final n in [0.0, 250.0, 500.0, 1000.0, 1500.0])
                          DropdownMenuItem(
                            value: n,
                            child: Text(
                              n == 0
                                  ? 'Alle Fußwege'
                                  : 'Geprüfter Fußweg bis ${n.round()} m',
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _maxWalk = v!),
                    ),
                  ],
                  if (shown!.isEmpty) const Text('Keine passenden Ladepunkte.'),
                  for (final port in shown) _port(port, now),
                ],
              ],
            ],
          );
        },
      ),
    ),
  );
}

class _Conditions extends StatefulWidget {
  const _Conditions(this.port, this.pause, this.session, this.choice);
  final RegisterChoice? choice;
  final CityVisit session;
  final ChargePort port;
  final int pause;
  @override
  State<_Conditions> createState() => _ConditionsState();
}

class _ConditionsState extends State<_Conditions> {
  final numbers = CityNumbers();
  String? error;
  @override
  void dispose() {
    numbers.dispose();
    super.dispose();
  }

  static const capacity = 'Nutzbare Kapazität in kWh',
      soc = 'Ladestand bei Ankunft in %',
      target = 'Ladeziel in %',
      car = 'Fahrzeug bei Akkutemperatur in kW',
      port = 'Anschluss in kW',
      share = 'Verfügbare Leistung geteilt in kW',
      pause = 'Pause in Minuten',
      wait = 'Wartezeit in Minuten',
      setup = 'Rüstzeit in Minuten',
      price = '€/kWh',
      after = 'Blockiergebühr ab Minute',
      fee = '€/angefangene Blockierminute';
  void accept() {
    if (!widget.session.available) return;
    try {
      final charge = ChargePlan(
        capacity: numbers.value(capacity),
        initialPercent: numbers.value(soc),
        targetPercent: numbers.value(target),
        vehicleKw: numbers.value(car),
        portKw: numbers.value(port),
        sharedKw: numbers.value(share),
        pause: numbers.whole(pause),
        wait: numbers.whole(wait),
        setup: numbers.whole(setup),
        priceCents: numbers.cents(price),
        blockAfter: numbers.optional(after) == null
            ? null
            : numbers.whole(after),
        blockCents: numbers.cents(fee),
      );
      final reg = widget.choice;
      if (reg != null &&
          (charge.sharedKw != reg.assumedKw ||
              charge.sharedKw > reg.stationKw ||
              charge.sharedKw > reg.portKw ||
              charge.portKw != reg.portKw)) {
        throw const FormatException(
          'Die Zuteilung darf keinen der beiden Nennwerte übersteigen.',
        );
      }
      charge.estimate(detourSeconds: 0, walkSeconds: 0);
      Navigator.pop(context, charge);
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.port.connector),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Bestätigte Werte für diesen Anschluss eingeben. Bei kaltem Akku niedrigere Fahrzeugleistung und bei gemeinsamer Nutzung den eigenen Leistungsanteil ansetzen. Wirkungsgrad 90 %, ab 80 % sinkt die Fahrzeugleistung modellhaft.',
        ),
        if (widget.choice != null)
          const Text(
            'Anschluss und Zuteilung stammen aus der Auswahl. Ändere die Zuteilung bei Bedarf im Register.',
          ),
        for (final id in [
          capacity,
          soc,
          target,
          car,
          port,
          share,
          pause,
          wait,
          setup,
        ])
          numbers.field(
            id,
            () {},
            enabled: widget.choice == null || (id != port && id != share),
            initial: switch (id) {
              pause => widget.pause.toString(),
              port when widget.choice != null => compactNumber(
                widget.choice!.portKw,
              ),
              share when widget.choice != null => compactNumber(
                widget.choice!.assumedKw,
              ),
              _ => null,
            },
          ),
        const Text(
          'Die Pause enthält Warte- und Rüstzeit. Während der Fußwege bleibt das Auto angeschlossen. Optionale Preise gelten ab Anstecken. Ohne Blockiergebühr beide Blockierfelder auf 0 setzen.',
        ),
        for (final id in [price, after, fee]) numbers.field(id, () {}),
        if (error != null) Text(error!),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(onPressed: accept, child: const Text('Wege berechnen')),
    ],
  );
}
