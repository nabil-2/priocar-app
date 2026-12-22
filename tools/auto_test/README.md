# Medientest für PrioCar

Die separate Test-APK prüft den Medienbrowser von PrioCar, Wiedergabe und Pause, die angezeigten Texte und das über den Content Provider gelieferte Bild. Synthetische Daten simulieren eine rote Ampel mit Kamera, eine unsichere Prognose, eine grüne Ampel ohne Kamera und eine lange Straßenbezeichnung. Bei der unsicheren Prognose prüft der Test den Titel „Grün in ca. 20 s · max. ca. 11 km/h“ und die goldene Farbe beider Werte auf dem Cover. Nach 3,25 Sekunden ohne neue Daten müssen die Anzeige leer und die vorherigen Bildadressen ungültig sein.

Für den Build werden JDK 17, Android SDK 36, Build Tools 36.0.0, zip und Python 3 benötigt. `ANDROID_HOME` verweist auf das SDK. Das externe Verzeichnis `DASH_DIR` enthält `keys/dash.p12` und `keys/dash.pass`. Die installierte PrioCar-APK und die Test-APK brauchen dieselbe Signatur.

```bash
tools/auto_test/run.sh --build-only
tools/auto_test/run.sh
```

Der erste Aufruf erstellt und prüft die Test-APK ohne Gerätezugriff. Der zweite installiert die Test-APK ausschließlich auf dem Testemulator `PrioSolo` mit der Seriennummer `emulator-5592` am lokalen ADB-Port 15039. Die Instrumentierung startet den Prozess von PrioCar neu.

Jeder Lauf hat ein eigenes Verzeichnis unter `build/auto_test/`. Die Dateien `*-cover.png` stammen aus der aktiven Mediensitzung. Für `*-wide.png` zeichnet der Widget-Renderer dieselben Daten mit 640 × 240 Pixeln. Wie Android Auto die Medienkarte im Auto zuschneidet und anordnet, lässt sich mit diesem Test nicht beurteilen.
