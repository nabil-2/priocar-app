# Karte und Navigation in PrioCar 2.15.0

Du kannst die Position auf der Standardkarte und der Google-Kartenvorschau mit einem [3D-Fahrzeug](vehicles.md) markieren. Bei aktiver Google-Routenführung verwendet Google sein eigenes Positionssymbol.

Die [aktuelle Fahransicht](design.md) zeigt den nächsten Abzweig, Reststrecke und Ankunft. Tippe auf das Ampelfeld, um die Prognose aufzuklappen. Das Ziel steht im Menü **⋮**.

Über **Ziel suchen** öffnest du **Ziel wählen** mit [gespeicherten Orten, häufigen und letzten Zielen](../README.md#ziele-speichern-und-wiederfinden). Hast du schon ein Ziel ausgewählt, heißt die Taste **Anderes Ziel**. Die [rote Zielmarke](design.md#kartenmarkierungen) zeigt mit ihrer Spitze auf den ausgewählten Ort. Tippe in der Vorschau auf den Ortsnamen, um die Tasten zu verbergen oder wieder einzublenden. Die lokale Suche und das Speichern funktionieren ohne Google-Schlüssel. Wenn die integrierte Google-Navigation aktiv ist, verwendet PrioCar für den Wegpunkt die ursprüngliche Ortsbezeichnung. Dein selbst gewählter Name bleibt in PrioCar.

**Fahrt & Daten** öffnest du über das Reglersymbol rechts in der Suchleiste. Auf einer laufenden Standardroute wählst du **⋮ → Fahrt & Daten**. Unter **Hilfe & Datenschutz** findest du die Bedienhinweise in **Karte & Navigation** und die Datenquellen in **Standort & Dienste**.

| Auswahl | Karte und Routenführung | Eigener Schlüssel |
|---|---|---|
| **Route starten** | OpenFreeMap mit OSRM oder Valhalla online oder [BRouter offline](offline.md) | Keiner |
| **Google-Navigation starten** | Google-Karte und Google-Routenführung direkt in PrioCar | Für das Navigation SDK for Android freigeschalteter Schlüssel |
| **In Google Maps starten** | Ziel in der separaten Google-Maps-App oder im Browser öffnen | Keiner |

## Google in PrioCar einrichten

Google beschränkt das [Navigation SDK for Android auf kommerzielle Anwendungen](https://developers.google.com/maps/documentation/navigation/android-sdk/policies). Für den privaten Einsatz bleiben die Standardkarte und die Übergabe an Google Maps verfügbar. Für die integrierte Navigation sind ein berechtigtes Projekt mit aktivierter Abrechnung, [Google Play-Dienste](https://developers.google.com/maps/documentation/navigation/android-sdk/setup-overview) und der genaue Standort erforderlich.

<img src="screens/google-settings.png" width="32%" alt="Google Maps in PrioCar in der früheren Einstellungsansicht">

Diese Aufnahme zeigt PrioCar 2.5.0 vom 22. Dezember 2026. In Version 2.10.0 findest du **Google Maps in PrioCar** direkt unter **Android Auto**.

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

Die [native Google-Navigationsansicht](https://developers.google.com/maps/documentation/navigation/android-sdk/reference/com/google/android/libraries/navigation/NavigationView) übernimmt Karte, Fahrtrichtung, Abbiegehinweise und Ankunftszeit. Die App startet Sprachführung und überlässt Google die Neuberechnung. Die vollständige Google-Maps-App mit Nutzerkonto, gespeicherten Orten und allen Suchfunktionen ist separat verfügbar. PrioCar sucht weiterhin mit Photon.

Für eine schnelle Route nutzt PrioCar [Googles Standardbewertung](https://developers.google.com/maps/documentation/navigation/android-sdk/reference/com/google/android/libraries/navigation/RoutingOptions.RoutingStrategy). Google kann die Route bei [geänderter Verkehrslage](https://developers.google.com/maps/documentation/navigation/android-sdk/pricing) anpassen. Eine minimale Fahrzeit ist dabei nicht garantiert. Für eine kurze Route sortiert Google die verfügbaren Wege nach Entfernung. Deine [Vorgaben zu Mautstraßen, Autobahnen und Fähren](https://developers.google.com/maps/documentation/navigation/android-sdk/reference/com/google/android/libraries/navigation/RoutingOptions) gehen beim Start mit derselben Anfrage an Google. Prüfe den vorgeschlagenen Weg, wenn du einen Abschnitt unbedingt vermeiden musst.

Die PrioCar-Hinweise bleiben unter der Navigation sichtbar. Zur Zuordnung von Ampeln und aktivierten Kamerahinweisen verwendet PrioCar den aktuellen Routenverlauf im Arbeitsspeicher. Bei einer Neuberechnung verwirft PrioCar den alten Verlauf. Die App sendet keine zweite Routenanfrage an OSRM oder Valhalla. Eine anfänglich verfügbare Google-Fahrzeit kann im [Fahrtrückblick](reports.md) mit der gemessenen Dauer verglichen werden. Google-Zeiten und der Streckenverlauf bleiben im Arbeitsspeicher. [Lernen an Kreuzungen](reports.md#lernen-an-kreuzungen) ist separat zuschaltbar. Google erhält bei aktiver Navigation den Standort und das Ziel. Die Google-Sprachführung kann im Hintergrund weiterlaufen. Mit **×** endet die Navigation. Ein Ort, den du währenddessen aus Google Maps teilst, bleibt bis zum Ende der laufenden Navigation vorgemerkt. Bei mehreren geteilten Zielen merkt sich PrioCar nur das zuletzt aufgelöste Ziel. Der Wechsel löst keine automatische Routenanfrage aus.

Bei abgelehnter Freischaltung bleibt die Standardkarte verfügbar. Wenn eine Google-Route fehlschlägt, bietet PrioCar **Standardroute berechnen** oder **In Google Maps starten** an. Die Online-Berechnung der Standardroute übermittelt Start und Ziel an OSRM oder Valhalla. Bei einer nicht geladenen Google-Karte lässt sich über **Standardkarte verwenden** zum bisherigen Anbieter wechseln.

## Standardkarte ohne API-Schlüssel

Auf der Standardkarte kannst du im Stand [Routen vergleichen](route-options.md) und die gewünschte Variante direkt starten. Auch die [Kurzbefehle für Zuhause und Arbeit](commute.md) funktionieren mit diesem Anbieter. Wenn du eine Google-Fahrzeit als Vergleich wünschst, kannst du sie von Hand eintragen. Für den optionalen [automatischen Abruf mit Verkehr](reports.md#google-fahrzeit-mit-verkehr) ist ein separater Schlüssel nötig.

<img src="screens/nav-drive.png" width="32%" alt="Die Karte folgt der Fahrtrichtung zur nächsten Abbiegung"> <img src="screens/nav-north.png" width="32%" alt="Dieselbe Route in der Nordansicht"> <img src="screens/nav-goal.png" width="32%" alt="Ausgewähltes Ziel mit zwei Startmöglichkeiten">

Die Bilder der Standardkarte zeigen PrioCar 2.3.0 vom 21. Dezember 2026 im Android-16-Emulator. Die Position an der Willy-Brandt-Straße ist simuliert. Die Hamburger Ampelmeldungen wurden live abgerufen. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## In PrioCar bleiben

1. **Standort verwenden** antippen und die genaue Position erlauben. Die freie Fahrt braucht kein Ziel. Ohne Fahrtrichtung zeigt PrioCar zunächst die Umgebung von oben. Zum Ausprobieren im Stand gibt es unter **Fahrt & Daten** in der Gruppe **Hilfe & Datenschutz** die Option **Hamburg ausprobieren**. Das Beispiel beendet eine laufende Route und die Fahrtanzeige.
2. Sobald eine Fahrtrichtung vorliegt, neigt sich die Kamera um 50 Grad und dreht die Straße nach vorn. Die Position bleibt im unteren Teil der Karte. Beim Anhalten bleibt die zuletzt bekannte Blickrichtung erhalten. Bei einer Route kann sich die Karte schon vor dem Losfahren nach dem ersten Streckenabschnitt ausrichten.
3. **2D** richtet die Karte nach Norden aus. Mit **3D** kehrst du zur Fahransicht zurück. Du kannst die Karte verschieben oder mit zwei Fingern zoomen und drehen. Das Fadenkreuz folgt anschließend wieder deiner Position.
4. Zum Navigieren einen Ort suchen, in Google Maps **Teilen → PrioCar** wählen oder einen Punkt auf der Karte länger gedrückt halten. **Route starten** zeigt in PrioCar die verbleibende Strecke in Blau und oben die nächste Abbiegung. Im Hamburg-Beispiel heißt die Taste **Beispielroute starten**. Vor Abzweigungen zoomt die Karte näher heran, bei höherem Tempo zeigt sie mehr von der Strecke. Bei einer Abweichung kannst du **Neu berechnen** wählen.
5. Zum Ändern des Ziels tippe auf die Reststrecke oder die Lupe. Über das Lesezeichen speicherst du das Ziel. Mit **×** beendest du die Route.

<img src="screens/nav-wide.png" width="88%" alt="Geteilte Fahransicht im Querformat">

Die Blickrichtung ist eine Anzeigehilfe. Sie ändert weder die GPS-Messung noch die Erkennung von Ampeln und Kameras. Die [Hinweise zu Ampeldaten](signals.md) gelten weiterhin.

## In Google Maps fahren

**In Google Maps starten** öffnet die Navigation zum gewählten Ziel. Während einer Route ist der Befehl unter **⋮** zu finden. Nur die Zielkoordinaten gehen über eine [Maps-URL](https://developers.google.com/maps/documentation/urls/get-started) an Google. Für diese Übergabe brauchst du keinen Schlüssel. Google Maps verwendet den eigenen aktuellen Standort und berechnet die Strecke selbst. Je nach Standortfreigabe erscheint zuerst die Streckenvorschau. Ohne installierte Maps-App kann sich die Webseite öffnen.

Die Google-Maps-App zeigt ihre eigene Bedienoberfläche. Ampelhinweise von PrioCar bleiben in PrioCar. Für die separate [Fahrtanzeige](android-auto.md) tippe in der Zielvorschau auf den Pfeil neben **In Google Maps starten** und aktiviere [Fahrtanzeige vor Maps starten](commute.md#fahrtanzeige-vor-maps-starten). Der Pfeil erscheint außerhalb des Hamburg-Beispiels, solange die Fahrtanzeige noch aus ist. Die Auswahl eines neuen Ziels in Google Maps wird erst nach dem Teilen an PrioCar übergeben.

## Kartendaten und Android-Build

Ohne Schlüssel verwendet PrioCar [MapLibre Native](https://maplibre.org/) und Vektordaten von [OpenFreeMap](https://openfreemap.org/quick_start/) auf Grundlage von OpenStreetMap. Das Hamburg-Beispiel läuft immer in diesem Modus. Online entscheidet die Auswahl unter [Routenoptionen](route-options.md), ob OSRM oder Valhalla die Strecke berechnet. Ohne Internet nutzt sie [heruntergeladene Karten](offline.md) und BRouter. Im Offline-Modus wechselt PrioCar bei vorhandenen Downloads zur Standardkarte. Eine laufende Google-Navigation bleibt bestehen. [Daten und Datenschutz](../README.md#daten-und-datenschutz)

Eine APK enthält beide Varianten. Das Navigation SDK liefert auch die Google-Karte für die freie Fahrt. Das zusätzliche Einbinden von `play-services-maps` ist damit unvereinbar. Die Build-Optionen `android/secrets.properties` und `PRIOCAR_MAPS_KEY` aus früheren Versionen sind entfallen. Der Google-Schlüssel wird erst auf dem Gerät eingerichtet.

Die Bildschirmaufnahmen der Standardkarte stammen aus dem Emulator. Eine Google-Route mit einem freigeschalteten Projekt und eine Fahrt auf der Straße wurden nicht getestet. [Prüfprotokoll](checks.md)
