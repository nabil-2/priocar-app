# Kartengalerie von PrioCar

Die [Galerie](../../docs/gallery/index.html) läuft als eigenständige Vorschau. Sie enthält ausschließlich statische Dateien, keine APK und keinen Download-Dienst. Das Verzeichnis [docs/gallery](../../docs/gallery/) lässt sich später als Ganzes in die PrioCar-Website übernehmen. Die App bindet es nicht ein.

Unter [Funktionen](../../docs/gallery/index.html#funktionen) zeigen je zwei Aufnahmen, wie die App beim Planen und auf der Straße aussieht. Ein direkter Verweis wie `#funktion-auto` öffnet das passende Thema. Die Pfeiltasten wechseln im Abschnitt zwischen den Themen, ein Klick vergrößert ein Bild. Die Bildunterschriften nennen das Datum des jeweiligen Beispiels. Der Browsertest prüft Direktaufrufe und Bildgrößen bei sechs Fenstergrößen.

## Lokal starten

Wechsle ins Stammverzeichnis des App-Repositorys und starte den Server.

```sh
python3 -m http.server 8080 --bind 127.0.0.1 --directory docs/gallery
```

Öffne im Browser [die Galerie](http://127.0.0.1:8080/), [den Vergleich am Tag und bei Nacht](http://127.0.0.1:8080/#globus/tag/vergleich), [die Innenstadt mit und ohne 3D](http://127.0.0.1:8080/#innenstadt/ohne-3d/vergleich) oder [die Stadtteilkarte](http://127.0.0.1:8080/#verteilung). Die Links funktionieren auch unter einem anderen Pfad, wenn die Adresse des Verzeichnisses auf `/` endet.

## Prüfen

[check.cjs](check.cjs) vergleicht alle ausgelieferten Dateien bytegenau mit dem Verzeichnis, darunter die Vollbilder, Vorschaubilder und dreizehn Bedienbeispiele. Chromium öffnet die 69 Kartenaufnahmen bei 390 und 1.440 Pixeln Breite. Die Prüfung umfasst Direktlinks, Tag, Nacht, ausgeschaltete Gebäude, Schieberegler, Vergrößern, Tastatur, Wischen und die Stadtteilkarte. Mit Node.js 22 oder 24 und dem lokalen Server in einem zweiten Terminal ausführen.

```sh
work=$(mktemp -d)
npm install --prefix "$work" --no-audit --no-fund playwright@1.66.1
"$work/node_modules/.bin/playwright" install --only-shell chromium
NODE_PATH="$work/node_modules" node tools/gallery/check.cjs http://127.0.0.1:8080/
```

## Bilder aktualisieren

Installiere PrioCar Full als Debug-App und ihr Testpaket auf dem Android-Emulator. Wähle bei mehreren Geräten vorab mit `ANDROID_SERIAL` den richtigen Emulator. Für die Grundkarte ist eine Internetverbindung nötig.

```sh
adb shell am instrument -w -e class 'de.nabil.priocar.MapCompositionTest#hamburgGallery' \
  -e gallery all de.nabil.priocar.test/androidx.test.runner.AndroidJUnitRunner
```

Prüfe das erfolgreiche Testergebnis. [MapCompositionTest](../../android/app/src/androidTest/java/de/nabil/priocar/MapCompositionTest.kt) liest den Karteninhalt direkt aus der Android-Ansicht. Er verwendet pro Aufnahme dieselbe simulierte Kameraposition für alle Darstellungen. Mit `-e gallery globus,innenstadt` lassen sich einzelne Orte separat überprüfen.

Nach einer vollständigen Aufnahme liest `bash tools/gallery/screens.sh` die Szenenliste mit Node.js und holt die Bilder vom Emulator. Bei bereits gesicherten Originaldateien kannst du den absoluten Pfad zum Ordner mit den Dateien `map-district-gallery-*.png` als Argument angeben. FFmpeg speichert die 1.920 × 1.200 Pixel großen Originale verlustfrei als WebP. Das Skript vergleicht die RGBA-Werte und erzeugt getrennte Vorschaubilder mit 320 × 200 Pixeln. Prüfe jede Aufnahme, die Beschreibungen in [scenes.js](../../docs/gallery/scenes.js) sowie Datum, Version und Quellen in der Galerie. Die Bedienbeispiele stammen aus [docs/screens](../../docs/screens/) und behalten ihre eigene Versionsangabe.

Die 250.000 Punkte und die Stadtteilgrenzen erzeugt [region.distribution](../landmarks/region/README.md#reproduce-the-input) aus der Gebäudeauswahl und dem amtlichen Grenzdatensatz. Die Prüfung in [test_distribution.py](../landmarks/region/test_distribution.py) vergleicht die sieben Bezirke, die Anzahl der Positionen und die Karte mit dem 500-Meter-Raster.

Die Galerie lädt keine externen Skripte oder Schriften. Die lokale Schrift stammt aus `@fontsource-variable/manrope` 5.3.2, Datei `manrope-latin-wght-normal.woff2`, unter der [SIL Open Font License](../../docs/gallery/Manrope-Lizenz.txt). Das Symbol übernimmt die Form des [Android-App-Symbols](../../android/app/src/main/res/drawable/launcher_mark.xml).
