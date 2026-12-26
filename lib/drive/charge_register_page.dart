import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'charge_ports.dart' show ChargePort;
import 'charge_register.dart';
import 'municipal_data.dart' show freshReport, reportStamp;

typedef RegisterGuard = ({Listenable changes, bool Function() valid});

Widget _guard(RegisterGuard? guard, Widget body) {
  if (guard == null) return body;
  return ListenableBuilder(
    listenable: guard.changes,
    child: body,
    builder: (context, child) => guard.valid()
        ? child!
        : body is _RegisterPage
        ? Scaffold(
            appBar: AppBar(title: const Text('Laderegister')),
            body: const Center(
              child: Text(
                'Bitte im Stand mit der aktuellen Planung neu öffnen.',
              ),
            ),
          )
        : AlertDialog(
            title: const Text('Laderegister'),
            content: const Text(
              'Bitte im Stand mit der aktuellen Planung neu öffnen.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Schließen'),
              ),
            ],
          ),
  );
}

typedef RegisterLookup = Future<List<RegisterSite>> Function(LatLng center);

Future<List<RegisterSite>> _local(LatLng point) async =>
    (await ChargeRegister.load()).nearby(point, radiusMeters: 5000);

String _kw(double n) =>
    '${n.toStringAsFixed(n == n.round() ? 0 : 1).replaceFirst('.', ',')} kW';

/// A local browser if no consumer is supplied. The caller must recheck the
/// planning snapshot before using the selection for any routing action.
class ChargeRegisterButton extends StatelessWidget {
  const ChargeRegisterButton({
    super.key,
    required this.point,
    this.onSelected,
    this.hamburg = const [],
    this.enabled = true,
    this.lookup,
    this.guard,
  });
  final LatLng point;
  final bool enabled;
  final List<HamburgReading> hamburg;
  final ValueChanged<RegisterChoice>? onSelected;
  final RegisterLookup? lookup;
  final RegisterGuard? guard;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: !enabled
        ? null
        : () async {
            // Once the visit is invalid, dismissing the modal and reopening
            // the browser must use the new planning snapshot.
            final initial = guard;
            var ended = false;
            bool valid() {
              if (initial != null && !initial.valid()) ended = true;
              return !ended;
            }

            if (!valid()) return;
            final scope = initial == null
                ? null
                : (changes: initial.changes, valid: valid);
            final choice = await Navigator.push<RegisterChoice>(
              context,
              MaterialPageRoute(
                builder: (_) => _guard(
                  scope,
                  _RegisterPage(
                    point,
                    lookup ?? _local,
                    List.unmodifiable(hamburg),
                    onSelected != null,
                    scope,
                  ),
                ),
              ),
            );
            if (context.mounted && choice != null && valid()) {
              onSelected?.call(choice);
            }
          },
    icon: const Icon(Icons.ev_station_outlined),
    label: const Text('Laderegister Deutschland'),
  );
}

class _RegisterPage extends StatefulWidget {
  const _RegisterPage(
    this.point,
    this.lookup,
    this.readings,
    this.select,
    this.guard,
  );
  final RegisterGuard? guard;
  final LatLng point;
  final RegisterLookup lookup;
  final List<HamburgReading> readings;
  final bool select;
  @override
  State<_RegisterPage> createState() => _RegisterState();
}

class _RegisterState extends State<_RegisterPage> {
  late final data = Future.sync(() => widget.lookup(widget.point));
  int radius = 1000, minimum = 0;
  String? plug;
  bool freeOnly = false;
  RegisterChoice? example;
  // Calculate the identity match just once per socket. Do not revive
  // timestamps that were in the future when the page was opened.
  final opened = DateTime.now();
  final _matched = <RegisterSocket, HamburgReading?>{};
  Timer? stale;
  @override
  void initState() {
    super.initState();
    _nextExpiry();
  }

  void _nextExpiry() {
    final now = DateTime.now();
    DateTime? next;
    for (final item in widget.readings) {
      final stamp = item.port.observed;
      if (stamp == null || stamp.isAfter(opened)) continue;
      final at = stamp.add(const Duration(minutes: 5, milliseconds: 1));
      if (at.isAfter(now) && (next == null || at.isBefore(next))) next = at;
    }
    if (next == null) return;
    stale = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _nextExpiry();
    });
  }

  @override
  void dispose() {
    stale?.cancel();
    super.dispose();
  }

  Future<void> _select(RegisterSite site, RegisterSocket socket) async {
    final prior = _matched[socket];
    final reading = freshReport(prior?.port.observed, DateTime.now(), 5)
        ? prior
        : null;
    if (freeOnly && reading == null) {
      setState(() {});
      return;
    }
    final result = await showDialog<RegisterChoice>(
      context: context,
      builder: (_) => _guard(
        widget.guard,
        _PowerDialog(site, socket, [?reading], widget.select),
      ),
    );
    if (!mounted || result == null || widget.guard?.valid() == false) return;
    if ((freeOnly || reading != null) &&
        result.hamburg?.free(DateTime.now()) != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Freimeldung abgelaufen. Erneut prüfen.')),
      );
      return;
    }
    if (widget.select) {
      Navigator.pop(context, result);
    } else {
      setState(() => example = result);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Eigene Annahme ${_kw(result.assumedKw)} an Ladepunkt ${result.portNumber}. Nur für diese Ansicht.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Laderegister Deutschland')),
    body: SafeArea(
      child: FutureBuilder<List<RegisterSite>>(
        future: data,
        builder: (context, state) {
          if (state.hasError) {
            return const Center(
              child: Text('Laderegister lokal nicht lesbar.'),
            );
          }
          if (!state.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final all = state.requireData;
          final types =
              all
                  .expand((g) => g.sockets)
                  .map((s) => s.connector)
                  .toSet()
                  .toList()
                ..sort();
          final now = DateTime.now();
          ChargePort? status(RegisterSite g, RegisterSocket s) {
            if (s.evse == null || widget.readings.isEmpty) return null;
            final reading = _matched.putIfAbsent(s, () {
              final port = g.match(s, widget.readings, opened);
              return port == null ? null : (evse: s.evse!, port: port);
            });
            return freshReport(reading?.port.observed, now, 5)
                ? reading?.port
                : null;
          }

          bool show(RegisterSite g, RegisterSocket s) =>
              (plug == null || s.connector == plug) &&
              (minimum == 0 || (s.portKw ?? 0) >= minimum) &&
              (!freeOnly || status(g, s)?.free(now) == true);
          final matches = all
              .where(
                (g) => g.meters <= radius && g.sockets.any((s) => show(g, s)),
              )
              .toList();
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: matches.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Bundesnetzagentur.de · Stand ${ChargeRegister.version} · gekürzt und räumlich indiziert · CC BY 4.0',
                    ),
                    const ExpansionTile(
                      title: Text('Quelle und Lizenz'),
                      tilePadding: EdgeInsets.zero,
                      children: [
                        SelectableText(
                          'https://www.bundesnetzagentur.de/DE/Fachthemen/ElektrizitaetundGas/E-Mobilitaet/Ladesaeulenkarte/start.htm',
                        ),
                        SelectableText(
                          'https://creativecommons.org/licenses/by/4.0/',
                        ),
                        Text(
                          'Die Bundesnetzagentur schließt die Haftung für Richtigkeit und Vollständigkeit aus.',
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Lokale Suche um den gewählten Besuch. Angaben können fehlen oder sich ändern. Preise, Zugang und Betrieb vor Ort prüfen.',
                    ),
                    const Text(
                      'Nennwerte sind Obergrenzen. Mehrere Stecker desselben Ladepunkts sind Alternativen. Die Leistung der Einrichtung kann sich auf mehrere Fahrzeuge verteilen.',
                    ),
                    if (widget.readings.isNotEmpty)
                      const Text(
                        'Zusatz bei eindeutiger Zuordnung · Freie und Hansestadt Hamburg · SensorThings · dl-de/by-2-0 · höchstens fünf Minuten alt. Keine Reservierung.',
                      ),
                    DropdownButton<int>(
                      isExpanded: true,
                      value: radius,
                      items: [
                        for (final n in [500, 1000, 2000, 5000])
                          DropdownMenuItem(
                            value: n,
                            child: Text('Bis $n m Luftlinie'),
                          ),
                      ],
                      onChanged: (v) => setState(() => radius = v!),
                    ),
                    DropdownButton<String>(
                      isExpanded: true,
                      value: plug ?? '',
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Alle Steckertypen'),
                        ),
                        for (final t in types)
                          DropdownMenuItem(value: t, child: Text(t)),
                      ],
                      onChanged: (v) =>
                          setState(() => plug = v == '' ? null : v),
                    ),
                    DropdownButton<int>(
                      isExpanded: true,
                      value: minimum,
                      items: [
                        for (final n in [0, 11, 22, 50, 100, 150, 300])
                          DropdownMenuItem(
                            value: n,
                            child: Text(
                              n == 0
                                  ? 'Alle Nennleistungen'
                                  : 'Stecker ab $n kW',
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => minimum = v!),
                    ),
                    if (widget.readings.isNotEmpty)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: freeOnly,
                        title: const Text('Nur in Hamburg frei gemeldet'),
                        onChanged: (v) => setState(() => freeOnly = v!),
                      ),
                    Text(
                      matches.isEmpty
                          ? 'Keine passenden Einrichtungen.'
                          : '${matches.length} ${matches.length == 1 ? 'Einrichtung' : 'Einrichtungen'} · nach Luftlinie',
                    ),
                  ],
                );
              }
              final site = matches[i - 1];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        site.address,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${site.meters.round()} m · Einrichtung ${site.stationId} · ${_kw(site.stationKw)} gesamt · ${site.ports} ${site.ports == 1 ? 'Ladepunkt' : 'Ladepunkte'}',
                      ),
                      if (site.maintenance)
                        const Text('Im Register in Wartung.'),
                      for (final socket in site.sockets)
                        if (show(site, socket)) ...[
                          const Divider(),
                          Text(
                            'Ladepunkt ${socket.portNumber} · ${socket.connector}',
                          ),
                          Text(
                            socket.portKw == null
                                ? 'Nennleistung nicht eindeutig zuordenbar'
                                : 'Stecker · ${_kw(socket.portKw!)} Nennleistung',
                          ),
                          if (status(site, socket) case final port?)
                            Text(
                              'Hamburg · ${port.availability(now)} · ${reportStamp(port.observed)}',
                            )
                          else
                            const Text('Verfügbarkeit unbekannt'),
                          if (!site.maintenance &&
                              socket.portKw != null &&
                              status(site, socket)?.blocked != true)
                            OutlinedButton(
                              onPressed: () => _select(site, socket),
                              child: const Text('Zuteilung prüfen'),
                            ),
                          if (example case final chosen?)
                            if (chosen.stationId == site.stationId &&
                                chosen.portNumber == socket.portNumber &&
                                chosen.connector == socket.connector)
                              Text('Eigene Annahme · ${_kw(chosen.assumedKw)}'),
                        ],
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}

class _PowerDialog extends StatefulWidget {
  const _PowerDialog(this.site, this.socket, this.readings, this.select);
  final RegisterSite site;
  final RegisterSocket socket;
  final List<HamburgReading> readings;
  final bool select;
  @override
  State<_PowerDialog> createState() => _PowerState();
}

class _PowerState extends State<_PowerDialog> {
  String value = '';
  String? error;
  void _confirm() {
    final raw = value.trim().replaceAll(',', '.');
    final parsed = RegExp(r'^\d{1,4}(?:\.\d)?$').hasMatch(raw)
        ? double.tryParse(raw)
        : null;
    try {
      if (parsed == null) {
        throw const FormatException(
          'Leistung mit höchstens einer Nachkommastelle eintragen.',
        );
      }
      final result = widget.site.choose(
        widget.socket,
        parsed,
        widget.readings,
        DateTime.now(),
      );
      Navigator.pop(context, result);
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Zuteilung prüfen'),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.site.address),
        Text(
          'Ladepunkt ${widget.socket.portNumber} · ${widget.socket.connector} · ${_kw(widget.socket.portKw!)} Nennleistung',
        ),
        Text(
          'Einrichtung insgesamt ${_kw(widget.site.stationKw)}. Die tatsächliche Zuteilung ist unbekannt. Prüfe sie beim Betreiber oder trage deine Annahme ein.',
        ),
        TextField(
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Angenommene Leistung in kW',
            errorText: error,
            errorMaxLines: 3,
          ),
          onChanged: (v) => setState(() {
            value = v;
            error = null;
          }),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        onPressed: _confirm,
        child: Text(widget.select ? 'Annahme übernehmen' : 'Annahme anzeigen'),
      ),
    ],
  );
}
