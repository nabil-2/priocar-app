# 3D-Fahrzeuge

Die zehn [Fahrzeugmodelle](../../docs/vehicles.md) sind eigene Annäherungen. Die Python-Dateien beschreiben Karosserien, Aufbauten, Räder, Leuchten und Anbauteile. Die App enthält fertige Netze und Vorschaubilder. Für einen normalen App-Build sind weder Python noch Node.js erforderlich.

## Modelle und Vorschaubilder erneuern

Aus dem Stammverzeichnis der App mit Python 3, Dart aus dem Flutter-SDK, Node.js und Playwright mit installiertem Chromium ausführen. Für `playwright` kann alternativ der Modulpfad in `PW` gesetzt werden.

```sh
flutter pub get
python3 -B tools/garage/models.py
THUMB=1 OUT="$PWD/assets/garage" node tools/garage/render.cjs gt3rs spider lc70 g63 s63 bodo rs3 rs6 rs7 golf6r
```

Beide Programme nehmen auch eine einzelne Modell-ID an. Ohne `THUMB` erzeugt das zweite Programm PNG-Ansichten für die Sichtprüfung. Die Website übernimmt Modelle, Vorschaubilder, Shader und WebGL-Vorschau mit `bash ../priocar-website/tools/garage.sh` aus einem benachbarten Checkout.

## Lackierungen

Der [Farbkatalog](../../lib/drive/paint_catalog.dart) liefert die sechs Lackierungen jedes Modells. Die erste entspricht der ursprünglichen Farbe. `dart tools/garage/paints.dart` gibt denselben Katalog für den Vorschaurenderer und die Website als JSON aus. `THUMB=1` erzeugt alle sechs Varianten pro Modell. Die Namen der Farbwerte dienen auch als Schlüssel für die lokale Auswahl.

Karosserieteile mit `body_paint` behalten beim Schattieren ihre Kennung. Der Vertex-Shader ändert nur deren RGB-Werte. Die Materialeigenschaften bleiben erhalten. Ein Farbwert von null stellt die ursprüngliche Lackierung wieder her. Beim Wechsel der Farbe bleibt das Modell im Grafikspeicher.

## Geometrie und Licht

* Ein Meter entspricht einer Einheit. Die Y-Achse zeigt nach oben, das Auto fährt in Richtung −Z. Der Ursprung liegt mittig zwischen den Stoßfängern auf der Fahrbahn.
* Eine `.pcar`-Datei enthält eine gzip-komprimierte Folge von Dreiecken. Jeder Eckpunkt enthält auf 32 Bytes Position und Normale als je drei Little-Endian-Floats sowie je vier Bytes für Farbe und Material. [AvatarMesh](../../android/app/src/main/kotlin/de/nabil/priocar/AvatarMesh.kt) prüft Größe und Geometrie beim Laden. Das letzte Materialbyte unterscheidet unveränderte Teile (0), lackierte Karosserie (32), Achsmitten (128) und drehende Teile (255). Die Achsmitten liefern den Radius je Achse. Beide Renderer drehen die markierten Teile um den Winkel Fahrstrecke geteilt durch Radius.
* [Android](../../android/app/src/main/kotlin/de/nabil/priocar/AvatarRenderer.kt) und [WebGL](studio.js) verwenden die gleichen [Shader](../../android/app/src/main/assets/garage/). Die Reflexe entstehen rechnerisch. Es werden keine Fotos oder Umgebungsaufnahmen geladen.

## Leuchten prüfen

`node tools/garage/check-lights.cjs` rendert alle zehn Modelle mit und ohne Blinklicht, Bremslicht und Abblendlicht. Der Test prüft die jeweilige Fahrzeugseite und die Rückkehr zur ursprünglichen Darstellung. Zusätzlich prüft er das automatische Nachtlicht, gemeldetes Ausschalten, den Lichtschein auf der Fahrbahn, Übergänge und transparente Ränder. Die Instrumentierung `FacadeGlowTest` prüft die Wandgeometrie. `FacadeMapTest` verwendet mit `-e facadeMap true` geladene Hamburger Gebäude im Emulator. Die [Quelle der Lampensignale](../../docs/vehicle-inputs.md) wird unabhängig davon getestet.

## Aufnahmen für die Website

[AvatarFilmTest](../../android/app/src/androidTest/java/de/nabil/priocar/AvatarFilmTest.kt) beschreibt die Befehle für die vier Filme der Standardkarte. `-e film lamps` zeigt den Golf mit simulierten Lichtsignalen bei Nacht, `-e film golf` wählt den VW Golf 6 R bei Tag, `-e film day` den 458 Spider und `-e film night` den 911 GT3 RS. Der Test läuft nur auf ausdrücklichen Aufruf. Er setzt auf einem virtuellen Display die Animationszeit in Schritten von 1/60 Sekunde und speichert 960 Bilder. Das ergibt 16 Sekunden mit 60 Bildern pro Sekunde. Die Abspielgeschwindigkeit sagt nichts über die Bildrate des jeweiligen Geräts aus. Anfahrt, Bremsen, Stillstand, Ampelwechsel und Anfahren sind simuliert. Die Karte verwendet reale Hamburger Kartendaten. Bei einer Veröffentlichung müssen diese Angaben und die Kartenquellen sichtbar bleiben.

## Referenzen für die Modellierung

Für Seitenlinie, Glasflächen, Überhänge, Radstand und Anbauteile dienten unter anderem die folgenden Aufnahmen und Maßzeichnungen als Orientierung. Die App und ihre Website verwenden die eigenen Netze. Die Referenzfotos sind in beiden nicht enthalten.

* [911 GT3 RS, Konfiguratorbilder](https://www.concoursvehicles.co.uk/wp-content/uploads/2024/02/Porsche-911-992-GT3-RS-For-Sale.pdf#page=12) · [458 Spider, offen](https://www.premierfinancialservices.com/car-review/model-masterpiece-ferrari-458-spider/) und [Abmessungen](https://di-uploads-development.s3.us-east-1.amazonaws.com/ferrarioflongisland/uploads/2020/02/458spider.pdf#page=26)
* [Land Cruiser 76](https://www.carexpert.com.au/car-reviews/2024-toyota-landcruiser-70-series-v8-review) · [AMG G 63](https://www.caranddriver.com/photos/g65593360/2025-mercedes-amg-g63-test-exterior-gallery/) · [AMG S 63](https://www.caranddriver.com/photos/g42157668/2023-mercedes-amg-s63-e-performance-gallery/) · [BRABUS BODO](https://www.brabus.com/_Resources/Persistent/9/9/f/5/99f53ea02591f316480a2143d428c13a87e0a29d/BRABUS%20BODO_web%20%2841%29-992x661.jpg)
* [Golf VI R, Karosserie und Details](https://autocatalogarchive.com/wp-content/uploads/2019/06/VW-Golf-R-2010-UK.pdf#page=4) · [Abmessungen und Räder](https://www.volkswagen.co.uk/idhub/content/dam/onehub_pkw/importers/gb/downloads/brochures/used-cars/golf-vi/vw_golf_mk6_2009-2013_july_2012.pdf#page=46) · [Bremsen](https://www.volkswagen-newsroom.com/en/the-golf-r-international-driving-presentation-ellmau-2010-2348/sport-chassis-of-the-golf-r-2378)
* [RS 3 Sportback](https://www.topgear.com/car-reviews/audi/rs3) · [RS 6 Avant](https://www.caranddriver.com/photos/g34631110/2021-audi-rs6-avant-by-the-numbers-gallery/) · [RS 7 Sportback](https://www.caranddriver.com/photos/g35032935/2021-audi-rs7-sportback-by-the-numbers-gallery/)
