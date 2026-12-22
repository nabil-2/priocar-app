# Routenoptionen, Spurwahl und Ankunftszeit

## Routenoptionen festlegen

Öffne **Fahrt & Daten → Routenoptionen**. In der Zielvorschau kannst du auch direkt auf die aktuelle Auswahl neben dem Reglersymbol tippen. PrioCar speichert die Einstellung auf dem Handy. Sie gilt ab der nächsten Berechnung, auch in [PrioCar Navi](android-auto.md#vollbild-mit-priocar-navi). Eine laufende Route bleibt zunächst unverändert. Während der Berechnung kannst du die Optionen nicht ändern.

<img src="screens/route-options.png" width="32%" alt="Kürzeste Strecke mit Vermeidung von Mautstraßen und Autobahnen">

Die Aufnahme der Routenoptionen stammt aus PrioCar 2.20.0.

* **Schnellste Route** bevorzugt eine kurze Fahrzeit. Auf der Standardkarte sind die Zeiten Schätzungen **ohne Live-Verkehr**.
* **Kürzeste Strecke** bevorzugt weniger Kilometer. Das kann über kleinere Straßen führen und länger dauern.
* Unter **Vermeiden** kannst du **Mautstraßen**, **Autobahnen** und **Fähren** einzeln oder gemeinsam auswählen. Prüfe den Weg vor der Abfahrt, wenn du einen Abschnitt unbedingt meiden musst. Online können solche Abschnitte im Vorschlag bleiben.

| Navigation | Wie die Auswahl wirkt |
|---|---|
| Standardkarte online | Bei der Voreinstellung **Schnellste Route** ohne weitere Vorgaben berechnet [OSRM](https://routing.openstreetmap.de/about.html) den Weg. Bei jeder anderen Auswahl übernimmt [Valhalla](https://valhalla.github.io/valhalla/start/introduction/#public-demo-server). Beide Dienste betreibt FOSSGIS. Der jeweilige Dienst erhält die Koordinaten von Start, Ziel und gegebenenfalls Zwischenstopp. |
| [Standardkarte offline](offline.md#routenoptionen-offline) | BRouter berechnet auf dem Gerät einen Vorschlag mit den gespeicherten Optionen. Die gesamte Strecke muss im gespeicherten Gebiet liegen. |
| [Google-Navigation in PrioCar](navigation.md#was-während-einer-google-route-passiert) | [Googles Navigation SDK](https://developers.google.com/maps/documentation/navigation/android-sdk/reference/com/google/android/libraries/navigation/RoutingOptions.RoutingStrategy) nutzt für **Schnellste Route** seine Standardbewertung (`DEFAULT_BEST`) mit Verkehrslage. Für **Kürzeste Strecke** sortiert es die verfügbaren Wege nach Entfernung (`SHORTER`). Google erhält auch deine [Vermeidungswünsche](https://developers.google.com/maps/documentation/navigation/android-sdk/reference/com/google/android/libraries/navigation/RoutingOptions). |
| **In Google Maps starten** | Der [Link zu Google Maps](https://developers.google.com/maps/documentation/urls/get-started#directions-action) übergibt das Ziel und die gewählten Vermeidungswünsche. Google Maps berechnet den Weg selbst. Die Auswahl zwischen schnell und kurz wird dabei nicht übertragen. |

Wählst du zum Beispiel **Kürzeste Strecke** und **Autobahnen** unter **Vermeiden**, fragt PrioCar bei [Valhalla](https://valhalla.github.io/valhalla/api/route/api-reference/) zuerst Wege mit möglichst wenig Autobahn an. Für eine Fahrt von A nach B vergleicht es bis zu drei Vorschläge und wählt davon den kürzesten. Bei einem Tank- oder Ladestopp gibt es nur einen Vorschlag. Keiner der Dienste garantiert die kürzeste mögliche Strecke oder Fahrzeit.

## Eine Route auswählen

Wähle auf der [Standardkarte](navigation.md#standardkarte-ohne-api-schlüssel) mit aktueller GPS-Position ein Ziel. Tippe in der Zielvorschau auf **Routen vergleichen**. Hat sich dein Standort seit dem Abruf um mehr als 35 m verschoben, starte den Vergleich neu. Die Skizze zeigt die Wege mit Norden oben. Der blaue Punkt markiert den Start. Die Spitze der roten Fahne zeigt auf das Ende der gewählten Strecke. Tippe auf die Zeile eines Wegs, um ihn hervorzuheben. Erst **Route 1 starten** oder die entsprechende Taste für eine andere Route beginnt die Navigation. Die App übernimmt genau den gewählten Verlauf, bis eine Neuberechnung nötig wird. [OSRM](https://project-osrm.org/docs/v5.24.0/api/#route-service) und Valhalla liefern manchmal nur einen Weg.

<img src="screens/compare-routes.png" width="32%" alt="Routen über Fruchtallee oder Ludwig-Erhard-Straße mit zu wenigen Messwerten für einen Vergleich der Stopps">

Im Beispiel aus PrioCar 2.13.0 vom 22. Dezember 2026 dauern beide Wege nach Eimsbüttel voraussichtlich elf Minuten. Der Weg über die Fruchtallee ist 200 Meter kürzer. Von den 14 beziehungsweise 15 Ampeln auf den beiden Wegen lässt sich hier keine auswerten. Du kannst Zeit, Strecke und Verlauf vergleichen. Die Lücken sind zu groß für eine zuverlässige Rangfolge nach Stopps. Aufnahme aus dem Android-16-Emulator mit simulierter Position in Hamburg und echten Routen von OSRM auf Daten von [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

### Was zählt als erwarteter Stopp?

Aktiviere **Live-Ampeln** in **Fahrt & Daten** unter **Ampeln**. PrioCar prüft die erkannten Haltelinien auf jeder Alternative. Bei ausreichenden Daten kannst du unter den Routen **Geschätzte Ampelstopps** aufklappen. Pro Vergleich berücksichtigt die App für den Abruf bis zu acht verschiedene Signalgruppen über alle Wege, höchstens zwei gleichzeitig. Die Vorschau startet keine laufende Überwachung der Wege.

* Für die erste Ampel kann eine klare Prognose bei sofortiger Abfahrt zählen. Die Ankunft muss weniger als 45 Sekunden entfernt sein und mit fünf Sekunden Spielraum in Grün oder in das noch laufende Rot fallen.
* Für weitere Schätzungen verwendet die App den nach Aktualität gewichteten Anteil eigener Halte an der entsprechenden Zufahrt, wenn du [lokales Lernen](reports.md#lernen-an-kreuzungen) aktiviert hast und genügend Werte vorliegen. Sonst kann für die nächsten zehn Fahrminuten der Zeitanteil ohne Grün aus drei hinreichend gleichmäßigen Umläufen als Näherung dienen.
* Die Summe dieser Anteile ergibt die erwarteten Ampelstopps. Ein Beispiel mit drei Schätzungen von 0,7, 0,8 und 0,6 ergibt gerundet zwei Stopps. Unbekannte Ampeln bleiben offen. Staus, Fußgänger und spätere Änderungen des Schaltplans können den tatsächlichen Verlauf verändern.

Für die [Anzeige der Stoppzahlen](../lib/drive/stop_comparison.dart) müssen auf **jedem** Weg wenigstens zwei und mindestens 75 % der bekannten Ampeln auswertbar sein. Die Anteile dürfen sich höchstens um 15 Prozentpunkte unterscheiden. Bei Lücken im Katalog von mehr als 1,2 km oder Wegen über 60 km entfällt die Stoppzahl. Außerhalb der [Ampelabdeckung](signals.md) bleiben die normalen Routen verfügbar.

## Strecke auf der Karte ansehen

Die [Routenübersicht](navigation.md#zoom-und-routenübersicht) zeigt nach dem Start wahlweise die gesamte oder die restliche Strecke. Die Navigation läuft in beiden Ansichten weiter. In [Android Auto](android-auto.md#karte-in-android-auto-bedienen) wechselt die vierte Kartentaste zwischen den Ansichten.

## Spurwahl

<img src="screens/route-lanes.png" width="48%" alt="Zwei markierte Spuren für die Linksabbiegung zum Sievekingdamm"> <img src="screens/route-lanes-ahead.png" width="48%" alt="Spurwahl für die Kreuzung vor dem nächsten Abbiegen">

Die App-Vorschauen aus Version 2.20.0 zeigen Spurdaten einer OSRM-Route. Die Pfeile hängen von den erfassten Fahrstreifen der jeweiligen Straße ab. Die Live-Ampeldaten einer Stadt spielen dafür keine Rolle. PrioCar hat die Spurwahl auch auf [Beispielrouten in Berlin, London, Paris, Chicago, Sydney und Tokio](checks.md#version-2200) ausgewertet.

Bis zu **400 m vor der nächsten Spurwahl** zeigt das Handy unter dem Abbiegehinweis die Fahrstreifen von links nach rechts. Hellgrün hinterlegte Spuren passen zur Route. Bei mehreren Pfeilen auf einer Spur zeigt der kräftigste Pfeil die empfohlene Richtung. Eine gestrichelte Linie steht für eine Spur ohne eigenen Richtungspfeil.

Zeigt das Handy eine Rechtsabbiegung in **200 m** und darunter **Spuren · 80 m**, gilt die Spurwahl für die frühere Kreuzung. Dort kann der Pfeil noch geradeaus zeigen. Du biegst erst an der zweiten Stelle rechts ab. [Android Auto](android-auto.md#vollbild-mit-priocar-navi) erhält in diesem Fall die Spurwahl als eigenen Schritt vor dem Abbiegen. Ob und wie das Auto die Pfeile zeigt, hängt vom Fahrzeug und der Anzeige ab.

Die Hinweise stammen aus den [Spurdaten der Route](https://project-osrm.org/docs/v5.24.0/api/#lane-object). PrioCar erkennt deine aktuelle Spur nicht. Bei fehlenden oder widersprüchlichen Angaben, mehr als acht Spuren, unterbrochener Ortung oder nach Verlassen der Route entfällt die Anzeige. BRouter liefert offline keine Spurpfeile. Bei der integrierten Google-Navigation zeigt Google die eigenen Hinweise. **Markierungen und Schilder vor Ort haben Vorrang.**

## Grüne Welle

Bei gleichmäßigem Tempo kann das Handy auf einer Standardroute **2 Ampeln** oder **3 Ampeln** unter dem gemeinsamen Tempobereich anzeigen. Die aufgeklappte Zeile nennt das **Grüne Welle**. Bei einem Bereich von 25–30 km/h an der ersten und 27–32 km/h an der zweiten Ampel blieben rechnerisch 27–30 km/h übrig. Das Beispiel setzt ein aktuelles Tempo und eine eingestellte Obergrenze von jeweils mindestens 32 km/h voraus.

Die [Berechnung](../lib/drive/green_wave.dart) beginnt bei der nächsten sicher zugeordneten Haltelinie und berücksichtigt im Vordergrund höchstens zwei weitere Linien entlang der Route bis 500 m voraus. Die gepufferten Grünfenster müssen sich bei konstantem Tempo erreichen lassen. Schon am langsamen Ende darf die letzte Ankunft einschließlich Ortungsfehler höchstens 60 Sekunden entfernt sein. Bei unklarer Zuordnung wird keine Kreuzung übersprungen.

Bei stockendem Verkehr, einer neuen Route, fehlenden Meldungen oder fehlender Überschneidung fällt der gemeinsame Bereich weg. In Android Auto bleibt die nächste Ampel maßgeblich. **Der Bereich liegt höchstens beim aktuellen Tempo und der selbst gewählten Obergrenze. PrioCar erkennt keine Tempolimits. Die Ampeln vor Ort und der Verkehr haben Vorrang.**

## Ankunftszeit am Ziel

Auf dem Handy steht die geschätzte Ankunft neben der Reststrecke. [PrioCar Navi](android-auto.md#vollbild-mit-priocar-navi) gibt die verbleibende Zeit an Android Auto weiter. In der integrierten Google-Navigation zeigt Google die eigene Schätzung an.

1. PrioCar berechnet die [Restzeit](../lib/drive/route.dart) mit den Fahrzeiten der einzelnen Abschnitte von OSRM, Valhalla oder BRouter. Wenn Abschnittszeiten fehlen, verteilt es die Gesamtdauer nach Strecke. Bei verlassener Route entfällt die Zeit bis zur Neuberechnung.
2. Wenn du [Fahrtzeiten lokal speicherst](reports.md#zeitvergleiche-und-datenschutz), können ab fünf passenden Fahrten auf derselben Strecke zur ähnlichen Tageszeit die Abweichungen zur ursprünglich berechneten Dauer einfließen. Die App verwendet die Werte am unteren und oberen Rand der mittleren 80 % und verwirft zu große Korrekturen. Bei mindestens einer Minute Abstand und genügend Platz erscheint eine Spanne, sonst ein einzelner Näherungswert.
3. Sind zusätzlich aus dem lokalen Lernen die übliche Wartezeit an der nächsten Ampel und die aktuelle Restwartezeit abschätzbar, berücksichtigt die [Zeitberechnung](../lib/drive/route_eta.dart) deren Unterschied. Bei sonst 20 Sekunden und aktuell noch 35 Sekunden ergibt das 15 Sekunden Zuschlag. Mit jedem Standort wird die Differenz neu berechnet. Sie summiert sich nicht über die Aktualisierungen.

Die Schätzung enthält keine Live-Staumeldungen. Die im [Rückblick](reports.md) verwendete ursprüngliche Fahrzeit bleibt auch dann erhalten, wenn sich die laufende Anzeige ändert.
