# Karte und Navigation in PrioCar

Du kannst die Position auf der Standardkarte und der Google-Kartenvorschau mit einem [3D-Fahrzeug](vehicles.md) markieren. Bei aktiver Google-Routenführung verwendet Google sein eigenes Positionssymbol.

Die [Fahransicht](design.md) zeigt den nächsten Abzweig, Reststrecke und Ankunft. Die Ampelprognose bleibt in einer kompakten Zeile. Das Ziel steht im Menü **⋮**.

Über **Ziel suchen** öffnest du **Ziel wählen** mit [gespeicherten Orten, häufigen und letzten Zielen](../README.md#ziele-speichern-und-wiederfinden). Hast du schon ein Ziel ausgewählt, heißt die Taste **Anderes Ziel**. Die [rote Zielmarke](design.md#kartenmarkierungen) zeigt mit ihrer Spitze auf den ausgewählten Ort. Tippe in der Vorschau auf den Ortsnamen, um die Tasten zu verbergen oder wieder einzublenden. Die lokale Suche und das Speichern funktionieren ohne Google-Schlüssel. Wenn die integrierte Google-Navigation aktiv ist, verwendet PrioCar für den Wegpunkt die ursprüngliche Ortsbezeichnung. Dein selbst gewählter Name bleibt in PrioCar.

Für [mehrere Ziele](planner.md) wähle **Route planen** neben der Suche oder **Stopp hinzufügen** in der Zielvorschau. Während der Navigation öffnet **⋮** die Liste der Routenoptionen. Dort kannst du die ausstehenden Stopps bearbeiten oder den nächsten überspringen.

**Fahrt & Daten** öffnest du über das Reglersymbol rechts in der Suchleiste. Auf einer laufenden Standardroute wählst du **⋮ → Fahrt & Daten**. Unter **Hilfe & Datenschutz** findest du die Bedienhinweise in **Karte & Navigation** und die Datenquellen in **Standort & Dienste**.

| Auswahl | Karte und Routenführung | Eigener Schlüssel |
|---|---|---|
| **Route starten** | OpenFreeMap mit OSRM oder Valhalla online oder [BRouter offline](offline.md) | Keiner |
| **Google-Navigation starten** | Google-Karte und Google-Routenführung direkt in PrioCar | Für das Navigation SDK for Android freigeschalteter Schlüssel |
| **In Google Maps starten** | Ziel in der separaten Google-Maps-App oder im Browser öffnen | Keiner |

## Vorschläge beim Tippen

PrioCar durchsucht zuerst deine gespeicherten, häufigen und letzten Ziele. Ab zwei Zeichen ergänzt die App auf dem Handy und in [PrioCar Navi](android-auto.md) nach 280 ms Tipppause weitere Treffer. Online erhält Photon den eingegebenen Suchtext und, falls verfügbar, die auf eine Nachkommastelle gerundeten Koordinaten deines Standorts. Auch ein noch unvollständiger Straßenname kann dabei übertragen werden.

Die [Sortierung](../lib/drive/place_rank.dart) berücksichtigt auf dem Gerät die Entfernung, Hausnummern und Schreibweisen wie „Hbf“ und „Hauptbahnhof“. Mit [Nur offline suchen und routen](offline.md#offline-fahren) stammen die zusätzlichen Vorschläge aus deinen heruntergeladenen Karten.

Erkannte Koordinaten und Maps-Links lösen beim Tippen keine Online-Vorschläge aus. Tippe auf dem Handy dafür auf **Suchen**. Zum Auflösen eines Maps-Kurzlinks stellt PrioCar eine Verbindung zu Google her.

## Google in PrioCar einrichten

Google beschränkt das [Navigation SDK for Android auf kommerzielle Anwendungen](https://developers.google.com/maps/documentation/navigation/android-sdk/policies). Für den privaten Einsatz bleiben die Standardkarte und die Übergabe an Google Maps verfügbar. Für die integrierte Navigation sind ein berechtigtes Projekt mit aktivierter Abrechnung, [Google Play-Dienste](https://developers.google.com/maps/documentation/navigation/android-sdk/setup-overview) und der genaue Standort erforderlich.

<img src="screens/google-settings.png" width="32%" alt="Google Maps in PrioCar in der früheren Einstellungsansicht">

Diese Aufnahme zeigt PrioCar 2.5.0 vom 22. Dezember 2026. Die aktuelle Einrichtung öffnest du unter **Fahrt & Daten → Google Maps in PrioCar**.

1. In einem berechtigten Projekt das **Navigation SDK for Android** [freischalten und einen eigenen Schlüssel anlegen](https://developers.google.com/maps/documentation/navigation/android-sdk/get-api-key). Ein Schlüssel, der ausschließlich das Maps SDK for Android freigibt, reicht für die Navigation nicht aus.
2. Den Schlüssel auf das Navigation SDK und die Android-App beschränken. Paketname und SHA-1 der hier signierten APK stehen unten und in der App unter **Google Maps in PrioCar → Schlüssel in Google Cloud einrichten**. Bei einer eigenen Signatur den eigenen Fingerabdruck verwenden.
3. [Preise und Kontingente](https://developers.google.com/maps/documentation/navigation/android-sdk/usage-and-billing) prüfen. Google kann pro angefragtem Ziel abrechnen, auch wenn keine Route gefunden wird. In Google Cloud lässt sich ein Tageskontingent setzen.
4. Im Stand **Fahrt & Daten → Google Maps in PrioCar** öffnen. Den Schlüssel im verdeckten Feld einfügen und unter **Nutzung und Kosten** die Hinweise prüfen. Die zulässige Nutzung, Datenübermittlung und möglichen Kosten bestätigen und **Prüfen und aktivieren** antippen. Den genauen Standort erlauben und die Bedingungen von Google lesen. Zum Prüfen fordert PrioCar keinen Weg zu einem Ziel an.
5. Das Hamburg-Beispiel ggf. über **Zum GPS** verlassen. Einen Ort suchen, aus Google Maps teilen oder auf der Karte länger drücken. **Google-Navigation starten** sendet die Zielkoordinaten an Google. Die Navigation bleibt in PrioCar.

```text
de.nabil.priocar
A9:ED:38:95:27:98:56:4F:EA:72:97:3F:AC:B2:50:A3:00:A4:94:29
```

Der Schlüssel wird auf dem Gerät mit einem Schlüssel aus dem Android Keystore verschlüsselt und außerhalb des Backup-Verzeichnisses abgelegt. Das Eingabefeld ist verdeckt, die Zwischenablage wird nur auf Anforderung gelesen. Android sperrt Bildschirmaufnahmen auf dieser Seite. Zugangsdaten gehören weder in einen Chat noch ins Repository.

**Deaktivieren und Schlüssel behalten** wechselt zur Standardkarte. **Schlüssel löschen** entfernt den gespeicherten Schlüssel auf dem Gerät. In Google Cloud bleibt er gültig, bis er dort gesperrt wird. Beim ersten Einrichten ist keine Neuinstallation nötig. Wurde der SDK-Schlüssel in diesem Prozess bereits gesetzt, erfordert ein anderer Schlüssel einen Neustart. Dann **Android-App-Infos öffnen**, die App vollständig beenden, neu öffnen und den gespeicherten Schlüssel erneut aktivieren. Google verlangt die [Übergabe vor der Initialisierung](https://developers.google.com/maps/documentation/navigation/android-sdk/reference/com/google/android/libraries/navigation/NavigationApi#setApiKey(java.lang.String)).

## Was während einer Google-Route passiert

Wähle unter **Fahrt & Daten → Grafik & GPS** die [Kartenansicht und Verkehrslage](map-layers.md#google-karte-auf-dem-handy). Während der Google-Route öffnet das Ebenensymbol die Kartenansichten und den Schalter für 3D-Gebäude. Ein Wechsel behält die Strecke bei. Über das Ampelsymbol kannst du **Verkehr anzeigen** oder **Verkehr ausblenden** wählen. Die integrierte Ansicht nutzt Googles Karten und Verkehrsdaten, sofern für das Gebiet verfügbar. Die separate Google-Maps-App hat eigene Einstellungen.

Die [native Google-Navigationsansicht](https://developers.google.com/maps/documentation/navigation/android-sdk/reference/com/google/android/libraries/navigation/NavigationView) übernimmt Karte, Fahrtrichtung, Abbiegehinweise und Ankunftszeit. Die App startet Sprachführung und überlässt Google die Neuberechnung. Die vollständige Google-Maps-App mit Nutzerkonto, gespeicherten Orten und allen Suchfunktionen ist separat verfügbar. Für die Zielsuche verwendet PrioCar je nach Verbindung und Einstellung Photon oder den lokalen Suchindex.

Für eine schnelle Route nutzt PrioCar [Googles Standardbewertung](https://developers.google.com/maps/documentation/navigation/android-sdk/reference/com/google/android/libraries/navigation/RoutingOptions.RoutingStrategy). Google kann die Route bei [geänderter Verkehrslage](https://developers.google.com/maps/documentation/navigation/android-sdk/pricing) anpassen. Eine minimale Fahrzeit ist dabei nicht garantiert. Für eine kurze Route sortiert Google die verfügbaren Wege nach Entfernung. Deine [Vorgaben zu Mautstraßen, Autobahnen und Fähren](https://developers.google.com/maps/documentation/navigation/android-sdk/reference/com/google/android/libraries/navigation/RoutingOptions) gehen beim Start mit derselben Anfrage an Google. Prüfe den vorgeschlagenen Weg, wenn du einen Abschnitt unbedingt vermeiden musst.

Die PrioCar-Hinweise bleiben unter der Navigation sichtbar. Zur Zuordnung von Ampeln und aktivierten Kamerahinweisen verwendet PrioCar den aktuellen Routenverlauf im Arbeitsspeicher. Bei einer Neuberechnung verwirft PrioCar den alten Verlauf. Die App sendet keine zweite Routenanfrage an OSRM oder Valhalla. Eine anfänglich verfügbare Google-Fahrzeit kann im [Fahrtrückblick](reports.md) mit der gemessenen Dauer verglichen werden. Google-Zeiten und der Streckenverlauf bleiben im Arbeitsspeicher. [Lernen an Kreuzungen](reports.md#lernen-an-kreuzungen) kannst du unabhängig davon ausschalten. Google erhält bei aktiver Navigation den Standort und das Ziel. Die Google-Sprachführung kann im Hintergrund weiterlaufen. Mit **×** endet die Navigation. Ein Ort, den du währenddessen aus Google Maps teilst, bleibt bis zum Ende der laufenden Navigation vorgemerkt. Bei mehreren geteilten Zielen merkt sich PrioCar nur das zuletzt aufgelöste Ziel. Der Wechsel löst keine automatische Routenanfrage aus.

Bei abgelehnter Freischaltung bleibt die Standardkarte verfügbar. Wenn eine Google-Route fehlschlägt, bietet PrioCar **Standardroute berechnen** oder **In Google Maps starten** an. Die Online-Berechnung der Standardroute übermittelt Start und Ziel an OSRM oder Valhalla. Bei einer nicht geladenen Google-Karte lässt sich über **Standardkarte verwenden** zum bisherigen Anbieter wechseln.

## Standardkarte ohne API-Schlüssel

Unter **Fahrt & Daten → Grafik & GPS** wählst du die [Straßenkarte, Satellitenbilder oder Gelände](map-layers.md). In der Routenvorschau schaltet das Ampelsymbol die [Verkehrsfarben](map-layers.md#verkehrslage) ein und aus. Für Hamburg und Teile des Umlands, Köln, Bordeaux, Nantes und Barcelona gibt es städtische Daten ohne Schlüssel. Die Berechnung der Standardroute bleibt davon unabhängig.

Für weitere Regionen kannst du unter **Fahrt & Daten → Grafik & GPS → Verkehrsdaten** einen eigenen [TomTom-Schlüssel](map-layers.md#international-mit-tomtom) speichern. Dann liefert TomTom die Verkehrsfarben auf der Standardkarte und in Android Auto. Es können Kosten entstehen. Der Schlüssel lässt sich dort wieder entfernen, um zu den städtischen Daten zurückzukehren.

Öffne mit aktueller Position [Routen vergleichen](planner.md#routen-vergleichen) in der Zielvorschau oder während der Navigation unter **⋮**. Tippe zur Auswahl auf eine graue Linie oder eine Fahrzeit. Die Starttaste übernimmt den Weg.

Auch die [Kurzbefehle für Zuhause und Arbeit](commute.md) funktionieren mit diesem Anbieter. Wenn du eine Google-Fahrzeit als Vergleich wünschst, kannst du sie von Hand eintragen. Den optionalen [Abruf mit Verkehr](reports.md#google-fahrzeit-mit-verkehr) gibt es auf der Standardkarte für direkte Fahrten ohne Zwischen-, Tank- oder Ladestopp. Er benötigt einen separaten Schlüssel.

<img src="screens/nav-drive.png" width="32%" alt="Die Karte folgt der Fahrtrichtung zur nächsten Abbiegung"> <img src="screens/nav-north.png" width="32%" alt="Dieselbe Route in der Nordansicht"> <img src="screens/nav-goal.png" width="32%" alt="Ausgewähltes Ziel mit zwei Startmöglichkeiten">

Die Bilder der Standardkarte zeigen PrioCar 2.3.0 vom 21. Dezember 2026 im Android-16-Emulator. Die Position an der Willy-Brandt-Straße ist simuliert. Die Hamburger Ampelmeldungen wurden live abgerufen. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## In PrioCar bleiben

1. **Standort verwenden** antippen und die genaue Position erlauben. Die freie Fahrt braucht kein Ziel. Solange die Fahrtrichtung unbekannt ist, bleibt dein Standort in der Mitte. Zum Ausprobieren im Stand gibt es unter **Fahrt & Daten** in der Gruppe **Hilfe & Datenschutz** die Option **Hamburg ausprobieren**. Das Beispiel beendet eine laufende Route und die Fahrtanzeige.
2. Die Navigation auf dem Handy beginnt in 3D. Sobald eine Fahrtrichtung vorliegt, dreht die 3D-Karte die Straße nach vorn. Die Position bleibt im unteren Teil der Karte. Beim Anhalten bleibt die zuletzt bekannte Blickrichtung erhalten. Bei einer Route kann sich die Karte schon vor dem Losfahren nach dem ersten Streckenabschnitt ausrichten.
3. **2D** zeigt die Karte von oben. Beim Folgen ist Norden oben. Beim Erkunden bleiben Ausschnitt und Drehung erhalten. **3D** stellt den letzten Blickwinkel wieder her, beim ersten Mal 50 Grad, auch [im Stand ohne Route](#karte-im-stand). Mit zwei Fingern kannst du [die Karte neigen und den Maßstab ändern](#zoom-und-routenübersicht).
4. Zum Navigieren einen Ort suchen, in Google Maps **Teilen → PrioCar** wählen oder einen Punkt auf der Karte länger gedrückt halten. **Route starten** zeigt in PrioCar die verbleibende Strecke in Blau und oben die nächste Abbiegung. Im Hamburg-Beispiel heißt die Taste **Beispielroute starten**. Bei einer Abweichung kannst du **Neu berechnen** wählen.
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

Auf einer laufenden Standardroute gibt es zwei eigene Tasten. **Gesamte Route** zeigt den Weg vom Start bis zum Ziel einschließlich des gefahrenen Abschnitts. **Restliche Route** passt den Ausschnitt an den noch offenen Weg an. Beide Ansichten zeigen Norden oben und bei aktiver Kameraquelle [Standorte entlang der Strecke](planner.md#kameras-entlang-der-route). Mit **Zurück zur Navigation** kehrst du zum vorherigen Maßstab zurück.

<img src="screens/route-overview.png" width="31%" alt="Routenmenü auf der Fahransicht."> <img src="screens/route-full.png" width="31%" alt="Die gesamte Strecke ab der Neustadt, der Ferrari steht auf der Willy-Brandt-Straße."> <img src="screens/route-remaining.png" width="31%" alt="Die Reststrecke ab der aktuellen Position.">

PrioCar 2.21.0 mit simuliertem Standort in Hamburg und einer Route von OSRM. Links die Auswahl, in der Mitte die gesamte Strecke von 3,8 km und rechts die restlichen 2,7 km bis zum Berliner Tor.

[PrioCar Navi in Android Auto](android-auto.md#karte-in-android-auto-bedienen) hat eine eigene Kartentaste. Bei der integrierten Google-Routenführung steuert Google die Karte.

Die Blickrichtung ist eine Anzeigehilfe. Sie ändert weder die GPS-Messung noch die Erkennung von Ampeln und Kameras. Die [Hinweise zu Ampeldaten](signals.md) gelten weiterhin.

## In Google Maps fahren

**In Google Maps starten** öffnet die Navigation zum gewählten Ziel. Während einer Route ist der Befehl unter **⋮** zu finden. Die Koordinaten von Ziel und verbleibenden Zwischenstopps sowie die gewählten Vermeidungswünsche gehen über eine [Maps-URL](https://developers.google.com/maps/documentation/urls/get-started) an Google. Für diese Übergabe brauchst du keinen Schlüssel. Google Maps verwendet den eigenen aktuellen Standort und berechnet die Strecke selbst. Prüfe dort, welche Zwischenstopps übernommen wurden. Je nach Standortfreigabe erscheint zuerst die Streckenvorschau. Ohne installierte Maps-App kann sich die Webseite öffnen.

Die Google-Maps-App zeigt ihre eigene Bedienoberfläche. Ampelhinweise von PrioCar bleiben in PrioCar. Für die separate [Fahrtanzeige](android-auto.md) tippe in der Zielvorschau auf den Pfeil neben **In Google Maps starten** und aktiviere [Fahrtanzeige vor Maps starten](commute.md#fahrtanzeige-vor-maps-starten). Der Pfeil erscheint außerhalb des Hamburg-Beispiels, solange die Fahrtanzeige noch aus ist. Die Auswahl eines neuen Ziels in Google Maps wird erst nach dem Teilen an PrioCar übergeben.

## Kartendaten und Android-Build

Für die Standardkarte verwendet PrioCar [MapLibre Native](https://maplibre.org/) und Vektordaten von [OpenFreeMap](https://openfreemap.org/quick_start/) auf Grundlage von OpenStreetMap. Das Hamburg-Beispiel läuft immer in diesem Modus. Online entscheidet die Auswahl unter [Routenoptionen](route-options.md), ob OSRM oder Valhalla die Strecke berechnet. Ohne Internet nutzt sie [heruntergeladene Karten](offline.md) und BRouter. Im Offline-Modus wechselt PrioCar bei vorhandenen Downloads zur Standardkarte. Eine laufende Google-Navigation bleibt bestehen. [Daten und Datenschutz](../README.md#daten-und-datenschutz)

Eine APK enthält beide Varianten. Das Navigation SDK liefert auch die Google-Karte für die freie Fahrt. Das zusätzliche Einbinden von `play-services-maps` ist damit unvereinbar. Die Build-Optionen `android/secrets.properties` und `PRIOCAR_MAPS_KEY` aus früheren Versionen sind entfallen. Der Google-Schlüssel wird erst auf dem Gerät eingerichtet.

Die Bildschirmaufnahmen der Standardkarte stammen aus dem Emulator. Eine Google-Route mit einem freigeschalteten Projekt und eine Fahrt auf der Straße wurden nicht getestet. [Prüfprotokoll](checks.md)
