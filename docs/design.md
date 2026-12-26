# PrioCar auf dem Handy

Unter **Fahrt & Daten → Fahrzeug** kannst du statt des blauen Pfeils ein [3D-Modell auswählen, die Lackierung ändern und die Nahansicht konfigurieren](vehicles.md). Auf dem Handy und auf Android-Radios mit direkt installierter App bleiben die Einstellungen auch bei Bewegung bedienbar. **Als Fahrer nimm Änderungen vor der Fahrt oder bei sicher abgestelltem Fahrzeug vor.** In [Android Auto](android-auto.md) gelten die Vorgaben des Fahrzeugs und des Systems.

## Bildschirmränder

Die Karte und die Routenvorschau nutzen im Querformat auch den Platz neben der Frontkamera. Bei Gestennavigation kann die Karte hinter dem schmalen Android-Balken am unteren Rand weiterlaufen. Eine manuell gewählte Zoomstufe bleibt beim Drehen in der Fahransicht erhalten. Geschwindigkeitsanzeige, Kartentasten, Quellenhinweise und Routenaktionen halten Abstand von Kamera und Systemtasten.

Mit den drei Android-Navigationstasten kann das System eine kontrastierende Fläche hinter den Tasten einblenden. Ob und wie groß ein Rand sichtbar bleibt, hängt auch von den Displayeinstellungen des Geräts ab.

## Kartenmarkierungen

![Rote Zielmarke, Standort, Fahrtrichtung, feste und mobile Kameras und fünf Ampelzustände auf hellem und dunklem Grund](screens/markers.png)

* **Ziel** – Die Spitze der roten Nadel zeigt auf die gewählten Koordinaten. Auch beim Drehen und Neigen der Karte bleibt die Spitze am Ziel. Im [Routenvergleich](planner.md#routen-vergleichen) bleibt das Ziel auch beim Wechsel der Variante markiert.
* **Gespeicherte Orte und Zwischenstopps** – Haus und Aktentasche markieren Zuhause und Arbeit. Blaue Nadeln zeigen die Reihenfolge der [Zwischenstopps](planner.md).
* **Standort** – Der blaue Punkt wird zum Richtungspfeil, sobald die Fahrtrichtung feststeht.
* **Kameras** – Die Spitze des roten Dreiecks mit weißem Stern zeigt auf den Standort. Das Zeichen hebt und senkt sich einmal in zwei Sekunden. Die aktuelle Warnung ist größer. Bei mobilen Meldungen ist der Rotton etwas heller. Wenn Android-Animationen ausgeschaltet sind, bleiben die Markierungen an Ort und Stelle. In der Entfernungszeile und auf der Medienkarte bewegt sich das Symbol nie. In der [Routenvorschau](planner.md#kameras-entlang-der-route) siehst du auch Standorte an Nebenstraßen. Die mitgelieferte Offline-Karte enthält feste Standorte.
* **Ampel** – Von links nach rechts siehst du Rot, Rot-Gelb, Grün, Gelb und eine Ampel ohne aktuelle Farbinformation.

Die Übersicht zeigt die Originalsymbole der App auf zwei Hintergründen. Die Standardkarte auf dem Handy und die [Karte in Android Auto](android-auto.md) verwenden dieselben Symbole.

<img src="screens/camera-route-day.webp" width="49%" alt="Rote Dreiecke am Jungfernstieg und am Ballindamm bei Tag"> <img src="screens/camera-route-night.webp" width="49%" alt="Dieselbe Beispielroute bei Nacht mit drei Blitzern und einer Zielnadel">

Beispielroute an der Binnenalster im Android-16-Emulator. Die Blitzer sind für diesen Vergleich frei platziert. Die größere Markierung links zeigt die aktuelle Warnung. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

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
* **km/h** rechts ist eine Schätzung. Ein goldenes Warndreieck bedeutet erhöhte Unsicherheit. **Ø** rechnet einen möglichen Halt mit ein. Der graue Vergleichswert hat keinen Bezug zu einem Grünfenster. Das runde Feld auf der Karte zeigt dein [gemessenes Tempo](vehicle-inputs.md#tempoquelle).

Ein Haken, zwei gegenläufige Pfeile oder das Pausenzeichen zeigen die [erwartete Ankunft bei gleichbleibendem Tempo](arrival.md). [So entsteht die Schätzung](forecast.md).

**Achte auf die Ampel vor Ort. Beschleunige nie, um noch Grün zu erreichen.**

## Zielvorschau verkleinern

| Routen auswählen | Mehr Karte |
|---|---|
| ![Vorschau mit Routentasten zum Hamburger Hauptbahnhof](screens/phone-preview.png) | ![Verkleinerte Vorschau mit Lesezeichen und Schließen](screens/phone-collapsed.png) |

Tippe auf den Ortsnamen, um die Tasten auszublenden. Ein weiterer Tipp holt sie zurück. Das Lesezeichen bleibt erreichbar. Mit **×** oder der Zurück-Geste verwirfst du die Vorschau. Die Auswahl allein startet keine Fahrt.

## Fahren mit und ohne Ziel

<img src="screens/phone-free.png" width="32%" alt="Freie Fahrt auf der Willy-Brandt-Straße"> <img src="screens/phone-red.png" width="32%" alt="Rote Ampel mit geschätzten 24 Sekunden bis Grün"> <img src="screens/phone-uncertain.png" width="32%" alt="Unsichere Einschätzung mit Durchschnitt einschließlich Halt">

**Ohne Ziel** bleibt die Suche auf der Karte. Das runde Feld links unten zeigt dein gemessenes Tempo. Ein rot umrandetes Schild zeigt bei ausreichendem Platz das bekannte [Tempolimit](planner.md#tempolimits). Das Ampelfeld darunter bezieht sich auf die nächste erkannte Zufahrt.

**Mit Route** steht die nächste Anweisung oben. Unten siehst du die verbleibende Strecke und die geschätzte Ankunft. Tippe auf die Reststrecke oder die Lupe, um ein anderes Ziel zu suchen. Das Lesezeichen speichert den Ort, **×** beendet die Route. Im [Menü **⋮**](screens/phone-options.png) siehst du das aktuelle Ziel und bei einer lokal berechneten Route den Zusatz **Offline**. Dort kannst du auch [Routen vergleichen und Stopps ändern](planner.md#unterwegs).

**Routenübersicht** zeigt auf der Standardkarte wahlweise den ganzen Weg oder den verbleibenden Abschnitt. **Zurück zur Navigation** stellt die bisherige Fahransicht wieder her. Beim [Zoomen mit zwei Fingern](navigation.md#zoom-und-routenübersicht) folgt die Karte weiter deiner Position, beim Verschieben bleibt der Ausschnitt stehen.

**Kartendaten** erscheinen beim Laden der Standardkarte für fünf Sekunden. Auf der Route öffnet **⋮ → Kartendaten** die Quellen und Lizenzen. Ohne Route findest du sie unter **Fahrt & Daten → Standort & Dienste**. Die [Hinweise von OpenStreetMap](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines#Interactive_maps) beschreiben das Ausblenden der Quellenzeile.

<img src="screens/phone-landscape.png" width="92%" alt="Querformat mit Karte links, Abbiegehinweis, Ampeldaten und Routentasten rechts">

## Start und Zielwahl

<img src="screens/phone-start.png" width="32%" alt="Start mit Standortfreigabe und Hamburg-Beispiel"> <img src="screens/phone-search.png" width="32%" alt="Zielsuche mit Vorschlägen während der Eingabe"> <img src="screens/phone-preview.png" width="32%" alt="Zielvorschau mit Routenvergleich und Übergabe an Google Maps">

* **Standort verwenden** öffnet die freie Fahrt. Zum Kennenlernen kannst du **Hamburg ausprobieren** wählen. Dabei ist die Position simuliert. Über **Zum GPS** wechselst du zurück. Das Beispiel kann echte Online-Anfragen auslösen.
* **Ziel suchen** bietet neben **Zuhause** und **Arbeit** die feste Markierung in der Kartenmitte, die vollständigen Listen und zwei Gruppen mit je bis zu drei Vorschlägen. Gespeicherte Orte werden nach zeitlich gewichteter Nutzung sortiert. Die letzten Ziele ergänzen die Vorschläge ohne Wiederholung. Lokale Treffer erscheinen sofort. Ab zwei Zeichen kann PrioCar nach einer kurzen Pause [Online-Vorschläge von Photon](navigation.md#vorschläge-beim-tippen) ergänzen. Das Info-Symbol öffnet **Suche & Datenschutz**. Die Anleitung zum Teilen eines Orts steht unter **Dokumentation → Suche & Verlauf**. Auf der Hauptkarte kannst du einen Punkt auch durch langes Drücken auswählen.
* Für [mehrere Ziele](planner.md) tippe neben der Suche auf **Route planen** oder in der Vorschau auf **Stopp hinzufügen**. Unten bleiben **Route ansehen** und **Starten** erreichbar, auch wenn du durch eine lange Liste scrollst. Die Vorschau zeigt Start und Ziel zum Bearbeiten und darunter die Route auf der Karte.
* In der Vorschau kannst du den Ort speichern, auf der Standardkarte [Routen vergleichen](planner.md#routen-vergleichen) oder direkt starten. Die Zurück-Geste schließt die Vorschau. Die im Beispiel angezeigte Schaltfläche **Beispielroute starten** heißt mit GPS **Route starten**. Mit **Abfahrt prüfen** vergleichst du die Zeiten für drei Abfahrten.
* **In Google Maps starten** öffnet die separate Maps-App. Wenn du dabei die Fahrtanzeige nutzen möchtest, tippe vor dem Start auf den Pfeil neben der Schaltfläche und aktiviere [Fahrtanzeige vor Maps starten](commute.md#fahrtanzeige-vor-maps-starten). Diese Option erscheint bei ausgeschaltetem Beispiel und inaktiver Fahrtanzeige. Die Auswahl gilt für dieses Ziel. GPS bleibt während der Fahrtanzeige aktiv.

## Einstellungen und Rückblick

<img src="screens/phone-settings.png" width="32%" alt="Navigation und Ampeln in den Einstellungen"> <img src="screens/phone-report.png" width="32%" alt="Fahrtrückblick vor der ersten echten Fahrt"> <img src="screens/phone-learning.png" width="32%" alt="Lokales Lernen mit vier simulierten Halten am Kleinen Burstah">

Öffne **Fahrt & Daten** über das Reglersymbol in der Suche oder während einer Standardroute über **⋮**.

| Abschnitt | Funktionen |
|---|---|
| Oben auf der Seite | [Android Auto und Handy-Benachrichtigung](android-auto.md), [Verkehr & Routes API](navigation.md#verkehr-und-routes-api-einrichten), [Routenoptionen](route-options.md), [Kurzbefehle](commute.md), [Fahrzeug](vehicles.md) und [Offlinekarten](offline.md) |
| Ampeln | Live-Ampeln, Ton bei Grün, Obergrenze der Temposchätzung und [Abdeckung](signals.md) |
| Kameras | [Standorte vor der Fahrt ansehen](#feste-blitzer-auf-der-karte), [Anzeige und Datenquelle](../README.md#kameras) |
| Grafik & GPS | [Leistungsmodus](#grafik-und-gps), [3D-Gebäude, Kartenansicht und Verkehrslage](map-layers.md) sowie [Tempolimits](planner.md#tempolimits) |
| Auswertung | [Fahrtrückblick, lokales Lernen und Datensicherung](reports.md) |
| Hilfe & Datenschutz | Dokumentation mit Suche, Beispiel, Bedienung der Karte, Standort, Datenquellen und Lizenzen |

### Grafik und GPS

Unter **Kartenansicht** wählst du **Standard**, **Satellit** oder **Gelände**. Die Schalter für **3D-Gebäude** und **Verkehrslage** sind getrennt. Die [Übersicht der Kartenansichten](map-layers.md) erklärt die Dachfarben in Hamburg, das Höhenprofil und die Verkehrsfarben.

**Tempolimits** zeigt das bekannte Straßenlimit in km/h. Deaktiviere die Option, um den Online-Abruf gerundeter Kartenpunkte zu stoppen. Dein [gemessenes Tempo](vehicle-inputs.md#tempoquelle) und das [Straßenlimit](planner.md#tempolimits) haben unterschiedliche Quellen.

Unter **Fahrt & Daten → Grafik & GPS** ist der **Leistungsmodus** anfangs eingeschaltet. PrioCar fordert alle 250 ms eine GPS-Messung an und nutzt für die [3D-Ansicht](vehicles.md#nahansicht-auf-handy-und-android-radio) die Bildrate des Displays. Wie viele Messungen und Bilder tatsächlich ankommen, hängt vom Gerät ab.

Auf einem langsameren Radio kannst du den Schalter ausschalten. Dann fragt PrioCar GPS alle 500 ms an und reduziert Bildrate und Auflösung bei der Fahrzeugdarstellung. Routenberechnung und [Live-Ampeln](forecast.md#wann-sieht-priocar-einen-wechsel) arbeiten in beiden Modi nach denselben Regeln.

### Feste Blitzer auf der Karte

Tippe auf der Hauptkarte auf das Ebenensymbol und schalte **Blitzer** im Stand ein. Der Ausschnitt lässt sich ohne Route und ohne Standortfreigabe frei verschieben. Die Uhr unter **Kartenebenen** zeigt die Quellen und die Anzahl der Positionen. Halte ein Symbol gedrückt, um seinen Namen zu lesen. Die übrigen Kartenebenen und ein gesetztes Ziel bleiben beim Umschalten erhalten. Auch in großen Übersichten bleibt jeder bekannte Punkt erhalten. Die roten Dreiecke auf Straßenniveau und die Punkte in der Übersicht liegen über der Route. Straßen- und Ortsnamen bleiben davor lesbar. Eine Zahl im Dreieck zählt die dicht beieinanderliegenden Positionen. Zoome hinein, um sie getrennt zu sehen.

Mit dem persönlichen Datenmodul ergänzt die Karte OpenStreetMap um die festen Standorte von Blitzer.de. Identische Koordinaten zählen einmal. Verschiedene Quellen können dieselbe Anlage um einige Meter versetzt melden. Bei gewähltem Direktabruf kommen mobile Meldungen dazu, solange der letzte erfolgreiche Abruf weniger als zehn Minuten zurückliegt. Verschieben und Zoomen lösen keinen Abruf aus. Unter **Fahrt & Daten → Kameras** kannst du die Warnquelle wechseln. Der Schalter im Ebenenmenü steuert Anzeige und Warnungen gemeinsam.

<p><a href="screens/camera-browser.png"><img src="screens/camera-browser.png" width="245" alt="Eingeblendete Blitzer auf der Hauptkarte im Hamburger Zentrum am Tag"></a> <a href="screens/camera-browser-night.png"><img src="screens/camera-browser-night.png" width="245" alt="Derselbe Ausschnitt bei Nacht mit geöffnetem Ebenenmenü und der Zahl der Standorte"></a></p>

PrioCar Lite 2.33.1 im Android-16-Emulator am 26. Dezember 2026 ohne Standortfreigabe. Diese Beispiele zeigen den öffentlichen Build mit den festen Positionen aus OpenStreetMap. Kartendaten und feste Standorte © [OpenStreetMap-Mitwirkende](https://www.openstreetmap.org/copyright).

| Amsinckstraße am Tag | Amsinckstraße bei Nacht |
|---|---|
| ![Fester Blitzer 44 Meter entfernt](screens/camera-day.png) | ![Dieselbe Kamera bei Nacht](screens/camera-night.png) |

[Blitzer und Ampel in der Winsener Straße](screens/camera-signals.png) · [Blitzer an der Otto-Braun-Straße in Berlin](screens/camera-berlin.png)

Alle vier Aufnahmen zeigen PrioCar 2.27.0 mit simulierten Standorten und der Offline-Karte. In der Winsener Straße liegt der Blitzer 49 Meter voraus, die Ampel 131 Meter.

<img src="screens/camera-consent.png" width="32%" alt="Hinweise und Bestätigung der Offline-Karte"> <img src="screens/camera-settings.png" width="32%" alt="Blitzer auf der Karte mit aktivierter Offline-Quelle">

Der Bestätigungsdialog stammt aus Version 2.12.1. Die Einstellungen rechts zeigen Version 2.22.1. Ab 2.22.1 ist bei der ersten Einrichtung **Blitzer auf der Karte** mit der mitgelieferten Offline-Quelle eingeschaltet. Eine vorhandene Auswahl bleibt erhalten, auch wenn du die Anzeige ausgeschaltet hast. In der [persönlichen Version](../README.md#kameras) kannst du über **Datenquelle wechseln** den direkten Abruf wählen. **In Deutschland vor der Fahrt ausschalten.**

Ein gemeldeter Standort der Gegenrichtung bleibt auf der Karte sichtbar. Bei eindeutig entgegengesetzter Überwachungsrichtung fällt er als nächste Warnung weg. Ohne Richtungsangabe ist diese Unterscheidung nicht möglich. Android kann fehlende Straßennamen anhand der Kameraposition online ermitteln.

### Rückblick

Im [Fahrtrückblick](reports.md) führt jede gespeicherte Fahrt zu ihrer eigenen Statistik. Die lokale Speicherung ist anfangs eingeschaltet. Du kannst sie ausschalten und den Verlauf ganz oder einzeln löschen. Das [lokale Lernen](reports.md#lernen-an-kreuzungen) ist unabhängig davon ebenfalls anfangs eingeschaltet. Du kannst die Lernwerte [sichern und importieren](reports.md#lerndaten-sichern-und-übertragen). Die Sicherung enthält keine Fahrten.

Die Ampelanzeige stammt aus Version 2.22.0. Suche, Zielvorschau und Einstellungen zeigen Version 2.22.1 im Android-16-Emulator. Die Ansicht für lokales Lernen aus 2.23.0 zeigt simulierte Messungen. Ältere Menüansichten zeigen Version 2.13.0. Die Position und das Ziel in Hamburg sind Beispiele. Die Standardkarte läuft ohne Google-Schlüssel. Die App hat die Route und die Ampeldaten online abgefragt. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## Zielvorschau im Vergleich

| 2.8.0 | 2.9.0 | 2.10.0 |
|---|---|---|
| ![Vorschau mit ausgeschalteten Routentasten](screens/phone-saved-28.png) | ![Direkte Übergabe an Maps](screens/phone-saved-29.png) | ![Einklappbare Zielvorschau im hellen Design](screens/phone-saved-210.png) |

Alle drei Bilder zeigen den als **Arbeit** gespeicherten Hamburger Hauptbahnhof ohne Standortfreigabe. Der Ort blieb bei beiden Updates erhalten. Seit Version 2.9.0 kannst du den Standort aktivieren oder das Ziel sofort an Google Maps übergeben. Sobald deine Position feststeht, erscheinen auch die verfügbaren Routenoptionen.
