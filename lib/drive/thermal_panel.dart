import 'package:flutter/material.dart';
import 'thermal_budget.dart';

class ThermalPanel extends StatelessWidget {
  const ThermalPanel(this.control, {super.key});
  final ThermalBudget control;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: control,
    builder: (context, _) {
      final load = control.reading;
      String ms(double? v) =>
          v == null ? '–' : '${v.toStringAsFixed(1).replaceFirst(".", ",")} ms';
      String stats(SurfaceLoad s) => 'P95 ${ms(s.p95)} · Spitze ${ms(s.peak)}';
      return ExpansionTile(
        title: const Text('Bildzeiten & Wärme'),
        subtitle: Text(
          load == null
              ? 'Keine Gerätemessung'
              : switch (control.level) {
                  2 => 'Dekoration seltener aktualisiert',
                  1 => 'Grafiklast leicht reduziert',
                  _ => 'Normale Aktualisierung',
                },
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (load != null) ...[
            Text('Handy · ${stats(load.phone)}'),
            Text('Projektion · ${stats(load.car)}'),
            if (load.available case final n?)
              Text('Freier Arbeitsspeicher · ${n ~/ 1048576} MiB'),
            if (load.charging case final charging?)
              Text(charging ? 'Akku lädt' : 'Akku lädt nicht'),
            if (load.microamps case final current?)
              Text('Akkustrom · ${(current / 1000).round()} mA'),
            if (load.status case final status?)
              Text(
                status == 0
                    ? 'Android meldet keine Drosselung. Unterstützung unklar.'
                    : 'Android-Wärmestufe · $status von 6',
              ),
            if (load.used case final used?)
              Text('Thermische Auslastung · ${(100 * used).round()} %'),
            if (load.status == null && load.used == null)
              const Text('Keine Wärmeangabe verfügbar.'),
          ],
          const Text(
            'Zeit zwischen Beginn und Ende des Kartenbilds. P95 zeigt ab 20 Bildern, wie lange 95 % höchstens brauchten. Messfenster etwa zwölf Sekunden. Kein Temperaturwert in Grad.',
          ),
        ],
      );
    },
  );
}
