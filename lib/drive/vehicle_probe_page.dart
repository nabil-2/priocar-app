import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'drive.dart';
import 'position_check.dart';
import 'city_controls.dart';
import 'vehicle_probe.dart';

class VehicleProbePage extends StatefulWidget {
  const VehicleProbePage(this.drive, {super.key});
  final Drive drive;
  @override
  State<VehicleProbePage> createState() => _ProbeState();
}

class _ProbeState extends State<VehicleProbePage> with WidgetsBindingObserver {
  final distances = CityNumbers();
  static const field = 'Maximaler Antennenabstand in m (optional)';
  Timer? timer;
  VehicleProbe? state;
  String? error;
  bool pending = false, confirmed = false;
  bool get still {
    final d = widget.drive;
    return !d.demo &&
        d.visible &&
        (d.currentSpeedKmh == null || d.currentSpeedKmh! < 1);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(load());
    timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted &&
          !pending &&
          widget.drive.visible &&
          ModalRoute.isCurrentOf(context) == true) {
        unawaited(load());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState status) {
    if (status == AppLifecycleState.resumed) {
      unawaited(load());
    }
  }

  @override
  void dispose() {
    distances.dispose();
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(
      VehicleProbe.request('stop').then<void>((_) {}).catchError((Object _) {}),
    );
    super.dispose();
  }

  Future<void> load([String action = 'read']) async {
    if (pending || !mounted) return;
    if ((action == 'start' || action == 'mileage' || action == 'track') &&
        (!still || !confirmed)) {
      return;
    }
    pending = true;
    try {
      if (action == 'mileage') {
        final sent = await VehicleProbe.mileage();
        if (!sent) {
          throw const FormatException(
            'Freigabe über den Host ist nicht verfügbar.',
          );
        }
        action = 'read';
      }
      final bound = action == 'start'
          ? distances.optional(field, max: 20)
          : null;
      state = await VehicleProbe.request(action, antenna: bound);
      if (action != 'read') confirmed = false;
      if (action != 'read' || error == 'Messdienst nicht erreichbar.') {
        error = null;
      }
      if (!still) confirmed = false;
    } on PlatformException catch (e) {
      error = e.code == 'unavailable'
          ? 'Kilometerstand nicht verfügbar.'
          : 'Messdienst nicht erreichbar.';
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Messdienst nicht erreichbar.';
    } finally {
      pending = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = state;
    final active = v?.running == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Fahrzeugdaten prüfen')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.drive,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Nur im Stand bedienen. Die Diagnose endet nach 60 Sekunden. Sie speichert keine Standortspur und verändert die Navigation nicht.',
              ),
              if (error != null) Text(error!),
              if (v != null) ...[
                Text(
                  'Android Auto · ${v.data['projection'] == true ? 'verbunden' : 'nicht verbunden'}',
                ),
                Text(
                  'Android Automotive · ${v.data['automotive'] == true ? 'Schnittstelle erkannt' : 'nicht erkannt'}',
                ),
                Text(
                  'Separater Empfänger · ${v.data['external'] == true ? 'erkannt' : 'keine Meldung'}',
                ),
                for (final f in const {
                  'gps': 'Genauer Standort',
                  'speed': 'Android Auto · Tempo',
                  'fuel': 'Android Auto · Energie',
                  'mileage': 'Android Auto · Kilometerstand',
                }.entries)
                  Text('${f.value} · ${v.permission(f.key)}'),
                const Text('Eine Freigabe allein garantiert keine Messung.'),
                if (v.data['tracking'] == true)
                  OutlinedButton(
                    onPressed: () => load('untrack'),
                    child: const Text('Kilometervergleich beenden'),
                  ),
                if (!active) ...[
                  distances.field(field, () {}),
                  const Text(
                    'Ohne bekannten Abstand zeigt die Diagnose nur den Vergleich der beiden Messungen.',
                  ),
                  CheckboxListTile(
                    value: confirmed && still,
                    onChanged: !still
                        ? null
                        : (b) => setState(() => confirmed = b!),
                    title: const Text(
                      'Ich stehe und möchte die Datenquellen prüfen',
                    ),
                  ),
                  if (v.data['projection'] == true &&
                      v.data['mileage'] == false)
                    OutlinedButton(
                      onPressed: still && confirmed
                          ? () => load('mileage')
                          : null,
                      child: const Text('Kilometerstand beim Host anfragen'),
                    ),
                  if (v.data['projection'] == true &&
                      v.data['mileage'] == true &&
                      v.data['tracking'] != true) ...[
                    const Text(
                      'Optional bis zum Trennen von Android Auto. Nur Summen bleiben im löschbaren Fahrtrückblick.',
                    ),
                    OutlinedButton(
                      onPressed: still && confirmed
                          ? () => load('track')
                          : null,
                      child: const Text('Kilometervergleich einschalten'),
                    ),
                  ],
                  FilledButton(
                    onPressed: still && confirmed ? () => load('start') : null,
                    child: const Text('60 Sekunden messen'),
                  ),
                ] else ...[
                  LinearProgressIndicator(value: v.seconds / 60),
                  OutlinedButton(
                    onPressed: () => load('stop'),
                    child: const Text('Messung beenden'),
                  ),
                ],
                if (v.report.isNotEmpty) ...[
                  Text('Messfenster · ${v.seconds} Sekunden'),
                  if (v.report['position'] case final Map summary)
                    PositionSummary(summary),
                  const Text(
                    'P95 ist die Grenze für 95 Prozent der Messungen. Pausen und Alter über zwei Sekunden sind markiert. Manche Quellen senden nur bei Änderungen. Bei einzelnen Angaben lässt sich keine Rate bestimmen.',
                  ),
                  for (final row in v.rows)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(row.name),
                      subtitle: Text(row.summary),
                    ),
                  if (!active)
                    OutlinedButton(
                      onPressed: () => load('clear'),
                      child: const Text('Messung löschen'),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
