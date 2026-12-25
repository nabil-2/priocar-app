# Hamburg in 3D

Beide Ausgaben von PrioCar enthalten die [520 Stationen der Tour in allen 104 Hamburger Stadtteilen](#alle-orte) mit ihren 3D-Modellen. Du kannst direkt zum Bergedorfer Schloss oder zum Reetdachhof in Gut Moor springen. Unter **Fahrt & Daten → Grafik & GPS → Hamburg in 3D** siehst du, welche Ausgabe installiert ist.

* **Lite** enthält die Tourmodelle. Außerhalb der Tour zeigt die Karte die üblichen Gebäude der Grundkarte.
* **Full** enthält **250.000 weitere Gebäude**. Zu den bisherigen 50.000 kommen 200.000 weitere hinzu. Zoome in Rahlstedt oder Langenhorn bis auf Straßenniveau und neige die Karte mit zwei Fingern. Beim Drehen erkennst du einzelne Dachformen, Fassaden und Innenhöfe.

Die Auswahl gilt auch für das Android-Radio und Android Auto. Beim [Wechsel zwischen den Ausgaben](../README.md#lite-und-full-bauen) per Update bleiben die Einstellungen und gespeicherten Orte erhalten.

[![Die Elbphilharmonie am Wasser, mit dem Backsteinsockel, der Glasfassade und dem gewellten Dach](screens/city-harbour.png)](screens/city-harbour.png)

## Häuser zwischen den Tourstationen

Die Aufnahmen zeigen die zusätzlichen Modelle aus Full.

| Ansichten bei Tag | Ansichten bei Nacht |
| --- | --- |
| [![Fassaden und Innenhöfe an der Außenalster](gallery/media/small/st-georg-day.webp)](gallery/media/st-georg-day.webp) | [![Leuchtende Fenster über den Straßen von St. Georg](gallery/media/small/st-georg-night.webp)](gallery/media/st-georg-night.webp) |
| [![Fehnweg in Langenhorn bei Tag](gallery/media/small/langenhorn-day.webp)](gallery/media/langenhorn-day.webp) | [![Fehnweg in Langenhorn bei Nacht](gallery/media/small/langenhorn-night.webp)](gallery/media/langenhorn-night.webp) |
| [![Pidder-Lüng-Weg in Rahlstedt bei Tag](gallery/media/small/rahlstedt-day.webp)](gallery/media/rahlstedt-day.webp) | [![Pidder-Lüng-Weg in Rahlstedt bei Nacht](gallery/media/small/rahlstedt-night.webp)](gallery/media/rahlstedt-night.webp) |
| [![Ginsterstieg in Rissen bei Tag](gallery/media/small/rissen-day.webp)](gallery/media/rissen-day.webp) | [![Ginsterstieg in Rissen bei Nacht](gallery/media/small/rissen-night.webp)](gallery/media/rissen-night.webp) |
| [![Fernblick in Marmstorf bei Tag](gallery/media/small/marmstorf-day.webp)](gallery/media/marmstorf-day.webp) | [![Fernblick in Marmstorf bei Nacht](gallery/media/small/marmstorf-night.webp)](gallery/media/marmstorf-night.webp) |
| [![Rote Speichergebäude am Wasser in der HafenCity](gallery/media/small/hafencity-day.webp)](gallery/media/hafencity-day.webp) | [![Kirchturm und Häuser am Bergedorfer Hafen](gallery/media/small/bergedorf-night.webp)](gallery/media/bergedorf-night.webp) |
| [![Rund um die Binnenalster bei Tageslicht](gallery/media/small/innenstadt-day.webp)](gallery/media/innenstadt-day.webp) | [![Dieselbe Übersicht mit Straßen- und Fensterbeleuchtung](gallery/media/small/innenstadt-night.webp)](gallery/media/innenstadt-night.webp) |

Tippe auf ein Bild für die volle Auflösung. Die [Galerie](../tools/gallery/README.md) zeigt 16 Straßenansichten, fünf Übersichten und vier Ansichten der Erde. Du kannst dieselbe Stelle bei Tag und Nacht vergleichen und in der Stadt die Gebäude ausblenden. Die interaktive Karte zeigt für jeden Stadtteil, wie viele neue Modelle er enthält.

PrioCar Full 2.33.0, Android-16-Emulator, simulierte Kamerapositionen vom 25. Dezember 2026. Grundkarte von [OpenFreeMap](https://openfreemap.org/), © [OpenMapTiles](https://openmaptiles.org/) und © [OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright). Wände und Dachflächen aus dem [Hamburger 3D-Stadtmodell](https://suche.transparenz.hamburg.de/dataset/3d-gebaeudemodell-lod3-0-hh-hamburg17) mit Vermessungsstand 2020. Die Anordnung der Fenster und die Beleuchtung sind simuliert.

Auf der Übersicht siehst du vereinfachte Baukörper und nachts einzelne Lichtpunkte. Beim Hineinzoomen lädt PrioCar die detaillierten Modelle aus der App. Die Karte bevorzugt nahe Häuser im Blickfeld. Verschiebst du die Karte schnell, können die Fenster und Dachformen einen Moment später erscheinen. Mit **3D-Gebäude** im Ebenenmenü wechselst du zu den Grundrissen.

Für die [Auswahl](../tools/landmarks/region/README.md) zählen unter anderem die Nähe zu wichtigen Straßen, Größe und Höhe, öffentliche Einrichtungen und Sehenswürdigkeiten. Auch am Stadtrand wurden Gebäude ausgewählt. Die 250.000 zusätzlichen Häuser erscheinen direkt auf der Karte. Die Suche der Tour führt zu den 520 Stationen mit eigenen Kamerapositionen.

Die Auswahl verteilt sich auf alle sieben Bezirke und 103 Stadtteile. Nur Neuwerk liegt außerhalb des städtischen 3D-Datensatzes. Dort zeigt die Tour weiterhin den von Hand modellierten Leuchtturm.

Für die feinen Details hält jede Kartenansicht höchstens 24 MiB an Geometrie im Grafikspeicher. Dazu kommen die vereinfachten Baukörper im Bild, bis zu 8 MiB für kürzlich verlassene Kartenausschnitte, die 520 Tourstationen und die Grundkarte.

[![Verteilung der zusätzlichen Gebäude pro 500-Meter-Quadrat. Wandsbek hat mit 70.299 die meisten, Hamburg-Nord mit 26.212 die wenigsten Modelle.](screens/hamburg-model-coverage.svg)](screens/hamburg-model-coverage.svg)

Die [Auswertung](../tools/landmarks/region/distribution.py) ordnet jedes Gebäude über einen Punkt im Grundriss einem Stadtteil zu. Die Rasterfelder verwenden den Schwerpunkt. Stadtmodell und vereinfachte Bezirksgrenzen von der Freien und Hansestadt Hamburg, LGV, [DL-DE/BY 2.0](https://www.govdata.de/dl-de/by-2-0). Auswahl mit © [OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## Rundblick ohne aktive Route

Öffne auf dem Handy oder Android-Radio **Fahrt & Daten → Grafik & GPS → Hamburg in 3D**. Die Tour beginnt an der Elbphilharmonie.

1. Tippe unten auf den Namen oder die **Lupe**. Gib ein Bauwerk, einen Stadtteil oder beides ein. Mit **Mühle** findest du mehrere Orte. **Mühle Reitbrook** führt direkt zur Reitbrooker Mühle. Auch **Muehle** funktioniert.
2. Tippe auf **Alle Bezirke**, um die Auswahl auf einen der sieben Bezirke zu begrenzen. Wähle einen Treffer. Mit den Pfeilen wechselst du danach zwischen den Orten dieses Bezirks. Der Suchtext filtert nur die Trefferliste.
3. Tippe auf die Karte, um die Drehung anzuhalten oder fortzusetzen. Ziehe seitlich zum Drehen, nach oben oder unten zum Neigen. Mit zwei Fingern kannst du zoomen. Oben rechts wechselst du zwischen Tag und Nacht.

Die Wiedergabetaste steuert die Drehung am Ziel. Die Kamerafahrt von Gebäude zu Gebäude bleibt beim Pausieren und nach der Auswahl aus der Liste erhalten. Wenn du während des Übergangs erneut einen Pfeil antippst, fliegt die Kamera von ihrer aktuellen Position zum neuen Ort. Bei deaktivierten Android-Animationen siehst du den Zielort direkt.

Zurück zur ganzen Stadt kommst du über die Lupe. Tippe auf den Bezirksnamen, wähle **Alle Bezirke** und öffne einen Ort. Eine laufende Fahrt behält ihr Ziel. Die Tour lässt deine Kartenquelle und die gespeicherten Anzeigeoptionen unverändert.

| Rathaus und Börse | Volksparkstadion |
| --- | --- |
| [![Hamburger Rathaus mit Turm und Innenhof](screens/city-hall.png)](screens/city-hall.png) | [![Tribünen und Flutlichtmasten des Volksparkstadions](screens/city-stadium.png)](screens/city-stadium.png) |
| [![Chilehaus mit beleuchteten Fenstern](screens/city-kontor.png)](screens/city-kontor.png) | [![Elbphilharmonie bei Nacht](screens/city-dusk.png)](screens/city-dusk.png) |
| Chilehaus bei Nacht | Elbphilharmonie bei Nacht |

Das Rathaus zeigt Version 2.28.0, die übrigen Aufnahmen zeigen Version 2.25.0 im Android-Emulator. Die Kamerapositionen sind simuliert. Die Beleuchtung ist eine gestalterische Annäherung. Sie zeigt weder die aktuelle Gebäudenutzung noch den tatsächlichen Lichtzustand.

## Flaggen an den Rathäusern

Suche in der Tour nach **Hamburger Rathaus** oder **Rathaus Harburg**. Tippe einmal auf die Karte und zoome mit zwei Fingern an die Spitze heran. Auch wenn die Kamera stillsteht, wandern Falten vom Mast zur freien Kante. Drehst du die Karte, siehst du die Rückseite des Tuchs.

| Hamburger Rathaus am Tag | Rathaus Harburg bei Nacht |
| --- | --- |
| [![Palästinensische Flagge oben am Rathausturm](screens/hamburg-flag.webp)](screens/hamburg-flag.webp) | [![Beleuchtete Flagge auf dem Harburger Rathausgiebel](screens/harburg-flag.webp)](screens/harburg-flag.webp) |

Die Aufnahmen stammen aus PrioCar 2.28.0 im Android-16-Emulator. Die Flaggen gehören zur Gestaltung der virtuellen Stadt. Der Wind ist simuliert. Die Karte gibt keine Auskunft über die tatsächliche Beflaggung oder das Wetter vor Ort.

## Aus den sieben Bezirken

Die folgenden Kartenaufnahmen stammen aus PrioCar 2.26.0 im Android-Emulator. Die Kamerapositionen sind simuliert. Ein Klick öffnet das jeweilige Bild.

| Windmühle Johanna · Wilhelmsburg | Bergedorfer Schloss · Bergedorf |
| --- | --- |
| [![Windmühle Johanna in Wilhelmsburg](screens/bezirke/johanna.webp)](screens/bezirke/johanna.webp) | [![Bergedorfer Schloss in Bergedorf](screens/bezirke/schloss.webp)](screens/bezirke/schloss.webp) |

| Altonaer Rathaus · Altona-Altstadt | The Fontenay · Rotherbaum bei Nacht |
| --- | --- |
| [![Altonaer Rathaus in Altona-Altstadt](screens/bezirke/altona.webp)](screens/bezirke/altona.webp) | [![The Fontenay in Rotherbaum](screens/bezirke/fontenay.webp)](screens/bezirke/fontenay.webp) |

| Mundsburg Center · Barmbek-Süd bei Nacht | Christuskirche · Wandsbek |
| --- | --- |
| [![Mundsburg Center in Barmbek-Süd](screens/bezirke/mundsburg.webp)](screens/bezirke/mundsburg.webp) | [![Christuskirche in Wandsbek](screens/bezirke/wandsbek.webp)](screens/bezirke/wandsbek.webp) |

| Stellwerk Alte Süderelbe · Altenwerder | Leuchtturm · Neuwerk bei Nacht |
| --- | --- |
| [![Stellwerk Alte Süderelbe in Altenwerder](screens/bezirke/stellwerk.webp)](screens/bezirke/stellwerk.webp) | [![Leuchtturm in Neuwerk](screens/bezirke/neuwerk.webp)](screens/bezirke/neuwerk.webp) |

| Energiebunker · Wilhelmsburg | Wasserturm · Bergedorf |
| --- | --- |
| [![Energiebunker in Wilhelmsburg](screens/bezirke/energiebunker.webp)](screens/bezirke/energiebunker.webp) | [![Wasserturm in Bergedorf](screens/bezirke/bergedorf.webp)](screens/bezirke/bergedorf.webp) |

## Unterwegs

**3D-Gebäude** ist ab Werk eingeschaltet. Auf dem Handy, dem Android-Radio und in PrioCar Navi unter Android Auto erscheinen die Modelle in der Straßen-, Satelliten- und Geländeansicht von PrioCar. Bei deaktivierter Option zeigt die Karte Grundrisse. Die Medienkarte hat keine eigene Kartenansicht. Die separate Tour auf dem Handy und Android-Radio nutzt immer die PrioCar-Karte.

Die Modelle sind in der App enthalten. Für Straßen, Wasser und die übrige Umgebung brauchst du eine Verbindung oder eine [gespeicherte Karte](offline.md). Die Ansicht zeigt die Bauwerke an ihren Kartenpositionen. Die App startet bei der Vorbeifahrt keinen automatischen Rundflug.

## Herkunft und Genauigkeit

Für die **250.000 zusätzlichen Gebäude** und **498 Stationen** der Tour bilden die vermessenen Dächer, Außenwände und Innenhöfe der Stadt die Grundlage. Die Geometrie beruht auf einer Befliegung von 2020. Bei der Tour dienten Luftbilder von 2026 zum Abgleich zahlreicher Grundrisse und Details. Spätere Änderungen können fehlen. Für **22 Orte** entstanden die Modelle von Hand, darunter die fünf historischen Hauptkirchen, der Hauptbahnhof und beide Fußballstadien. Auch der Leuchtturm Neuwerk gehört dazu. Die Insel liegt außerhalb des städtischen 3D-Datensatzes.

Die Modelle zeigen typische Fenster, Materialien und Lichtstimmungen. Die Höhen beziehen sich auf den jeweiligen Gebäudegrund. Stehen mehrere Gebäude in einem gemeinsamen Kartenobjekt, prüft PrioCar die Überdeckung für jeden Grundriss einzeln. Nahe Häuser können in der Tour wie in der Navigation die Sicht verdecken. Bei abweichenden Grundrissen oder ungenauen Gebäudehöhen sind Überschneidungen möglich.

### Details nach Fotos und Bauzeichnungen

* Die [Solaranlage am Energiebunker](../tools/landmarks/bunker.py) folgt den Aufnahmen von [HHS Planer + Architekten](https://www.hhs.ag/projekte/energiebunker-47) und der [IBA Hamburg](https://www.internationale-bauausstellung-hamburg.de/projekte/energiebunker/projekt/energiebunker.html).
* Die [Mühlenmodelle](../tools/landmarks/mills.py) ergänzen die vermessenen Baukörper um Hauben, Achsen und Flügel. Als Vorlagen dienten die [Bergedorfer Mühle](https://bergedorfer-muehle.de/technik/), die [Reitbrooker Mühle](https://de.wikipedia.org/wiki/Reitbrooker_M%C3%BChle) und die [Windmühle Johanna](https://de.wikipedia.org/wiki/Windm%C3%BChle_Johanna). Die Flügelstellung ist fest.
* Für die [Wassertürme](../tools/landmarks/storage.py) zeigen Bilder aus [Altona](https://de.wikipedia.org/wiki/Wasserturm_%28Bahnbetriebswerk_Hamburg-Altona%29) und [Bergedorf](https://de.wikipedia.org/wiki/Wasserturm_Hamburg-Bergedorf) die schmaleren Schäfte und die umlaufenden Galerien.
* Beim [Stellwerk Alte Süderelbe](../tools/landmarks/signal_box.py) stammen die Dachumrisse aus dem Stadtmodell. [Fotos von Christoph Bellin](https://bildarchiv-hamburg.com/photo/gebaeude-stellwerk-europas-groesstem-containerbahnhof-alte-suederelbe-hamburg-71drYn16F7) zeigen, wie der verglaste Leitstand, seine Stützen und der seitliche Trakt zusammenhängen.
* Beim [Leuchtturm Neuwerk](../tools/landmarks/neuwerk.py) dienten der [Bauforschungsbericht von Winterfuchs, 2023, S. 16](https://immobilien-lig.hamburg.de/resource/blob/780910/907dc7d0bfb98aa379b38bb009a51007/bauforschung-ergebnisbericht-winterfuchs-2023-data.pdf#page=16) und [Ansichten aus mehreren Richtungen](https://commons.wikimedia.org/wiki/Category:Leuchtturm_Neuwerk) als Vorlagen für Außentreppe, Kupferdach und Laterne.

### Datenquellen und Lizenzen

* Freie und Hansestadt Hamburg, Landesbetrieb Geoinformation und Vermessung (LGV), [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0). Geometrien und Farben aus dem [3D-Gebäudemodell LoD3.0-HH](https://suche.transparenz.hamburg.de/dataset/3d-gebaeudemodell-lod3-0-hh-hamburg17) wurden angepasst und mit [Luftbildern des LGV](https://suche.transparenz.hamburg.de/dataset/luftbilder-hamburg-dop-zeitreihe-unbelaubt7) verglichen. Die [ALKIS-Verwaltungsgrenzen vom 20. Mai 2026](https://suche.transparenz.hamburg.de/dataset/alkis-verwaltungsgrenzen-hamburg31) ordnen jeden Standort einem Stadtteil und Bezirk zu. Die Modelle enthalten keine Luftbildtexturen.
* Die [Denkmalliste Hamburg](https://suche.transparenz.hamburg.de/dataset/denkmalliste-hamburg17) half bei der Auswahl der Alten Schule Francop und der Hofanlage im Lemsahler Dorfkern. Freie und Hansestadt Hamburg, Kulturbehörde, Denkmalschutzamt, 2013, [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0).
* Gebäudeabgleich und Grundkarte © [OpenStreetMap-Mitwirkende](https://www.openstreetmap.org/copyright), [ODbL](https://opendatacommons.org/licenses/odbl/1-0/). [Hamburg-Auszug von Geofabrik](https://download.geofabrik.de/europe/germany/hamburg.html), [OpenFreeMap](https://openfreemap.org/), © [OpenMapTiles](https://openmaptiles.org/). Die abgeleitete Liste der [ersetzten Gebäude-IDs](../android/app/src/libre/assets/landmarks/replaced.txt) steht unter ODbL 1.0.
* Die [Auswahl der zusätzlichen Gebäude](../tools/landmarks/region/selection.tsv) mit den Kennungen der Stadt und Hinweisen für die Fassadengestaltung steht unter [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Daten vom LGV und von © OpenStreetMap-Mitwirkenden über Geofabrik.
* [MapLibre Native](https://github.com/maplibre/maplibre-native/tree/android-v13.8.0), [BSD-2-Clause](../android/app/src/libre/assets/landmarks/maplibre-LICENSE.md). [Modellbau und Prüfungen](../tools/landmarks/README.md).

## Alle Orte

Öffne einen Bezirk, um die Orte nach Stadtteil zu sehen. Die Namen entsprechen dem [Verzeichnis in PrioCar 2.26.0](../assets/hamburg.json). Ein Ort kann mehrere Gebäude umfassen. Für die Hamburger Sternwarte kannst du drei Teleskopgebäude einzeln auswählen.

<details>
<summary>Altona · 76 Orte in 14 Stadtteilen</summary>

| Stadtteil | Orte |
| --- | --- |
| Altona-Altstadt | Altes Fährterminal Altona • Altes Krankenhaus Altona • Altonaer Rathaus • Cruise Center Altona • Dockland • Ehemalige Knabenarbeitsschule • Evangelisch-reformierte Kirche Altona • Fischauktionshalle • Forum Altona • Gemeindezentrum Sankt Theresien • Hafenklang • Hauptkirche St. Trinitatis • Hochbunker Holstenstraße 75 a • Hochbunker Schomburgstraße • Holsten-Haus • Kristall an der Elbe • Sankt Pauli Kirche • St. Johannis Altona • Technisches Rathaus Altona |
| Altona-Nord | Altonaer Bahnwasserturm • Amtsgericht Altona • Stage Theater Neue Flora • Viktoria-Kaserne |
| Bahrenfeld | Arena am Volkspark • Euler Hermes Campus • Friedhofskapelle Groß Flottbek • Gastwerk Hotel • Landgang Brauerei • NH Hamburg Altona • q.beyond Arena • Steinway-Haus • Volksparkstadion |
| Blankenese | Amtsgericht Blankenese • Blankeneser Kirche • Goßlerhaus • Maria Grün Blankenese • Villa Jako • Wasserwerk Altona |
| Groß Flottbek | Groß Flottbeker Kirche |
| Iserbrook | Villa Mignon |
| Lurup | Bäderland Elbgaustraße • Seniorenzentrum Böttcherkamp • St. Jakobus Lurup • Zwölf-Apostel-Kirche Lurup |
| Nienstedten | Elbschloss Residenz • Internationaler Seegerichtshof • Kirche Nienstedten • Landhaus Baur • Landhaus J. C. Godeffroy |
| Osdorf | Elbe-Einkaufszentrum • Heidbarghof |
| Othmarschen | Bargheer-Museum • Christianeum • Christuskirche Othmarschen • Das Weisse Hotel • Ernst Barlach Haus • Ernst und Claere Jung Stiftung • Glockenturm der Ansgarkirche • Jenisch Haus |
| Ottensen | Altonaer Kaispeicher • Altonaer Museum • Augustinum Hamburg • Christianskirche • Fabrik • Gymnasium Altona • Kreuzkirche Ottensen • Mercado Ottensen • Thalia in der Gaußstraße • Villa im Heine-Park • Zeisehallen |
| Rissen | Haus Rissen • Johanneskirche Rissen |
| Sternschanze | Rote Flora • Wasserturm Sternschanze |
| Sülldorf | Friedhofskapelle Blankenese • St. Michaelskirche Sülldorf |

</details>

<details>
<summary>Bergedorf · 43 Orte in 14 Stadtteilen</summary>

| Stadtteil | Orte |
| --- | --- |
| Allermöhe | Dreieinigkeitskirche Allermöhe • Hufnerhaus Hamburg |
| Altengamme | St. Nicolai Altengamme |
| Bergedorf | Alter Bahnhof Bergedorf • Amtsgericht Bergedorf • Bergedorfer Rathaus • Bergedorfer Schloss • Bergedorfer Windmühle • Bugenhagenkirche Nettelnburg • City-Center Bergedorf · Ost • City-Center Bergedorf · West • Hamburger Sternwarte · Großer Refraktor • Hamburger Sternwarte · Oskar-Lühning-Teleskop • Hamburger Sternwarte · Spiegelteleskop • Hansa-Gymnasium Bergedorf • Hasse-Haus • Kornwassermühle Bergedorf • St. Marien Bergedorf • St. Petri und Pauli Bergedorf • Stuhlrohrhallen • Wasserturm Bergedorf |
| Billwerder | St. Nikolai Billwerder |
| Curslack | Alter Bahnhof Curslack • Rieck Haus • St. Johannis Curslack |
| Kirchwerder | St. Severini Kirchwerder • Zollenspieker Fährhaus |
| Lohbrügge | Auferstehungskirche Lohbrügge • Hamburger Verein für Luftfahrt • Wasserturm Lohbrügge |
| Moorfleet | Bürgerhaus Moorfleet • St. Nikolai Moorfleet |
| Neuallermöhe | Bürgerhaus Allermöhe • Franz-von-Assisi-Kirche |
| Neuengamme | Klinkerwerk der KZ-Gedenkstätte Neuengamme • KZ-Gedenkstätte Neuengamme · Block 1–4 • KZ-Gedenkstätte Neuengamme · Walther-Werke • St. Johannis Neuengamme |
| Ochsenwerder | St. Pankratius Ochsenwerder |
| Reitbrook | Alte Schule Reitbrook • Reitbrooker Mühle |
| Spadenland | Feuerwehr Spadenland |
| Tatenberg | Fährhaus Tatenberg |

</details>

<details>
<summary>Eimsbüttel · 59 Orte in 9 Stadtteilen</summary>

| Stadtteil | Orte |
| --- | --- |
| Eidelstedt | Christuskirche Eidelstedt • Eidelstedt Center • Elisabethkirche • Porsche Zentrum Hamburg Nord-West • St. Gabriel Eidelstedt |
| Eimsbüttel | Apostelkirche Eimsbüttel • Bunker Alardusstraße • Christuskirche • Delphi Showpalast • Emilie-Wüstenfeld-Gymnasium • Gymnasium Kaiser-Friedrich-Ufer • Hamburg-Haus Eimsbüttel • Haus der Zukunft • Jerusalem-Kirche Eimsbüttel • Kaifu-Bad • St. Bonifatius Eimsbüttel • Synagoge Hohe Weide |
| Harvestehude | Anglo-German Club • Bezirksamt Eimsbüttel • Hauptkirche St. Nikolai am Klosterstern • Sophienpalais • St. Andreas Harvestehude • St. Elisabeth Harvestehude • Theater im Zimmer |
| Hoheluft-West | Tabakfabrik Hoheluft |
| Lokstedt | Bürgerhaus Lenzsiedlung • Christ-König-Kirche Lokstedt • DRK Landesgeschäftsstelle Hamburg • Lokstedter Wasserturm • UKE-Akademie für Bildung & Karriere |
| Niendorf | Kirche am Markt Niendorf • Künstlerhaus Sootbörn • Mutzenbecher Villa • Sportzentrum Sachsenweg • Tibarg Center • Villa Brettschneider • Waldschule Niendorf |
| Rotherbaum | Bahnhof Hamburg Dammtor • Budge-Palais • Curio-Haus • Grand Elysée Hamburg • Museum am Rothenbaum – Kulturen und Künste der Welt • Philturm • Slomanburg • St. Johannis Harvestehude • Staats- und Universitätsbibliothek • The Fontenay • Universität Hamburg - Hauptgebäude • Villa Laeisz |
| Schnelsen | Adventskirche • Bait-ur-Rasheed Moschee |
| Stellingen | Alte Hagenbeck’sche Dressurhalle • Fazle-Omar Moschee • ICE-Werk Hamburg-Langenfelde • Park-Hotel Hagenbeck • St. Prokopius Stellingen • Stellinger Kirche • Tropen-Aquarium Hagenbeck • Wasserturm Hamburg-Stellingen |

</details>

<details>
<summary>Hamburg-Mitte · 163 Orte in 19 Stadtteilen</summary>

| Stadtteil | Orte |
| --- | --- |
| Billbrook | STILL · Niederlassung Hamburg |
| Billstedt | Bäderland Billstedt |
| Borgfelde | Berufliche Hochschule Hamburg • Erlöserkirche Borgfelde • Gustav-Radbruch-Haus |
| Finkenwerder | Gorch-Fock-Halle • St. Nikolai Finkenwerder • Zentrum für Angewandte Luftfahrtforschung |
| HafenCity | Campus Tower HafenCity • Cinnamon Tower • Deutsches Zollmuseum • Elbphilharmonie • HafenCity Universität Hamburg • Hafenpolizeiwache Nr. 2 • Internationales Maritimes Museum Hamburg • Kaffeebörse • Kesselhaus • Kühne Logistics University • Marco Polo Tower • Miniatur Wunderland • Oberhafen-Kantine • Speicherstadtmuseum • Speicherstadtrathaus • SPIEGEL-Verlag • Vespucci Haus • Wasserschloss |
| Hamburg-Altstadt | Afrikahaus • Alte Oberfinanzdirektion • Bundesbank Hamburg • Chilehaus • Deichtorcenter • Deichtorhallen • Europa Passage • Flüggerhaus • Hamburger Börse • Hamburger Kunsthalle • Hamburger Rathaus • Haus der Patriotischen Gesellschaft • Haus der Photographie • Helmut-Schmidt-Haus • Hotel Barceló Hamburg • Hulbe-Haus • Kallmorgen Tower • Laeiszhof • Mahnmal St. Nikolai • Meßberghof • Miramar-Haus • Montanhof • Rappolthaus • Sprinkenhof • St. Jacobi • St. Katharinen • St. Petri • Stella-Haus • Thalia Theater • Thaliahof |
| Hamm | Christuskirche Hamm • Elbschloss an der Bille • Ganztagsschule Osterbrook • Hansaburg • Musikbunker Hamburg • Störtebeker-Haus |
| Hammerbrook | Berliner Bogen • Blumengroßmarkt Hamburg • DAK-Zentrale • Doppel-X-Haus • Fruchthof Hamburg • Großmarkthalle Hamburg • Hammaburg • Markthalle Hamburg • Markthalle-Süd |
| Horn | Al-Nour-Moschee • Martinskirche Horn • Volksschule Beim Pachthof |
| Kleiner Grasbrook | Wasserschutzpolizeischule |
| Neustadt | Alsterhaus • Alte Post • Brahms Kontor • Elbhof • Emporio-Haus • Englische Kirche • Finanzbehörde • Gewerbehaus am Holstenwall • Görtz-Palais • Gustaf-Adolfskyrkan • Hamburger Engelsaal • Hamburgische Staatsoper • Hanseatisches Oberlandesgericht • Justizbehörde • Kaisergalerie • Kaufmannshaus • Laeiszhalle Musikhalle Hamburg • Michel · St. Michaelis • Millerntorwache • Museum für Hamburgische Geschichte • Slomanhaus • Sozialgericht Hamburg • Stadthaus • Strafjustizgebäude • Verlagshaus Gruner + Jahr • Vier Jahreszeiten • Ziviljustizgebäude |
| Neuwerk | Leuchtturm Neuwerk |
| Rothenburgsort | Betriebswerkstatt Tiefstack • Gedenkstätte Bullenhuser Damm • Institut für Hygiene und Umwelt • Rothenburgsorter Wasserturm • Sankt Thomas • Schulungszentrum Deichverteidigung • St. Erich Rothenburgsort • WasserForum Hamburg |
| St. Georg | Bieberhaus • Deutsches Schauspielhaus • Dreieinigkeitskirche St. Georg • Hamburg Hauptbahnhof • Handelshof • Hotel Atlantic • Motel One Hamburg-Alster • Museum für Kunst und Gewerbe Hamburg • St. Marien-Dom |
| St. Pauli | Alter Elbtunnel · St. Pauli • Astraturm • Atlantic-Haus • Congress Center Hamburg • Empire Riverside Hotel • Friedenskirche St. Pauli • Heinrich-Hertz-Turm • Hotel Hafen Hamburg • Kirche des Hlg. Johannes von Kronstadt zu Hamburg • Millerntor-Stadion • Operettenhaus Hamburg • Panoptikum • Polizeikommissariat 15 - Davidwache • Rindermarkthalle • Rumbaumsche Schule • Schmidts Tivoli • St. Pauli Theater • St. Pauli-Landungsbrücken • Tanzende Türme • Villa Magdalena K. |
| Steinwerder | Alter Elbtunnel · Südportal • Stage Theater im Hafen Hamburg • Theater an der Elbe |
| Veddel | BallinStadt • Feuerwache Veddel |
| Waltershof | ECL Kontor • Lotsenhaus Seemannshöft • Nautische Zentrale |
| Wilhelmsburg | Altes Gemeindehaus Wilhelmsburg • Behörde für Stadtentwicklung und Wohnen • BIQ · Das Algenhaus • Bürgerhaus Wilhelmsburg • Energiebunker Wilhelmsburg • Inselpark Arena • Kreuzkirche Kirchdorf • Rathaus Wilhelmsburg • Rethe-Speicher • Schule Neuhof • Sprach- und Bewegungszentrum • St. Bonifatius Wilhelmsburg • T-750 Hamburg • Wasserturm Groß Sand • Windmühle Johanna |

</details>

<details>
<summary>Hamburg-Nord · 72 Orte in 13 Stadtteilen</summary>

| Stadtteil | Orte |
| --- | --- |
| Alsterdorf | Alte Küche Alsterdorf • Feuerwache Alsterdorf • Martin-Luther-Kirche Alsterdorf • St. Nicolaus Alsterdorf |
| Barmbek-Nord | Adolf-von-Elm-Hof • Auferstehungskirche Barmbek • Glasmuseum Barmbek • Museum der Arbeit • Wasserturmpalais Barmbek |
| Barmbek-Süd | Alstercity • Amtsgericht Barmbek • Arbeitsgericht Hamburg • Bartholomäus-Therme • Berufliche Schule Uferstraße • Bugenhagenkirche • Griffelkunst-Vereinigung • Hamburger Meile • Heinrich-Groß-Hof • Hochbunker Humboldtstraße • Jugendmusikzentrum Trockendock • Mundsburg Center • St. Sophien Barmbek |
| Dulsberg | Beach Center Hamburg • Dulsberghof • Frohbotschaftskirche Dulsberg |
| Eppendorf | Gymnasium Eppendorf • Köster-Stiftung Eppendorf • Medizinhistorisches Museum Hamburg • St. Anschar Eppendorf • St. Johannis Eppendorf • St. Martinus Eppendorf • Technisches Rathaus Hamburg-Nord |
| Fuhlsbüttel | Gymnasium Alstertal • Hamburg Airport · Terminal 1 • Radisson Blu Hotel, Hamburg Airport • St. Lukas Fuhlsbüttel • Terminal Tango |
| Groß Borstel | Airport Hostel Hamburg • St. Peter Groß Borstel • Stavenhagenhaus |
| Hoheluft-Ost | Neuapostolische Kirche Hoheluft-Ost • St. Markus Hoheluft |
| Hohenfelde | Alstertower • Bäderland Alsterschwimmhalle |
| Langenhorn | Fritz-Schumacher-Schule • Joachim Herz Stiftung |
| Ohlsdorf | Friedhofsverwaltung Ohlsdorf • Kapelle 13 Ohlsdorf • St. Marien Ohlsdorf |
| Uhlenhorst | Gästehaus des Senats • Imam-Ali-Moschee • St. Gertrud Uhlenhorst • U-Bahnhof Mundsburg |
| Winterhude | Allianz-Haus am Kapstadtring • EDEKA-Zentrale • Epiphanienkirche Winterhude • ERGO-Haus am Überseering • Goldbekhaus • Hochbunker Barmbeker Straße • Kampnagel • Komödie Winterhuder Fährhaus • Leichtathletik-Halle • Leonardo Hotel Hamburg City Nord • Matthäuskirche Winterhude • Oval Office • Planetarium Hamburg • Polizeimuseum Hamburg • Polizeitrainingszentrum • Silberling • Sporthalle Hamburg • Stadtparkturm • Telekom-Haus City Nord |

</details>

<details>
<summary>Harburg · 49 Orte in 17 Stadtteilen</summary>

| Stadtteil | Orte |
| --- | --- |
| Altenwerder | St. Gertrud Altenwerder • Stellwerk Alte Süderelbe |
| Cranz | Alte Schule Cranz • Altes Fährhaus Cranz |
| Eißendorf | Apostelkirche Harburg · mittendrin |
| Francop | Alte Schule Francop |
| Gut Moor | Reetdachhof Gut Moor |
| Harburg | Amtsgericht Hamburg-Harburg • Channel Tower Harburg • Christuskirche Harburg • Finanzamt Harburg • Fischhalle Harburg • Harburg Arcaden • Harburg Camii • Harburg Carrée • Harburger Schloss • Kreuzkirche Harburg • Palmspeicher • Phoenix-Center Harburg • Rathaus Harburg • Sammlung Falckenberg • Silo am Schellerdamm • Speicher am Kaufhauskanal • St. Johannis Harburg • St. Maria Harburg • Villa Lammerich |
| Hausbruch | Thomaskirche Hausbruch |
| Heimfeld | Freie Christengemeinde Hamburg-Harburg • Friedrich-Ebert-Halle • Hamburg Innovation Port • Neuapostolische Kirche Hamburg-Harburg • Privathotel Lindtner • St. Paulus Heimfeld |
| Langenbek | Hospiz für Hamburgs Süden |
| Marmstorf | Auferstehungskirche Marmstorf |
| Moorburg | St. Maria Magdalena Moorburg |
| Neuenfelde | St. Pankratius Neuenfelde |
| Neugraben-Fischbek | Alte Fischbeker Schulkate • Auszeit Garni Hotel Hamburg • CU Arena • Michaeliskirche Neugraben • Süderelbe-Einkaufszentrum |
| Neuland | Alte Schule Neuland • ELBCAMPUS |
| Rönneburg | Hanne Darboven Stiftung |
| Sinstorf | Friedhofskapelle Langenbek • Sinstorfer Kirche |
| Wilstorf | St. Franz-Joseph Wilstorf • Wohnpark Außenmühle |

</details>

<details>
<summary>Wandsbek · 58 Orte in 18 Stadtteilen</summary>

| Stadtteil | Orte |
| --- | --- |
| Bergstedt | Alte Mühle an der Saselbek • Bergstedter Kirche • Landhaus Mahr |
| Bramfeld | Gemeindezentrum Osterkirche • Marktplatz Galerie Bramfeld • Osterkirche Bramfeld |
| Duvenstedt | Alte Schule Duvenstedt • Max-Kramp-Haus |
| Eilbek | Friedenskirche Eilbek • Hammonia-Kontor • Versöhnungskirche Eilbek |
| Farmsen-Berne | Deutsche Rentenversicherung Nord • Erlöserkirche Farmsen • Gutshaus Berne • Jugendzentrum Farmsen • Schule Berne |
| Hummelsbüttel | Philemon-Kirche |
| Jenfeld | Einkaufszentrum Berliner Platz • Helmut-Schmidt-Universität |
| Lemsahl-Mellingstedt | Hofanlage im Lemsahler Dorfkern |
| Marienthal | Bezirksamt Wandsbek |
| Poppenbüttel | Alstertal-Einkaufszentrum • Marktkirche Poppenbüttel |
| Rahlstedt | Christophorus-Gemeindezentrum • Dankeskirche Rahlstedt • Dietrich-Bonhoeffer-Kirche Rahlstedt • Friedhofskapelle Rahlstedt • Hamburgische Münze • Haus der Wilden Weiden • Herrenhaus Höltigbaum • Kirche Alt-Rahlstedt • Martinskirche Rahlstedt |
| Sasel | Sasel-Haus |
| Steilshoop | St. Johannis Steilshoop |
| Tonndorf | Tonndorfer Kirche |
| Volksdorf | Amalie Sieveking Krankenhaus • Franksches Kontorhaus • Hospiz Bruder Gerhard • Koralle Volksdorf • Lukaskirche Volksdorf • Spiekerhus Volksdorf • Walddörfer-Gymnasium |
| Wandsbek | Alte Ölmühle Wandsbek • Amtsgericht Wandsbek • Bovehaus • Christuskirche Wandsbek • Heimatmuseum Wandsbek • Hochbunker Von-Hein-Straße • Jungheinrich-Zentrale • Schimmelmann-Mausoleum • St. Joseph Wandsbek • Staatsarchiv Hamburg • Villa Martens |
| Wellingsbüttel | Herrenhaus Wellingsbüttel • Lutherkirche Wellingsbüttel |
| Wohldorf-Ohlstedt | Kleinbahnhof Wohldorf • Wohldorfer Herrenhaus • Wohldorfer Kornmühle |

</details>

## Die 94 Orte

**Archiv der Version 2.24.0 vom 23. Dezember 2026.** Die Bildtafeln zeigen die 94 ursprünglichen Stationen in der damaligen Reihenfolge. Jede Aufnahme zeigt die erste Kameraposition im Android-Emulator auf einer Karte mit 640 × 320 Pixeln und ausgeblendeten Bedienelementen. Zum aktuellen [Verzeichnis mit 520 Orten](#alle-orte).

<details>
<summary>01–16 · Elbphilharmonie bis St. Marien-Dom</summary>

[![Hamburger Wahrzeichen 1 bis 16](screens/hamburg-01.webp)](screens/hamburg-01.webp)
</details>

<details>
<summary>17–32 · St. Katharinen bis Budge-Palais</summary>

[![Hamburger Wahrzeichen 17 bis 32](screens/hamburg-17.webp)](screens/hamburg-17.webp)
</details>

<details>
<summary>33–48 · Alsterschwimmhalle bis Hamburger Kunsthalle</summary>

[![Hamburger Wahrzeichen 33 bis 48](screens/hamburg-33.webp)](screens/hamburg-33.webp)
</details>

<details>
<summary>49–64 · Staatsoper bis Kirche des Heiligen Johannes von Kronstadt</summary>

[![Hamburger Wahrzeichen 49 bis 64](screens/hamburg-49.webp)](screens/hamburg-49.webp)
</details>

<details>
<summary>65–80 · Kühne Logistics University bis Slomanhaus</summary>

[![Hamburger Wahrzeichen 65 bis 80](screens/hamburg-65.webp)](screens/hamburg-65.webp)
</details>

<details>
<summary>81–94 · Sprinkenhof bis Ziviljustizgebäude</summary>

[![Hamburger Wahrzeichen 81 bis 94](screens/hamburg-81.webp)](screens/hamburg-81.webp)
</details>

### Ortsverzeichnis

1. Elbphilharmonie
2. Hamburger Rathaus
3. Michel · St. Michaelis
4. Chilehaus
5. Heinrich-Hertz-Turm
6. Hamburg Hauptbahnhof
7. Planetarium Hamburg
8. Dockland
9. Wasserschloss
10. Mahnmal St. Nikolai
11. Tanzende Türme
12. Volksparkstadion
13. Millerntor-Stadion
14. Marco Polo Tower
15. Alter Elbtunnel · St. Pauli
16. St. Marien-Dom
17. St. Katharinen
18. St. Petri
19. St. Jacobi
20. St. Pauli-Landungsbrücken
21. Fischauktionshalle
22. Speicherstadtrathaus
23. Afrikahaus
24. Alsterhaus
25. Alte Post
26. Altonaer Kaispeicher
27. Arena am Volkspark
28. Astraturm
29. Atlantic-Haus
30. Bahnhof Hamburg Dammtor
31. Brahms Kontor
32. Budge-Palais
33. Bäderland Alsterschwimmhalle
34. Christianskirche
35. Christuskirche
36. Congress Center Hamburg
37. Curio-Haus
38. Deichtorcenter
39. Deichtorhallen
40. Deutsches Schauspielhaus
41. Empire Riverside Hotel
42. Emporio-Haus
43. Englische Kirche
44. Europa Passage
45. Fabrik
46. Finanzbehörde
47. Hamburger Börse
48. Hamburger Kunsthalle
49. Hamburgische Staatsoper
50. Handelshof
51. Hauptkirche St. Nikolai am Klosterstern
52. Hauptkirche St. Trinitatis
53. Haus der Patriotischen Gesellschaft
54. Haus der Photographie
55. Helmut-Schmidt-Haus
56. Hotel Atlantic
57. Hotel Hafen Hamburg
58. Internationales Maritimes Museum Hamburg
59. Justizbehörde
60. Kaffeebörse
61. Kaisergalerie
62. Kaufmannshaus
63. Kesselhaus
64. Kirche des Hlg. Johannes von Kronstadt zu Hamburg
65. Kühne Logistics University
66. Laeiszhalle Musikhalle Hamburg
67. Laeiszhof
68. Lokstedter Wasserturm
69. Meßberghof
70. Montanhof
71. Museum am Rothenbaum – Kulturen und Künste der Welt
72. Museum für Hamburgische Geschichte
73. Museum für Kunst und Gewerbe Hamburg
74. Philturm
75. Polizeikommissariat 15 - Davidwache
76. Rindermarkthalle
77. Rothenburgsorter Wasserturm
78. SPIEGEL-Verlag
79. Sankt Pauli Kirche
80. Slomanhaus
81. Sprinkenhof
82. Stadthaus
83. Stage Theater Neue Flora
84. Stage Theater im Hafen Hamburg
85. Strafjustizgebäude
86. Thalia Theater
87. Theater an der Elbe
88. Universität Hamburg - Hauptgebäude
89. Vespucci Haus
90. Vier Jahreszeiten
91. Wasserturm Hamburg-Stellingen
92. Wasserturm Sternschanze
93. Zeisehallen
94. Ziviljustizgebäude
