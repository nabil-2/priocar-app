# 3D-Fahrzeuge

Die zehn [Fahrzeugmodelle](../../docs/vehicles.md) sind eigene Annäherungen. Die Python-Dateien beschreiben Karosserien, Innenräume, Türen, Räder, Leuchten und Anbauteile. Die App enthält fertige Netze und Vorschaubilder. Für einen normalen App-Build sind weder Python noch Node.js erforderlich.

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

### Schrift auf dem Dach des Land Cruiser

Die [Schahāda](shahada.svg) stammt aus der [gemeinfreien Vektorgrafik der saudi-arabischen Regierung auf Wikimedia Commons](https://commons.wikimedia.org/wiki/File:الشهادة_في_علم_السعودية.svg). Die 32 Pfade enthalten die Schriftzeichen und diakritischen Zeichen. Das Motiv misst 2,34 m in Längsrichtung (Z) und 78 cm quer zum Fahrzeug (X). Der Mittelpunkt liegt 70,6 cm hinter dem Modellursprung auf der Z-Achse. Mit der Motorhaube links steht der Schriftzug aufrecht. Der Fragment-Shader projiziert die Schrift nur auf lackierte Flächen oberhalb von 1,90 m. So folgen die Zeichen auch den sieben Rippen des Dachs.

`bash tools/garage/roof.sh` erzeugt mit librsvg, ImageMagick und gzip die gepackte Alphamaske `lc70-roof.a8z` mit 1024 × 512 Texeln. Die App bringt diese Datei mit. Der zweite Texturkanal ist vom Bodenschatten getrennt. Beim ersten Laden des Land Cruiser entstehen die Mipmap-Stufen für kleine Maßstäbe und schräge Blickwinkel. Der Shader wählt die Tintenfarbe anhand der Grundfarbe vor der Beleuchtung. Bei einem Modellwechsel setzen beide Renderer die Projektion zurück. Erneuere die sechs Vorschauen nach einer Änderung mit `THUMB=1 OUT="$PWD/assets/garage" node tools/garage/render.cjs lc70`.

[AvatarFilmTest](../../android/app/src/androidTest/java/de/nabil/priocar/AvatarFilmTest.kt) prüft mit `-e roofPreview true` den Rundblick, die sechs Lackierungen, die Helligkeitsunterschiede zwischen Schrift und Dach sowie die geöffneten Türen. Ergänze für das Querformat `-e landscape true`. Die Aufnahmen liegen in `cache/roof-preview/`.

## Geometrie und Dateiformat

Eine Einheit entspricht einem Meter. Die Y-Achse zeigt nach oben, das Auto fährt in Richtung −Z. Die Baupläne messen Z ab der Fahrzeugfront. [models.py](models.py) verschiebt die Geometrie einschließlich aller Scharniere vor dem Speichern um die halbe Modelllänge. Der Ursprung liegt dann mittig auf der Fahrbahn.

[mesh.py](mesh.py) speichert eine `.pcar`-Datei als gzip-komprimierte Folge von 32-Byte-Datensätzen. Position und Normale belegen je drei 32-Bit-Fließkommazahlen in Little-Endian-Reihenfolge. Darauf folgen acht einzelne Bytes für Rot, Grün, Blau, Metallanteil, Rauheit, Leuchtstärke, Umgebungsabschattung und Kennung.

Die **ersten drei Datensätze** tragen die Kennung 64. Ihre Positionen geben die Scharnierachsen der vorderen Türen, der hinteren Türen und der Heckklappe an. [AvatarMesh](../../android/app/src/main/kotlin/de/nabil/priocar/AvatarMesh.kt) trennt diese 96 Bytes vor der Größenberechnung und dem Hochladen ab. Erst danach bilden je drei Eckpunkte ein Dreieck. Die Größenangabe von `models.py` zählt den Vorspann als ein zusätzliches Dreieck mit.

| Kennung im letzten Byte | Bedeutung |
|---|---|
| 0–6 | Grundmaterial, zum Beispiel Türverkleidung |
| 16–22 | Durchsichtige Scheiben |
| 32–38 | Umlackierbare Karosserie |
| 128 | Nabenmitte mit Achshöhe und Z-Position |
| 255 | Mit dem Rad drehendes Teil |

In den ersten drei Gruppen bestimmt der Abstand zum Gruppenanfang das bewegliche Teil. 0 bleibt fest, 1 und 2 stehen für vorn links und rechts, 3 und 4 für hinten links und rechts. 5 bezeichnet die Heckklappe, 6 den zweiten Heckflügel des Land Cruiser. So bezeichnet 17 das Glas der linken Vordertür und 33 deren Außenlack. Alle drei Ecken eines Dreiecks gehören zum selben Teil. Die Achshöhe entspricht dem Rollradius. Die Drehung der Räder in Radiant ergibt sich aus Fahrstrecke geteilt durch Radius.

## Innenraum, Türen und Schatten

[cabin.py](cabin.py) liefert unter anderem Sitze, Armaturen und Lenkrad. [doors.py](doors.py) teilt die Außenhaut an den Türfugen, interpoliert die Normalen an den Schnittkanten und ergänzt Türverkleidungen und Laderaum. Seitentüren drehen um Y, eine nach oben öffnende Heckklappe um X. Ein negativer X-Wert am Heckscharnier kennzeichnet die seitlich angeschlagenen Hecktüren von G 63 und Land Cruiser. Beim Land Cruiser steuert ein Schalter beide Flügel.

[DoorPose](../../android/app/src/main/kotlin/de/nabil/priocar/DoorPose.kt) berücksichtigt nur vorhandene Türen. Die fünf Schaltwerte werden für die Darstellung auf Öffnungsgrade zwischen 0 und 1 abgebildet. Der Übergang dauert bei eingeschalteten Animationen 485 ms für eine Seitentür und 760 ms für das Heck. [Android](../../android/app/src/main/kotlin/de/nabil/priocar/AvatarRenderer.kt) und [WebGL](studio.js) verwenden dieselben [Shader](../../android/app/src/main/assets/garage/). Beide zeichnen zuerst die undurchsichtigen Flächen. Sämtliche Scheibendreiecke stehen am Ende der Datei. Die Renderer zeichnen erst die Rückseiten und dann die Vorderseiten der Scheiben mit vormultiplizierten Farbwerten und Tiefentest.

Der Schatten entsteht aus zwei Projektionen des Netzes. Die senkrechte Projektion erfasst den Abstand zur Fahrbahn einschließlich der Reifenkontakte, die schräge den Schlagschatten. Die Renderer filtern die vier Kanäle unterschiedlich stark und halten das Ergebnis in einer Textur mit 256 × 512 Pixeln. Nachts wird der Schlagschatten schwächer. Kameradrehung, Lackwechsel und rollende Räder verwenden die gespeicherte Textur weiter. Für die Neuberechnung beim Öffnen und Schließen unterscheiden die Renderer pro Tür vier Stellungen einschließlich der beiden Endlagen.

## Türen und Glas prüfen

Das folgende Beispiel erzeugt pro Fahrzeug drei PNG-Dateien. Die erste Ansicht zeigt die geschlossene Karosserie, die zweite die geöffneten Türen und das Heck, die dritte die Rückansicht bei Nacht mit Abblendlicht und Warnblinker.

```sh
OUT="$(mktemp -d)"
POSES='[[-90,79,0,0],[38,54,0,0.1,0,0,1.46,null,0,[1,1,1,1,1]],[-35,64,1,0.1,0,27,2.45,null,0,[0,0,0,0,1]]]' \
  OUT="$OUT" node tools/garage/render.cjs golf6r rs7 lc70 g63
printf '%s\n' "$OUT"
```

Jeder Eintrag in `POSES` entspricht den Argumenten von `draw` in [studio.js](studio.js). Der letzte Parameter enthält die Öffnungsgrade in der Reihenfolge vorn links, vorn rechts, hinten links, hinten rechts, Heck. Bei direkter WebGL-Nutzung erhält `load(bytes, id, roof)` das entpackte Fahrzeug als `Uint8Array` und die Modell-ID für die Lampenanordnung. Für den Land Cruiser ist zusätzlich die entpackte Alphamaske als `Uint8Array` erforderlich.

[AvatarViewTest](../../android/app/src/androidTest/java/de/nabil/priocar/AvatarViewTest.kt) prüft unter anderem die Scheibenreihenfolge, die beweglichen Teile aller zehn Netze und das Öffnen und Schließen im Android-Renderer. [RoadAvatarTest](../../android/app/src/androidTest/java/de/nabil/priocar/RoadAvatarTest.kt) prüft Modellwechsel und Übergänge. [garage_test.dart](../../test/garage_test.dart) prüft, wann die Karte Türmeldungen übernimmt und wieder verwirft.

## Leuchten prüfen

`node tools/garage/check-lights.cjs` rendert alle zehn Modelle mit und ohne Blinklicht, Bremslicht und Abblendlicht. Beim Land Cruiser vergleicht der Test außerdem die gerenderten Schriftzeichen mit der Alphamaske in Leserichtung. Der Test prüft die jeweilige Fahrzeugseite und die Rückkehr zur ursprünglichen Darstellung. Zusätzlich prüft er das automatische Nachtlicht, gemeldetes Ausschalten, den Lichtschein auf der Fahrbahn, Übergänge und transparente Ränder. Die Instrumentierung `FacadeGlowTest` prüft die Wandgeometrie. `FacadeMapTest` verwendet mit `-e facadeMap true` geladene Hamburger Gebäude im Emulator. Die [Quelle der Lampensignale](../../docs/vehicle-inputs.md) wird unabhängig davon getestet.

## Aufnahmen für die Website

[AvatarFilmTest](../../android/app/src/androidTest/java/de/nabil/priocar/AvatarFilmTest.kt) beschreibt die Befehle für die vier Filme der Standardkarte. `-e film lamps` zeigt den Golf mit simulierten Lichtsignalen bei Nacht, `-e film golf` wählt den VW Golf 6 R bei Tag, `-e film day` den 458 Spider und `-e film night` den 911 GT3 RS. Der Test läuft nur auf ausdrücklichen Aufruf. Er setzt auf einem virtuellen Display die Animationszeit in Schritten von 1/60 Sekunde und speichert 960 Bilder. Das ergibt 16 Sekunden mit 60 Bildern pro Sekunde. Die Abspielgeschwindigkeit sagt nichts über die Bildrate des jeweiligen Geräts aus. Anfahrt, Bremsen, Stillstand, Ampelwechsel und Anfahren sind simuliert. Die Karte verwendet reale Hamburger Kartendaten. Bei einer Veröffentlichung müssen diese Angaben und die Kartenquellen sichtbar bleiben.

## Referenzen für die Modellierung

Für Seitenlinie, Glasflächen, Überhänge, Radstand und Anbauteile dienten unter anderem die folgenden Aufnahmen und Maßzeichnungen als Orientierung. Die App und ihre Website verwenden die eigenen Netze. Die Referenzfotos sind in beiden nicht enthalten.

* [911 GT3 RS, Konfiguratorbilder](https://www.concoursvehicles.co.uk/wp-content/uploads/2024/02/Porsche-911-992-GT3-RS-For-Sale.pdf#page=12) · [458 Spider, offen](https://www.premierfinancialservices.com/car-review/model-masterpiece-ferrari-458-spider/) und [Abmessungen](https://di-uploads-development.s3.us-east-1.amazonaws.com/ferrarioflongisland/uploads/2020/02/458spider.pdf#page=26)
* [Land Cruiser 76](https://www.carexpert.com.au/car-reviews/2024-toyota-landcruiser-70-series-v8-review) · [AMG G 63](https://www.caranddriver.com/photos/g65593360/2025-mercedes-amg-g63-test-exterior-gallery/) · [AMG S 63](https://www.caranddriver.com/photos/g42157668/2023-mercedes-amg-s63-e-performance-gallery/) · [BRABUS BODO](https://www.brabus.com/_Resources/Persistent/9/9/f/5/99f53ea02591f316480a2143d428c13a87e0a29d/BRABUS%20BODO_web%20%2841%29-992x661.jpg)
* [Golf VI R, Karosserie und Details](https://autocatalogarchive.com/wp-content/uploads/2019/06/VW-Golf-R-2010-UK.pdf#page=4) · [Abmessungen und Räder](https://www.volkswagen.co.uk/idhub/content/dam/onehub_pkw/importers/gb/downloads/brochures/used-cars/golf-vi/vw_golf_mk6_2009-2013_july_2012.pdf#page=46) · [Bremsen](https://www.volkswagen-newsroom.com/en/the-golf-r-international-driving-presentation-ellmau-2010-2348/sport-chassis-of-the-golf-r-2378)
* [RS 3 Sportback](https://www.topgear.com/car-reviews/audi/rs3) · [RS 6 Avant](https://www.caranddriver.com/photos/g34631110/2021-audi-rs6-avant-by-the-numbers-gallery/) · [RS 7 Sportback](https://www.caranddriver.com/photos/g35032935/2021-audi-rs7-sportback-by-the-numbers-gallery/)
