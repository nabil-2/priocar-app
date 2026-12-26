import 'package:flutter/material.dart';
import 'city_controls.dart';

String positionSummary(Map report) {
  String meters(String key) {
    final v = report[key];
    return v is num && v.isFinite && v >= 0
        ? '${compactNumber(v.toDouble())} m'
        : 'unbekannt';
  }

  String channel(String key) {
    final age = report['${key}Age'];
    return age is int && age >= 0
        ? '${meters('${key}Accuracy')} · $age ms${age > 2000 ? ' · veraltet' : ''}'
        : 'keine gültige Messung';
  }

  final outcome = switch (report['status']) {
    'phone' => 'Nur Telefon aktuell',
    'car' => 'Nur Fahrzeug aktuell',
    'time' => 'Zeitversatz über 500 ms',
    'offset' => 'Antennenabstand unbekannt. Nur Abstandsanzeige.',
    'outlier' => 'Positionen widersprechen sich. Beide getrennt prüfen.',
    'duplicate' =>
      'Mögliche Doppelmeldung. Keine höhere Genauigkeit angesetzt.',
    'consistent' =>
      'Vereinbar · gemeinsame Unsicherheit ${meters('accuracy')} · Verschiebung ab Telefon ${meters('shift')}',
    _ => 'Keine aktuellen Positionen',
  };
  return [
    'Telefon · ${channel('phone')}',
    'Fahrzeug · ${channel('car')}',
    if (report['apart'] != null) 'Abstand ${meters('apart')}',
    outcome,
    '${report['pairs'] ?? 0} Paare · ${report['duplicates'] ?? 0} mögliche Duplikate · ${report['outliers'] ?? 0} Widersprüche · ${report['invalid'] ?? 0} verworfen',
  ].join('\n');
}

class PositionSummary extends StatelessWidget {
  const PositionSummary(this.report, {super.key});
  final Map report;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Positionsvergleich',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      Text(positionSummary(report)),
      const Text(
        'Stand zum Messzeitpunkt. Nur horizontal, ohne Höhenvergleich. Gleiches GNSS-Signal möglich. Keine Änderung der Zielführung.',
      ),
    ],
  );
}
