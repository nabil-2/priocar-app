part of 'reports_page.dart';

class LearningPage extends StatelessWidget {
  const LearningPage(this.reports, {this.catalog, super.key});
  final TripReports reports;
  final LaneCatalog? catalog;

  Future<void> _remove(BuildContext context, {String? junction}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          junction == null
              ? 'Alle Lerndaten löschen?'
              : 'Kreuzung $junction vergessen?',
        ),
        content: const Text(
          'Die lokalen Messwerte und Korrekturen werden entfernt. Gespeicherte Orte und Vergleichsfahrten bleiben erhalten.',
        ),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) reports.learning.clear(junction);
  }

  String _seconds(double s) =>
      '${s.toStringAsFixed(1).replaceFirst(".", ",")} s';

  @override
  Widget build(BuildContext context) {
    final learning = reports.learning;
    final labels = {
      if (catalog != null)
        for (final lane in catalog!.lanes) lane.junction: lane.name,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Lokales Lernen')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: learning,
          builder: (ctx, _) {
            final items = learning.junctions;
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
              itemCount: items.length + 1,
              itemBuilder: (ctx, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SwitchListTile(
                        value: learning.enabled,
                        onChanged: learning.loaded ? learning.setEnabled : null,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Lernen auf diesem Gerät'),
                        subtitle: const Text(
                          'Speichert für bis zu 90 Tage Signalgruppe und Zufahrt, Kalendertag, Zeitfenster, Prognosefehler und Haltezeiten. Ohne Adressen und GPS-Spuren.',
                        ),
                      ),
                      const Text(
                        'Eine Korrektur muss sich an späteren Tagen bewähren. Sie kann Grün später und Gelb früher ansetzen. Die gemeldete Farbe bleibt unverändert.',
                      ),
                      if (!learning.enabled)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text(
                            'Ausgeschaltet. Vorhandene Daten bleiben gespeichert und werden nicht verwendet.',
                          ),
                        ),
                      if (learning.failed)
                        const Text(
                          'Lerndaten konnten nicht geladen oder gespeichert werden. Bitte erneut versuchen.',
                        ),
                      if (items.isEmpty && !learning.failed)
                        const _Card('Noch keine Messwerte', [
                          Text(
                            'PrioCar braucht eine echte Fahrt mit Live-Ampeln und eine eindeutig erkannte Zufahrt. Das Hamburg-Beispiel zählt nicht.',
                          ),
                        ]),
                      if (items.isNotEmpty || learning.failed)
                        TextButton(
                          onPressed: () => _remove(context),
                          child: const Text('Alle Lerndaten löschen'),
                        ),
                      if (items.isNotEmpty)
                        const Text(
                          'Pro Zufahrt und Zeitfenster zählt jeder Tag einmal. Die Fehler gelten für dieselben nachträglich bestätigten Prognosen.',
                        ),
                    ],
                  );
                }
                final item = items[index - 1];
                return _Card(labels[item.id] ?? 'Kreuzung ${item.id}', [
                  Text(
                    '${item.visits} Tagesstichproben · ${item.measured} Prognosen · ${item.unavailable} ohne Zeitangabe',
                  ),
                  if (item.tested == 0)
                    const Text('Noch keine Vergleichswerte für die Korrektur.')
                  else
                    Text(
                      'Vergleich an ${item.tested} späteren Prognosen\nLive ${_seconds(item.before!)} · mit Korrektur ${_seconds(item.after!)} mittlere Abweichung',
                    ),
                  if (item.passed > 0)
                    Text('Halt bei ${item.stops} von ${item.passed} Zufahrten'),
                  if (item.restart != null)
                    Text(
                      'Anfahren nach Grün · im Mittel ${_seconds(item.restart!)}',
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => _remove(context, junction: item.id),
                      child: const Text('Kreuzung vergessen'),
                    ),
                  ),
                ]);
              },
            );
          },
        ),
      ),
    );
  }
}
