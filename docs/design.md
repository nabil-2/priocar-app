# PrioCar 2.10.0 auf dem Handy

## Tag und Nacht

| Helles Android-Design | Dunkles Android-Design |
|---|---|
| ![Navigation am Tag](screens/phone-navigation.png) | ![Dieselbe Route bei Nacht](screens/phone-night.png) |

Die Standardkarte und die Bedienelemente übernehmen das Design des Handys. Beim Umschalten bleiben Position und Route erhalten. Die Karte kann einen Moment brauchen, um die Farben neu zu zeichnen. In Android Auto bestimmt weiterhin das Fahrzeug die Darstellung.

**Die gemeldete Ampelphase steht links.** Rechts steht das geschätzte Tempo in normaler Schriftfarbe. Gold mit **Unsicher** markiert eine unsichere Schätzung. Grau steht für einen Vergleichswert ohne Grünprognose. **Ø inkl. Halt** ist ein Durchschnitt einschließlich Wartezeit. Tippe auf das Ampelfeld, um das Alter der Meldung und deine Obergrenze einzusehen. [So entsteht die Schätzung](forecast.md)

**Achte auf die Ampel vor Ort. Beschleunige nie, um noch Grün zu erreichen.**

## Zielvorschau verkleinern

| Routen auswählen | Mehr Karte |
|---|---|
| ![Vorschau mit Routentasten zum Hamburger Hauptbahnhof](screens/phone-preview.png) | ![Verkleinerte Vorschau mit Lesezeichen und Schließen](screens/phone-collapsed.png) |

Tippe auf den Ortsnamen, um die Tasten auszublenden. Ein weiterer Tipp holt sie zurück. Das Lesezeichen bleibt erreichbar. Mit **×** oder der Zurück-Geste verwirfst du die Vorschau. Die Auswahl allein startet keine Fahrt.

## Fahren mit und ohne Ziel

<img src="screens/phone-free.png" width="32%" alt="Freie Fahrt auf der Willy-Brandt-Straße"> <img src="screens/phone-red.png" width="32%" alt="Rote Ampel und geschätzter Tempobereich"> <img src="screens/phone-uncertain.png" width="32%" alt="Unsichere Einschätzung mit Durchschnitt einschließlich Halt">

**Ohne Ziel** bleibt die Suche auf der Karte. Das runde Feld links unten zeigt dein aktuelles Tempo. Das Ampelfeld darunter bezieht sich auf die nächste erkannte Zufahrt.

**Mit Route** steht die nächste Anweisung oben. Unten siehst du die verbleibende Strecke, die geschätzte Ankunft und das Ziel. Über die Lupe kannst du ein anderes Ziel suchen. Im Querformat öffnest du die Suche auch durch Tippen auf das Ziel. Das Lesezeichen speichert den Ort, **×** beendet die Route.

<img src="screens/phone-landscape.png" width="92%" alt="Querformat mit Karte links, Abbiegehinweis, Ampeldaten und Routentasten rechts">

## Start und Zielwahl

<img src="screens/phone-start.png" width="32%" alt="Start mit Standortfreigabe und Hamburg-Beispiel"> <img src="screens/phone-search.png" width="32%" alt="Zielsuche vor dem Speichern der ersten Orte"> <img src="screens/phone-preview.png" width="32%" alt="Zielvorschau mit Routenvergleich und Übergabe an Google Maps">

* **Standort verwenden** öffnet die freie Fahrt. Zum Kennenlernen kannst du **Hamburg ausprobieren** wählen. Dabei ist die Position simuliert. Über **Zum GPS** wechselst du zurück. Das Beispiel kann echte Online-Anfragen auslösen.
* **Ziel suchen** bündelt häufige, letzte und gespeicherte Ziele. Jeder Ort erscheint einmal. Während der Eingabe durchsucht PrioCar die Orte auf deinem Gerät. Bestätige eine Adresse mit **Suchen**, um die Online-Suche zu starten. Unter **Aus Google Maps übernehmen** findest du die Anleitung zum Teilen eines Orts. Du kannst einen Punkt auch auf der Karte gedrückt halten.
* In der Vorschau kannst du den Ort speichern, im Stand [Routen vergleichen](route-options.md) oder direkt starten. Die Zurück-Geste schließt die Vorschau. Die im Beispiel angezeigte Schaltfläche **Beispielroute starten** heißt mit GPS **Route starten**, bei eingerichteter Google-Navigation **Google-Navigation starten**.
* **In Google Maps starten** öffnet die separate Maps-App. Wenn du dabei die Fahrtanzeige nutzen möchtest, tippe vor dem Start auf den Pfeil neben der Schaltfläche und aktiviere [Fahrtanzeige vor Maps starten](commute.md#fahrtanzeige-vor-maps-starten). Diese Option erscheint bei ausgeschaltetem Beispiel und inaktiver Fahrtanzeige. Die Auswahl gilt für dieses Ziel. GPS bleibt während der Fahrtanzeige aktiv.

## Einstellungen und Rückblick

<img src="screens/phone-settings.png" width="32%" alt="Navigation und Ampeln in den Einstellungen"> <img src="screens/phone-report.png" width="32%" alt="Fahrtrückblick vor der ersten echten Fahrt"> <img src="screens/phone-learning.png" width="32%" alt="Lokales Lernen im ausgeschalteten Zustand">

Öffne **Fahrt & Daten** über das Reglersymbol in der Suche oder während einer Standardroute über **⋮**.

| Abschnitt | Funktionen |
|---|---|
| Oben auf der Seite | [Android Auto und Handy-Benachrichtigung](android-auto.md), [Google Maps in PrioCar](navigation.md) und [Kurzbefehle](commute.md) |
| Ampeln | Live-Ampeln, Ton bei Grün, Obergrenze der Temposchätzung und [Abdeckung](signals.md) |
| Kameras | [Anzeige und Datenquelle](../README.md#kameras) |
| Auswertung | [Fahrtrückblick und lokales Lernen](reports.md) |
| Hilfe & Datenschutz | Beispiel, Bedienung der Karte, Standort, Datenquellen und Lizenzen |

Der Fahrtrückblick enthält nach der Fahrt die wichtigsten Ergebnisse. **Prognosen im Detail** führt zu den Einzelheiten, wenn Beobachtungen vorliegen. Das Speichern der Fahrtzeiten und das Lernen aus wiederholten Fahrten sind unabhängig voneinander und anfangs ausgeschaltet.

Die Aufnahmen stammen aus dem Android-16-Emulator. Die Position und das Ziel in Hamburg sind Beispiele. Die Standardkarte läuft ohne Google-Schlüssel. Die App hat die Route und die Ampeldaten online abgefragt. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## Zielvorschau im Vergleich

| 2.8.0 | 2.9.0 | 2.10.0 |
|---|---|---|
| ![Vorschau mit ausgeschalteten Routentasten](screens/phone-saved-28.png) | ![Direkte Übergabe an Maps](screens/phone-saved-29.png) | ![Einklappbare Zielvorschau im hellen Design](screens/phone-saved-210.png) |

Alle drei Bilder zeigen den als **Arbeit** gespeicherten Hamburger Hauptbahnhof ohne Standortfreigabe. Der Ort blieb bei beiden Updates erhalten. Seit Version 2.9.0 kannst du den Standort aktivieren oder das Ziel sofort an Google Maps übergeben. Sobald deine Position feststeht, erscheinen auch die verfügbaren Routenoptionen.
