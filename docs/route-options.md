# Routen vergleichen und Ankunft einschätzen

## Eine Route auswählen

Wähle im Stand auf der [Standardkarte](navigation.md#standardkarte-ohne-api-schlüssel) mit aktueller GPS-Position ein Ziel. Tippe in der Zielvorschau auf **Routen vergleichen**. Die Skizze zeigt die Wege mit Norden oben. Der blaue Punkt markiert den Start. Die Spitze der roten Fahne zeigt auf das Ende der gewählten Strecke. Tippe auf die Zeile eines Wegs, um ihn hervorzuheben. Erst **Route 1 starten** oder die entsprechende Taste für eine andere Route beginnt die Navigation. Die App übernimmt genau den gewählten Verlauf, bis eine Neuberechnung nötig wird. [OSRM](https://project-osrm.org/docs/v5.24.0/api/#route-service) liefert manchmal nur einen Weg. Bei [Offline-Routen](offline.md) berechnet BRouter genau einen Vorschlag.

<img src="screens/compare-routes.png" width="32%" alt="Routen über Fruchtallee oder Ludwig-Erhard-Straße mit zu wenigen Messwerten für einen Vergleich der Stopps">

Im Beispiel aus PrioCar 2.13.0 vom 22. Dezember 2026 dauern beide Wege nach Eimsbüttel voraussichtlich elf Minuten. Der Weg über die Fruchtallee ist 200 Meter kürzer. Von den 14 beziehungsweise 15 Ampeln auf den beiden Wegen lässt sich hier keine auswerten. Du kannst Zeit, Strecke und Verlauf vergleichen. Die Lücken sind zu groß für eine zuverlässige Rangfolge nach Stopps. Aufnahme aus dem Android-16-Emulator mit simulierter Position in Hamburg und echten Routen von OSRM auf Daten von [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

### Was zählt als erwarteter Stopp?

Aktiviere **Live-Ampeln** in **Fahrt & Daten** unter **Ampeln**. PrioCar prüft die erkannten Haltelinien auf jeder Alternative. Bei ausreichenden Daten kannst du unter den Routen **Geschätzte Ampelstopps** aufklappen. Pro Vergleich berücksichtigt die App für den Abruf bis zu acht verschiedene Signalgruppen über alle Wege, höchstens zwei gleichzeitig. Die Vorschau startet keine laufende Überwachung der Wege.

* Für die erste Ampel kann eine klare Prognose bei sofortiger Abfahrt zählen. Die Ankunft muss weniger als 45 Sekunden entfernt sein und mit fünf Sekunden Spielraum in Grün oder in das noch laufende Rot fallen.
* Für weitere Schätzungen verwendet die App den Anteil eigener Halte an der entsprechenden Zufahrt, wenn du [lokales Lernen](reports.md#lernen-an-kreuzungen) aktiviert hast und genügend Werte vorliegen. Sonst kann für die nächsten zehn Fahrminuten der Zeitanteil ohne Grün aus drei hinreichend gleichmäßigen Umläufen als Näherung dienen.
* Die Summe dieser Anteile ergibt die erwarteten Ampelstopps. Ein Beispiel mit drei Schätzungen von 0,7, 0,8 und 0,6 ergibt gerundet zwei Stopps. Unbekannte Ampeln bleiben offen. Staus, Fußgänger und spätere Änderungen des Schaltplans können den tatsächlichen Verlauf verändern.

Für die [Anzeige der Stoppzahlen](../lib/drive/stop_comparison.dart) müssen auf **jedem** Weg wenigstens zwei und mindestens 75 % der bekannten Ampeln auswertbar sein. Die Anteile dürfen sich höchstens um 15 Prozentpunkte unterscheiden. Bei Lücken im Katalog von mehr als 1,2 km oder Wegen über 60 km entfällt die Stoppzahl. Außerhalb der [Ampelabdeckung](signals.md) bleiben die normalen Routen verfügbar.

## Grüne Welle

Bei gleichmäßigem Tempo kann das Handy auf einer Standardroute **2 Ampeln** oder **3 Ampeln** unter dem gemeinsamen Tempobereich anzeigen. Die aufgeklappte Zeile nennt das **Grüne Welle**. Bei einem Bereich von 25–30 km/h an der ersten und 27–32 km/h an der zweiten Ampel blieben rechnerisch 27–30 km/h übrig. Das Beispiel setzt ein aktuelles Tempo und eine eingestellte Obergrenze von jeweils mindestens 32 km/h voraus.

Die [Berechnung](../lib/drive/green_wave.dart) beginnt bei der nächsten sicher zugeordneten Haltelinie und berücksichtigt im Vordergrund höchstens zwei weitere Linien entlang der Route bis 500 m voraus. Die gepufferten Grünfenster müssen sich bei konstantem Tempo erreichen lassen. Schon am langsamen Ende darf die letzte Ankunft einschließlich Ortungsfehler höchstens 60 Sekunden entfernt sein. Bei unklarer Zuordnung wird keine Kreuzung übersprungen.

Bei stockendem Verkehr, einer neuen Route, fehlenden Meldungen oder fehlender Überschneidung fällt der gemeinsame Bereich weg. In Android Auto bleibt die nächste Ampel maßgeblich. **Der Bereich liegt höchstens beim aktuellen Tempo und der selbst gewählten Obergrenze. PrioCar erkennt keine Tempolimits. Die Ampeln vor Ort und der Verkehr haben Vorrang.**

## Ankunftszeit am Ziel

Auf dem Handy steht die geschätzte Ankunft neben der Reststrecke. [PrioCar Navi](android-auto.md#vollbild-mit-priocar-navi) gibt die verbleibende Zeit an Android Auto weiter. In der integrierten Google-Navigation zeigt Google die eigene Schätzung an.

1. PrioCar berechnet die [Restzeit](../lib/drive/route.dart) mit den Zeiten der einzelnen OSRM-Abschnitte. Wenn Abschnittszeiten fehlen, verteilt es die Gesamtdauer nach Strecke. Bei verlassener Route entfällt die Zeit bis zur Neuberechnung.
2. Wenn du [Fahrtzeiten lokal speicherst](reports.md#zeitvergleiche-und-datenschutz), können ab fünf passenden Fahrten auf derselben Strecke zur ähnlichen Tageszeit die Abweichungen zur OSRM-Dauer einfließen. Die App verwendet die Werte am unteren und oberen Rand der mittleren 80 % und verwirft zu große Korrekturen. Bei mindestens einer Minute Abstand und genügend Platz erscheint eine Spanne, sonst ein einzelner Näherungswert.
3. Sind zusätzlich aus dem lokalen Lernen die übliche Wartezeit an der nächsten Ampel und die aktuelle Restwartezeit abschätzbar, berücksichtigt die [Zeitberechnung](../lib/drive/route_eta.dart) deren Unterschied. Bei sonst 20 Sekunden und aktuell noch 35 Sekunden ergibt das 15 Sekunden Zuschlag. Mit jedem Standort wird die Differenz neu berechnet. Sie summiert sich nicht über die Aktualisierungen.

Die Schätzung enthält keine Live-Staumeldungen. Die im [Rückblick](reports.md) verwendete ursprüngliche Fahrzeit bleibt auch dann erhalten, wenn sich die laufende Anzeige ändert.
