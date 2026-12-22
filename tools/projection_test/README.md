# Test der Android-Auto-Karte

Zwei Tests prüfen unterschiedliche Teile der Anzeige. Die Karte und die Vorlagen kommen aus der App. Die Darstellung durch das Fahrzeug lässt sich damit nicht überprüfen.

## Oberfläche der signierten APK

`tools/projection_test/run.sh --build-only` benötigt JDK 17, Android SDK 36, Build Tools 36.0.0, zip und Python 3. `ANDROID_HOME` verweist auf das SDK. `PRIOCAR_TEST_KEYSTORE` verweist auf den lokalen Keystore mit einem Schlüssel und `PRIOCAR_TEST_PASSWORD_FILE` auf die zugehörige Passwortdatei. Bewahre beide Dateien außerhalb des Repositories auf. Die installierte App und die Instrumentierung brauchen dieselbe Signatur.

`tools/projection_test/run.sh` prüft die installierte APK auf dem isolierten Android-16-Emulator `PrioSolo` am ADB-Port 15039 mit der Seriennummer `emulator-5592`. Der Test startet den App-Prozess neu, prüft die Dienste und die Fahrzeugbeschreibung und übergibt dem echten SurfaceCallback eine ImageReader-Oberfläche. Ein synthetischer Weg in Hamburg dient als Beispiel. Für die Karte muss OpenFreeMap erreichbar sein.

Unter `build/projection_test/run.*/` liegen die Aufnahmen der Kartenfläche bei Tag und Nacht einschließlich der PrioCar-Hinweise. Der Test sucht im Verlauf der Beispielroute nach der roten Zielmarke und der hervorgehobenen Kamera. Er prüft ebenfalls das Löschen der Daten und die Freigabe der virtuellen Displays. Die Bilddateien zeigen die Kartenfläche ohne die vom Host gesetzten Schaltflächen oder Navigationsansagen.

Mit `PRIOCAR_TEST_VEHICLE=1 tools/projection_test/run.sh` wählst du den roten 458 Spider. Für den blauen Golf 6 R verwende `PRIOCAR_TEST_VEHICLE=golf6r tools/projection_test/run.sh`. Mit `PRIOCAR_TEST_VEHICLE=golf6r-red tools/projection_test/run.sh` prüfst du denselben Golf in Rot auf der Karte und in der Nahansicht. Der Test prüft die jeweilige Karosseriefarbe an der erwarteten Position im unteren Kartenbereich bei beiden Bildschirmgrößen. Standardmäßig bleibt der Navigationspfeil ausgewählt.

Im Fahrzeugtest entstehen zwei weitere Aufnahmen mit verkleinerter sichtbarer Kartenfläche. `projection-800x480-focus.png` zeigt die feste Nahansicht an einer roten Ampel. Für `projection-1280x720-focus.png` simuliert der Test nachts den Aufruf der 360°-Ansicht nach der Parkfreigabe. Die Instrumentierung überprüft die vergrößerte Karosserie, die Ampelanzeige, das Schließen bei Rot und die Rückkehr zur Fahransicht bei Bewegung. Die Parkfreigabe selbst muss separat im Android-Auto-Host geprüft werden.

## AndroidX-Testhost

[CarHostTest](../../android/app/src/androidTest/java/de/nabil/priocar/CarHostTest.java) verwendet TestCarContext, SessionController und einen simulierten Host. In einem separaten, leeren Android-Emulator die Debug-Version verwenden. Der Test startet zuerst die Autoverbindung, prüft die Vorlagen für Navigation und Suche und stellt nach dem Trennen erneut eine Verbindung her.

```bash
flutter pub get
cd android
./gradlew :app:connectedDebugAndroidTest
```

Der optionale Test `simulatedHamburgRouteSurvivesPhoneAttachment` benötigt das zusätzliche Instrumentierungsargument `hamburg=true`, Standortberechtigungen und fortlaufend simulierte GPS-Positionen an der Willy-Brandt-Straße (53.5475256, 9.9873799). Er sendet die Testposition und den Hamburger Hauptbahnhof an den öffentlichen OSRM-Dienst. Er gehört ausschließlich auf einen isolierten Emulator mit diesen Testpositionen.

Für die Überprüfung der Host-Oberfläche empfiehlt Google den [Desktop Head Unit](https://developer.android.com/training/cars/testing/dhu) mit einer eingerichteten Android-Auto-App auf dem Telefon.
