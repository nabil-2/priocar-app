import 'package:flutter/material.dart';

import 'design.dart';

/// Local, searchable help. Reading a chapter never starts a provider request.
enum Chapter {
  maps(Icons.layers_outlined, 'Karte & Ansicht', [
    _Entry(
      'Ausschnitt wählen',
      'Verschiebe oder drehe die Karte zum Erkunden. Das Fadenkreuz folgt wieder deinem Standort. Die Kompassnadel richtet den Ausschnitt nach Norden aus.',
    ),
    _Entry(
      'Höhe und Neigung',
      'Ziehe zwei Finger zusammen zum Herauszoomen. Wische mit beiden nach oben für mehr Neigung oder nach unten für die Draufsicht.',
    ),
    _Entry(
      'Ebenen',
      'Öffne das Ebenensymbol für Standard, Satellit, Gelände und 3D-Gebäude. Auf der Standardkarte stammen die Straßen aus OpenStreetMap über OpenFreeMap. EOX und der Hamburger LGV liefern Satelliten- und Luftbilder. Mapzen liefert Höhendaten über AWS.',
    ),
    _Entry(
      'Nachtlichter und Globus',
      'Zoome auf der Standardkarte ganz heraus. Die Erdkugel zeigt Aufnahmen von NASA Earth Observatory. Blue Marble stammt von 2004, Black Marble mit Nachtlichtern von 2016. Beim Hineinzoomen zeigen Lichtpunkte Städte, Straßen und beleuchtete Fenster. Die Beleuchtung ist eine Annäherung.',
    ),
    _Entry(
      'Route hinter Gebäuden',
      'Die blaue Linie liegt auf der Straße. Verdeckt ein 3D-Gebäude den Weg, zeigen kurze blaue Striche den Verlauf hinter dem Haus.',
    ),
    _Entry(
      'Verkehr',
      'Hamburg liefert die Verkehrslage im Kartenausschnitt. Köln, Barcelona, Bordeaux und Nantes liefern eine Stadtübersicht. Mit eigenem Schlüssel kann TomTom die Verkehrskacheln liefern.',
    ),
    _Entry(
      'Leistung',
      'Der Leistungsmodus aktualisiert Bild und Standort häufiger. Mit weniger Grafiklast bleiben Ampelprognose, Navigation und Fahrzeuganimation aktiv.',
    ),
  ]),
  places(Icons.search_rounded, 'Suche & Verlauf', [
    _Entry(
      'Beim Tippen',
      'Zuerst erscheinen eigene Orte. Ab zwei Zeichen und nach 280 ms Pause erhält Photon den Suchtext und, falls verfügbar, die auf eine Nachkommastelle gerundete Position. Offline stammen Treffer aus den gespeicherten Karten.',
    ),
    _Entry(
      'Kartenpunkt oder Link',
      'Halte eine Stelle auf der Karte gedrückt. In Google Maps kannst du auch „Teilen“ und „PrioCar“ wählen. Eingegebene Koordinaten und Links verarbeitet die App erst mit „Suchen“. Kurzlinks löst Google auf.',
    ),
    _Entry(
      'Häufige Ziele',
      'Ab zwei Starts zählt ein Ziel als häufig. Jeder Start erhält nach 30 Tagen noch das halbe Gewicht. Ein neuer Start zählt wieder voll. t ist das Alter in Tagen.',
      formula: 'w(t) = 0,5 ^ (t / 30)',
    ),
    _Entry(
      'Löschen',
      'Unter „Ziel suchen → Verlauf“ löschst du einzelne Ziele oder den ganzen Verlauf samt offener Route und Parkplatz. Es gibt kein Zeitlimit. Gespeicherte Orte bleiben erhalten.',
    ),
    _Entry(
      'Pausieren',
      'Schaltest du den Zielverlauf aus, bleiben frühere Ziele erhalten. Die offene Route und der letzte Parkplatz werden entfernt. Neue Fahrten werden nicht hinzugefügt.',
    ),
  ]),
  planning(Icons.alt_route_rounded, 'Routen & Stopps', [
    _Entry(
      'Startpunkt',
      'Tippe im Planer auf die erste Zeile für den aktuellen Standort, einen anderen Ort oder einen Kartenpunkt. Eine entfernte Route kannst du vorab ansehen. Die Navigation beginnt am Standort.',
    ),
    _Entry(
      'Reihenfolge',
      'Ziehe einen Stopp am Griff. Bis zu acht Zwischenstopps sind möglich. Die angezeigte Fahrzeit enthält keine Pausen. Beim Starten übernimmt PrioCar die geprüfte Vorschau.',
    ),
    _Entry(
      'Routenberechnung',
      'Online gehen Start, Stopps und Ziel an OSRM oder Valhalla bei FOSSGIS. OSRM liefert die schnelle Standardroute. Bei kürzester Strecke oder Vermeidungen rechnet Valhalla. Offline rechnet BRouter auf dem Gerät.',
    ),
    _Entry(
      'Straßen und Fähren',
      'Eingeschaltet bedeutet erlaubt. Schalte eine Option aus, um sie zu meiden. Online kann es unvermeidbare Abschnitte geben. Bei „Kürzeste Strecke“ vergleicht PrioCar dann die Länge der angebotenen Ausweichrouten.',
    ),
    _Entry(
      'Während der Fahrt',
      'Die beiden Routentasten zeigen die gesamte Strecke oder den verbleibenden Weg. Mit dem Pfeil kommst du zurück zur Navigation. Unter „Routenoptionen“ änderst du die Stopps.',
    ),
  ]),
  signals(Icons.traffic_outlined, 'Ampeln & Prognose', [
    _Entry(
      'Quelle',
      'Hamburg meldet den Zustand einzelner Signalgruppen. PrioCar ordnet deine Zufahrt zu und gleicht MQTT mit HTTPS ab. Widersprüche oder zu alte Daten blenden den Zustand aus.',
    ),
    _Entry(
      'Grünfenster',
      'Für eine engere Schätzung müssen mindestens drei vollständige Umläufe vorliegen. Umlauf und Grünzeit dürfen höchstens vier Sekunden schwanken. Die Rechnung lässt vier Sekunden nach Grünbeginn und fünf vor Grünende frei.',
    ),
    _Entry(
      'Durchschnitt mit Halt',
      'Teile die Strecke s in Metern durch die Zeit t in Sekunden, einschließlich Wartezeit. Für 70 m in 42 s ergibt sich ein Durchschnitt von 6 km/h.',
      formula: 'v = 3,6 × s / t',
    ),
    _Entry(
      'Anzeige',
      'Gold kennzeichnet eine unsichere Schätzung. Grau zeigt ein Vergleichstempo. Meldungen können verspätet sein. Die Ampel vor Ort hat Vorrang. Nie für Grün beschleunigen.',
    ),
  ]),
  learning(Icons.insights_outlined, 'Lokales Lernen', [
    _Entry(
      'Ausgangswerte',
      'Das Hamburger Startmodell beruht auf gemeldeten Ampelwechseln und simulierten Warteschlangen. Nur deine Fahrten mit Live-Ampeln erscheinen in der persönlichen Liste und Sicherung.',
    ),
    _Entry(
      'Nach einem Halt',
      'PrioCar merkt sich Abstand und Wartezeit an der Zufahrt. Je Richtung und Zeitfenster zählt jeder Tag einmal. Neuere Beobachtungen wiegen stärker. Nach einer Taktänderung muss sich eine Korrektur neu bewähren.',
    ),
    _Entry(
      'Korrektur prüfen',
      'Eine Korrektur darf Grün später und Gelb früher ansetzen. Die gemeldete Farbe bleibt gleich. Verglichen wird der mittlere absolute Zeitfehler über dieselben n Wechsel.',
      formula: 'MAE = Σ |Prognose − Wechsel| / n',
    ),
    _Entry(
      'Gespeicherte Werte',
      'Zufahrt, Signalgruppe, Tag, Zeitfenster, Prognosefehler, Haltezeiten und Abstände bleiben lokal, bis du sie löschst. Ausschalten pausiert die Nutzung. Die App speichert keine GPS-Spuren.',
    ),
    _Entry(
      'Sicherung',
      'Die JSON-Datei ist unverschlüsselt. Besuchstage und Kreuzungen können Wege verraten. Beim Import kommen nur neue Werte hinzu. Der erste Wert eines doppelten Eintrags bleibt erhalten.',
    ),
  ]),
  cameras(Icons.camera_alt_outlined, 'Kameras', [
    _Entry(
      'Ohne Route',
      'Öffne unter „Fahrt & Daten → Kameras“ die Kartenansicht, um Standorte im Stand zu prüfen. Schalte die Anzeige vor der Fahrt in Deutschland aus.',
    ),
    _Entry(
      'Feste Standorte',
      'OpenStreetMap kann Lücken, alte Standorte und Punkte der Gegenrichtung enthalten. Android kann fehlende Straßennamen anhand der Kameraposition online ermitteln.',
    ),
    _Entry(
      'Entlang der Route',
      'In der Übersicht sieht man bekannte Punkte bis 350 m neben der Strecke. Darunter können Seitenstraßen sein. Die Auswahl erfolgt auf dem Gerät.',
    ),
  ]),
  google(Icons.navigation_outlined, 'Google Maps', [
    _Entry(
      'Separate Maps-App',
      '„In Google Maps starten“ übergibt Ziel, Zwischenstopps und Vermeidungswünsche an Google. Du brauchst keinen eigenen Schlüssel. Mit der Fahrtanzeige bleiben Hinweise im Hintergrund erreichbar.',
    ),
    _Entry(
      'Integrierte Navigation',
      'Google übernimmt Karte und Navigation. Die Suche nutzt weiterhin Photon oder lokale Offlinekarten. Das Navigation SDK erfordert einen freigeschalteten Schlüssel und eine zulässige kommerzielle Nutzung. Google erhält Standort und Ziel. Kosten sind möglich.',
    ),
    _Entry(
      'Schlüssel',
      'Unter „Fahrt & Daten → Google Maps in PrioCar“ findest du Paketname und Signatur für die Einschränkung in Google Cloud. Löschen entfernt den Schlüssel vom Gerät. In Google Cloud bleibt er gültig.',
    ),
  ]);

  const Chapter(this.icon, this.title, this._entries);
  final IconData icon;
  final String title;
  final List<_Entry> _entries;

  bool matches(String query) =>
      title.toLowerCase().contains(query) ||
      _entries.any(
        (e) => '${e.heading} ${e.text} ${e.formula ?? ''}'
            .toLowerCase()
            .contains(query),
      );

  void open(BuildContext context) => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => _ChapterPage(this)),
  );
}

class _Entry {
  const _Entry(this.heading, this.text, {this.formula});
  final String heading, text;
  final String? formula;
}

class Handbook extends StatefulWidget {
  const Handbook({super.key});

  @override
  State<Handbook> createState() => _HandbookState();
}

class _HandbookState extends State<Handbook> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final results = Chapter.values.where((topic) => topic.matches(_query));
    return Scaffold(
      appBar: AppBar(title: const Text('Dokumentation')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            TextField(
              decoration: const InputDecoration(
                hintText: 'Thema suchen',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
            const SizedBox(height: 16),
            if (results.isEmpty)
              const Text('Kein passendes Kapitel.')
            else
              GroupPanel(
                children: [
                  for (final topic in results)
                    ListTile(
                      leading: Icon(topic.icon, color: context.accent),
                      title: Text(topic.title),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        FocusScope.of(context).unfocus();
                        topic.open(context);
                      },
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class ChapterButton extends StatelessWidget {
  const ChapterButton(this.chapter, {super.key});
  final Chapter chapter;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Dokumentation',
    icon: const Icon(Icons.help_outline_rounded),
    onPressed: () => chapter.open(context),
  );
}

class _ChapterPage extends StatelessWidget {
  const _ChapterPage(this.chapter);
  final Chapter chapter;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(chapter.title)),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          for (final entry in chapter._entries) ...[
            SectionLabel(entry.heading),
            Text(entry.text, style: const TextStyle(height: 1.45)),
            if (entry.formula case final formula?)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SelectableText(
                  formula,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.accent,
                    fontWeight: FontWeight.w600,
                    fontSize: 17,
                  ),
                ),
              ),
          ],
        ],
      ),
    ),
  );
}
