# Karte und Navigation in PrioCar

PrioCar zeigt deine Position auf der eigenen Karte mit einem Pfeil oder [3D-Fahrzeug](vehicles.md). Auch wenn Google Maps Verkehrsschätzungen liefert, bleiben Karte, Ampelhinweise und Abbiegeanweisungen in PrioCar.

Die [Fahransicht](design.md) zeigt den nächsten Abzweig, Reststrecke und Ankunft. Die Ampelprognose bleibt in einer kompakten Zeile. Das Ziel steht im Menü **⋮**.

Über **Ziel suchen** öffnest du **Ziel wählen** mit [gespeicherten Orten, häufigen und letzten Zielen](../README.md#ziele-speichern-und-wiederfinden). Hast du schon ein Ziel ausgewählt, heißt die Taste **Anderes Ziel**. Die [rote Zielmarke](design.md#kartenmarkierungen) zeigt mit ihrer Spitze auf den ausgewählten Ort. Tippe in der Vorschau auf den Ortsnamen, um die Tasten zu verbergen oder wieder einzublenden. Die lokale Suche und das Speichern funktionieren ohne Google-Schlüssel. Dein selbst gewählter Name bleibt bei der Routenanfrage in PrioCar.

Für [mehrere Ziele](planner.md) wähle **Route planen** neben der Suche oder **Stopp hinzufügen** in der Zielvorschau. Mit aktivem Standort kannst du direkt im Planer **Starten** wählen. Wenn du die Strecke zuerst prüfen möchtest, wähle **Route ansehen**. Tippe auf die Start- und Zielzeilen oben auf der Karte, um den Plan zu bearbeiten. Während der Navigation öffnet **⋮** die Liste der Routenoptionen. Dort kannst du die ausstehenden Stopps bearbeiten oder den nächsten überspringen.

**Fahrt & Daten** öffnest du über das Reglersymbol rechts in der Suchleiste. Auf einer laufenden Standardroute wählst du **⋮ → Fahrt & Daten**. Unter **Hilfe & Datenschutz** findest du die Bedienhinweise in **Karte & Navigation** und die Datenquellen in **Standort & Dienste**.

| Auswahl | Karte und Routenführung | Eigener Schlüssel |
|---|---|---|
| **Route starten** | OpenFreeMap mit OSRM oder Valhalla online oder [BRouter offline](offline.md) | Keiner |
| **Verkehr & Routes API** | Prognosen und Verkehrsabschnitte für die PrioCar-Route | Eigener Schlüssel für die Google Maps Routes API |
| **In Google Maps starten** | Ziel in der separaten Google-Maps-App oder im Browser öffnen | Keiner |

## Vorschläge beim Tippen

PrioCar durchsucht zuerst deine gespeicherten, häufigen und letzten Ziele. Ab zwei Zeichen ergänzt die App auf dem Handy und in [PrioCar Navi](android-auto.md) nach 280 ms Tipppause weitere Treffer. Online erhält Photon den eingegebenen Suchtext und, falls verfügbar, die auf eine Nachkommastelle gerundeten Koordinaten deines Standorts. Auch ein noch unvollständiger Straßenname kann dabei übertragen werden.

Die [Sortierung](../lib/drive/place_rank.dart) berücksichtigt auf dem Gerät die Entfernung, Hausnummern und Schreibweisen wie „Hbf“ und „Hauptbahnhof“. Mit [Nur offline suchen und routen](offline.md#offline-fahren) stammen die zusätzlichen Vorschläge aus deinen heruntergeladenen Karten.

Erkannte Koordinaten und Maps-Links lösen beim Tippen keine Online-Vorschläge aus. Tippe auf dem Handy dafür auf **Suchen**. Zum Auflösen eines Maps-Kurzlinks stellt PrioCar eine Verbindung zu Google her.

## Verkehr und Routes API einrichten

Die Google Maps Routes API v2 liefert auf Wunsch zusätzlich Fahrzeiten und Verkehrsdaten. Die frühere eingebettete Google-Navigation entfällt. Für die eigene Karte und **In Google Maps starten** brauchst du keinen Schlüssel.

Die Kombination mit MapLibre ist für Projekte mit passenden [EWR-Bedingungen für die Routes API](https://developers.google.com/maps/comms/eea/routes) ausgelegt. Prüfe vor dem Aktivieren die Bedingungen deines Abrechnungskontos. Abbiegehinweise und Straßennamen stammen aus der PrioCar-Route.

1. Öffne im Stand **Fahrt & Daten → Verkehr & Routes API → Routes API einrichten**. Im Android-Dialog stehen der Paketname und der SHA-1-Fingerabdruck der installierten App.
2. Prüfe [Abrechnung und Kontingente](https://developers.google.com/maps/documentation/routes/usage-and-billing). Aktiviere im eigenen Google-Cloud-Projekt die [Routes API](https://developers.google.com/maps/documentation/routes/get-api-key) und setze Projektkontingente. Der Maps Demo Key unterstützt laut Google nur `computeRoutes`, keine Routenmatrix.
3. Verwende einen eigenen Schlüssel für diese App. [Beschränke den Schlüssel](https://developers.google.com/maps/api-security-best-practices#secure-direct-mobile) auf die Routes API und die angezeigte Android-App mit ihrer installierten Signatur. Prüfe, dass andere Apps abgewiesen werden. Zugangsdaten gehören weder in den Quelltext noch in einen Chat.
4. Füge den Schlüssel in den geschützten Android-Dialog ein. Mit der Bestätigung und **Aktivieren** erlaubst du automatische, eventuell kostenpflichtige Anfragen, auch während einer Fahrt mit Android Auto. Android speichert den Schlüssel verschlüsselt auf dem Gerät.
5. Über **Schlüssel ersetzen** wechselst du den Schlüssel. **Routes-Schlüssel löschen** beendet automatische Google-Anfragen auf diesem Gerät. Den Schlüssel selbst kannst du in Google Cloud sperren.

Der frühere lokale Speicherplatz für den Einzelabruf (v1) bleibt auf eine bestätigte Abfrage bei den [Angaben zur gestarteten Route](reports.md#google-fahrzeit-mit-verkehr) beschränkt. Erst die neue Einrichtung speichert die Freigabe für automatische Abfragen (v2) und ersetzt den bisherigen Schlüssel. Eine Freigabe für das alte Navigation SDK aktiviert diese Funktion ebenfalls nicht.

### Verbrauch und Kosten

Der lokale Zähler startet bei **96 Einheiten täglich**. Unter **Tageslimit** stehen 20, 50, 96, 250, 500 oder 1.000 zur Wahl. Gezählt wird bis Mitternacht in der Zeitzone des Geräts. Eine Routenanfrage zählt einmal. Bei einer Matrix von einem Start zu sechs Parkplätzen zählen sechs Ziele. Mehrere Abfahrten, Streckenprüfungen und Aktualisierungen kosten weitere Einheiten. Auch fehlgeschlagene Versuche können im Zähler stehen. Die [Abrechnung bei Google](https://developers.google.com/maps/documentation/routes/usage-and-billing) hängt von den angefragten Funktionen ab. Der Gerätezähler gibt keinen Eurobetrag an.

Bei aktivierter Funktion gehen die Koordinaten des gewählten Starts oder des genauen Standorts, das Ziel und gegebenenfalls Zwischenpunkte an Google. Für Vergleiche können auch weitere Punkte der gewählten Strecke, alternative Ziele, Abfahrtszeiten, Fahrtrichtung, Vermeidungswünsche, Antriebsart und Mautpassart übertragen werden. Die Daten für die Streckenanzeige bleiben im Arbeitsspeicher. Einzelheiten zu [Vergleichsfahrten und Verlauf](reports.md#zeitvergleiche-und-datenschutz) findest du im Fahrtrückblick.

### Verkehr für die gewählte Route

PrioCar vergleicht den Straßenverlauf mit der eigenen Route. Zwei Wege ähnlicher Länge können über verschiedene Elbquerungen oder auf parallelen Straßen verlaufen. Nur bei passendem Verlauf übernimmt PrioCar die Verkehrsschätzung für die Navigation. In der [Abfahrtsplanung](planner.md#abfahrt-planen) beziehen sich die prognostizierten Zeiten auf die jeweils berechnete Fahrt. Der beim Start gewählte Weg kann davon abweichen.

Fehlen passende Google-Daten, ist das Tageslimit erreicht oder fehlt der Schlüssel, kann PrioCar die [offenen Verkehrsdaten](map-layers.md#verkehr-auf-der-route) für örtlich passende Abschnitte verwenden. Ohne aktuelle Meldungen bleiben die Streckenzeit und gegebenenfalls eigene Vergleichsfahrten. Eine ausgefallene Verkehrsabfrage löscht weder Ziel noch Stopps.

## Standardkarte ohne API-Schlüssel

Unter **Fahrt & Daten → Grafik & GPS** wählst du die [Straßenkarte, Satellitenbilder oder Gelände](map-layers.md). In der Routenvorschau schaltet das Ampelsymbol die [Verkehrsfarben](map-layers.md#verkehrslage) ein und aus. Für Hamburg und Teile des Umlands, Köln, Bordeaux, Nantes und Barcelona gibt es städtische Daten ohne Schlüssel. Die Schätzung für die gewählte Strecke hat einen eigenen Schalter unter **Verkehr & Routes API → Offene Verkehrsdaten**.

Für weitere Regionen kannst du unter **Fahrt & Daten → Grafik & GPS → Verkehrsdaten** einen eigenen [TomTom-Schlüssel](map-layers.md#international-mit-tomtom) speichern. Dann liefert TomTom die Verkehrsfarben auf der Standardkarte und in Android Auto. Es können Kosten entstehen. Der Schlüssel lässt sich dort wieder entfernen, um zu den städtischen Daten zurückzukehren.

Öffne mit aktueller Position [Routen vergleichen](planner.md#routen-vergleichen) in der Zielvorschau oder während der Navigation unter **⋮**. Tippe zur Auswahl auf eine graue Linie oder eine Fahrzeit. Die Starttaste übernimmt den Weg.

Auch die [Kurzbefehle für Zuhause und Arbeit](commute.md) funktionieren ohne Schlüssel. Für den [Vergleich im Fahrtrückblick](reports.md#google-fahrzeit-mit-verkehr) kannst du direkt nach dem Routenstart im Stand über **⋮ → Angaben bei Abfahrt** eine Dauer in Minuten eingeben.

<img src="screens/nav-drive.png" width="32%" alt="Die Karte folgt der Fahrtrichtung zur nächsten Abbiegung"> <img src="screens/nav-north.png" width="32%" alt="Dieselbe Route in der Nordansicht"> <img src="screens/nav-goal.png" width="32%" alt="Ausgewähltes Ziel mit zwei Startmöglichkeiten">

Die Bilder der Standardkarte zeigen PrioCar 2.3.0 vom 21. Dezember 2026 im Android-16-Emulator. Die Position an der Willy-Brandt-Straße ist simuliert. Die Hamburger Ampelmeldungen wurden live abgerufen. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## In PrioCar bleiben

1. **Standort verwenden** antippen und die genaue Position erlauben. Die freie Fahrt braucht kein Ziel. Solange die Fahrtrichtung unbekannt ist, bleibt dein Standort in der Mitte. Zum Ausprobieren im Stand gibt es unter **Fahrt & Daten** in der Gruppe **Hilfe & Datenschutz** die Option **Hamburg ausprobieren**. Das Beispiel beendet eine laufende Route und die Fahrtanzeige.
2. Die Navigation auf dem Handy beginnt in 3D. Sobald eine Fahrtrichtung vorliegt, dreht die 3D-Karte die Straße nach vorn. Die Position bleibt im unteren Teil der Karte. Beim Anhalten bleibt die zuletzt bekannte Blickrichtung erhalten. Bei einer Route kann sich die Karte schon vor dem Losfahren nach dem ersten Streckenabschnitt ausrichten.
3. **2D** zeigt die Karte von oben. Beim Folgen ist Norden oben. Beim Erkunden bleiben Ausschnitt und Drehung erhalten. **3D** stellt den letzten Blickwinkel wieder her, beim ersten Mal 50 Grad, auch [im Stand ohne Route](#karte-im-stand). Mit zwei Fingern kannst du [die Karte neigen und den Maßstab ändern](#zoom-und-routenübersicht).
4. Unter **Ziel suchen** einen Ort eingeben oder **Ort auf der Karte auswählen** antippen. Bewege die Karte unter der Markierung, zoome bei Bedarf und tippe auf **Punkt übernehmen**. Du kannst auch in Google Maps **Teilen → PrioCar** wählen oder auf der Hauptkarte länger drücken. **Route starten** zeigt in PrioCar die verbleibende Strecke in Blau und oben die nächste Abbiegung. Im Hamburg-Beispiel heißt die Taste **Beispielroute starten**. Bei einer Abweichung kannst du **Neu berechnen** wählen.
5. Zum Ändern des Ziels tippe auf die Reststrecke oder die Lupe. Über das Lesezeichen speicherst du das Ziel. Mit **×** beendest du die Route.

<img src="screens/nav-wide.png" width="88%" alt="Geteilte Fahransicht im Querformat">

Die Querformat-Aufnahme zeigt die frühere Bedienleiste aus Version 2.3.0.

## Karte im Stand

<img src="screens/map-flat.png" width="36%" alt="2D-Ansicht mit zentriertem Golf auf der Willy-Brandt-Straße, rechts die Taste 3D"> <img src="screens/map-tilt.png" width="36%" alt="Gleicher Standort in der geneigten 3D-Ansicht mit Blick bis zum Neuen Wall, rechts die Taste 2D">

Die Taste am rechten Rand zeigt die Ansicht, zu der du wechseln kannst. Ein Tipp auf **3D** neigt die Karte. Ohne bekannte Fahrtrichtung blickst du nach Norden. Über die Taste mit dem Rundpfeil öffnest du die [Nahansicht eines gewählten Fahrzeugs](vehicles.md#nahansicht-auf-handy-und-android-radio).

Die Standardkarte setzt Straßennamen direkt auf die in den Kartendaten hinterlegte Linie. Bei getrennten Fahrbahnen kann diese Linie zwischen den Fahrspuren liegen.

Beide Aufnahmen zeigen PrioCar 2.21.1 mit simuliertem Standort in Hamburg bei 0 km/h und ohne Route. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## Zoom und Routenübersicht

Wählst du einen Ort aus der Suche, über einen geteilten Link oder durch langes Drücken, fährt die Karte zum Ziel. Bei weit entfernten Orten siehst du kurz einen größeren Ausschnitt. Wählst du sofort einen anderen Ort, geht die Bewegung an der gerade sichtbaren Stelle weiter. Zum Unterbrechen kannst du die Karte mit dem Finger festhalten und verschieben.

Über das Fadenkreuz kehrst du zu deinem Standort zurück. Während sich die Karte bewegt, bleibt dein Fahrzeug an seiner geografischen Position. Die Kamera übernimmt auch die Fahrtrichtung und Neigung. Bei ausgeschalteten Android-Animationen wechselt die Ansicht direkt.

**Neigen** geht in der Fahransicht mit und ohne Route. Lege zwei Finger auf die Karte. Sie dürfen unterschiedlich hoch liegen. Wische parallel nach oben, um den Blick bis auf 60 Grad zu neigen. Wische nach unten bis zur Draufsicht für **2D**. Der Winkel bleibt beim Weiterfahren erhalten. In der Fahrzeugnahansicht steuerst du weiter die Kamera um das Modell. Bei Android Auto hängt die Gestensteuerung vom Fahrzeugdisplay ab. PrioCar erhält dort Verschiebe- und Zoomgesten, aber keine einzelnen Fingerpositionen.

Auf dem Handy und auf einem Android-Radio mit direkt installierter App folgt die Karte beim Zoomen weiter deiner Position. Ziehe zwei Finger auseinander oder zusammen. Der gewählte Maßstab bleibt erhalten, bis du **Zentrieren** antippst. Dann zoomt PrioCar wieder automatisch vor Abzweigungen näher heran und zeigt bei höherem Tempo mehr Strecke. Verschiebst oder drehst du die Karte, bleibt der Ausschnitt stehen. Die rot-graue Kompassnadel zeigt nach Norden. Tippe auf die Nadel, um deinen Ausschnitt nach Norden auszurichten. **Zentrieren** holt das Fahrzeug zurück.

Beim Hineinzoomen wächst das [3D-Fahrzeug](vehicles.md#größe-auf-der-karte) mit der dargestellten Straße. Seine Proportionen bleiben erhalten. Das gilt auch in PrioCar Navi auf Android Auto. Der Navigationspfeil behält seine Größe.

<img src="screens/vehicle-zoom.png" width="31%" alt="Der Golf auf der vergrößerten Willy-Brandt-Straße in der Fahransicht.">

Kartenansicht von PrioCar 2.21.0 mit simuliertem Standort in Hamburg. Die Breite einer Fahrspur ist eine Annäherung anhand des Kartenstils. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

Im Nahbereich kannst du zoomen, bis nur noch ein Teil des Autos sichtbar ist. Auf einer Route folgt die Modellmitte bei passender Fahrtrichtung und kleinem Abstand dem nächstgelegenen Punkt des noch zu fahrenden Weges. Bei freier Fahrt vergleicht PrioCar die Position mit sichtbaren Straßen und prüft, wie sicher der Wechsel von einer Straße zur nächsten ist. Dabei berücksichtigt die App die horizontale GPS-Genauigkeit, Richtung, Geschwindigkeit, Einbahnstraßen und getrennte Ebenen. Bleibt die Zuordnung unklar, zeigt sie die gemessene Position. Die Korrektur betrifft nur die Kartenansicht. Sie ändert weder die Koordinaten für die Routenberechnung noch die Warnungen.

Auf einer laufenden Standardroute stehen der Kompass und die Tasten für die Routenansicht untereinander. **Gesamte Route** zeigt den Weg vom Start bis zum Ziel einschließlich des gefahrenen Abschnitts. **Restliche Route** passt den Ausschnitt an den noch offenen Weg an. Beide Ansichten zeigen Norden oben und bei aktiver Kameraquelle [Standorte entlang der Strecke](planner.md#kameras-entlang-der-route). Mit **Zurück zur Navigation** kehrst du zum vorherigen Maßstab zurück.

<img src="screens/route-overview.png" width="31%" alt="Routenmenü auf der Fahransicht."> <img src="screens/route-full.png" width="31%" alt="Die gesamte Strecke ab der Neustadt, der Ferrari steht auf der Willy-Brandt-Straße."> <img src="screens/route-remaining.png" width="31%" alt="Die Reststrecke ab der aktuellen Position.">

PrioCar 2.21.0 mit simuliertem Standort in Hamburg und einer Route von OSRM. Links die Auswahl, in der Mitte die gesamte Strecke von 3,8 km und rechts die restlichen 2,7 km bis zum Berliner Tor.

[PrioCar Navi in Android Auto](android-auto.md#karte-in-android-auto-bedienen) hat eine eigene Kartentaste.

Die Blickrichtung ist eine Anzeigehilfe. Sie ändert weder die GPS-Messung noch die Erkennung von Ampeln und Kameras. Die [Hinweise zu Ampeldaten](signals.md) gelten weiterhin.

## In Google Maps fahren

**In Google Maps starten** öffnet die Navigation zum gewählten Ziel. Während einer Route ist der Befehl unter **⋮** zu finden. Die Koordinaten von Ziel und verbleibenden Zwischenstopps sowie die gewählten Vermeidungswünsche gehen über eine [Maps-URL](https://developers.google.com/maps/documentation/urls/get-started) an Google. Für diese Übergabe brauchst du keinen Schlüssel. Google Maps verwendet den eigenen aktuellen Standort und berechnet die Strecke selbst. Prüfe dort, welche Zwischenstopps übernommen wurden. Je nach Standortfreigabe erscheint zuerst die Streckenvorschau. Ohne installierte Maps-App kann sich die Webseite öffnen.

Die Google-Maps-App zeigt ihre eigene Bedienoberfläche. Ampelhinweise von PrioCar bleiben in PrioCar. Für die separate [Fahrtanzeige](android-auto.md) tippe in der Zielvorschau auf den Pfeil neben **In Google Maps starten** und aktiviere [Fahrtanzeige vor Maps starten](commute.md#fahrtanzeige-vor-maps-starten). Der Pfeil erscheint außerhalb des Hamburg-Beispiels, solange die Fahrtanzeige noch aus ist. Die Auswahl eines neuen Ziels in Google Maps wird erst nach dem Teilen an PrioCar übergeben.

## Kartendaten und Android-Build

Für die Standardkarte verwendet PrioCar [MapLibre Native](https://maplibre.org/) und Vektordaten von [OpenFreeMap](https://openfreemap.org/quick_start/) auf Grundlage von OpenStreetMap. Das Hamburg-Beispiel läuft immer in diesem Modus. Online entscheidet die Auswahl unter [Routenoptionen](route-options.md), ob OSRM oder Valhalla die Strecke berechnet. Ohne Internet nutzt sie [heruntergeladene Karten](offline.md) und BRouter. Im Modus **Nur offline suchen und routen** pausieren die automatischen Routes-Anfragen. [Daten und Datenschutz](../README.md#daten-und-datenschutz)
