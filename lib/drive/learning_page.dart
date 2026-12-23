part of 'reports_page.dart';

class LearningPage extends StatelessWidget {
  const LearningPage(this.reports, {this.catalog, super.key});
  final TripReports reports;
  final LaneCatalog? catalog;

  Future<void> _backup(BuildContext context, {required bool importing}) async {
    final learning = reports.learning;
    if (!learning.loaded || learning.backupBusy) return;
    String message;
    try {
      final count = importing
          ? await learning.importBackup()
          : await learning.exportBackup();
      if (count == null) return;
      final amount = count == 1 ? '1 Messwert' : '$count Messwerte';
      message = !importing
          ? '$amount gesichert.'
          : count == 0
          ? 'Die Sicherung enthält keine neuen Messwerte.'
          : '$amount hinzugefügt.';
    } on FormatException {
      message = 'Diese Datei ist keine kompatible PrioCar-Sicherung.';
    } catch (_) {
      message = importing
          ? 'Import fehlgeschlagen. Prüfe, ob die Datei lesbar ist.'
          : 'Sichern fehlgeschlagen. Prüfe den Speicherort und den freien Platz.';
    }
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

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
          'Die lokalen Messwerte und Korrekturen werden entfernt. Sicherungsdateien, gespeicherte Orte und Vergleichsfahrten bleiben erhalten.',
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
    if (confirmed == true && context.mounted && !reports.learning.backupBusy) {
      reports.learning.clear(junction);
    }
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
            final ready = learning.loaded && !learning.backupBusy;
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
                            onChanged: ready ? learning.setEnabled : null,
                            title: const Text('Lernen auf diesem Gerät'),
                          ),
                          _Block([
                            const Text(
                              'PrioCar prüft die Schaltzeiten und lernt, wie weit du bei Rot vor der Haltelinie stehst. So lässt sich die Wartezeit besser schätzen.',
                            ),
                            const _Note(
                              'PrioCar speichert Zufahrt, Signalgruppe, Tag, Zeitfenster, Prognosefehler, Haltezeiten und Abstände lokal, bis du sie löschst. Keine Adressen oder GPS-Spuren.',
                            ),
                            if (!learning.enabled && items.isNotEmpty)
                              Text(
                                'Lernen ist aus. Vorhandene Daten bleiben gespeichert und ungenutzt.',
                                style: TextStyle(color: context.gold),
                              ),
                          ], top: 0),
                          const _Details('Wie lernt PrioCar?', [
                            Text(
                              'Das Hamburger Startmodell nutzt gemeldete Ampelwechsel und simulierte Warteschlangen. Nur deine Fahrten mit Live-Ampeln zählen in der Liste und in der Sicherung.',
                            ),
                            _Note(
                              'Der erste bestätigte Halt liefert einen Richtwert für die nächste Fahrt. Je Richtung und Zeitfenster zählt jeder Tag einmal. Neuere Messungen wiegen stärker. Ändert sich der Schaltplan, muss sich die Korrektur erneut bewähren.',
                            ),
                            _Note(
                              'Sie darf Grün später und Gelb früher ansetzen. Die gemeldete Farbe bleibt unverändert.',
                            ),
                            _Note(
                              'Der Vergleich prüft auch Vorschläge, die noch im Hintergrund laufen. Er zeigt die mittlere Abweichung für dieselben Ampelwechsel.',
                            ),
                          ]),
                        ],
                      ),
                      const SectionLabel('Sicherung & Import'),
                      GroupPanel(
                        children: [
                          _Block([
                            const Text(
                              'Die JSON-Datei ist unverschlüsselt. Kreuzungen und Besuchstage können deine Wege verraten. Bewahre die Datei privat auf.',
                            ),
                            const _Note(
                              'Der Import ergänzt nur neue Messwerte. Bei doppelten Einträgen zählt der erste Wert.',
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: ready
                                      ? () => _backup(context, importing: false)
                                      : null,
                                  icon: const Icon(Icons.save_alt_rounded),
                                  label: const Text('Exportieren'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: ready
                                      ? () => _backup(context, importing: true)
                                      : null,
                                  icon: const Icon(Icons.file_open_outlined),
                                  label: const Text('Importieren'),
                                ),
                              ],
                            ),
                          ]),
                          if (learning.backupBusy)
                            const LinearProgressIndicator(
                              semanticsLabel: 'Sicherung wird verarbeitet',
                            ),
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
                          onPressed: learning.backupBusy
                              ? null
                              : () => _remove(context),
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
                        if (item.distanceStops > 0)
                          Text(
                            'Ø ${item.stopMeters!.round()} m vor der Haltelinie · ${item.distanceStops} ${item.distanceStops == 1 ? 'Messung' : 'Messungen'}',
                          ),
                        if (item.restart != null)
                          Text(
                            'Anfahren nach Grün · im Mittel ${_seconds(item.restart!)}',
                          ),
                      ]),
                      const Divider(),
                      TextButton(
                        onPressed: learning.backupBusy
                            ? null
                            : () => _remove(context, junction: item.id),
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
