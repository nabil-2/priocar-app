import 'package:flutter/material.dart';
import 'drive.dart';
import 'weather_preview.dart' show weatherLabel;

class AtmospherePanel extends StatelessWidget {
  const AtmospherePanel(this.drive, {super.key});
  final Drive drive;
  Future<void> _consent(BuildContext context) async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Wetter automatisch laden?'),
        content: const SingleChildScrollView(
          child: Text(
            'Der Deutsche Wetterdienst erhält deine IP-Adresse. PrioCar lädt deutschlandweite Radardaten und Werte der Station Hamburg-Fuhlsbüttel. Standort und Route bleiben auf dem Gerät.\n\n'
            'Bei geöffneter App oder aktiver Android-Auto-Verbindung mit GPS, auch ohne Navigation. Höchstens alle fünf Minuten. Bis zu 2,125 MiB Nutzdaten pro Abruf, rund 26 MiB pro Stunde plus Verbindungsdaten, auch im Mobilfunknetz.\n\n'
            'Die Auswahl und der früheste nächste Abruf bleiben auf diesem Gerät gespeichert. Du kannst den Abruf hier jederzeit ausschalten und die Wetterdaten löschen.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Aktivieren'),
          ),
        ],
      ),
    );
    if (agreed == true &&
        context.mounted &&
        drive.visible &&
        drive.parked &&
        !drive.demo &&
        drive.routing.municipal &&
        drive.weatherOnline &&
        drive.atmosphere.enabled) {
      drive.atmosphere.setAutomatic(true);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: drive,
    builder: (ctx, _) {
      final live = drive.atmosphere;
      final allow =
          drive.parked &&
          drive.visible &&
          !drive.demo &&
          drive.weatherOnline &&
          drive.routing.municipal;
      return ExpansionTile(
        title: const Text('Tageslicht & Wetter'),
        subtitle: Text(
          !live.enabled
              ? 'Aus'
              : live.automatic
              ? 'Sonnenstand und DWD-Abruf'
              : 'Sonnenstand · kein automatischer Abruf',
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          SwitchListTile(
            title: const Text('Tageslicht und Wetter anzeigen'),
            subtitle: const Text(
              'Sonnenstand aus GPS und Uhrzeit. Nutzt auch einmalig geladene Wetterdaten.',
            ),
            value: live.enabled,
            onChanged: live.setEnabled,
          ),
          if (live.enabled) ...[
            SwitchListTile(
              title: const Text('Bewegung reduzieren'),
              subtitle: const Text('Niederschlag als ruhende Momentaufnahme'),
              value: live.reduced,
              onChanged: live.setReduced,
            ),
            SwitchListTile(
              title: const Text('DWD automatisch aktualisieren'),
              subtitle: const Text(
                'Auch ohne Route · bis zu 2,125 MiB alle fünf Minuten, auch mobil',
              ),
              value: live.automatic,
              onChanged: live.automatic
                  ? (_) => live.setAutomatic(false)
                  : allow
                  ? (_) => _consent(ctx)
                  : null,
            ),
            if (!allow && !live.automatic)
              const Text(
                'Aktivierung im Stand, online und mit eingeschalteten offenen Verkehrsdaten.',
              ),
            if (live.automatic && live.loading)
              const Text('Wetter wird aktualisiert …'),
            if (live.automatic && live.failed)
              const Text(
                'Aktualisierung fehlgeschlagen. Abgelaufene Werte werden ausgeblendet.',
              ),
            if (live.automatic &&
                (!drive.weatherOnline ||
                    !drive.routing.municipal ||
                    drive.demo))
              const Text('Automatischer Abruf pausiert.'),
            if (live.automatic || drive.hasWeather)
              Text(weatherLabel(drive.weather, drive.now)),
            const Text(
              'DWD · RADAR HYMEC NG und RV, bis 15 Minuten. Station Hamburg-Fuhlsbüttel im Umkreis von 25 km, bis 90 Minuten. Die Karte zeigt Schätzungen. Fehlende Partikel können auch fehlende Daten bedeuten.',
            ),
          ],
          if (drive.hasWeather)
            TextButton(
              onPressed: () => live.setAutomatic(false),
              child: const Text('Abruf stoppen und Wetterdaten löschen'),
            ),
        ],
      );
    },
  );
}
