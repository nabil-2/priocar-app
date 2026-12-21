# Fahransicht ab PrioCar 2.3.0

<img src="screens/nav-drive.png" width="32%" alt="Die Karte folgt der Fahrtrichtung zur nächsten Abbiegung"> <img src="screens/nav-north.png" width="32%" alt="Dieselbe Route in der Nordansicht"> <img src="screens/nav-goal.png" width="32%" alt="Ausgewähltes Ziel mit zwei Startmöglichkeiten">

Die Bilder stammen aus dem Android-16-Emulator. Die Position an der Willy-Brandt-Straße ist simuliert. Die Hamburger Ampelmeldungen wurden live abgerufen. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## In PrioCar bleiben

1. **Standort verwenden** antippen und die genaue Position erlauben. Die freie Fahrt braucht kein Ziel. Ohne Fahrtrichtung zeigt PrioCar zunächst die Umgebung von oben. Zum Ausprobieren im Stand gibt es **Hamburg ausprobieren**.
2. Sobald eine Fahrtrichtung vorliegt, neigt sich die Kamera um 50 Grad und dreht die Straße nach vorn. Die Position bleibt im unteren Teil der Karte. Beim Anhalten bleibt die zuletzt bekannte Blickrichtung erhalten. Bei einer Route kann sich die Karte schon vor dem Losfahren nach dem ersten Streckenabschnitt ausrichten.
3. **2D** richtet die Karte nach Norden aus. Mit **3D** kehrst du zur Fahransicht zurück. Du kannst die Karte verschieben oder mit zwei Fingern zoomen und drehen. Das Fadenkreuz folgt anschließend wieder deiner Position.
4. Zum Navigieren einen Ort suchen, aus Google Maps teilen oder auf der Karte länger gedrückt halten und loslassen. **Route starten** zeigt in PrioCar die verbleibende Strecke in Blau und oben die nächste Abbiegung. Vor Abzweigungen zoomt die Karte näher heran, bei höherem Tempo zeigt sie mehr von der Strecke. Bei einer Abweichung kann die Route neu berechnet werden.

<img src="screens/nav-wide.png" width="88%" alt="Geteilte Fahransicht im Querformat">

Die Blickrichtung ist eine Anzeigehilfe. Sie ändert weder die GPS-Messung noch die Erkennung von Ampeln und Kameras. Die [Hinweise zu Ampeldaten](signals.md) gelten weiterhin.

## In Google Maps fahren

**In Google Maps starten** öffnet die Navigation zum gewählten Ziel. Während einer Route ist der Befehl unter **⋮** zu finden. Nur die Zielkoordinaten gehen über eine [Maps-URL](https://developers.google.com/maps/documentation/urls/get-started) an Google. Für diese Übergabe brauchst du keinen Schlüssel. Google Maps verwendet den eigenen aktuellen Standort und berechnet die Strecke selbst. Je nach Standortfreigabe erscheint zuerst die Streckenvorschau. Ohne installierte Maps-App kann sich die Webseite öffnen.

Die Google-Maps-App zeigt ihre eigene Bedienoberfläche. Ampelhinweise von PrioCar bleiben in PrioCar. Für die separate [Fahrtanzeige](android-auto.md) vor dem Wechsel **Fahrt & Daten → Android Auto → Fahrtanzeige starten** wählen. Das funktioniert mit echtem GPS. Die Auswahl eines neuen Ziels in Google Maps wird erst nach dem Teilen an PrioCar übergeben.

## Kartendaten und Android-Build

Ohne Schlüssel verwendet PrioCar [MapLibre Native](https://maplibre.org/) und eine eigene Kartengestaltung mit Vektordaten von [OpenFreeMap](https://openfreemap.org/quick_start/). Das Kartenmaterial beruht auf OpenStreetMap. Der sichtbare Ausschnitt wird über das Netz geladen. **Fahrt & Daten → Karte & Navigation** nennt den aktiven Anbieter. Die Ortssuche und die Routenberechnung in PrioCar verwenden in beiden Versionen Photon und OSRM. [Daten und Datenschutz](../README.md#daten-und-datenschutz)

Eine alternative Version bindet Google Maps direkt in PrioCar ein. Dafür braucht der Entwickler ein [Google-Cloud-Projekt mit aktiver Abrechnung und Maps SDK für Android](https://developers.google.com/maps/documentation/android-sdk/get-api-key). Die [Abrechnungsbedingungen](https://developers.google.com/maps/documentation/android-sdk/usage-and-billing) des eigenen Projekts prüfen. Der Standardbuild richtet kein Google-Konto ein und enthält keinen Google-Maps-Schlüssel.

* Den Schlüssel auf **Maps SDK for Android** und als Android-App auf `de.nabil.priocar` mit dem SHA-1-Fingerabdruck des tatsächlich installierten Signaturzertifikats beschränken. Ein in die APK eingebetteter Schlüssel ist auslesbar.
* In der von Git ignorierten Datei `android/secrets.properties` die Zeile `MAPS_API_KEY=...` eintragen oder die Umgebungsvariable `PRIOCAR_MAPS_KEY` setzen. Das Projekt danach mit `flutter build apk --release` neu bauen. Gradle bindet nur den zum Build gehörenden Kartenanbieter ein.
* Ohne den Eintrag und die Umgebungsvariable entsteht wieder die schlüsselfreie Version. Die Google-Variante benötigt Google Play-Dienste. Sie ersetzt die Grundkarte. Google-eigene Routen und Sprachansagen sind über **In Google Maps starten** verfügbar.
