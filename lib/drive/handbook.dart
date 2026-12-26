import 'package:flutter/material.dart';

import 'camera_feed.dart' show cameraEndpoint;
import 'design.dart';

const liteEdition = bool.fromEnvironment('PRIOCAR_LITE');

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
      'Tageslicht & Wetter',
      'Unter Grafik & GPS berechnet PrioCar den Sonnenstand für den GPS-Ort. Verschieben der Karte ändert den Ort des Wetters nicht. Das Design bleibt wie eingestellt. Bei 3D-Gebäuden siehst du morgens und abends wärmeres Licht. Wolken mildern die Kontraste. Regen und Schnee verändern die Farben leicht. Daraus lässt sich keine Schneedecke ablesen. DWD-Daten kannst du einmal in den Routendetails oder nach Bestätigung automatisch auch bei freier Fahrt laden. Automatisch bis 2,125 MiB je fünf Minuten, auch mobil. Fehlende oder alte Werte bedeuten kein verlässliches Trockenzeichen. Bewegung reduzieren hält die Darstellung ruhig. Zum Löschen den Abruf dort ausschalten.',
    ),
    _Entry(
      'Scheibenwischer am 3D-Auto',
      'Wähle ein 3D-Auto und sieh es dir im Stand von schräg vorn an. Bei Regen, Schneeregen, Schnee, Graupel oder Hagel zeigt die Karte auf dem Handy und in Android Auto bewegliche Frontwischer. Art und Stärke des Niederschlags bestimmen das Tempo. Fehlt nur die Stärke, wischen sie in langen Abständen. Bei kleinem Kartensymbol, in erkannten Tunneln, ohne aktuelle Wetterdaten oder mit „Bewegung reduzieren“ ruhen sie. Die Animation verwendet die vorhandenen Wetterdaten und steuert keine Fahrzeugfunktion.',
    ),
    _Entry(
      'Ebenen',
      'Öffne das Ebenensymbol für Standard, Satellit, Gelände und 3D-Gebäude. Auf der Standardkarte stammen die Straßen aus OpenStreetMap über OpenFreeMap. EOX und der Hamburger LGV liefern Satelliten- und Luftbilder. Mapzen liefert Höhendaten über AWS.',
    ),
    _Entry(
      'Hamburg in 3D',
      liteEdition
          ? 'PrioCar Lite enthält die 520 Stationen der Tour als 3D-Modelle. Schalte die 3D-Gebäude ein und neige die Karte. Die übrigen Häuser siehst du als Baukörper der Grundkarte. Für Straßen ohne Internet brauchst du die Offlinekarte.'
          : 'PrioCar Full enthält neben den 520 Stationen der Tour 250.000 weitere Gebäude. Schalte auf der PrioCar-Karte die 3D-Gebäude ein, zoome in eine Hamburger Straße und neige die Karte. Die Modelle sind in der App gespeichert. Für Straßen ohne Internet brauchst du die Offlinekarte.',
    ),
    _Entry(
      'Von Ort zu Ort',
      'Wähle einen Ort über die Lupe oder wechsle mit den Pfeilen. Die Kamera fliegt auch bei pausierter Drehung zum nächsten Gebäude. Über die Wiedergabetaste drehst du dich am Ziel weiter. Wenn du in Android Animationen deaktiviert hast, wechselt die Ansicht direkt.',
    ),
    _Entry(
      'Wie die Häuser entstehen',
      liteEdition
          ? 'Für 498 Orte der Tour stammen die Gebäudeformen aus dem Hamburger Stadtmodell von 2020. Weitere 22 Modelle entstanden von Hand. Fensterteilung und Beleuchtung sind gestaltet.'
          : 'Wände und Dachformen stammen aus dem Hamburger Stadtmodell von 2020. Die Auswahl berücksichtigt unter anderem Größe, Straßennähe und öffentliche Orte. Beim Heranzoomen kommen Fassaden und Fenster hinzu. Fensterteilung und Beleuchtung sind gestaltet. Die Tour bleibt auf die 520 ausgewählten Orte beschränkt.',
    ),
    _Entry(
      'Nachtlichter und Globus',
      'Zoome auf der Standardkarte ganz heraus. Die Erdkugel zeigt Aufnahmen von NASA Earth Observatory. Blue Marble stammt von 2004, Black Marble mit Nachtlichtern von 2016. Beim Hineinzoomen zeigen Lichtpunkte Städte, Straßen und beleuchtete Fenster. Die Beleuchtung ist eine Annäherung.',
    ),
    _Entry(
      'Querformat und Gestenleiste',
      'Die Karte reicht neben die Frontkamera und unter die Android-Gestenleiste. Schaltflächen bleiben daneben erreichbar. Bei der Navigation mit drei Tasten kann Android die Leiste farbig hinterlegen.',
    ),
    _Entry(
      'Route hinter Gebäuden',
      'Die blaue Linie liegt auf der Straße. Hinter einem 3D-Gebäude scheint sie durch die Fassade hindurch. Sie bleibt auch während der 360°-Ansicht etwa so breit wie ein gezeichneter Fahrstreifen.',
    ),
    _Entry(
      'Verkehr',
      'Öffne „Kartenebenen → Verkehrslage“. Hamburg, Köln, Barcelona, Bordeaux und Nantes liefern offene Daten. Die Zahl der Abschnitte gilt für das abgerufene Gebiet. Die Uhrzeit nennt die jüngste Messung, in Köln den Abruf. Grün bedeutet fließenden Verkehr, Orange dichten, Rot zähen und Dunkelrot gestauten Verkehr. Ohne Messung bleibt die Straße farblos. Fehlen die Farben, prüfe den Hinweis im Ebenenmenü. Bei einer Störung wechselt PrioCar in Hamburg nach Möglichkeit zum zweiten städtischen Dienst. Ein eigener TomTom-Schlüssel ermöglicht weitere Regionen. Google Routes liefert Verkehr entlang berechneter Strecken.',
    ),
    _Entry(
      'Verkehr auf der Route',
      'Die Verkehrsebene zeigt die Umgebung. Für die Ankunft nutzt PrioCar separat die Meldungen zu passenden Abschnitten. „Fahrt & Daten → Verkehr & Routes API → Offene Verkehrsdaten“ ist anfangs eingeschaltet. In den fünf Städten schätzt PrioCar aus den gemeldeten Verkehrsarten einen Zuschlag. Fehlende Meldungen sind kein Zeichen für freie Fahrt.',
    ),
    _Entry(
      'Leistung',
      'Der Leistungsmodus aktualisiert Bild und Standort häufiger. Mit weniger Grafiklast bleiben Ampelprognose, Navigation und Fahrzeuganimation aktiv.',
    ),
  ]),
  places(Icons.search_rounded, 'Suche & Verlauf', [
    _Entry(
      'Beim Tippen',
      'In der leeren Suche siehst du bis zu drei Favoriten und bis zu drei weitere kürzlich gewählte Ziele. Zuhause und Arbeit haben eigene Tasten. Beim Tippen erscheinen zuerst eigene Orte. Ab zwei Zeichen und nach 280 ms Pause erhält Photon den Suchtext und, falls verfügbar, die auf eine Nachkommastelle gerundete Position. Offline stammen Treffer aus den gespeicherten Karten.',
    ),
    _Entry(
      'Kartenpunkt oder Link',
      'Tippe in „Ziel suchen“ auf „Ort auf der Karte auswählen“. Verschiebe die Karte unter der Markierung und tippe auf „Punkt übernehmen“. Auf der Hauptkarte funktioniert auch langes Drücken. In Google Maps kannst du auch „Teilen“ und „PrioCar“ wählen. Eingegebene Koordinaten und Links verarbeitet die App erst mit „Suchen“. Kurzlinks löst Google auf.',
    ),
    _Entry(
      'Häufige Ziele',
      'Ab zwei Starts zählt ein Ziel als häufig. Jeder Start erhält nach 30 Tagen noch das halbe Gewicht. Ein neuer Start zählt wieder voll. t ist das Alter in Tagen.',
      formula: _Equation.weight,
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
      'Route starten',
      'Öffne „Route planen“ neben der Suche. Wenn du ein Ziel und eine aktuelle Position hast, kannst du unten sofort „Starten“ wählen. „Route ansehen“ zeigt zuerst die Strecke. Tippe dort oben auf Start und Ziel zum Bearbeiten. Ziehe das Zeitfeld hoch für die einzelnen Abschnitte.',
    ),
    _Entry(
      'Start und Ziel tauschen',
      'Die beiden Pfeile tauschen die Endpunkte. Bei einem Start ab GPS wird der Standort beim Tausch als festes Ziel übernommen. Deine Zwischenstopps bleiben in ihrer Reihenfolge.',
    ),
    _Entry(
      'Startpunkt',
      'Tippe im Planer auf die erste Zeile für den aktuellen Standort, einen anderen Ort oder einen Kartenpunkt. Für die Vorschau reicht ein gewählter Start. Bei einem weiter entfernten Start kannst du mit „Mit Anfahrt starten“ zuerst dorthin fahren. Punktbögen zeigen den Abstand zwischen gewähltem Ort und Straße. Sie stellen keinen geprüften Fußweg dar.',
    ),
    _Entry(
      'Reihenfolge',
      'Ziehe einen der bis zu acht Zwischenstopps am Griff. Unter „Abfahrt planen“ trägst du Aufenthalte ein und fixierst Termine mit dem Schloss. „Reihenfolge prüfen“ vergleicht die Fahrzeit bei anderer Reihenfolge zwischen festen Stopps. Prüfe den Vorschlag. Erst „Reihenfolge übernehmen“ ändert den Plan.',
    ),
    _Entry(
      'Abfahrt und Termin',
      'Tippe am Ziel auf „Abfahrt prüfen“ oder bei Zuhause und Arbeit auf die Uhr. Vergleiche jetzt, in 15 und in 30 Minuten. Unter „Ankunft festlegen“ wählst du den Termin. Parken und Fußweg zählen zur Ankunft. Der Puffer bestimmt die letzte geprüfte Abfahrt. „Termin gefährdet“ warnt im Vergleich, wenn keine Zeit mehr passt.',
    ),
    _Entry(
      'Vorsichtig planen',
      'Ein ungünstiger Verkehrsverlauf ist eine Möglichkeit. Ohne Google-Prognose nutzt PrioCar die eigene Route und ab fünf passenden Vergleichsfahrten frühere Zeiten. Die vorsichtige Variante nimmt dann den oberen Zeitwert. Ohne Vergleichsdaten dient für spätere Abfahrten die Streckenzeit als Näherung.',
    ),
    _Entry(
      'Parken, tanken oder laden',
      'Unter „Route planen → Abfahrt planen → Parken am Ziel“ suchst du Parkplätze oder wählst einen Kartenpunkt. Vergleiche die Gesamtzeit mit eigenen Minuten für Parken und Fußweg. „Als Einfahrt übernehmen“ behält die Adresse. Bei knapper Reichweite kannst du auch Tank- oder Ladestopps mit Wartezeit vergleichen. Verfügbarkeit, Preise und Zufahrt selbst prüfen.',
    ),
    _Entry(
      'Routenberechnung',
      'Online gehen Start, Stopps und Ziel an OSRM oder Valhalla bei FOSSGIS. OSRM liefert die schnelle Standardroute. Bei kürzester Strecke oder Vorgaben zu Maut, Autobahnen und Fähren rechnet Valhalla. Offline rechnet BRouter auf dem Gerät.',
    ),
    _Entry(
      'Straßen und Fähren',
      'Eingeschaltet bedeutet erlaubt. Schalte eine Option aus, um sie zu meiden. Online kann es unvermeidbare Abschnitte geben. Bei „Kürzeste Strecke“ vergleicht PrioCar dann die Länge der angebotenen Ausweichrouten.',
    ),
    _Entry(
      'Bahnübergang und Hafenbrücken',
      'Öffne im Stand „Route ansehen → Details anzeigen → Bahnübergang Koppeldamm“. „Jetzt prüfen“ nutzt den gespeicherten Regionalfahrplan auch ohne Netz. Beachte Ausgabetag und letzte Prüfung. Fehlt der Fahrplantag, ist keine Schätzung möglich. Online kannst du mit „Offene Verkehrsdaten“ auch ohne Paket Fahrplan und Echtzeitmeldungen von GTFS.de abrufen. Zusammen bis zu 32 MiB ohne Standort. Echtzeit wird nicht offline gespeichert. Die Lage der Schranke bleibt unbekannt. Die Schätzung umfasst nur mögliche Regionalzüge zwischen Tornesch und Elmshorn. Güterzüge, andere Gleiswege und Störungen können die Wartezeit verändern. An drei beweglichen Hafenbrücken findest du den Verweis zur Hafenbehörde. Beachte die Signale vor Ort.',
    ),
    _Entry(
      'Wie wird die Wartezeit geschätzt?',
      'Aus den Haltzeiten schätzt die App den Zuglauf mit bis zu 20 Sekunden zum Anfahren und Bremsen. 18 gleich gewichtete Szenarien verschieben die Ankunft um bis zu 30 Sekunden und die Zugzeiten um bis zu eine Minute. Angenommen sind 35 oder 60 Sekunden Vorlauf, 25 Sekunden Nachlauf und 12, bei stockendem Verkehr 32, ankommende Autos pro 100 Sekunden. Nach dem Öffnen fahren im Modell 50 pro 100 Sekunden ab. Neun von zehn Szenarien liegen ungefähr bis zum 90. Perzentil. Diese Annahmen sind vor Ort ungeprüft. Die Routenzeit bleibt unverändert.',
    ),
    _Entry(
      'Busspuren in Hamburg',
      'Unter „Route ansehen → Details anzeigen“ siehst du mögliche Busspuren. Bei einer passenden Strecke fragt „Offene Verkehrsdaten“ das Hamburger Verzeichnis stadtweit ohne Standort und Ziel ab. Bei unklarer Zuordnung entfällt die konkrete Spurhilfe am betroffenen Manöver. Die Abbiegerichtung bleibt. Offline oder nach einem fehlgeschlagenen Abruf kannst du im Stand mit „Jetzt prüfen“ den gespeicherten oder mitgelieferten Bestand auswerten. Der Bestand kann Lücken haben. Taxi- und Radfreigaben gelten nicht automatisch für Pkw. Beachte die Beschilderung und Zeiten vor Ort.',
    ),
    _Entry(
      'Verkehrszeichen in Hamburg',
      'Im Stand unter „Route ansehen → Details anzeigen → Verkehrszeichen in Hamburg“ den Kartenausschnitt an der Strecke wählen. Erst „Jetzt abrufen“ oder ein erneuter Online-Abruf übermittelt den gerundeten Ausschnitt an Hamburg. Mit „Diesen Ausschnitt offline speichern“ behältst du die Schilder und den gerundeten Bereich auf dem Gerät. Du kannst einen Ausschnitt speichern, ihn ersetzen oder dort löschen. Wähle offline denselben Bereich und tippe auf „Jetzt prüfen“. Auch online kannst du „Nur gespeicherten Ausschnitt verwenden“ wählen. Die App ordnet Schilder nach Abstand, Straße und möglicher Leserichtung zu. Das Erfassungsdatum und die Reihenfolge am Mast helfen dir, ältere Angaben und Zusatzzeichen zu erkennen. Für die Fahrt gelten die aktuellen Schilder vor Ort.',
    ),
    _Entry(
      'Verkehrskameras in Hamburg',
      'Im Stand kannst du unter „Route ansehen → Details anzeigen → Verkehrskameras in Hamburg“ die städtischen Verzeichnisse separat abrufen. Zuerst siehst du Standorte nahe einer gemeldeten Verzögerung, dann in Fahrtreihenfolge. Der Quellenlink führt zur Stadt. Auf einer Offline-Route oder nach einem fehlgeschlagenen Abruf siehst du nur die gespeicherten oder mitgelieferten Standorte entlang der Strecke. Blickwinkel und Aufnahmezeit sind unbestätigt. Es gibt keine automatische Bild- oder Videoanzeige. Die Einstellungen für Geschwindigkeitskontrollen bleiben unabhängig.',
    ),
    _Entry(
      'Wasserstand im Hamburger Hafen',
      'In den Routendetails kannst du im Stand eine Parkdauer wählen und Pegel, Evakuierungsgebiete und Hamburger Meldungen des Bundeswarnportals gemeinsam abrufen. St. Pauli zeigt Zentimeter über Pegelnull und den jüngsten Trend. Das Gebiet am Straßenende ist keine aktuelle Warnung. Vor Abfahrt und Rückkehr die amtliche Vorhersage und den Geltungsbereich der Warnungen prüfen. Deiche, Sperrwerke und örtliche Gegebenheiten können den Schutz verändern.',
    ),
    _Entry(
      'Schwerverkehr im Hafenumfeld',
      'In den Routendetails kannst du die Hamburger Infrarotzählungen für einen festen Hafenausschnitt ohne Standort abrufen. Die App vergleicht nur gleichzeitige Zählungen an derselben Zählstelle in passender Richtung. Bei wenigen Fahrzeugen bleibt der Anteil besonders unsicher. Ein Modell mit je einem zusätzlichen schweren und sonstigen Fahrzeug glättet die Schätzung. Die Streuung beschreibt die Unsicherheit des Anteils im Modell. Die Verkehrslage wird getrennt angezeigt.',
    ),
    _Entry(
      'Wetter auf der Strecke',
      'Im Stand unter „Route ansehen → Details anzeigen → Wetter auf der Strecke“ die Schwelle wählen. „Jetzt abrufen“ lädt einmalig bis zu 19 MiB vom Deutschen Wetterdienst ohne Übertragung der Route. Voraussetzung ist „Offene Verkehrsdaten“. Die Prognose nimmt die Abfahrt jetzt ohne zusätzliche Pausen an. Die App prüft die Strecke in bis zu 250 m langen Stücken. Drei Fahrzeiten mit bis zu zehn Prozent Abweichung treffen auf dieselbe Regenentwicklung. Die gemeldeten Entfernungen und Zeiten sind Mittelwerte darüber. Fehlende Felder bleiben offen. Amtliche Warnungen bitte separat prüfen.',
    ),
    _Entry(
      'Wetter am Standort',
      'Das aktuelle Radar schätzt Niederschlagsart und Menge getrennt. Es verfällt nach 15 Minuten. Die Station Hamburg-Fuhlsbüttel ergänzt im Umkreis von 25 km bis zu 90 Minuten lang Wolken und Wind. Lokale Verhältnisse können abweichen. Die Daten bleiben im Arbeitsspeicher. Unter „Wetter auf der Strecke“ kannst du sie löschen. Ohne frische Daten ist das Wetter unbekannt.',
    ),
    _Entry(
      'Tief stehende Sonne',
      'In den Routendetails prüft „Tief stehende Sonne“ im Stand die ersten 75 km bei Abfahrt jetzt. Auf längeren Abschnitten mit tief stehender Sonne voraus kann es zu Blendung kommen. Die App berücksichtigt die erwartete Durchfahrtszeit, die Richtung und, soweit verfügbar, Gelände und Bewölkung. In Startnähe kann sie für die erste Minute auch kurze Lichtmessungen des Handys berücksichtigen. In Tunneln entfallen die Hinweise. An Brücken bleibt die Straßenhöhe offen. Die vorhandenen Dachpunkte zeigen nur mögliche Abschattung, besonders in Lite fehlen viele Gebäude. Kein Hinweis schließt Blendung aus.',
    ),
    _Entry(
      'Baustellen in Hamburg',
      'Öffne „Route ansehen → Details anzeigen → Baustellen in Hamburg“. Für die Abfahrt jetzt schätzt PrioCar die Durchfahrt ohne Pausen und prüft, ob die Arbeiten dann geplant sind. Du siehst den Hinweis der Stadt, die letzte Änderung und die Zuordnung zur Fahrtrichtung. Bei einer möglichen Sperrung vergleiche andere Routen. Offline oder bei fehlenden aktuellen Daten kannst du im Stand mit „Jetzt prüfen“ die zuletzt heruntergeladenen Baustellen auswerten. Prüfe den Datenstand. Diese Planungshilfe löst unterwegs keine Warnung aus. Ein leeres Ergebnis sagt nichts über die Durchfahrt aus. Maßgeblich sind die Schilder vor Ort.',
    ),
    _Entry(
      'Baustellen unterwegs',
      'Bis 1,5 km vorher kann ein kurzer Hinweis erscheinen. Fehlt das Änderungsdatum oder liegt es mehr als 90 Tage zurück, bleibt die Meldung in der Vorschau. Der Dienst liefert Punkte. Betroffene Fahrstreifen und tatsächliche Sperrungen bleiben unsicher. Fehlende Hinweise bedeuten keine freie Fahrt. Die Verkehrsschätzung bleibt unverändert. „Fahrt & Daten → Verkehr & Routes API → Offene Verkehrsdaten“ schaltet auch den stadtweiten Baustellenabruf ohne Standort und Ziel aus.',
    ),
    _Entry(
      'Tunnel und Einfahrt',
      'Schalte „Tunnel“ unter „Routenoptionen → Erlauben“ aus, wenn du andere Wege bevorzugst. In Hamburg hilft ein lokaler OpenStreetMap-Auszug bei der Zuordnung von Tunneln und Brücken. Die Abdeckung hat Lücken. Für die Anfahrt kannst du die Einfahrt selbst setzen oder bei Google Maps die Zielseite und einen Abholpunkt bevorzugen.',
    ),
    _Entry(
      'Verkehr, Abfahrt & Kosten',
      'Öffne die Details der Route. Wenn verfügbar, siehst du die Zeitquelle, die nächste Staustrecke und Mautangaben. „Preis unbekannt“ heißt, dass für die erkannte Maut der Betrag fehlt. Antrieb, Verbrauch, Energiepreis und Mautpass wählst du unter „Verkehr & Routes API“. Ersetze die Beispielwerte durch deine eigenen.',
    ),
    _Entry(
      'Umweg',
      'Bei einer passenden Alternative mit zunächst mindestens fünf Minuten Ersparnis siehst du die Zeit und die Entfernung bis zum Abzweig. Tippe auf die Ersparnis, um zu wechseln. Die übrigen Stopps bleiben erhalten. Mit „Auf Route bleiben“ verwirfst du den Vorschlag. Die Mindestersparnis stellst du unter „Verkehr & Routes API“ ein.',
    ),
    _Entry(
      'Während der Fahrt',
      'Die beiden Routentasten zeigen die gesamte Strecke oder den verbleibenden Weg. Mit dem Pfeil kommst du zurück zur Navigation. Unter „Routenoptionen“ änderst du die Stopps.',
    ),
  ]),
  offline(Icons.offline_pin_outlined, 'Offlinekarten', [
    _Entry(
      'Gebiet speichern',
      'Wähle einen Rahmen für die ganze Strecke. PrioCar lädt Straßenkarten von OpenFreeMap und ein Wegenetz von BRouter. Mehrere Gebiete teilen sich dieselben Straßendateien.',
    ),
    _Entry(
      'Suche und Route',
      'Der lokale Index findet beschriftete Orte, Straßen und Einrichtungen. Hausnummern können fehlen. Wähle dann einen Kartenpunkt. Auch mit Zwischenstopps muss die ganze Route im gespeicherten Gebiet liegen.',
    ),
    _Entry(
      'Netzverbindung',
      'Offline nutzt die Karte die Straßenansicht. Satellit, Gelände und Verkehrsfarben sind im Download nicht enthalten. Live-Ampeln und aktuelle Kamerameldungen brauchen weiterhin Internet.',
    ),
    _Entry(
      'Speicher',
      'Karten, Suchindex und Straßendaten liegen im App-Speicher. Ein Update braucht vorübergehend Platz für eine zweite Kopie. Straßendateien werden beim Löschen des letzten zugehörigen Gebiets frei.',
    ),
  ]),
  signals(Icons.traffic_outlined, 'Ampeln & Prognose', [
    _Entry(
      'Quelle',
      'Hamburg meldet den Zustand einzelner Signalgruppen. PrioCar ordnet deine Zufahrt zu und gleicht MQTT mit HTTPS ab. Widersprüche oder zu alte Daten blenden den Zustand aus.',
    ),
    _Entry(
      'Nächster Wechsel',
      'Bei Rot vergleicht PrioCar zwei Zeitreihen aus bis zu fünf Messungen. Wie lange blieb es rot? Wie viel Zeit lag zwischen zwei Grünanfängen? Die regelmäßigere Reihe zählt. Meist gilt der mittlere Wert der sortierten Zeiten.',
    ),
    _Entry(
      'Wechselnder Takt',
      'Folgen abwechselnd kurze und lange Phasen, mittelt die App die beiden passenden Werte. Auf 36, 42, 36 und 42 Sekunden folgen so geschätzt 36 Sekunden. Stark schwankende Zeiten können die Schätzung verhindern.',
    ),
    _Entry(
      'Grünfenster',
      'Für eine engere Schätzung müssen mindestens drei vollständige Umläufe vorliegen. Umlauf und Grünzeit dürfen höchstens vier Sekunden schwanken. Die Rechnung lässt vier Sekunden nach Grünbeginn und fünf vor Grünende frei.',
    ),
    _Entry(
      'Überlappung',
      'Fehlt ein stabiler Takt, prüft die App den gemeinsamen Teil der beobachteten Grünzeiten. Vom spätesten Beginn bis zum frühesten geschätzten Ende müssen nach den Zeitpuffern noch mindestens drei Sekunden bleiben. Die Anzeige bleibt unsicher.',
    ),
    _Entry(
      'Durchschnitt mit Halt',
      'Teile die Strecke s in Metern durch die Zeit t in Sekunden, einschließlich Wartezeit. Für 70 m in 42 s ergibt sich ein Durchschnitt von 6 km/h.',
      formula: _Equation.speed,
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
      formula: _Equation.error,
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
  vehicle(Icons.directions_car_outlined, 'Fahrzeug & GPS', [
    _Entry(
      'Gemessenes Tempo',
      'Das aktuelle GPS-Tempo hat Vorrang, wenn seine Unsicherheit höchstens 2 m/s beträgt. Sonst kann ein freigegebenes Fahrzeugsignal einspringen. Das rot umrandete Schild zeigt das Tempolimit aus Kartendaten.',
    ),
    _Entry(
      'Kurze GPS-Lücke',
      'Mit Route, Fahrzeugtempo und Drehrate kann die Karte die Position bis sieben Sekunden nach dem letzten genauen Standort schätzen. Das Symbol bewegt sich höchstens 85 m. Ampeln, Warnungen und Routenfortschritt warten auf GPS.',
    ),
    _Entry(
      'Lichter und Türen',
      'Das 3D-Modell zeigt empfangene Lichtsignale. Fehlen sie, kann es Abblendlicht bei Nacht und Bremslicht bei sinkendem Tempo simulieren. Türen erscheinen bei passenden Messwerten im Stand oder bis 1,5 km/h. Prüfe sie am Fahrzeug.',
    ),
    _Entry(
      'Letzter Parkplatz',
      'Nach einer Fahrt ab 8 km/h und drei Sekunden Halt kann die getrennte Fahrzeugverbindung den Parkplatz vormerken. Der Zielverlauf muss aktiv sein.',
    ),
  ]),
  carDisplay(Icons.dvr_outlined, 'Android Auto', [
    _Entry(
      'Karte bedienen',
      'Mit + und − änderst du den Maßstab. Die Übersichtstaste wechselt von der Fahrt zur ganzen Route, zur restlichen Strecke und zurück. Nach dem Verschieben führt das Fadenkreuz wieder zum Fahrzeug.',
    ),
    _Entry(
      'Nahansicht',
      'Wähle am Handy unter „Fahrt & Daten → Fahrzeug“ ein Modell. In PrioCar Navi öffnet „360°“ den Rundblick. Mit „Zur Karte“ siehst du die Strecke wieder.',
    ),
    _Entry(
      'Fahrtanzeige',
      'Öffne „Fahrt & Daten → Android Auto“ und starte die Fahrtanzeige mit GPS und Benachrichtigungen. In der normalen Benachrichtigung stehen Ampel und Blitzer kurz untereinander. Klappe sie für die Live-Grafik auf. Dafür brauchst du keine Medienkarte. Sie bleibt als eigene Option im Player verfügbar.',
    ),
    _Entry(
      'Sperrbildschirm',
      'Mit der Fahrtanzeige läuft GPS auch bei gesperrtem Handy. Live-Werte und aktivierte Hinweise können auf dem Sperrbildschirm stehen. Beende die Anzeige in der Benachrichtigung.',
    ),
  ]),
  reports(Icons.query_stats_rounded, 'Fahrtrückblick', [
    _Entry(
      'Wenn GPS im Tunnel ausfällt',
      'Fahrzeugtempo und Drehrate können die Position kurz auf der Karte fortschreiben. „Position geschätzt“ nennt die zunehmende Unsicherheit in Metern. An einer bekannten Gabelung bleibt die Schätzung aus, solange mehrere erlaubte Ausgänge möglich sind. Fehlende Messwerte, Widersprüche oder eine erkannte Bewegung des Handys beenden sie. Maximal sieben Sekunden und 85 Meter. Erst zusammenpassende GPS-Messungen am Ausgang setzen die Navigation fort. Geschätzte Punkte zählen weder als GPS-Messung noch im Fahrtrückblick.',
    ),
    _Entry(
      'Vor einem Funkloch',
      'Öffne in der Routenvorschau „Netzlücken & Offlinekarten“. Optional zählt PrioCar echte Verbindungsfehler der Karten- und Routenanfragen auf Fahrten in groben Gebieten. Nur der letzte Messtag und Summen bleiben auf diesem Gerät. Das Abschalten löscht die Statistik. Flugmodus und absichtlicher Offlinebetrieb zählen nicht als Netzfehler. Für die ersten 300 km und das Ziel schlägt die App Streckenpakete vor. Verfügbare Bereiche zählen nicht erneut. Die Pakete nutzen ein ungetaktetes Netz. Unter „Offlinekarten“ siehst du, ob sie fertig sind. Einzelne gespeicherte Abschnitte reichen nicht für eine durchgehende Neuberechnung. Die laufende Route bleibt auf dem Gerät. Meldungen und Ampeldaten behalten ihre normalen Gültigkeitsgrenzen.',
    ),
    _Entry(
      'Bildzeiten & Wärme',
      'Unter „Grafik & GPS“ siehst du die Bildzeiten für Handy und Projektion getrennt. Lastspitzen erscheinen neben P95. Die Wärmeanzeige hängt von den unterstützten Android-Sensoren ab. Bei anhaltend teuren Bildern, Speicherdruck oder Wärme erneuert PrioCar Reflexe, Fahnen und Dachfarben seltener. Zusätzliche Streckenpakete können warten. Nach stabiler Erholung kehren die Details schrittweise zurück. Navigation, Prognosen und Fahrzeugmodelle bleiben erhalten. Der Leistungsmodus bleibt deine eigene Wahl.',
    ),
    _Entry(
      'Fahrbahn nicht eindeutig',
      'Bei nahe beieinanderliegenden Fahrbahnen, einem Positionssprung oder einer Messlücke können Spurhinweise und Ampelprognosen aussetzen. Die App prüft den Straßenverlauf mit den lokal angezeigten Kartendaten und den bekannten Zufahrten. Erst zusammenpassende Messungen geben die Hinweise wieder frei. GPS-Position und Route bleiben unverändert.',
    ),
    _Entry(
      'Wie ruhig war die Fahrt?',
      'Unter „Fahrtrückblick → Auf diesem Gerät → Speicherung & Löschen“ kannst du die Messung für diese Sitzung aktivieren. Befestige das Handy vor der Fahrt. Während die App sichtbar ist, erkennt sie die Vorwärtsachse anhand mehrerer gerader Geschwindigkeitsänderungen. Das kann einige Zeit dauern. Bewegungssensoren liefern Beschleunigung und Drehung. Der Ruck beschreibt, wie rasch sich die Beschleunigung ändert. Gezählt werden stärkere Bremsphasen und vertikale Stöße. Aussetzer, lose Halterung oder zu wenig Daten verhindern eine verlässliche Auswertung. Der Rückblick enthält keine Benotung und speichert keine einzelnen Sensorwerte.',
    ),
    _Entry(
      'Zuverlässig zum Termin',
      'Wähle in den Routendetails eine Ankunftszeit oder übernimm sie aus der Planung. Parken, Fußweg, Zwischenstopps und Puffer aus dem Plan kommen zur Fahrzeit hinzu. PrioCar vergleicht dieselbe Strecke in zweistündigen Zeitfenstern, getrennt nach Werktagen und Wochenenden. Es zählt die erste passende Fahrt pro Tag in den letzten 180 Tagen. Die Abweichung von der Planung verbessert den Mittelwert. Erst ab neun Vergleichstagen erscheint eine obere Schätzung. Die Rückprüfung verwendet je Fahrt nur frühere Tage und zeigt auch die mittlere Spanne zwischen unterem und oberem Zeitwert. Für die Routenwahl zählt die niedrigste Obergrenze bei Abfahrt jetzt. Die vorgeschlagenen späteren Startzeiten gelten nur für geprüfte Zeiten. Änderungen bei Verkehr und Baustellen können das Ergebnis verschieben.',
    ),
    _Entry(
      'Warum stand ich?',
      'Unter „Fahrtrückblick“ verteilt PrioCar gemessene Standzeit unter 2 km/h auf Rotlicht, Rückstau, eine möglicherweise blockierte Ausfahrt und sonstige Ursachen. Eine Sekunde kann mehrere Anteile haben. Die Gewichtung ist eine Schätzung aus Ampelphase, Abstand, Verkehrslage und Stop-and-go. Bei unsicherer Spur oder fehlender Phase wird kein Rot angenommen. Für langsames Rollen unter 15 km/h schätzt die App den Zeitverlust getrennt anhand der geplanten Geschwindigkeit des Abschnitts. Lücken werden nicht aufgefüllt.',
    ),
    _Entry(
      'Fahrzeit',
      'Öffne „Fahrt & Daten → Fahrtrückblick“ und tippe auf eine Fahrt. Schon ab der ersten Fahrt siehst du die verfügbaren Zeiten, Halte, Geschwindigkeiten und Ampelprognosen. Die Messung beginnt ab 4 km/h. Wartezeiten zählen mit. Nach freier Fahrt wähle „Rückblick abschließen“. Das Hamburg-Beispiel bleibt außen vor.',
    ),
    _Entry(
      'Fahrzeiten lokal speichern',
      'Die Speicherung ist anfangs an. Du kannst sie ausschalten. Frühere Fahrten bleiben ohne feste Obergrenze auf deinem Gerät. Mit dem Stift kannst du eine Fahrt benennen. Lösche einzelne Fahrten in den Details oder alle unter „Speicherung & Löschen“. GPS-Spuren und Google-Fahrzeiten werden nicht gespeichert.',
    ),
    _Entry(
      'Verkehr bei Abfahrt',
      'PrioCar nutzt vorhandene Verkehrsdaten deiner Route. Fehlen sie, kann die gemessene Fahrzeit einen groben Hinweis geben. Im Stand direkt nach dem Routenstart kannst du unter „Fahrtrückblick · optionale Angaben“ den Verkehr selbst einschätzen und eine Google-Fahrzeit eintragen. Du musst nichts angeben.',
    ),
    _Entry(
      'Vergleichszeit',
      'Eine frühere Fahrt auf derselben Strecke reicht für eine erste Orientierung. Wenige Fahrten und andere Bedingungen machen den Vergleich unsicher. Mit aktivierter Routes API kann PrioCar eine passende Schätzung zum Start übernehmen. Der frühere Schlüssel für Einzelabrufe erlaubt bestätigte Vergleiche für direkte Fahrten.',
    ),
    _Entry(
      'Ankunft',
      'Bei höchstens 15 m Reststrecke prüft PrioCar den Standort und wartet auf sechs Sekunden unter 2 km/h. Eine erkannte Haltelinie in den nächsten 30 m verhindert die automatische Ankunft.',
    ),
    _Entry(
      'Prognosen im Detail',
      'Vergleiche den erwarteten mit dem gemeldeten Schaltzeitpunkt. Für die nächste Grünphase zählt der Grünbeginn. Bei Grün bewertet PrioCar Gelbbeginn und Countdown bis Rot getrennt.',
    ),
  ]),
  cameras(Icons.camera_alt_outlined, 'Kameras', [
    _Entry(
      'Ohne Route',
      'Tippe im Stand auf der Hauptkarte auf „Kartenebenen → Blitzer“. Derselbe Schalter ist unter „Fahrt & Daten → Kameras“ erreichbar. Schalte die Anzeige vor der Fahrt in Deutschland aus.',
    ),
    _Entry(
      'Blitzer auf der Hauptkarte',
      'Die Karte zeigt die bekannten Standorte im Ausschnitt unter den Straßennamen. Schieben und Zoomen aktualisieren die Auswahl. In der Übersicht siehst du Punkte. Eine Zahl im Dreieck steht für mehrere nahe Einträge. Zoome hinein, um sie getrennt zu sehen. Dieselbe Anlage kann mit leicht versetzten Positionen erfasst sein.',
    ),
    if (cameraEndpoint == 'native')
      _Entry(
        'Quellen auf der Karte',
        'Die Karte zeigt die festen Standorte aus OpenStreetMap und Blitzer.de zusammen. Mit „Blitzer.de direkt“ siehst du auch mobile Meldungen aus dem letzten Abruf, solange er weniger als zehn Minuten zurückliegt. Das Verschieben der Karte löst keinen Blitzerabruf aus.',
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
      'Verkehr & Routes API',
      'PrioCar führt dich auf der eigenen Karte. Öffne „Fahrt & Daten → Verkehr & Routes API“ für zusätzliche Schätzungen von Google Maps. Beschränke deinen Schlüssel auf die Routes API und die angezeigte Android-App mit ihrer Signatur. Mit „Aktivieren“ erlaubst du automatische, eventuell kostenpflichtige Anfragen auf Handy und Android Auto.',
    ),
    _Entry(
      'Tageslimit',
      'PrioCar zählt anfangs bis zu 96 Einheiten pro Gerät und Tag. Eine Route zählt einmal, eine Matrix je Ziel. Auch Fehler können mitzählen. Der Zähler beginnt um Mitternacht neu. Preise und Projektkontingente prüfst du in Google Cloud. „Routes-Schlüssel löschen“ beendet die automatischen Google-Anfragen auf dem Gerät.',
    ),
    _Entry(
      'Weg und Zeit',
      'PrioCar vergleicht den Straßenverlauf mit der eigenen Route. Auf einer Parallelstraße kann der Verkehr anders sein. Fehlt eine passende Schätzung, bleiben die eigenen Fahrzeiten und verfügbare Meldungen der Stadt. Im Offline-Modus pausieren die automatischen Google-Anfragen.',
    ),
    _Entry(
      'Separate Maps-App',
      '„In Google Maps starten“ übergibt Ziel, Zwischenstopps und Vermeidungswünsche an Google. Du brauchst keinen eigenen Schlüssel. Mit der Fahrtanzeige bleiben Hinweise im Hintergrund erreichbar.',
    ),
  ]);

  const Chapter(this.icon, this.title, this._entries);
  final IconData icon;
  final String title;
  final List<_Entry> _entries;

  bool matches(String query) =>
      title.toLowerCase().contains(query) ||
      _entries.any(
        (e) => '${e.heading} ${e.text} ${e.formula?.label ?? ''}'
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
  final _Equation? formula;
}

enum _Equation {
  weight('w(t) = 0,5 ^ (t / 30)'),
  speed('v = 3,6 × s / t'),
  error('MAE = Σ |Prognose − Wechsel| / n');

  const _Equation(this.label);
  final String label;
}

/// Keep the equation on one line even with large text on a small screen.
/// Assistive technology reads the expression in mathematical order.
class _Formula extends StatelessWidget {
  const _Formula(this.equation);
  final _Equation equation;

  @override
  Widget build(BuildContext context) {
    Widget fraction(String top, String bottom) => IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(' $top ', textAlign: TextAlign.center),
          Divider(color: context.accent, height: 6, thickness: 1.4),
          Text(bottom, textAlign: TextAlign.center),
        ],
      ),
    );
    return Semantics(
      label: equation.label,
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        decoration: BoxDecoration(
          color: context.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: DefaultTextStyle(
            style: TextStyle(
              color: context.accent,
              fontSize: 20,
              fontWeight: FontWeight.w500,
              height: 1.25,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: switch (equation) {
                _Equation.speed => [
                  const Text('v = 3,6 × '),
                  fraction('s', 't'),
                ],
                _Equation.error => [
                  const Text('MAE = '),
                  fraction('Σ |Prognose − Wechsel|', 'n'),
                ],
                _Equation.weight => [
                  const Text('w(t) = 0,5'),
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.textScalerOf(context).scale(23),
                    ),
                    child: DefaultTextStyle.merge(
                      style: const TextStyle(fontSize: 13),
                      child: fraction('t', '30'),
                    ),
                  ),
                ],
              },
            ),
          ),
        ),
      ),
    );
  }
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
            if (entry.formula case final formula?) _Formula(formula),
          ],
        ],
      ),
    ),
  );
}
