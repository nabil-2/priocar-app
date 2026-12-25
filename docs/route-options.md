# Routenoptionen, Spurwahl und Ankunftszeit

## Routenoptionen festlegen

Öffne **Fahrt & Daten → Routenoptionen**. In der Zielvorschau öffnet die aktuelle Auswahl neben dem Reglersymbol dieselben Optionen. Im [Routenplaner](planner.md) findest du das Reglersymbol oben rechts. PrioCar speichert die Einstellung auf dem Handy. Sie gilt ab der nächsten Berechnung, auch in [PrioCar Navi](android-auto.md#vollbild-mit-priocar-navi). Eine laufende Route bleibt zunächst unverändert. Während der Berechnung kannst du die Optionen nicht ändern.

<img src="screens/allowed-roads.png" width="32%" alt="Unter Erlauben sind Mautstraßen, Autobahnen und Fähren eingeschaltet">

Grundeinstellung von PrioCar 2.30 im Android-16-Emulator am 25. Dezember 2026. In der [früheren Ansicht aus 2.20.0](screens/route-options.png) bedeutete ein eingeschalteter Schalter, dass du die Straße meiden wolltest.

* **Schnellste Route** bevorzugt eine kurze Fahrzeit. Bei passenden Verkehrsdaten kann PrioCar die Vorschläge nach den aktuellen Schätzungen sortieren. Die [Verkehrsebene auf der Karte](map-layers.md#verkehrslage) kannst du unabhängig davon einblenden.
* **Kürzeste Strecke** bevorzugt weniger Kilometer. Das kann über kleinere Straßen führen und länger dauern.
* Unter **Erlauben** sind **Mautstraßen**, **Autobahnen**, **Fähren** und **Tunnel** anfangs eingeschaltet. Schalte aus, was du meiden möchtest. Gespeicherte Wünsche gelten weiterhin. Prüfe den Weg vor der Abfahrt, wenn du einen Abschnitt unbedingt meiden musst. Online können solche Abschnitte im Vorschlag bleiben.

| Navigation | Wie die Auswahl wirkt |
|---|---|
| Standardkarte online | Bei der Voreinstellung **Schnellste Route** ohne weitere Vorgaben berechnet [OSRM](https://routing.openstreetmap.de/about.html) den Weg. Bei **Kürzeste Strecke** und bei Vorgaben zu Mautstraßen, Autobahnen oder Fähren übernimmt [Valhalla](https://valhalla.github.io/valhalla/start/introduction/#public-demo-server). Beide Dienste betreibt FOSSGIS. Der jeweilige Dienst erhält die Koordinaten von Start, Ziel und gegebenenfalls Zwischenstopps. |
| [Standardkarte offline](offline.md#routenoptionen-offline) | BRouter berechnet auf dem Gerät einen Vorschlag mit den gespeicherten Optionen. Die gesamte Strecke muss im gespeicherten Gebiet liegen. |
| [Verkehr & Routes API](navigation.md#verkehr-und-routes-api-einrichten) | Bei aktivierten automatischen Anfragen erhält Google Maps die Koordinaten und die gewünschten Vermeidungen. PrioCar prüft für die Navigation, ob der Vorschlag zum gewählten Weg passt. |
| **In Google Maps starten** | Der [Link zu Google Maps](https://developers.google.com/maps/documentation/urls/get-started#directions-action) übergibt Ziel, ausstehende Zwischenstopps und Vermeidungswünsche. Google Maps berechnet den Weg selbst. Die Auswahl zwischen schnell und kurz wird dabei nicht übertragen. |

Wählst du zum Beispiel **Kürzeste Strecke** und schaltest unter **Erlauben** die **Autobahnen** aus, fragt PrioCar bei [Valhalla](https://valhalla.github.io/valhalla/api/route/api-reference/) zuerst Wege mit möglichst wenig Autobahn an. Für eine Fahrt von A nach B vergleicht es bis zu drei Vorschläge und wählt davon den kürzesten. Bei einem Tank- oder Ladestopp gibt es nur einen Vorschlag. Keiner der Dienste garantiert die kürzeste mögliche Strecke oder Fahrzeit.

### Tunnel und Elbquerungen

Schalte **Tunnel** aus, damit PrioCar Alternativen möglichst ohne bekannte Tunnel bevorzugt. Für die Verkehrsanfrage kann auch Google Maps diese Präferenz erhalten. In Hamburg hilft ein lokaler Auszug aus [OpenStreetMap](https://www.openstreetmap.org/copyright) über [Geofabrik](https://download.geofabrik.de/europe/germany/hamburg.html), Tunnel und Brücken dem Straßenverlauf zuzuordnen. Vergleiche bei einer Fahrt über die Elbe die tatsächlichen Linien. Ein unbekannter Verlauf kann weitere Tunnel enthalten. Die Auswahl ist keine Sperre.

Unter **Fahrt & Daten → Verkehr & Routes API** kannst du **Ankunft auf der Zielseite** und **Abholpunkt bevorzugen** einschalten. Bei aktiver Google-Abfrage gehen diese Wünsche mit. Auch ohne Schlüssel kann die Vorschau aus dem Ende der gewählten Strecke die Zielseite und die ungefähre Entfernung zum Abholpunkt ableiten. Wenn die Zufahrt unklar ist, setze die [Einfahrt](commute.md#eine-einfahrt-statt-der-hausadresse-wählen) selbst. Die Beschilderung vor Ort entscheidet, wo du halten darfst.

### Fahrtkosten und Maut

Unter **Fahrkosten** stellst du Antrieb, Verbrauch je 100 km und Preis pro Liter oder Kilowattstunde ein. Die Vorgaben sind Beispiele. Für Benzin startet PrioCar mit 7 l/100 km und 1,80 €/l, für Strom mit 18 kWh/100 km und 0,39 €/kWh. Bei 50 km und den Benzin-Beispielwerten ergeben sich 3,5 Liter und 6,30 €.

Bei direkten Fahrten kann Google Maps eine Eco-Route und ein Kraftstoffäquivalent melden. PrioCar nutzt passende Verbrauchswerte bei Benzin und Diesel. Für Elektro und Hybrid rechnet die App mit deinem eigenen Durchschnitt. Die Vorschau zeigt eine verfügbare Mautangabe separat. **Preis unbekannt** bedeutet, dass Maut erkannt wurde, aber kein Preis vorliegt. Fehlt die Angabe ganz, ist die Strecke nicht zwingend mautfrei. Den **Mautpass bei Google Maps** kannst du in den Fahrkosten auswählen.

## Eine Route auswählen

Öffne **Routen vergleichen** in der Zielvorschau, im [Planer](planner.md) oder auf einer laufenden Standardroute unter **⋮**. Tippe auf der Karte auf eine graue Linie oder unten auf eine Fahrzeit. Die gewählte Strecke erscheint blau. Ziehe das untere Feld für Details nach oben. Erst **Route 1 starten** oder die entsprechende Taste für eine andere Route übernimmt den gewählten Weg.

Bei mehreren Zielen vergleicht PrioCar Wege zwischen den vorgegebenen Stopps. [OSRM](https://project-osrm.org/docs/v5.24.0/api/#route-service) und Valhalla liefern manchmal nur einen Weg. Bei verändertem Standort kannst du die [Routen aktualisieren](planner.md#unterwegs). In [Android Auto](planner.md#android-auto) startet die Auswahl aus der Liste direkt die Navigation.

### Was zählt als erwarteter Stopp?

Aktiviere **Live-Ampeln** in **Fahrt & Daten** unter **Ampeln**. PrioCar prüft die erkannten Haltelinien auf jeder Alternative. Bei ausreichenden Daten kannst du unter den Routen **Geschätzte Ampelstopps** aufklappen. Pro Vergleich berücksichtigt die App für den Abruf bis zu acht verschiedene Signalgruppen über alle Wege, höchstens zwei gleichzeitig. Die Vorschau startet keine laufende Überwachung der Wege.

* Für die erste Ampel kann eine klare Prognose bei sofortiger Abfahrt zählen. Die Ankunft muss weniger als 45 Sekunden entfernt sein und mit fünf Sekunden Spielraum in Grün oder in das noch laufende Rot fallen.
* Bei aktivem [Lernen auf diesem Gerät](reports.md#lernen-an-kreuzungen) und genügend Beobachtungen zählt an weiteren Ampeln, wie oft du an der jeweiligen Zufahrt halten musstest. Neuere Werte wiegen stärker. Sonst kann für die nächsten zehn Fahrminuten der Zeitanteil ohne Grün aus drei hinreichend gleichmäßigen Umläufen als Näherung dienen.
* Die Summe dieser Anteile ergibt die erwarteten Ampelstopps. Ein Beispiel mit drei Schätzungen von 0,7, 0,8 und 0,6 ergibt gerundet zwei Stopps. Unbekannte Ampeln bleiben offen. Staus, Fußgänger und spätere Änderungen des Schaltplans können den tatsächlichen Verlauf verändern.

Für die [Anzeige der Stoppzahlen](../lib/drive/stop_comparison.dart) müssen auf **jedem** Weg wenigstens zwei und mindestens 75 % der bekannten Ampeln auswertbar sein. Die Anteile dürfen sich höchstens um 15 Prozentpunkte unterscheiden. Bei Lücken im Katalog von mehr als 1,2 km oder Wegen über 60 km entfällt die Stoppzahl. Außerhalb der [Ampelabdeckung](signals.md) bleiben die normalen Routen verfügbar.

## Strecke auf der Karte ansehen

Die [Routenübersicht](navigation.md#zoom-und-routenübersicht) zeigt nach dem Start wahlweise die gesamte oder die restliche Strecke. Die Navigation läuft in beiden Ansichten weiter. In [Android Auto](android-auto.md#karte-in-android-auto-bedienen) wechselt die vierte Kartentaste zwischen den Ansichten.

## Spurwahl

<img src="screens/route-lanes.png" width="48%" alt="Zwei markierte Spuren für die Linksabbiegung zum Sievekingdamm"> <img src="screens/route-lanes-ahead.png" width="48%" alt="Spurwahl für die Kreuzung vor dem nächsten Abbiegen">

Die App-Vorschauen aus Version 2.20.0 zeigen Spurdaten einer OSRM-Route. Die Pfeile hängen von den erfassten Fahrstreifen der jeweiligen Straße ab. Die Live-Ampeldaten einer Stadt spielen dafür keine Rolle. PrioCar hat die Spurwahl auch auf [Beispielrouten in Berlin, London, Paris, Chicago, Sydney und Tokio](checks.md#version-2200) ausgewertet.

Bis zu **400 m vor der nächsten Spurwahl** zeigt das Handy unter dem Abbiegehinweis die Fahrstreifen von links nach rechts. Hellgrün hinterlegte Spuren passen zur Route. Bei mehreren Pfeilen auf einer Spur zeigt der kräftigste Pfeil die empfohlene Richtung. Eine gestrichelte Linie steht für eine Spur ohne eigenen Richtungspfeil.

Zeigt das Handy eine Rechtsabbiegung in **200 m** und darunter **Spuren · 80 m**, gilt die Spurwahl für die frühere Kreuzung. Dort kann der Pfeil noch geradeaus zeigen. Du biegst erst an der zweiten Stelle rechts ab. [Android Auto](android-auto.md#vollbild-mit-priocar-navi) erhält in diesem Fall die Spurwahl als eigenen Schritt vor dem Abbiegen. Ob und wie das Auto die Pfeile zeigt, hängt vom Fahrzeug und der Anzeige ab.

Die Hinweise stammen aus den [Spurdaten der Route](https://project-osrm.org/docs/v5.24.0/api/#lane-object). PrioCar erkennt deine aktuelle Spur nicht. Bei fehlenden oder widersprüchlichen Angaben, mehr als acht Spuren, unterbrochener Ortung oder nach Verlassen der Route entfällt die Anzeige. BRouter liefert offline keine Spurpfeile. **Markierungen und Schilder vor Ort haben Vorrang.**

## Grüne Welle

Bei gleichmäßigem Tempo kann das Handy auf einer Standardroute **2 Ampeln** oder **3 Ampeln** unter dem gemeinsamen Tempobereich anzeigen. Bei einem Bereich von 25–30 km/h an der ersten und 27–32 km/h an der zweiten Ampel blieben rechnerisch 27–30 km/h übrig. Das Beispiel setzt ein aktuelles Tempo und eine eingestellte Obergrenze von jeweils mindestens 32 km/h voraus.

Die [Berechnung](../lib/drive/green_wave.dart) beginnt bei der nächsten sicher zugeordneten Haltelinie und berücksichtigt im Vordergrund höchstens zwei weitere Linien entlang der Route bis 500 m voraus. Die gepufferten Grünfenster müssen sich bei konstantem Tempo erreichen lassen. Schon am langsamen Ende darf die letzte Ankunft einschließlich Ortungsfehler höchstens 60 Sekunden entfernt sein. Bei unklarer Zuordnung wird keine Kreuzung übersprungen.

Für die [aktuelle Zufahrt](forecast.md#wann-sieht-priocar-einen-wechsel) prüft PrioCar die Meldungen alle 500 ms. Für bis zu zwei weitere Ampeln empfängt die App ebenfalls Änderungen direkt. Die zusätzliche Abfrage erfolgt hier etwa alle vier Sekunden. Nach Fehlern wartet sie dafür zwölf Sekunden.

Bei stockendem Verkehr, einer gemeldeten Schlange im vorausliegenden Abschnitt, einer neuen Route, fehlenden Meldungen oder fehlender Überschneidung fällt der gemeinsame Bereich weg. In Android Auto bleibt die nächste Ampel maßgeblich. Der Bereich überschreitet weder dein aktuelles Tempo noch die gewählte Obergrenze. Ein niedrigeres [Tempolimit der aktuellen Straße](planner.md#tempolimits) begrenzt den Bereich zusätzlich. **Schilder, Ampeln und Verkehr vor Ort haben Vorrang.**

## Ankunftszeit am Ziel

Bei dicht beieinanderliegenden Streckenabschnitten hilft ab 10 km/h die gemessene Fahrtrichtung, den richtigen Abschnitt zu erkennen. Voraussetzung sind eine GPS-Genauigkeit von höchstens 15 m und eine Richtungsungenauigkeit von höchstens 20°.

Auf dem Handy steht die geschätzte Ankunft neben der Reststrecke. [PrioCar Navi](android-auto.md#vollbild-mit-priocar-navi) gibt die verbleibende Zeit an Android Auto weiter. Bei aktueller [Verkehrsschätzung](map-layers.md#verkehr-auf-der-route) für die gewählte Strecke verwendet PrioCar deren Restzeit. Die App addiert keine zweite Ampelwartezeit darauf. Fehlt eine geeignete Meldung, gelten die folgenden Rechenschritte.

1. PrioCar berechnet die [Restzeit](../lib/drive/route.dart) mit den Fahrzeiten der einzelnen Abschnitte von OSRM, Valhalla oder BRouter. Wenn Abschnittszeiten fehlen, verteilt es die Gesamtdauer nach Strecke. Bei verlassener Route entfällt die Zeit bis zur Neuberechnung.
2. Wenn du [Fahrtzeiten lokal speicherst](reports.md#zeitvergleiche-und-datenschutz), können ab fünf passenden Fahrten auf derselben Strecke zur ähnlichen Tageszeit die Abweichungen zur ursprünglich berechneten Dauer einfließen. Die App verwendet die Werte am unteren und oberen Rand der mittleren 80 % und verwirft zu große Korrekturen. Bei mindestens einer Minute Abstand und genügend Platz erscheint eine Spanne, sonst ein einzelner Näherungswert.
3. Sind zusätzlich aus dem lokalen Lernen die übliche Wartezeit an der nächsten Ampel und die aktuelle Restwartezeit abschätzbar, berücksichtigt die [Zeitberechnung](../lib/drive/route_eta.dart) deren Unterschied. Bei sonst 20 Sekunden und aktuell noch 35 Sekunden ergibt das 15 Sekunden Zuschlag. Mit jedem Standort wird die Differenz neu berechnet. Sie summiert sich nicht über die Aktualisierungen.

Die im [Rückblick](reports.md) verwendete ursprüngliche Fahrzeit bleibt auch dann erhalten, wenn sich die laufende Anzeige ändert.
