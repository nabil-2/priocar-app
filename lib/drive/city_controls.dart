import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'city_visit.dart';
import 'route.dart';

String euros(int? cents) => cents == null
    ? 'Preis unbekannt'
    : '${(cents / 100).toStringAsFixed(2).replaceFirst('.', ',')} €';
String compactNumber(double n) => n.toStringAsFixed(1).replaceFirst('.', ',');
String walkLabel(StreetPath walk) =>
    '${walk.minutes} Min. · ${walk.meters.round()} m${walk.needsAccess ? ' · Zugang bis ${(walk.startGap + walk.endGap).ceil()} m zusätzlich prüfen' : ''}';

class StreetCredit extends StatelessWidget {
  const StreetCredit({super.key});
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () async {
      try {
        await launchUrl(
          Uri.https('www.openstreetmap.org', '/note/new'),
          mode: LaunchMode.externalApplication,
        );
      } on Exception {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Kartenlink nicht verfügbar.')),
          );
        }
      }
    },
    child: const Text(
      'OSRM · FOSSGIS · © OpenStreetMap-Mitwirkende · Kartenfehler melden',
    ),
  );
}

class VisitSummary extends StatelessWidget {
  const VisitSummary(this.roads, {super.key});
  final VisitRoads roads;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Fahrzeitänderung ${roads.extraSeconds >= 0 ? '+' : ''}${compactNumber(roads.extraSeconds / 60)} Min.',
      ),
      Text('Zu Fuß hin ${walkLabel(roads.there)}'),
      Text('Zu Fuß zurück ${walkLabel(roads.back)}'),
      const StreetCredit(),
    ],
  );
}

/// Explicit input only. Values stay in the current planning screen.
class CityNumbers {
  final _fields = <String, TextEditingController>{};
  TextEditingController input(String id, [String? fallback]) =>
      _fields.putIfAbsent(id, () => TextEditingController(text: fallback));
  void dispose() {
    for (final f in _fields.values) {
      f.dispose();
    }
  }

  double? optional(String id, {double max = 10000}) {
    final raw = input(id).text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return null;
    final v = double.tryParse(raw);
    if (v == null || !v.isFinite || v < 0 || v > max) {
      throw FormatException('„$id“ prüfen.');
    }
    return v;
  }

  double value(String id, {double max = 10000}) =>
      optional(id, max: max) ?? (throw FormatException('„$id“ eintragen.'));
  int whole(String id, {int max = 1440}) {
    final v = value(id, max: max.toDouble());
    if (v != v.truncate()) {
      throw FormatException('„$id“ als ganze Zahl eintragen.');
    }
    return v.toInt();
  }

  int? cents(String id) {
    final value = optional(id);
    if (value == null) return null;
    if ((value * 100 - (value * 100).round()).abs() > 1e-6) {
      throw FormatException('„$id“ in Cent-Schritten eingeben.');
    }
    return (value * 100).round();
  }

  Widget field(
    String id,
    VoidCallback clear, {
    String? initial,
    bool enabled = true,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextField(
      controller: input(id, initial),
      enabled: enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: id,
        border: const OutlineInputBorder(),
      ),
      onChanged: (_) => clear(),
    ),
  );
}

/// All parking subpages, including map selection and local-only tools,
/// expire with the same preview. Do not revive a form after a brief drive.
Route<T> parkingRoute<T>(CityVisit session, Widget child) =>
    MaterialPageRoute<T>(
      builder: (_) => ListenableBuilder(
        listenable: session.drive,
        child: child,
        builder: (_, page) => session.canPark
            ? page!
            : Scaffold(
                appBar: AppBar(title: const Text('Parken am Ziel')),
                body: const SafeArea(
                  child: Center(child: Text(parkingExpired)),
                ),
              ),
      ),
    );

const parkingExpired =
    'Fahrt geändert oder in Bewegung. Bitte im Stand neu öffnen.';
