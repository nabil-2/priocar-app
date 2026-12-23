# PrioCar 2.22.0 auf dem Handy

Unter **Fahrt & Daten → Fahrzeug** kannst du statt des blauen Pfeils ein [3D-Modell auswählen, die Lackierung ändern und die Nahansicht konfigurieren](vehicles.md). Auf dem Handy und auf Android-Radios mit direkt installierter App bleiben die Einstellungen auch bei Bewegung bedienbar. **Als Fahrer nimm Änderungen vor der Fahrt oder bei sicher abgestelltem Fahrzeug vor.** In [Android Auto](android-auto.md) gelten die Vorgaben des Fahrzeugs und des Systems.

## Kartenmarkierungen

![Rote Zielmarke, Standort, Fahrtrichtung, feste und mobile Kameras und fünf Ampelzustände auf hellem und dunklem Grund](screens/markers.png)

* **Ziel** – Die Spitze der roten Nadel zeigt auf die gewählten Koordinaten. Auch beim Drehen und Neigen der Karte bleibt die Spitze am Ziel. Im [Routenvergleich](route-options.md) zeigt sie das Ende der Strecke.
* **Standort** – Der blaue Punkt wird zum Richtungspfeil, sobald die Fahrtrichtung feststeht.
* **Kameras** – Am gelben Blitz erkennst du eine Kamera. Das Kamerasymbol steht für einen festen Standort, das orange Radarsymbol für eine mobile Meldung, sofern die Quelle sie liefert. Das größere Symbol mit farbigem Hintergrund gehört zur aktuellen Warnung. Die mitgelieferte Offline-Karte enthält feste Standorte.
* **Ampel** – Von links nach rechts siehst du Rot, Rot-Gelb, Grün, Gelb und eine Ampel ohne aktuelle Farbinformation.

Die Übersicht zeigt die Originalsymbole der App auf zwei Hintergründen. Die Standardkarte auf dem Handy und die [Karte in Android Auto](android-auto.md) verwenden dieselben Symbole. Bei aktiver Google-Routenführung zeichnet das Google Navigation SDK die eigene Position und das Ziel.

## Tag und Nacht

| Helles Android-Design | Dunkles Android-Design |
|---|---|
| ![Navigation am Tag](screens/phone-navigation.png) | ![Dieselbe Route bei Nacht](screens/phone-night.png) |

Die Standardkarte und die Bedienelemente übernehmen das Design des Handys. Beim Umschalten bleiben Position und Route erhalten. Die Karte kann einen Moment brauchen, um die Farben neu zu zeichnen. In Android Auto bestimmt weiterhin das Fahrzeug die Darstellung.

## Ampel im Detail

<img src="screens/phone-comparison.png" width="32%" alt="Grüne Ampel in 70 Metern mit grauem Vergleichstempo von 30 km/h ohne Countdown">

Die Zeile bleibt auch beim Antippen kompakt. Die Karte behält ihre Größe. Die gleichen Symbole erscheinen in der freien Fahrt und auf einer Route.

* **Ampel und Meter** zeigen die letzte Meldung und die Entfernung zur Haltelinie. Leuchtet die obere Lampe, wurde Rot gemeldet. Die untere Lampe steht für Grün. Eine durchgestrichene Wolke steht für fehlende aktuelle Daten.
* **Stoppuhr und Sekunden** zeigen bei Rot, wann das Grünfenster voraussichtlich beginnt, und bei Grün, wie lange es noch nutzbar ist. Bei einer Schätzung für den nächsten Umlauf ersetzt ein goldenes Wiederholungszeichen die Stoppuhr. Ohne Zeitprognose verschwindet die Uhr.
* **km/h** rechts ist eine Schätzung. Ein goldenes Warndreieck bedeutet erhöhte Unsicherheit. **Ø** rechnet einen möglichen Halt mit ein. Der graue Vergleichswert hat keinen Bezug zu einem Grünfenster. Das runde Feld auf der Karte zeigt das gemessene Tempo.

Ein Haken, zwei gegenläufige Pfeile oder das Pausenzeichen zeigen die [erwartete Ankunft bei gleichbleibendem Tempo](arrival.md). [So entsteht die Schätzung](forecast.md).

**Achte auf die Ampel vor Ort. Beschleunige nie, um noch Grün zu erreichen.**

## Zielvorschau verkleinern

| Routen auswählen | Mehr Karte |
|---|---|
| ![Vorschau mit Routentasten zum Hamburger Hauptbahnhof](screens/phone-preview.png) | ![Verkleinerte Vorschau mit Lesezeichen und Schließen](screens/phone-collapsed.png) |

Tippe auf den Ortsnamen, um die Tasten auszublenden. Ein weiterer Tipp holt sie zurück. Das Lesezeichen bleibt erreichbar. Mit **×** oder der Zurück-Geste verwirfst du die Vorschau. Die Auswahl allein startet keine Fahrt.

## Fahren mit und ohne Ziel

<img src="screens/phone-free.png" width="32%" alt="Freie Fahrt auf der Willy-Brandt-Straße"> <img src="screens/phone-red.png" width="32%" alt="Rote Ampel mit geschätzten 24 Sekunden bis Grün"> <img src="screens/phone-uncertain.png" width="32%" alt="Unsichere Einschätzung mit Durchschnitt einschließlich Halt">

**Ohne Ziel** bleibt die Suche auf der Karte. Das runde Feld links unten zeigt dein aktuelles Tempo. Das Ampelfeld darunter bezieht sich auf die nächste erkannte Zufahrt.

**Mit Route** steht die nächste Anweisung oben. Unten siehst du die verbleibende Strecke und die geschätzte Ankunft. Tippe auf die Reststrecke oder die Lupe, um ein anderes Ziel zu suchen. Das Lesezeichen speichert den Ort, **×** beendet die Route. Im [Menü **⋮**](screens/phone-options.png) siehst du das aktuelle Ziel und bei einer lokal berechneten Route den Zusatz **Offline**.

**Routenübersicht** zeigt auf der Standardkarte wahlweise den ganzen Weg oder den verbleibenden Abschnitt. **Zurück zur Navigation** stellt die bisherige Fahransicht wieder her. Beim [Zoomen mit zwei Fingern](navigation.md#zoom-und-routenübersicht) folgt die Karte weiter deiner Position, beim Verschieben bleibt der Ausschnitt stehen.

**Kartendaten** erscheinen beim Laden der Standardkarte für fünf Sekunden. Auf der Route öffnet **⋮ → Kartendaten** die Quellen und Lizenzen. Ohne Route findest du sie unter **Fahrt & Daten → Standort & Dienste**. Die [Hinweise von OpenStreetMap](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines#Interactive_maps) beschreiben das Ausblenden der Quellenzeile.

<img src="screens/phone-landscape.png" width="92%" alt="Querformat mit Karte links, Abbiegehinweis, Ampeldaten und Routentasten rechts">

## Start und Zielwahl

<img src="screens/phone-start.png" width="32%" alt="Start mit Standortfreigabe und Hamburg-Beispiel"> <img src="screens/phone-search.png" width="32%" alt="Zielsuche vor dem Speichern der ersten Orte"> <img src="screens/phone-preview.png" width="32%" alt="Zielvorschau mit Routenvergleich und Übergabe an Google Maps">

* **Standort verwenden** öffnet die freie Fahrt. Zum Kennenlernen kannst du **Hamburg ausprobieren** wählen. Dabei ist die Position simuliert. Über **Zum GPS** wechselst du zurück. Das Beispiel kann echte Online-Anfragen auslösen.
* **Ziel suchen** bündelt häufige, letzte und gespeicherte Ziele. Jeder Ort erscheint einmal. Während der Eingabe durchsucht PrioCar die Orte auf deinem Gerät. Bestätige eine Adresse mit **Suchen**, um die Online-Suche zu starten. Unter **Aus Google Maps übernehmen** findest du die Anleitung zum Teilen eines Orts. Du kannst einen Punkt auch auf der Karte gedrückt halten.
* In der Vorschau kannst du den Ort speichern, [Routen vergleichen](route-options.md) oder direkt starten. Die Zurück-Geste schließt die Vorschau. Die im Beispiel angezeigte Schaltfläche **Beispielroute starten** heißt mit GPS **Route starten**, bei eingerichteter Google-Navigation **Google-Navigation starten**.
* **In Google Maps starten** öffnet die separate Maps-App. Wenn du dabei die Fahrtanzeige nutzen möchtest, tippe vor dem Start auf den Pfeil neben der Schaltfläche und aktiviere [Fahrtanzeige vor Maps starten](commute.md#fahrtanzeige-vor-maps-starten). Diese Option erscheint bei ausgeschaltetem Beispiel und inaktiver Fahrtanzeige. Die Auswahl gilt für dieses Ziel. GPS bleibt während der Fahrtanzeige aktiv.

## Einstellungen und Rückblick

<img src="screens/phone-settings.png" width="32%" alt="Navigation und Ampeln in den Einstellungen"> <img src="screens/phone-report.png" width="32%" alt="Fahrtrückblick vor der ersten echten Fahrt"> <img src="screens/phone-learning.png" width="32%" alt="Lokales Lernen im ausgeschalteten Zustand">

Öffne **Fahrt & Daten** über das Reglersymbol in der Suche oder während einer Standardroute über **⋮**.

| Abschnitt | Funktionen |
|---|---|
| Oben auf der Seite | [Android Auto und Handy-Benachrichtigung](android-auto.md), [Google Maps in PrioCar](navigation.md), [Routenoptionen](route-options.md), [Kurzbefehle](commute.md), [Fahrzeug](vehicles.md) und [Offlinekarten](offline.md) |
| Ampeln | Live-Ampeln, Ton bei Grün, Obergrenze der Temposchätzung und [Abdeckung](signals.md) |
| Kameras | [Anzeige und Datenquelle](../README.md#kameras) |
| Auswertung | [Fahrtrückblick und lokales Lernen](reports.md) |
| Hilfe & Datenschutz | Beispiel, Bedienung der Karte, Standort, Datenquellen und Lizenzen |

### Feste Blitzer auf der Karte

| Amsinckstraße am Tag | Amsinckstraße bei Nacht |
|---|---|
| ![Fester Blitzer 44 Meter entfernt](screens/camera-day.png) | ![Dieselbe Kamera bei Nacht](screens/camera-night.png) |

[Blitzer und Ampel in der Winsener Straße](screens/camera-signals.png) · [Blitzer an der Otto-Braun-Straße in Berlin](screens/camera-berlin.png)

Die Kamerabeispiele zeigen simulierte Standorte. Die Aufnahmen der Amsinckstraße bei Tag und Nacht stammen aus PrioCar 2.22.0. Die Beispiele aus der Winsener Straße und aus Berlin stammen aus 2.13.0.

<img src="screens/camera-consent.png" width="32%" alt="Hinweise und Bestätigung der Offline-Karte"> <img src="screens/camera-settings.png" width="32%" alt="Blitzer auf der Karte mit aktivierter Offline-Quelle">

Die öffentliche Version 2.12.1 zeigt beim Einschalten die Hinweise zur Datenquelle. Mit **Nur Offline-Karte** aktivierst du die mitgelieferten festen Standorte. **Abbrechen** lässt die Anzeige aus. Die [persönliche Version](../README.md#kameras) bietet auch den direkten Abruf an. Nur dann erscheint **Datenquelle wechseln**.

### Rückblick

Der Fahrtrückblick zeigt unter **Prognosen im Detail** die einzelnen Beobachtungen. Beide Speicheroptionen sind anfangs aus. [Lerndaten](reports.md#lernen-an-kreuzungen) bleiben ab 2.21.0 lokal, bis du sie löschst. Für [Vergleichsfahrten](reports.md#zeitvergleiche-und-datenschutz) gelten weiterhin höchstens 240 Einträge und 180 Tage.

Die Beispiele für die Ampelanzeige und Zielvorschau stammen aus Version 2.22.0 auf einem Android-16-Emulator. Ältere Menüansichten zeigen Version 2.13.0. Die Ansicht zum lokalen Lernen stammt aus Version 2.10.0 und zeigt noch die frühere Speicherregel. Die Position und das Ziel in Hamburg sind Beispiele. Die Standardkarte läuft ohne Google-Schlüssel. Die App hat die Route und die Ampeldaten online abgefragt. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## Zielvorschau im Vergleich

| 2.8.0 | 2.9.0 | 2.10.0 |
|---|---|---|
| ![Vorschau mit ausgeschalteten Routentasten](screens/phone-saved-28.png) | ![Direkte Übergabe an Maps](screens/phone-saved-29.png) | ![Einklappbare Zielvorschau im hellen Design](screens/phone-saved-210.png) |

Alle drei Bilder zeigen den als **Arbeit** gespeicherten Hamburger Hauptbahnhof ohne Standortfreigabe. Der Ort blieb bei beiden Updates erhalten. Seit Version 2.9.0 kannst du den Standort aktivieren oder das Ziel sofort an Google Maps übergeben. Sobald deine Position feststeht, erscheinen auch die verfügbaren Routenoptionen.
