# Kartenansicht und Verkehrslage

Tippe auf das Ebenensymbol am Kartenrand. Auch bei laufender Navigation wechselst du so zwischen Straßenkarte, Satellitenbild und Gelände und schaltest 3D-Gebäude ein oder aus. Das Info-Symbol öffnet die Quellen und Lizenzen.

Mit **Blitzer** blendest du [die bekannten Standorte des Kartenausschnitts](design.md#feste-blitzer-auf-der-karte) direkt auf der Hauptkarte ein und aus. Der Schalter steuert auch die Warnungen. Richte die Quelle im Stand ein. In Deutschland vor der Fahrt ausschalten.

Für weitere Einstellungen öffne **Fahrt & Daten → Grafik & GPS → Kartenansicht**. Wähle **Standard**, **Satellit** oder **Gelände**. Die Schalter **3D-Gebäude** und **Verkehrslage** gelten unabhängig von dieser Auswahl. Beim ersten Start ist die Straßenkarte mit 3D-Gebäuden aktiv, die Verkehrslage ist ausgeblendet.

## Ohne Google-Schlüssel

Die Auswahl gilt auf dem Handy, direkt auf einem Android-Radio und für die Karte in [PrioCar Navi](android-auto.md). Die Medienkarte zeigt keine Karte. Alle drei Ansichten verwenden Straßen, Namen und Gebäude aus [OpenStreetMap](https://www.openstreetmap.org/copyright) über [OpenFreeMap](https://openfreemap.org/) und [OpenMapTiles](https://openmaptiles.org/).

| Ansicht | Was du siehst |
|---|---|
| **Standard** | Die Straßenkarte im hellen oder dunklen Design. Das ist auch die Ansicht für [Offlinekarten](offline.md). |
| **Satellit** | Ein weltweites Mosaik aus Satellitenaufnahmen mit Straßen und Namen. In Deutschland erscheinen beim Hineinzoomen [höher aufgelöste Luftbilder der Länder](aerial.md). Das Aufnahmejahr kann vom heutigen Straßenverlauf abweichen. |
| **Gelände** | Höhenlinien und Schattierung zeigen Hügel und Täler. Bei passenden Kartenmaßstäben siehst du die Höhe von Gipfeln und Pässen in Metern. Neige die Karte mit **3D** oder auf dem Handy mit zwei Fingern. In der geneigten Ansicht folgen Karte und Route gemeinsam dem Höhenprofil. |

Wenn du auf dem Handy die freie Karte ganz herauszoomst, erscheint die Erde als Kugel. Bei einer Route oder einem gewählten Ziel bleibt die Karte flach, damit auch lange Strecken und alle Stopps sichtbar bleiben. Die Tagesansicht zeigt die [Blue Marble vom August 2004](https://science.nasa.gov/earth/earth-observatory/blue-marble-next-generation/base-topography-bathymetry/), die Nachtansicht die [Black Marble von 2016](https://science.nasa.gov/earth/earth-observatory/earth-at-night/maps/). Die Bilder von NASA Earth Observatory sind in der App enthalten. PrioCar lädt nur das gerade benötigte Bild in den Grafikspeicher.

<p>
  <img src="screens/earth-day.png" width="370" alt="Blaue Atmosphäre und Tageslicht über Europa, Afrika und dem Atlantik">
  <img src="screens/earth-night.png" width="370" alt="Die Erde bei Nacht mit beleuchteten Städten in Europa und entlang des Nils">
</p>

Kartenausschnitte aus dem Android-Emulator vom 25. Dezember 2026 mit simulierter Kameraposition. Bilddaten von NASA Earth Observatory.

Im Nachtmodus überlappen sich mehrere Maßstäbe. Aus der Ferne siehst du die Lichter des Satellitenbildes. In der Region und der Stadt schätzt PrioCar die Beleuchtung anhand der Orte, der Landnutzung und der Straßen. Bei den Hamburger Wahrzeichen bleiben Lichtpunkte aus den echten Modellfenstern auch dann erhalten, wenn die einzelnen Fenster zu klein zum Zeichnen sind. Die Lichter zeigen keine aktuellen Messungen.

<p>
  <img src="screens/hamburg-night-streets.png" width="49%" alt="Beleuchtete Straßen entlang des Hamburger Hafens">
  <img src="screens/hamburg-night-region.png" width="49%" alt="Lichter um Hamburg, Lübeck und Bremerhaven bei größerer Entfernung">
</p>

PrioCar 2.30 im Android-16-Emulator am 25. Dezember 2026 mit simulierter Kameraposition. Kartendaten von [OpenFreeMap](https://openfreemap.org/), © [OpenMapTiles](https://openmaptiles.org/) und © [OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

Auf der Standardkarte können Gebäude das [3D-Fahrzeug](vehicles.md#größe-auf-der-karte) verdecken. Verdeckte Streckenabschnitte erscheinen als hellere, durchscheinende Linie auf der Fassade. Auf der Straße bleibt die Linie kräftig blau. Die Live-Ampel dreht und bewegt sich mit der Karte. Auch beim Neigen bleibt sie an der Haltelinie verankert.

Die Straßen der Geländekarte haben tagsüber und nachts die gleichen Farben wie auf der Standardkarte. Auf der Geländekarte nimmt die Überhöhung am Rand und bei kurzen Sichtweiten ab. In Hamburg prüft die App die Höhendaten entlang des 10. Längengrads auf einen schmalen, wiederkehrenden Einbruch. Erkennt sie das Muster, interpoliert sie die betroffenen Höhen für Schattierung und Gelände aus den Nachbarwerten.

**3D-Gebäude** zeigt die in der Karte erfassten Baukörper. Lite und Full enthalten die [520 Tourstationen in allen sieben Bezirken und 104 Stadtteilen](hamburg-3d.md#alle-orte). In Full siehst du beim Hineinzoomen zusätzlich [250.000 Hamburger Gebäude](hamburg-3d.md) mit eigenen Modellen. Neige die Karte, um zum Beispiel die Flügel der Reitbrooker Mühle oder die Solaranlage am Energiebunker in Wilhelmsburg zu sehen.

Auf dem Handy und Android-Radio kannst du unter **Fahrt & Daten → Grafik & GPS → Hamburg in 3D** eine [Tour](hamburg-3d.md#rundblick-ohne-aktive-route) öffnen. Tippe auf die Lupe und suche nach einem Bauwerk oder Stadtteil. Über **Alle Bezirke** kannst du die Tour auf einen Bezirk eingrenzen. Die Modelle sind in der App enthalten. Für die Umgebung brauchst du eine Verbindung oder eine [Offlinekarte](offline.md).

Straßen und Verkehrsfarben liegen unter den Gebäuden. Straßennamen brauchen ausreichend Platz zwischen den Häusern. In engen Straßen siehst du deshalb in der geneigten Ansicht weniger Namen. Die aktive Route und die Markierungen bleiben über den Gebäuden sichtbar.

Für die übrigen Gebäude gilt die jeweilige Kartenabdeckung. Die Höhe ist teilweise geschätzt. In Hamburg übernimmt PrioCar bei nahen Gebäuden die [Farben der Dachflächen](../android/app/src/libre/kotlin/de/nabil/priocar/PhotoRoofs.kt) aus bereits geladenen Luftbildern. Dafür fallen keine zusätzlichen Bildabrufe an. Die Fassaden bleiben vereinfacht. Fehlen Bilder oder geeignete Gebäudeumrisse, bleiben die üblichen Kartenfarben erhalten.

## Höhenlinien und Relief

Die Linien verbinden Punkte gleicher Höhe. Je näher die Linien beieinanderliegen, desto steiler ist das Gelände. Die Abstände in Höhenmetern passen sich dem Kartenmaßstab an. PrioCar berechnet die [Höhenlinien](../android/app/src/libre/kotlin/de/nabil/priocar/ContourLines.kt) auf dem Gerät aus denselben Höhendaten wie das Relief. Wenn du die Karte stark neigst, blendet PrioCar die Höhenangaben aus.

Das [Geländemodell](../android/app/src/libre/kotlin/de/nabil/priocar/TerrainMesh.kt) verwendet Höhen relativ zur Kartenmitte. Der Höhenfaktor passt sich dem sichtbaren Ausschnitt an. Er reicht von 0,36 auf kurze Entfernung bis 1,75 im Überblick. Die Darstellung glättet steile Flanken und läuft zum Bildrand aus, damit Straßen und Ziele bedienbar bleiben. Bei fehlenden Höhenwerten oder auf Geräten ohne passende Grafikunterstützung bleibt die Karte flach. Die Schattierung funktioniert unabhängig von der 3D-Ansicht. Steigungen oder Durchfahrtshöhen lassen sich daraus nicht ablesen.

<p><img src="screens/terrain-stelvio.png" width="49%" alt="Stilfser Joch mit Passhöhe und Höhenlinien"> <img src="screens/terrain-alps.png" width="49%" alt="Blick über den Eibsee zur Zugspitze"></p>

<img src="screens/aerial-hamburg.png" width="480" alt="Die Dachfarben des Hamburger Rathauses aus den Luftbildern des LGV">

Die Aufnahmen zeigen simulierte Standorte im Android-Emulator. Die beiden Geländekarten stammen aus PrioCar 2.25.0. Höhen von Mapzen mit Copernicus EU-DEM, Luftbilder Hamburg DOP 2026 vom LGV, [Datenlizenz Deutschland 2.0](https://www.govdata.de/dl-de/by-2-0). EOxCloudless [https://cloudless.eox.at](https://cloudless.eox.at) by [EOX IT Services GmbH](https://eox.at) (Contains modified Copernicus Sentinel data 2025) · [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).

## Verkehrslage

Öffne **Kartenebenen → Verkehrslage** auf der Hauptkarte. Den gleichen Schalter findest du unter **Fahrt & Daten → Grafik & GPS → Verkehrslage**. In der Routenvorschau kannst du die Farben auch direkt über das Ampelsymbol **Verkehr anzeigen** oder **Verkehr ausblenden** umschalten.

Der Schalter steuert die Darstellung auf der Karte. Die [Verkehrsschätzung für die Route](#verkehr-auf-der-route) lässt sich unabhängig davon einstellen. Die [Ampelprognose](forecast.md) bezieht ihre Daten aus einem eigenen Dienst. Eine farbig markierte Straße sagt nichts darüber aus, ob dort Ampeldaten verfügbar sind.

### Stadtverkehr ohne Schlüssel

Auf der Standardkarte und in **PrioCar Navi** siehst du in **Hamburg und Teilen des Umlands, Köln, Bordeaux, Nantes und Barcelona** die gemeldete Verkehrslage. Grün bedeutet fließenden Verkehr, Orange dichten Verkehr, Rot stockenden Verkehr und Dunkelrot Stau. Köln meldet keine eigene Stufe für dichten Verkehr. Eine Straße ohne Farbe kann auch bedeuten, dass dort Messwerte fehlen. Zoome näher heran, um kleinere Straßen zu sehen. Bei größerem Ausschnitt erscheinen im Raum Hamburg vor allem Autobahnen und Hauptverkehrsstraßen.

**Keine Farben zu sehen?** Öffne das Ebenenmenü. Die Zeile unter **Verkehrslage** gibt je nach Situation einen Hinweis zum Zoomen, zur regionalen Abdeckung oder zum Abruf. Im Offline-Modus ist die Ebene pausiert. Bei Erfolg siehst du die Stadt, die Zahl der Abschnitte im abgerufenen Gebiet und die Uhrzeit der neuesten Messung in deiner Ortszeit. In Köln steht dort die Abrufzeit. Der abgerufene Bereich kann über den sichtbaren Kartenausschnitt hinausgehen. Ein Abschnitt entspricht einem gemeldeten Linienzug. Die beiden Richtungen einer Straße können einzeln gezählt werden.

<img src="screens/traffic-menu.png" width="260" alt="Eingeschaltete Verkehrslage mit den zuletzt abgerufenen Hamburger Straßenabschnitten und Uhrzeit">
<img src="screens/traffic-main.png" width="260" alt="Verkehrsfarben auf der Hauptkarte in Hamburg ohne TomTom">

Aufnahmen vom 26. Dezember 2026 im Android-Emulator. Verkehrslage Hamburg, Freie und Hansestadt Hamburg, Behörde für Verkehr und Mobilitätswende. Darstellung angepasst, [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0).

Die [Hamburger Verkehrslage](https://suche.transparenz.hamburg.de/dataset/verkehrslage-hamburg17) ist über zwei städtische Schnittstellen verfügbar. Bei einer Zeitüberschreitung, einem Verbindungsfehler, HTTP 502 bis 504, einer unlesbaren Antwort oder ausschließlich überalterten Messungen kann PrioCar einmal zur anderen Schnittstelle wechseln. Der [Geodienst](https://geodienste.hamburg.de/wfs_hh_verkehrslage?SERVICE=WFS&REQUEST=GetCapabilities) erhält denselben gerundeten Ausschnitt und die gleiche Auswahl an Straßenklassen. Nach dem Wechsel wird er bis zu drei Minuten bevorzugt. Für beide Anfragen zusammen sind bis zu 14 Sekunden vorgesehen. Berechtigungsfehler und Anfragelimits lösen keinen Wechsel aus. Scheitert die Aktualisierung, bleiben zuvor angezeigte und noch gültige Messungen höchstens bis zu ihrem ursprünglichen Ablauf sichtbar. PrioCar versucht den Abruf bei aktiver Karte automatisch erneut.

Die Google Routes API liefert [Verkehr für berechnete Strecken](https://developers.google.com/maps/documentation/routes/traffic_on_polylines). Ein Routes-Schlüssel schaltet deshalb keine regionalen Straßenfarben frei. Das Aktivieren der Verkehrslage löst auch keine kostenpflichtige Routenabfrage aus.

Hamburg aktualisiert die Werte etwa alle fünf Minuten. Für Hamburg, Bordeaux, Nantes und Barcelona blendet PrioCar Messungen ab einem Alter von zwölf Minuten aus. Für Barcelona zählt der aktuelle Zustand des Abschnitts, die 15-Minuten-Prognose bleibt unberücksichtigt. Köln liefert keine Zeitstempel für einzelne Abschnitte. PrioCar verwendet eine Antwort aus Köln höchstens zehn Minuten. Die Messung selbst kann älter sein.

<p><img src="screens/traffic-hamburg.png" width="520" alt="Hamburger Innenstadt mit grün und orange markierten Straßen"></p>

Aufnahme im Emulator vom 23. Dezember 2026 mit Daten der Freien und Hansestadt Hamburg, Behörde für Verkehr und Mobilitätswende. Darstellung angepasst, [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0).

### International mit TomTom

<img src="screens/traffic-source.png" width="260" alt="Ältere Anbieterauswahl mit offenen Verkehrsdaten und Einrichtung von TomTom und Google">

Die Aufnahme vom 23. Dezember 2026 zeigt die frühere Anbieterauswahl. Die Einstellungen der Routes API findest du heute direkt unter **Fahrt & Daten**.

Für deine persönliche Nutzung auf der Standardkarte (MapLibre) und in Android Auto kannst du einen eigenen Schlüssel für die **TomTom Traffic API** hinterlegen. Prüfe vorab die [Abdeckung von Traffic Flow](https://docs.tomtom.com/traffic-api/documentation/tomtom-maps/v1/product-information/market-coverage) und die [Preise und Freikontingente](https://docs.tomtom.com/pricing). Je nach Tarif und Zahl der abgerufenen Kartenkacheln können bei TomTom Kosten entstehen.

1. Öffne am Handy **Fahrt & Daten → Grafik & GPS → Verkehrsdaten**. Unter dem Schalter steht die aktuell ausgewählte Quelle. Für die offenen Hamburger Daten kannst du es dabei belassen. Für einen eigenen Schlüssel tippe auf **TomTom einrichten**.
2. Füge deinen TomTom-Schlüssel ein und tippe auf **Speichern und aktivieren**. Damit schaltest du auch die Verkehrslage ein.
3. Öffne die gewünschte Gegend auf der Standardkarte. TomTom prüft den Schlüssel bei der ersten Kartenanfrage. Die Verkehrsfarben kommen jetzt auch in den fünf genannten Städten von TomTom. Sie zeigen, wie schnell der Verkehr im Vergleich zur freien Fahrt auf diesem Abschnitt fließt.

Fehlen die Farben, öffne **Verkehrsdaten** erneut. Dort findest du Hinweise zu einem abgelehnten Schlüssel, einem erreichten Anfragelimit oder Verbindungsproblemen. Bei einem Fehler oder fehlender Abdeckung wechselt PrioCar nicht automatisch zu einer anderen Quelle. Wähle **TomTom-Schlüssel löschen → Löschen**, um wieder die städtischen Meldungen zu verwenden.

## Verkehr auf der Route

In der Routenvorschau zeigt **Verkehr, Abfahrt & Kosten** die Quelle für die gewählte Strecke und bei verfügbaren Daten den Stand der Schätzung. Die farbigen Abschnitte auf der Route markieren zähen Verkehr und Stau. Der Hinweis nennt den ungefähren Beginn und die Länge. Die Ursache der Verzögerung ist daraus nicht ersichtlich.

1. Bei aktivierter [Google Maps Routes API](navigation.md#verkehr-und-routes-api-einrichten) prüft PrioCar, ob die erhaltene Linie dem gewählten Straßenverlauf folgt. Die Differenz zur Referenzzeit bezieht sich auf diesen Weg.
2. Fehlt eine passende Google-Prognose, wertet PrioCar bei aktiver Option **Fahrt & Daten → Verkehr & Routes API → Offene Verkehrsdaten** die Meldungen aus Hamburg, Köln, Nantes, Bordeaux und Barcelona aus. Der Schalter ist anfangs eingeschaltet. Die Abfrage ist unabhängig von der sichtbaren Verkehrsebene und von TomTom.
3. Die Städte melden Verkehrsstufen. PrioCar [ordnet sie auf dem Gerät](../lib/drive/city_traffic.dart) den örtlich passenden Abschnitten auf bis zu 16 km voraus zu. Auf diesen Abschnitten verwendet das [Rechenmodell](../lib/drive/traffic_match.dart) für zähen Verkehr 25 km/h, für Stau 8 km/h. Das sind Annahmen. Ist die Strecke laut Router ohnehin langsamer, entsteht kein zusätzlicher Aufschlag. Auf allen übrigen Abschnitten bleibt die Streckenzeit maßgeblich.

Bei einer längeren Fahrt kann sich die Schätzung deshalb erst ändern, wenn du in die Nähe eines erfassten Abschnitts kommst. Ohne ausreichende Meldungen bleibt die [eigene Ankunftsschätzung](route-options.md#ankunftszeit-am-ziel).

## Verbindung und Datenquellen

Mit **Nur offline suchen und routen** zeigt PrioCar auf der eigenen Karte und in Android Auto die Straßenkarte ohne Satellitenbilder, Geländedaten und Verkehrsfarben. Diese Zusatzdaten gehören nicht zum Download. Automatische Google-Routenanfragen und die städtische Verkehrsschätzung pausieren.

Online erhalten die jeweiligen Kartendienste Anfragen für den sichtbaren Kartenausschnitt. Daraus lässt sich ableiten, welche Gegend du betrachtest. Für die [städtische Verkehrslage](../android/app/src/libre/kotlin/de/nabil/priocar/TrafficFlow.kt) erhält Hamburg einen gerundeten Kartenausschnitt. In Köln, Bordeaux, Nantes und Barcelona ruft PrioCar die jeweilige Übersicht ohne Standortkoordinaten ab. Bei aktivierter TomTom-Verkehrslage gehen Anfragen für die Kartenkacheln mit deinem Schlüssel an TomTom.

* **Satellit** · EOxCloudless [https://cloudless.eox.at](https://cloudless.eox.at) by [EOX IT Services GmbH](https://eox.at) (Contains modified Copernicus Sentinel data 2025). Die [kostenlose Lizenz](https://cloudless.eox.at/license-non-commercial) gilt für nicht kommerzielle Nutzung unter [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).
* **Luftbilder in Deutschland** · [Quellen, Lizenzen und Auflösung nach Bundesland](aerial.md). Beim Hineinzoomen fragt PrioCar passende Landesdienste mit dem jeweiligen Kachelausschnitt an. An Grenzen können mehrere Dienste beteiligt sein.
* **Luftbilder Hamburg** · [DOP 2026](https://suche.transparenz.hamburg.de/dataset/luftbilder-hamburg-dop-zeitreihe-unbelaubt7), Freie und Hansestadt Hamburg, Landesbetrieb Geoinformation und Vermessung. Farben und Darstellung angepasst. [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0).
* **Gelände** · Weltweite Höhendaten aus [Mapzen Terrain Tiles auf AWS](https://registry.opendata.aws/terrain-tiles/). Die [Quellen und Lizenzen von Tilezen](https://github.com/tilezen/joerd/blob/master/docs/attribution.md) unterscheiden sich je nach Gebiet.
* **[Verkehrslage Hamburg](https://suche.transparenz.hamburg.de/dataset/verkehrslage-hamburg17)** · Freie und Hansestadt Hamburg, Behörde für Verkehr und Mobilitätswende. Darstellung angepasst. [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0).
* **[Verkehrsaufkommen Köln](https://ckan.open.nrw.de/dataset/verkehrsaufkommen-stadt-koln-k)** · Amt für Verkehrsmanagement Stadt Köln. [Datenlizenz Deutschland – Zero 2.0](https://www.govdata.de/dl-de/zero-2-0).
* **[État du trafic en temps réel](https://datahub.bordeaux-metropole.fr/explore/dataset/ci_trafi_l/)** · Bordeaux Métropole. Farben und Darstellung angepasst. [Licence Ouverte](https://www.etalab.gouv.fr/wp-content/uploads/2014/05/Licence_Ouverte.pdf).
* **[Fluidité des axes routiers de Nantes Métropole](https://data.nantesmetropole.fr/explore/dataset/244400404_fluidite-axes-routiers-nantes-metropole/)** · Nantes Métropole. Farben und Darstellung angepasst. [Open Database License](https://opendatacommons.org/licenses/odbl/1-0/).
* **Barcelona** · Ajuntament de Barcelona, Open Data BCN. [Aktuelle Verkehrslage](https://opendata-ajuntament.barcelona.cat/data/en/dataset/trams) mit den [Straßenabschnitten](https://opendata-ajuntament.barcelona.cat/data/en/dataset/transit-relacio-trams) verknüpft und farblich angepasst. [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
* **[TomTom Traffic Flow](https://docs.tomtom.com/traffic-api/documentation/tomtom-maps/v1/traffic-flow/raster-flow-tiles)** · © TomTom. Für die Nutzung mit eigenem Schlüssel gelten die Bedingungen deines TomTom-Kontos.
