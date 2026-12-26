import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'design.dart';
import 'drive.dart';
import 'energy_model.dart';
import 'energy_terrain.dart';
import 'energy_tour.dart';
import 'journey_planner.dart';
import 'route.dart';
import 'visit_weather.dart';

class EnergyPage extends StatefulWidget {
  const EnergyPage(
    this.drive,
    this.plan,
    this.draft, {
    super.key,
    required this.revision,
    this.weather,
  });

  final Drive drive;
  final PlannedTrip plan;
  final JourneyDraft draft;
  final int revision;
  final VisitWeather? weather;

  @override
  State<EnergyPage> createState() => _EnergyPageState();
}

enum _Mode {
  range('Reichweite'),
  electric('Elektro'),
  petrol('Benzin'),
  diesel('Diesel');

  const _Mode(this.label);
  final String label;
}

String _value(double n) => n.abs() < .05 && n != 0
    ? n < 0
          ? 'knapp unter 0'
          : '<0,1'
    : n.toStringAsFixed(1).replaceFirst('.', ',');

class _EnergyPageState extends State<EnergyPage> {
  Drive get d => widget.drive;
  PlannedTrip get plan => widget.plan;
  late final _vehicleRange = plan.customOrigin ? null : d.vehicleRangeMeters;
  final _form = GlobalKey<FormState>();
  final _output = GlobalKey();
  final _numbers = <String, double>{};
  var _mode = _Mode.range;
  bool _terrain = false, _powered = false, _busy = false;
  bool _useWeather = false;
  bool get _hasWind =>
      widget.weather?.usable(DateTime.now()) == true && widget.weather!.paired;
  bool get _range => _mode == _Mode.range;
  bool get _ev => _mode == _Mode.electric;
  String get _unit => _range
      ? 'km'
      : _ev
      ? 'kWh'
      : 'l';
  String? _error;
  List<String> _result = [];
  DriveRoute? _back;
  List<double?>? _heightCache;
  Future<bool> _mayDownload() async {
    if (!_current() || !_terrain || d.offlineMode) return false;
    final local = d.services.offline;
    if (local != null && await local.policy() == LocalPolicy.local) {
      return false;
    }
    return _current() && _terrain && !d.offlineMode;
  }

  bool _routed = false;
  late final _offline = d.offlineMode;
  late final _activeRoute = d.route;
  bool get _valid =>
      !d.demo &&
      !plan.demo &&
      (!d.offlineMode || plan.route.offline) &&
      d.routing.revision == widget.revision &&
      d.routePreferences.bits == plan.preferences.bits &&
      d.offlineMode == _offline &&
      identical(d.route, _activeRoute) &&
      (plan.customOrigin || d.canStartPlan(plan));
  bool _current() =>
      mounted && d.visible && _valid && ModalRoute.isCurrentOf(context) == true;

  void _reset() {
    _error = null;
    _result = [];
  }

  Widget _field(
    String id,
    String label,
    double max, {
    double min = 0,
    bool optional = false,
    String? initial,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      key: ValueKey('${_mode.name}-$id'),
      initialValue: initial,
      enabled: !_busy,
      keyboardType: TextInputType.numberWithOptions(
        decimal: true,
        signed: min < 0,
      ),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      onChanged: (_) => setState(_reset),
      validator: (s) {
        final raw = s?.trim() ?? '';
        if (optional && raw.isEmpty) return null;
        final n = double.tryParse(raw.replaceFirst(',', '.'));
        if (n == null || !n.isFinite || n < min || n > max) {
          return 'Wert von ${_value(min)} bis ${_value(max)} eingeben.';
        }
        _numbers[id] = n;
        return null;
      },
    ),
  );

  Future<void> _calculate() async {
    if (_busy || !_current()) return;
    FocusScope.of(context).unfocus();
    _numbers.clear();
    setState(_reset);
    if (!_form.currentState!.validate()) return;
    if (!_range && _numbers['left']! > _numbers['capacity']!) {
      setState(() => _error = 'Vorrat ist größer als das nutzbare Volumen.');
      return;
    }
    if (!_range && _useWeather && !_hasWind) {
      setState(
        () => _error = 'Windmessung abgelaufen. Wind bitte erneut wählen.',
      );
      return;
    }
    if (!_range &&
        !_useWeather &&
        (_numbers['wind'] == null) != (_numbers['from'] == null)) {
      setState(() => _error = 'Windstärke und Richtung gemeinsam angeben.');
      return;
    }
    final reserve = _numbers['reserve']!;
    setState(() => _busy = true);
    try {
      if (!_routed) {
        final home = await roadHome(plan, d.services, _current);
        if (!_current()) return;
        _back = home;
        _routed = true;
      }
      final back = _back;
      final outKm = plan.route.totalMeters / 1000;
      final homeKm = (back?.totalMeters ?? 0) / 1000;
      final total = outKm + homeKm;
      final lines = [
        'Hin ${_value(outKm)} km · zurück ${_value(homeKm)} km · gesamt ${_value(total)} km',
        if (back == null) 'Das Ziel ist bereits der Startpunkt.',
        if (back != null && back.offline != plan.route.offline)
          'Hin- und Rückweg verwenden unterschiedliche Routendienste.',
      ];
      if (_range) {
        final left = _numbers['left']! - total;
        lines.addAll([
          'Am Ziel ${_value(_numbers['left']! - outKm)} km · nach Rückkehr ${_value(left)} km',
          _margin(left, reserve),
          'Streckenvergleich ohne Verbrauchsmodell. Die tatsächliche Reichweite kann abweichen.',
        ]);
      } else {
        final out = EnergyPath(plan.route, plan.arrivals, [
          for (final (i, visit) in widget.draft.visits.indexed)
            i == plan.stops.length - 1 ? 0 : visit.minutes,
        ]);
        final home = back == null
            ? null
            : EnergyPath(back, [back.totalMeters], [0]);
        out.validateTiming();
        home?.validateTiming();
        final heights = _terrain && !_offline
            ? _heightCache ??
                  await terrainHeights(
                    [...out.points, if (home != null) ...home.points],
                    current: _current,
                    networkAllowed: _mayDownload,
                    returnStart: out.points.length,
                  )
            : null;
        if (!_current()) return;
        if (heights != null && heights.any((v) => v != null)) {
          _heightCache = heights;
        }
        final car = EnergyVehicle(
          electric: _ev,
          diesel: _mode == _Mode.diesel,
          massKg: _numbers['mass']!,
          available: _numbers['left']!,
          capacity: _numbers['capacity']!,
          auxiliaryKw: _numbers['aux']!,
          batteryC: _numbers['temp'],
        );
        final cases = await estimateTour(
          car,
          out,
          home,
          heights,
          poweredStops: _powered,
          windSpeedMps: _useWeather
              ? (_hasWind ? widget.weather!.windSpeedMps : null)
              : _numbers['wind'],
          windFromDeg: _useWeather
              ? (_hasWind ? widget.weather!.windFromDeg : null)
              : _numbers['from'],
        );
        if (!_current()) return;
        if (_useWeather && !_hasWind) {
          _error = 'Windmessung abgelaufen. Wind bitte erneut wählen.';
          return;
        }
        final center = cases[1];
        final low = cases.map((s) => s.minimum).reduce(math.min);
        final returns = cases.map((s) => s.remaining);
        lines.addAll([
          'Verbrauch im mittleren Fall ${_value(center.used)} $_unit · davon Hinfahrt ${_value(center.outwardUsed)} $_unit',
          'Am Ziel ${_value(car.available - center.outwardUsed)} $_unit · bei Rückkehr ${_value(returns.reduce(math.min))} bis ${_value(returns.reduce(math.max))} $_unit',
          'Niedrigster Vorrat der Tour ${_value(low)} $_unit',
          _margin(low, reserve),
          if (_ev)
            'Rückgewinnung im mittleren Fall ${_value(center.recovered)} kWh',
          if (_ev && car.batteryC == null)
            'Akkutemperatur fehlt. Keine Rückgewinnung angerechnet.',
          if (center.missingWind) 'Wind unbekannt. Berechnung bei Windstille.',
          if (center.missingHeights)
            'Höhen fehlen ganz oder teilweise. Betroffene Abschnitte zählen als eben.',
          'Minuswerte zeigen einen rechnerischen Fehlbetrag. Die Spanne beschreibt drei Szenarien, keine garantierte Reichweite.',
        ]);
      }
      if (_current()) _result = lines;
    } on RouteException catch (e) {
      if (_current()) _error = e.message;
    } on ArgumentError {
      if (_current()) {
        _error =
            'Strecke oder Fahrzeugwerte sind für das Modell nicht plausibel.';
      }
    } catch (_) {
      if (_current()) _error = 'Rückweg derzeit nicht verfügbar.';
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final output = _output.currentContext;
          if (output != null && _current()) {
            Scrollable.ensureVisible(
              output,
              duration: const Duration(milliseconds: 220),
            );
          }
        });
      }
    }
  }

  String _margin(double left, double reserve) {
    final delta = left - reserve;
    if (delta < 0 && delta > -.1) {
      return 'Zur gewünschten Reserve fehlen weniger als 0,1 $_unit.';
    }
    if (delta < 0) {
      return 'Zur gewünschten Reserve fehlen ${_value(-delta)} $_unit.';
    }
    if (delta < .1) return 'Die Reserve wird nur knapp erreicht.';
    return 'Über der gewünschten Reserve bleiben ${_value(delta)} $_unit.';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Hin- und Rückweg')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) => Stack(
          children: [
            if (!_valid)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Fahrt geändert. Bitte Planung neu öffnen.'),
              ),
            Visibility(
              visible: _valid,
              maintainState: true,
              child: Form(
                key: _form,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Bis ${plan.stops.last.name} und zurück zum Start',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Alle geplanten Stopps liegen auf dem Hinweg. Der Rückweg führt direkt zum Start. Ohne Anfahrt, Nachtanken oder Nachladen.',
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final m in _Mode.values)
                            ChoiceChip(
                              label: Text(m.label),
                              selected: _mode == m,
                              onSelected: _busy
                                  ? null
                                  : (_) => setState(() {
                                      _mode = m;
                                      _powered = false;
                                      _reset();
                                    }),
                            ),
                        ],
                      ),
                      _field(
                        'left',
                        _range
                            ? 'Verfügbare Reichweite in km'
                            : 'Aktueller Vorrat in $_unit',
                        _range ? 20000 : 1000,
                        initial: _range && _vehicleRange != null
                            ? (_vehicleRange / 1000).floor().toString()
                            : null,
                      ),
                      if (_range && _vehicleRange != null)
                        const Text(
                          'Vorschlag vom Fahrzeug beim Öffnen. Bitte prüfen.',
                        ),
                      _field(
                        'reserve',
                        'Gewünschte Reserve in $_unit',
                        _range ? 20000 : 1000,
                      ),
                      if (!_range) ...[
                        _field(
                          'capacity',
                          _ev
                              ? 'Nutzbare Akkukapazität in kWh'
                              : 'Tankvolumen in l',
                          1000,
                          min: 1,
                        ),
                        _field(
                          'mass',
                          'Gesamtmasse mit Ladung in kg',
                          7000,
                          min: 300,
                        ),
                        _field('aux', 'Nebenverbrauch in kW', 25),
                        if (_ev)
                          _field(
                            'temp',
                            'Akkutemperatur in °C (optional)',
                            70,
                            min: -50,
                            optional: true,
                          ),
                        if (_hasWind || _useWeather)
                          CheckboxListTile(
                            title: Text(
                              _hasWind
                                  ? 'Aktuellen Wind verwenden (max. 15 Min.)'
                                  : 'Wind nicht mehr verfügbar',
                            ),
                            value: _useWeather,
                            onChanged: _busy
                                ? null
                                : (v) => setState(() {
                                    _useWeather = v! && _hasWind;
                                    _reset();
                                  }),
                          ),
                        if (!_useWeather) ...[
                          _field(
                            'wind',
                            'Wind in m/s (optional)',
                            60,
                            optional: true,
                          ),
                          _field(
                            'from',
                            'Wind aus Richtung in ° (0 = Nord)',
                            360,
                            optional: true,
                          ),
                        ],
                        if (widget.draft.visits
                            .take(plan.stops.length - 1)
                            .any((v) => v.minutes > 0))
                          CheckboxListTile(
                            value: _powered,
                            contentPadding: EdgeInsets.zero,
                            onChanged: _busy
                                ? null
                                : (v) => setState(() {
                                    _powered = v!;
                                    _reset();
                                  }),
                            title: Text(
                              _ev
                                  ? 'Nebenverbrauch auch bei Zwischenhalten'
                                  : 'Leerlauf und Nebenverbrauch bei Zwischenhalten',
                            ),
                          ),
                        if (!_offline)
                          CheckboxListTile(
                            value: _terrain,
                            contentPadding: EdgeInsets.zero,
                            onChanged: _busy
                                ? null
                                : (v) => setState(() {
                                    _terrain = v!;
                                    if (!_terrain) _heightCache = null;
                                    _reset();
                                  }),
                            title: const Text('Geländehöhen abrufen'),
                            subtitle: const Text(
                              'Mapzen Terrain Tiles auf AWS. AWS sieht die IP-Adresse und angefragte Gebiete, keine Punktliste. Höhenbezug je Quelle unterschiedlich. Brücken und Tunnel können abweichen.',
                            ),
                          ),
                        const Text(
                          'Modell für Pkw mit mittleren Abschnittstempi und geplanten Halten. Drei Szenarien verändern Roll- und Luftwiderstand gemeinsam um ±10 %. Wind gilt für die gesamte Fahrt.',
                        ),
                        if (!_ev)
                          const Text(
                            'Bei eingeschaltetem Motor im Stand zusätzlich 0,7 l/h.',
                          ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        _offline
                            ? 'Rückweg wird auf dem Gerät berechnet.'
                            : 'Beim Prüfen erhält ${plan.preferences.router} Ziel und Start für den Rückweg. Fahrzeugwerte bleiben hier.',
                      ),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: _busy ? null : _calculate,
                        child: const Text('Tour prüfen'),
                      ),
                      if (_busy) const LinearProgressIndicator(),
                      if (_error case final message?)
                        Text(message, style: TextStyle(color: context.gold)),
                      if (_result.isNotEmpty &&
                          !_range &&
                          _useWeather &&
                          !_hasWind)
                        const Text(
                          'Windmessung abgelaufen. Bitte erneut prüfen.',
                        )
                      else if (_result.isNotEmpty)
                        Semantics(
                          key: _output,
                          liveRegion: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final (i, label) in _result.indexed)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Text(
                                    label,
                                    style: i == 0
                                        ? Theme.of(
                                            context,
                                          ).textTheme.titleMedium
                                        : null,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
