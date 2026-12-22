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
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: items.length + 1,
              itemBuilder: (ctx, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GroupPanel(
                        children: [
                          SwitchListTile(
                            value: learning.enabled,
                            onChanged: learning.loaded
                                ? learning.setEnabled
                                : null,
                            title: const Text('Lernen auf diesem Gerät'),
                          ),
                          _Block([
                            const Text(
                              'PrioCar prüft Ampelprognosen und schätzt, wie oft du an einer Zufahrt hältst.',
                            ),
                            const _Note(
                              'Zufahrt, Signalgruppe, Tag, Zeitfenster, Prognosefehler und Haltezeiten bleiben auf diesem Gerät, bis du sie löschst. Keine Adressen oder GPS-Spuren.',
                            ),
                            if (!learning.enabled && items.isNotEmpty)
                              Text(
                                'Lernen ist aus. Vorhandene Daten bleiben gespeichert und ungenutzt.',
                                style: TextStyle(color: context.gold),
                              ),
                          ], top: 0),
                          const _Details('Wie lernt PrioCar?', [
                            Text(
                              'Nur echte Fahrten mit Live-Ampeln und eindeutiger Zufahrt zählen. Das Hamburg-Beispiel bleibt außen vor.',
                            ),
                            _Note(
                              'Je Zufahrt und Zeitfenster zählt jeder Tag einmal. Neuere Messungen wiegen stärker. Ändert sich der Schaltplan, muss sich die Korrektur erneut bewähren.',
                            ),
                            _Note(
                              'Sie darf Grün später und Gelb früher ansetzen. Die gemeldete Farbe bleibt unverändert.',
                            ),
                            _Note(
                              'Der Vergleich zeigt für dieselben bestätigten Prognosen die mittlere Abweichung mit und ohne Korrektur.',
                            ),
                          ]),
                        ],
                      ),
                      if (learning.failed)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: _Note(
                            'Lerndaten konnten nicht geladen oder gespeichert werden. Bitte erneut versuchen.',
                            error: true,
                          ),
                        ),
                      if (items.isNotEmpty || learning.failed)
                        TextButton(
                          onPressed: () => _remove(context),
                          child: const Text('Alle Lerndaten löschen'),
                        ),
                      if (learning.enabled &&
                          items.isEmpty &&
                          !learning.failed &&
                          learning.loaded)
                        const Padding(
                          padding: EdgeInsets.fromLTRB(4, 16, 4, 0),
                          child: _Note(
                            'Hier erscheinen die ersten Messwerte nach einer Fahrt mit Live-Ampeln.',
                          ),
                        ),
                      if (items.isNotEmpty)
                        SectionLabel('Kreuzungen (${items.length})'),
                    ],
                  );
                }
                final item = items[index - 1];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: GroupPanel(
                    children: [
                      _Block([
                        Text(
                          labels[item.id] ?? 'Kreuzung ${item.id}',
                          style: _heading,
                        ),
                        _Note(
                          '${item.visits} Tagesstichproben · ${item.measured} Prognosen · ${item.unavailable} ohne Zeitangabe',
                        ),
                        if (item.tested > 0) ...[
                          const Divider(),
                          Text(
                            'Ø Abweichung · ${item.tested} ${item.tested == 1 ? 'Prognose' : 'Prognosen'}',
                          ),
                          Wrap(
                            spacing: 24,
                            runSpacing: 12,
                            children: [
                              _Metric('Live', _seconds(item.before!)),
                              _Metric('Mit Korrektur', _seconds(item.after!)),
                            ],
                          ),
                        ],
                        if (item.passed > 0)
                          Text(
                            'Halt bei ${item.stops} von ${item.passed} Zufahrten',
                          ),
                        if (item.restart != null)
                          Text(
                            'Anfahren nach Grün · im Mittel ${_seconds(item.restart!)}',
                          ),
                      ]),
                      const Divider(),
                      TextButton(
                        onPressed: () => _remove(context, junction: item.id),
                        child: const Text('Kreuzung vergessen'),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
