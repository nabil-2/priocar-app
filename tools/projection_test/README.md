# Test der Android-Auto-Karte

Zwei Tests prüfen unterschiedliche Teile der Anzeige. Die Karte und die Vorlagen kommen aus der App. Die Darstellung durch das Fahrzeug lässt sich damit nicht überprüfen.

## Oberfläche der signierten APK

`tools/projection_test/run.sh --build-only` benötigt JDK 17, Android SDK 36, Build Tools 36.0.0, zip und Python 3. `ANDROID_HOME` verweist auf das SDK. `PRIOCAR_TEST_KEYSTORE` verweist auf den lokalen Keystore mit einem Schlüssel und `PRIOCAR_TEST_PASSWORD_FILE` auf die zugehörige Passwortdatei. Bewahre beide Dateien außerhalb des Repositories auf. Die installierte App und die Instrumentierung brauchen dieselbe Signatur.

`tools/projection_test/run.sh` prüft die installierte APK auf dem isolierten Android-16-Emulator `PrioSolo` am ADB-Port 15039 mit der Seriennummer `emulator-5592`. Der Test startet den App-Prozess neu, prüft die Dienste und die Fahrzeugbeschreibung und übergibt dem echten SurfaceCallback eine ImageReader-Oberfläche. Ein synthetischer Weg in Hamburg dient als Beispiel. Für die Karte muss OpenFreeMap erreichbar sein.

Unter `build/projection_test/run.*/` liegen die Aufnahmen der Kartenfläche bei Tag und Nacht einschließlich der PrioCar-Hinweise. Der Test sucht im Verlauf der Beispielroute nach der roten Zielmarke und der hervorgehobenen Kamera. Er prüft ebenfalls das Löschen der Daten und die Freigabe der virtuellen Displays. Die Bilddateien zeigen die Kartenfläche ohne die vom Host gesetzten Schaltflächen oder Navigationsansagen.

Mit einem Fahrzeug prüft der Test zusätzlich die Gesamtstrecke und die Reststrecke. Die Kamera liegt auf der simulierten Ost-West-Achse nach rund 83 Prozent der Gesamtstrecke und nach rund 57 Prozent der Reststrecke. Der Test verlangt das Warnsymbol und die rote Zielmarke an den jeweils erwarteten Bildschirmpositionen sowie die blaue Linie auf der Westseite. Ein unverändertes Bild oder eine Zwischenansicht beim Drehen reichen nicht aus. Auf dem Software-Renderer darf die endgültige Ansicht bis zu 25 Sekunden benötigen. Diese Frist gilt ausschließlich für die Prüfung.

Mit `PRIOCAR_TEST_VEHICLE=1 tools/projection_test/run.sh` wählst du den roten 458 Spider. Für den blauen Golf 6 R verwende `PRIOCAR_TEST_VEHICLE=golf6r tools/projection_test/run.sh`. Mit `PRIOCAR_TEST_VEHICLE=golf6r-red tools/projection_test/run.sh` prüfst du denselben Golf in Rot auf der Karte und in der Nahansicht. Der Test prüft die jeweilige Karosseriefarbe an der erwarteten Position im unteren Kartenbereich bei beiden Bildschirmgrößen. Standardmäßig bleibt der Navigationspfeil ausgewählt.

Mit `PRIOCAR_TEST_VEHICLE=lc70-red tools/projection_test/run.sh` prüfst du den roten Land Cruiser bei Tag und Nacht. Die Dachschrift kannst du in den Bildern mit der Endung `-focus.png` kontrollieren. Für den automatischen Farbvergleich aller sechs Lackierungen verwende den [Test der Dachschrift](../garage/README.md#schrift-auf-dem-dach-des-land-cruiser).

Mit `PRIOCAR_TEST_LANDMARKS=1 tools/projection_test/run.sh` prüfst du ab Version 2.24.0 auch die Elbphilharmonie. Die Aufnahmen `-harbour.png` zeigen die normale Karte bei Tag und die Geländeansicht bei Nacht. Ein Farbtest prüft Backsteinsockel und beleuchtete Fenster. Die Aufnahmen dienen zusätzlich der Sichtkontrolle.

Der Fahrzeugtest schaltet außerdem über die Routentaste von der Fahransicht zur gesamten Strecke, dann zur Reststrecke und zurück. Er prüft für beide Displaygrößen, dass die beiden Übersichten unterschiedliche Bilder liefern. Die Dateien tragen die Endungen `-full.png` und `-remaining.png`. Die Strecke vor dem aktuellen Fahrzeugpunkt ist simuliert.

Die Nahaufnahmen zeigen die verkleinerte sichtbare Kartenfläche. `projection-800x480-focus.png` zeigt die automatische Kamerafahrt beim simulierten Halt an einer roten Ampel. Für `projection-1280x720-focus.png` startet der Test nachts die langsame 360°-Ansicht im Stand. Über `onScroll` zieht er anschließend nach links und unten. Für `projection-1280x720-rotated.png` prüft er zwölf Sekunden nach dem Loslassen, dass die Nahansicht geöffnet bleibt und sich das Bild geändert hat. Dabei sendet er weiter aktuelle Positionsmeldungen im Stand.

Beim simulierten Anfahren mit 4 m/s endet die Nahansicht. Eine automatische Anforderung darf sie während der Fahrt nicht erneut öffnen. Der Test simuliert dann einen Tipp auf **360°** und prüft nachts das Zeitlimit von zehn Sekunden. Fehlen verlässliche Fahrdaten, muss sich die Ansicht schließen. Ein weiterer Tipp darf sie dann nicht erneut öffnen. Welche Bedienelemente der Android-Auto-Host tatsächlich anbietet, lässt sich mit diesem Test nicht überprüfen.

## AndroidX-Testhost

[CarHostTest](../../android/app/src/androidTest/java/de/nabil/priocar/CarHostTest.java) verwendet TestCarContext, SessionController und einen simulierten Host. In einem separaten, leeren Android-Emulator die Debug-Version verwenden. Der Test startet zuerst die Autoverbindung, prüft die Vorlagen für Navigation und Suche und stellt nach dem Trennen erneut eine Verbindung her.

```bash
flutter pub get
cd android
./gradlew :app:connectedDebugAndroidTest
```

Der optionale Test `simulatedHamburgRouteSurvivesPhoneAttachment` benötigt das zusätzliche Instrumentierungsargument `hamburg=true`, Standortberechtigungen und fortlaufend simulierte GPS-Positionen an der Willy-Brandt-Straße (53.5475256, 9.9873799). Er sendet die Testposition und den Hamburger Hauptbahnhof an den öffentlichen OSRM-Dienst. Er gehört ausschließlich auf einen isolierten Emulator mit diesen Testpositionen.

Für die Überprüfung der Host-Oberfläche empfiehlt Google den [Desktop Head Unit](https://developer.android.com/training/cars/testing/dhu) mit einer eingerichteten Android-Auto-App auf dem Telefon.
