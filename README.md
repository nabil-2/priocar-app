# PrioCar für Android

[Routenplanung](docs/planner.md) · [Kartenansichten](docs/map-layers.md) · [Hamburg in 3D](docs/hamburg-3d.md) · [Offlinekarten](docs/offline.md) · [Fahransicht](docs/design.md) · [Funktionen](docs/ideas.md) · [Testprotokoll](docs/checks.md)

PrioCar plant Routen mit Zwischenstopps auf dem Handy und zeigt den Weg auch in Android Auto. In Hamburg schätzt die App, wann die nächste Ampel umschaltet und welches Tempo zum Grünfenster passt. In der Vorschau siehst du bekannte [Blitzer entlang der Route](#kameras). Für die **freie Fahrt** brauchst du kein Ziel.

<img src="docs/screens/phone-navigation.png" width="31%" alt="Abbiegehinweis zum Hauptbahnhof mit geneigter Karte und grüner Ampel"> <img src="docs/screens/phone-night.png" width="31%" alt="Dieselbe Route im dunklen Android-Design"> <img src="docs/screens/phone-preview.png" width="31%" alt="Rote Zielnadel am Hamburger Hauptbahnhof mit Tasten zum Starten der Route">

Die Fahransichten zeigen Version 2.22.0, die Zielvorschau Version 2.22.1 auf einem Android-16-Emulator ohne API-Schlüssel. Die Positionen sind simuliert, die Hamburger Ampelmeldungen wurden live abgerufen. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## Neu in 2.35.0

Im [Querformat](docs/design.md#bildschirmränder) reicht die Karte bis neben die Frontkamera. Der Android-Gestenbalken kann über der Karte liegen. Die Bedienelemente bleiben außerhalb der Systembereiche.

Im [Routenplaner](docs/planner.md) kannst du direkt auf **Starten** tippen oder zuerst **Route ansehen** wählen. Über die Pfeile tauschst du Start und Ziel. Bei einem Start abseits der Straße zeigt die Karte einen gepunkteten Bogen bis zum Straßenanschluss.

Beim [Zoomen und Drehen](docs/navigation.md#zoom-und-routenübersicht) wächst das Fahrzeug mit der Karte. Die Ampel bleibt an der Haltelinie. Der Weg leuchtet auf der Straße blau und scheint durch Gebäude hindurch. In der 360°-Ansicht bleibt seine Breite an die Straße angepasst. Standardkarte und Gelände nutzen dieselben Straßenfarben.

## Änderungen in 2.34.0

Öffne **Fahrt & Daten → [Fahrtrückblick](docs/reports.md)** und tippe auf eine Fahrt. Schon die erste Fahrt hat eine eigene Auswertung mit Fahrzeit, Halten, Geschwindigkeiten und verfügbaren Ampelprognosen. Der Verlauf bleibt auf dem Gerät, bis du ihn löschst. Die Speicherung ist anfangs an. Eine frühere Entscheidung gegen die Speicherung bleibt beim Update erhalten.

PrioCar schätzt den Verkehr aus den verfügbaren Daten der gewählten Route. Direkt nach dem Routenstart kannst du im Stand freiwillig eine Einschätzung oder eine Google-Fahrzeit ergänzen. Für den Rückblick kannst du einfach losfahren.

## Änderungen in 2.33.1

Mit **Kartenebenen → Blitzer** blendest du [bekannte Standorte](docs/design.md#feste-blitzer-auf-der-karte) auf der Hauptkarte ein und aus. In der persönlichen Ausgabe ergänzt der lokale Bestand von Blitzer.de die festen Standorte aus OpenStreetMap. Zahlen im Dreieck helfen bei Überlagerungen. Straßennamen und Ortsnamen stehen vor den Symbolen.

In der [Hamburg-Tour](docs/hamburg-3d.md#rundblick-ohne-aktive-route) fliegt die Kamera auch nach einer Listenauswahl und bei pausierter Drehung weiter von Ort zu Ort.

## Änderungen in 2.33.0

**[PrioCar Full](docs/hamburg-3d.md)** zeigt 200.000 weitere Hamburger Gebäude. Die bisherigen 50.000 sind weiterhin dabei. Insgesamt siehst du damit **250.000 zusätzliche Modelle** in 103 Stadtteilen. Schalte **3D-Gebäude** ein, neige die Karte und zoome zum Beispiel an den Fehnweg in Langenhorn oder den Ginsterstieg in Rissen.

Das zusätzliche Gebäudepaket in Full belegt rund 1,01 GB. Die App lädt Fassaden in der Nähe und zeigt entfernte Häuser mit weniger Details. Die [Galerie](docs/hamburg-3d.md#häuser-zwischen-den-tourstationen) zeigt 16 Straßenszenen bei Tag und bei Nacht.

**PrioCar Lite** enthält die ursprünglichen 520 Tourstationen mit ihren 3D-Modellen. Die Tour, Routenplanung, Verkehrsdaten und Offlinekarten funktionieren in beiden Ausgaben. [Lite und Full bauen](#lite-und-full-bauen)

## Änderungen in 2.32.0

* Mit **[Lite und Full](docs/hamburg-3d.md)** gab es erstmals zwei APKs mit derselben Tour. Der Unterschied durch die damals 50.000 zusätzlichen Gebäude betrug rund 424 MB.
* **[Abfahrt planen](docs/planner.md#abfahrt-planen)** vergleicht jetzt, in 15 und in 30 Minuten. Rechne Aufenthalte, Parkplatzsuche, Fußweg und Puffer ein. Für gespeicherte Ziele öffnet die Uhr neben Zuhause oder Arbeit den Vergleich.
* **[Verkehr & Routes API](docs/navigation.md#verkehr-und-routes-api-einrichten)** aktiviert nach der Schlüsseleingabe Google-Prognosen. Ohne Schlüssel nutzt PrioCar die eigene Route, frühere Fahrten und passende Verkehrsmeldungen der Städte. Eine andere Strecke übernimmt PrioCar bei Stau erst nach deiner Bestätigung.
* **[Unterwegs](docs/android-auto.md)** bleiben die eigene 3D-Karte, Ampelanzeige und Abbiegehinweise auf Handy und Android Auto erhalten. Die frühere eingebettete Google-Navigation entfällt. Du kannst dein Ziel weiter in der externen Google-Maps-App öffnen.

## Neu in 2.31.0

Auf der PrioCar-Karte stehen neben den 520 Stationen der [Hamburg-Tour](docs/hamburg-3d.md) jetzt **50.000 weitere Gebäude**. Zoome zum Beispiel in Ottensen an eine Häuserzeile und neige die Karte. Aus der Nähe siehst du die vermessenen Dachformen, Fenster und nachts beleuchtete Fassaden. Die Modelle gehören zur App und funktionieren auch mit [Offlinekarten](docs/offline.md).

[![Fassaden in Hamburg-St. Georg bei Tag](docs/gallery/media/small/st-georg-day.webp)](docs/gallery/media/st-georg-day.webp) [![Dasselbe Viertel mit beleuchteten Fenstern](docs/gallery/media/small/st-georg-night.webp)](docs/gallery/media/st-georg-night.webp)

Android 16, simulierte Kameraposition, 25. Dezember 2026. [Weitere Ansichten und Quellen](docs/hamburg-3d.md#häuser-zwischen-den-tourstationen) · [Interaktive Galerie lokal öffnen](tools/gallery/README.md)

## Änderungen für 2.30.0

* **[Karte](docs/map-layers.md)** · Die Kompassnadel richtet den Ausschnitt nach Norden aus. Mit dem Ebenensymbol kannst du auch während der Fahrt die Ansicht wechseln. Beim Herauszoomen in der freien Karte siehst du die Erde bei Tag oder Nacht.
* **[Navigation](docs/navigation.md#zoom-und-routenübersicht)** · Die Navigation beginnt in 3D. Zwei Tasten zeigen den gesamten oder den verbleibenden Weg. Hinter Gebäuden verschwindet das Fahrzeug auf der Standardkarte, die Route bleibt als durchscheinende Linie sichtbar.
* **[Start und Ziel](docs/planner.md)** · Wähle im Planer deinen Standort, einen anderen Ort oder einen Punkt auf der Karte. Unter **Ziel suchen** erreichst du Orte und Verlauf getrennt. Es gibt keine automatische Löschung nach 24 oder 48 Stunden mehr.
* **[Fahrt & Daten](docs/route-options.md)** · Öffne die **Dokumentation**, um nach Funktionen, Datenquellen und Berechnungen zu suchen. Bei den Routenoptionen bedeutet ein eingeschalteter Schalter, dass die Straße oder Fähre erlaubt ist. Deine gespeicherte Auswahl bleibt erhalten.
* **[Kameras](#kameras)** · Im Stand kannst du die Karte mit Kamerastandorten auch ohne Route ansehen.

## Neu in 2.29.1

Die [Schahāda auf dem Toyota Land Cruiser 70](docs/vehicles.md#dachschrift-des-land-cruiser) verläuft jetzt längs über fast das gesamte Dach. Die Schriftfarbe passt sich der Lackierung an. Öffne **Fahrzeug ansehen**, ziehe mit einem Finger nach unten und drehe die Ansicht, bis die Motorhaube nach links zeigt.

## Neu in 2.28.0

Am Turm des Hamburger Rathauses und auf dem Giebel des Rathauses Harburg weht im [3D-Modell die palästinensische Flagge](docs/hamburg-3d.md#flaggen-an-den-rathäusern). Öffne **Fahrt & Daten → Grafik & GPS → Hamburg in 3D** und suche nach **Rathaus**. Tippe auf die Karte, um die Kamerafahrt anzuhalten. Die Flagge bewegt sich weiter.

## Neu in 2.27.0

Ein [rotes Dreieck mit weißem Blitzstern](docs/design.md#kartenmarkierungen) zeigt auf den Blitzer. Es bewegt sich sanft auf und ab. Die aktuelle Warnung ist größer als die übrigen Markierungen. Neben der Entfernungsangabe bleibt das Symbol ruhig.

<img src="docs/screens/camera-day.png" width="31%" alt="Rotes Dreieck an der Amsinckstraße am Tag"> <img src="docs/screens/camera-night.png" width="31%" alt="Derselbe Blitzer bei Nacht"> <img src="docs/screens/camera-signals.png" width="31%" alt="Ein Blitzer und eine Ampel an der Winsener Straße">

Android-16-Emulator mit simuliertem Standort und festen Kameras aus der Offline-Karte. [Karte in Android Auto](docs/android-auto.md#vollbild-mit-priocar-navi) · [Prüfungen](docs/checks.md#version-2270)

## Neu in 2.26.0

**[Hamburg in 3D](docs/hamburg-3d.md)** wächst um 426 Orte. Die Karte zeigt jetzt [520 Orte in allen 104 Stadtteilen](docs/hamburg-3d.md#alle-orte), vom Bergedorfer Schloss über den Energiebunker in Wilhelmsburg bis zum Leuchtturm auf Neuwerk.

Öffne **Fahrt & Daten → Grafik & GPS → Hamburg in 3D** und tippe unten auf die Lupe. Suche nach einem Bauwerk oder Stadtteil. Wähle zum Beispiel **Bergedorf** als Bezirk und öffne einen Ort. Mit den Pfeilen erkundest du dann die 43 Stationen im Bezirk.

<img src="docs/screens/bezirke/johanna.webp" width="49%" alt="Windmühle Johanna in Wilhelmsburg am Tag"> <img src="docs/screens/bezirke/mundsburg.webp" width="49%" alt="Die drei Mundsburg-Türme in Barmbek-Süd bei Nacht">

[Aufnahmen aus allen sieben Bezirken](docs/hamburg-3d.md#aus-den-sieben-bezirken) · [Prüfungen und Grenzen der Tests](docs/checks.md#version-2260)

## Neu in 2.25.0

* Die [Geländekarte](docs/map-layers.md) zeigt Höhenlinien, Pässe und Gipfel. Beim Neigen treten Bergkämme und Täler deutlicher hervor.
* In der PrioCar-Karte verdecken Gebäude die Straßen dahinter. Die Karte berücksichtigt beim Platzieren von Straßennamen die Höhe der Häuser. In Hamburg ersetzt ein detailliertes Modell nur noch die passenden Teile eines Häuserblocks. Die Tour [Hamburg in 3D](docs/hamburg-3d.md) startet an 14 Stationen mit einem freieren Blick.

<img src="docs/screens/terrain-stelvio.png" width="49%" alt="Höhenlinien und Kehren am Stilfser Joch"> <img src="docs/screens/city-kontor-day.png" width="49%" alt="Chilehaus zwischen Meßberghof und Sprinkenhof">

## Neu in 2.24.1

* Wenn der GPS-Empfänger die Verbindung beendet, versucht PrioCar während der Nutzung automatisch, die Ortung wieder aufzunehmen. Eine verspätete Routenberechnung ersetzt die laufende Navigation nur, wenn die neue Strecke noch zum aktuellen Standort passt.
* Spurhinweise bleiben auch vor einer letzten Abzweigung direkt am Ziel sichtbar. In Android Auto bleibt das eigene Fahrzeug auf der Karte im Kombiinstrument zu sehen. Kleine GPS-Schwankungen lösen seltener doppelte Ansagen aus.
* Bei widersprüchlichen Ampelmeldungen wartet PrioCar auf einen bestätigten Stand. Für die Ankunft zählen neue Positionsmessungen. Die Lernfunktion ordnet jede Prognose der zum Zeitpunkt der Schätzung erkannten Fahrtrichtung zu.
* Bei überlappenden Offlinekarten bevorzugt PrioCar die neuere Kartenausgabe. [Prüfungen und Grenzen der Tests](docs/checks.md#version-2241)

## Neu in 2.24.0

Die erste Version von **Hamburg in 3D** zeigte [94 Wahrzeichen](docs/hamburg-3d.md#die-94-orte) auf der Karte, unter anderem die Elbphilharmonie, das Rathaus und beide Fußballstadien. Unter **Fahrt & Daten → Grafik & GPS → Hamburg in 3D** kannst du die Bauwerke auch ohne aktive Route umkreisen.

<img src="docs/screens/city-harbour.png" width="49%" alt="Die Elbphilharmonie auf der PrioCar-Karte"> <img src="docs/screens/city-kontor.png" width="49%" alt="Das Chilehaus im Nachtmodus">

## Neu in 2.23.0

* **[Halt vor der Ampel](docs/reports.md#lernen-an-kreuzungen)** erfasst bei zuverlässigem GPS, wie weit du bei Rot vor der Linie stehst und wann du wieder anfährst. Schon ein bestätigter Halt kann beim nächsten Mal die Wartezeit korrigieren.
* Das **[Hamburger Startmodell](docs/hamburg-study.md)** nutzt gemeldete Schaltzeiten und simulierte Warteschlangen. Es funktioniert ohne Download. Persönliche Einträge bleiben davon getrennt. Auch ein rechnerisch erreichbares Grün kann bei einer Warteschlange unsicher sein.

## Neu in 2.22.1

* **[Route planen](docs/planner.md)** nimmt bis zu acht Zwischenstopps und ein Endziel auf. Ziehe die Orte in die gewünschte Reihenfolge. Unterwegs kannst du Stopps bearbeiten, überspringen und [Routen vergleichen](docs/planner.md#routen-vergleichen).
* **[Satellit, Gelände und Verkehrslage](docs/map-layers.md)** ergänzen die Straßenkarte. Verkehrsfarben gibt es ohne Schlüssel in Hamburg und Teilen des Umlands, Köln, Bordeaux, Nantes und Barcelona. Für weitere Länder kannst du einen eigenen TomTom-Schlüssel verwenden.
* **Zuhause und Arbeit** bekommen eigene Kartensymbole. Schon beim Tippen erscheinen nahe Ziele und passende Adressen. Bei freier Fahrt und während der Navigation zeigt ein rot umrandetes Schild das bekannte [Tempolimit](docs/planner.md#tempolimits) in km/h.
* **Live-Ampeln** erhalten Änderungen direkt aus Hamburg. Parallel prüft PrioCar die aktuelle Zufahrt bis zu zweimal pro Sekunde. Der [Leistungsmodus](docs/design.md#grafik-und-gps) ist anfangs eingeschaltet. Auf älteren Radios kannst du die Grafiklast und die Häufigkeit der GPS-Abfragen senken.
* **[Sicherung & Import](docs/reports.md#lerndaten-sichern-und-übertragen)** überträgt lokale Ampelbeobachtungen als JSON. Bei einer Neuinstallation sind das Lernen und die Offline-Blitzerkarte aktiv. Ein Update behält deine Auswahl bei.

## Neu in 2.22.0

* Wähle ein Ziel oder tippe auf das Fadenkreuz. Die Karte gleitet zur neuen Position. Bei längeren Wegen zoomt sie kurz heraus. Beim [Zurückkehren zum Standort](docs/navigation.md#zoom-und-routenübersicht) bleibt das Fahrzeug auf der Straße.
* Auf dem Handy oder Android-Radio kannst du die Karte mit zwei Fingern stufenlos neigen. Wische nach oben für mehr Tiefe und nach unten bis zur Draufsicht. **3D** ruft den zuletzt gewählten Winkel wieder auf.
* Die [Ampelanzeige](docs/design.md#ampel-im-detail) bleibt kompakt. Entfernung, Countdown und Tempo stehen direkt in der Zeile.
* Auf der Karte markiert eine rote Nadel das Ziel. [Blitzer](docs/design.md#kartenmarkierungen) erkennst du am roten Dreieck mit weißem Stern.

## Neu in 2.21.1

Mit **[3D](docs/navigation.md#karte-im-stand)** kannst du die Karte schon vor dem Losfahren neigen. Dafür reicht dein Standort. Auf der Standardkarte folgen Straßennamen der Straßenmitte und die künstlichen Kreise an Kreuzungen sind entfernt.

## Neu in 2.21.0

* **[Rundfahrt in 3D](docs/vehicles.md#nahansicht-auf-handy-und-android-radio)** mit frei wählbarem Blickwinkel auf dem Handy und in Android Auto, auch ohne Route. In der Fahransicht wächst dein Modell beim Zoomen mit der Straße. Die Bremslichter reagieren auf Verzögerungen.
* **[Kartenansicht](docs/navigation.md#zoom-und-routenübersicht)** mit dauerhaftem Zoom und zwei Übersichten für die gesamte Fahrt oder den restlichen Weg. Verschiebe oder drehe die Karte zum Erkunden. Über die Kompassnadel richtest du den Ausschnitt nach Norden aus, über das Ebenensymbol wechselst du die Karte.
* **[Lernen an Kreuzungen](docs/reports.md#lernen-an-kreuzungen)** behält ältere Beobachtungen und gewichtet neue stärker. Du kannst gespeicherte Beobachtungen selbst löschen.

## Spurwahl und Routen

Unter **Fahrt & Daten → [Routenoptionen](docs/route-options.md)** wählst du die schnellste oder kürzeste Strecke und kannst Mautstraßen, Autobahnen, Fähren und Tunnel möglichst meiden. In der Vorschau siehst du die Fahrzeit, die voraussichtliche Ankunft und bei passenden Meldungen die nächste stockende Strecke.

Wähle **Abfahrt prüfen** am Ziel oder tippe bei **Zuhause** oder **Arbeit** auf die Uhr. Der [Zeitvergleich](docs/planner.md#abfahrt-planen) zeigt, wie sich die Ankunft bei Abfahrt jetzt, in 15 oder in 30 Minuten ändert. Unter **Route planen → Abfahrt planen** kannst du Aufenthalte eintragen, Termine fixieren, die Reihenfolge prüfen und Parkplätze vergleichen. Erst nach deiner Bestätigung ändert sich die Planung.

Auf der Route markieren [Spurpfeile](docs/route-options.md#spurwahl) die passenden Fahrstreifen, auch an Kreuzungen vor dem nächsten Abbiegen. Sie funktionieren unabhängig von der [Ampelabdeckung](docs/signals.md). Android Auto erhält die Hinweise über die Navigationsvorlage.

<img src="docs/screens/route-lanes.png" width="56%" alt="Zwei von drei Fahrstreifen passen zur Linksabbiegung">

Alle zehn [Fahrzeuge](docs/vehicles.md) haben einen modellierten Innenraum, getönte Scheiben und Schatten, die der Fahrzeugform folgen. Bei einem kompatiblen Empfänger bewegen sich die Türen im Stand mit den gemeldeten Türkontakten.

## Automatische Fahrzeugdaten in 2.18.0

PrioCar erkennt verfügbare Datenquellen auf dem Handy, direkt auf dem Android-Radio und in Android Auto. Unter **Fahrt & Daten → Android Auto → Fahrzeugdaten** zeigt die App die aktuelle Tempoquelle und verfügbare Zusatzsignale. Wenn das GPS-Tempo fehlt oder zu ungenau ist, kann ein frischer Fahrzeugwert einspringen.

Über **Ziel suchen → Tankstellen** oder **Tankstopp hinzufügen** kannst du [auf der Karte nach Tankstellen suchen](docs/planner.md#tankstellen-auf-der-karte). Mit eigenem Tankerkönig-Schlüssel zeigen die Pins Preise für E5, E10 oder Diesel. Das geht auch ohne Reichweitenwarnung. Auf einer Standardroute prüft PrioCar die gemeldete Restreichweite vor der Abfahrt. Bei knapper Reserve kannst du direkt starten oder eine Tankstelle oder einen Ladepunkt als Stopp wählen. Die [Liste der zehn Fahrzeugfunktionen](docs/vehicle-ideas.md) zeigt die nötigen Datenquellen. Die [Übersicht](docs/vehicle-inputs.md) erklärt die automatische Zuordnung von Ampeln, die kurzzeitig geschätzte Position bei GPS-Ausfall und die Bedienung am Radio.

In **Route ansehen** kannst du [Hin- und Rückweg prüfen](docs/planner.md#hin--und-rückweg-prüfen). Trage die verfügbare Reichweite ein oder schätze den niedrigsten Vorrat für beide Richtungen mit deinen Fahrzeugwerten. Auf Wunsch lädt die App für die Steigungen grobe Geländekacheln von [Mapzen auf AWS](https://registry.opendata.aws/terrain-tiles/).

Mit [Ladepause prüfen](docs/planner.md#ladepause-prüfen) vergleichst du in Hamburg den Ladestand während eines Besuchs mit der gewünschten Weiterfahrt. Hamburg erhält das gerundete Suchgebiet. Für jeden gewählten Anschluss prüfen die Routendienste Fahr- und Fußwege. Leistung und Tarif gibst du selbst ein.

Über [Parken am Ziel](docs/planner.md#parken-am-ziel) prüfst du Hamburger Parkhäuser nach Höhe, Preis und Öffnung. Die Stadt erhält bei der Verzeichnisabfrage keinen Zielpunkt. Der Routendienst erhält die Fahrtpunkte bei der Wegprüfung. Einfahrt und Fußgängerausgang lassen sich getrennt markieren.

Über **Rastplatz suchen** im Planer oder im Menü der Navigation findest du [Pausen an deutschen Autobahnen](docs/planner.md#rast-an-der-autobahn). Wähle die gewünschte Fahrzeit, Ausstattung und den zulässigen Umweg. Prüfe vor dem Einfügen die berechnete Zufahrt. Die Zahl der Pkw-Stellplätze beschreibt die Größe der Anlage. Die Belegung ist unbekannt.

Der [experimentelle CAN-Leser](docs/vehicle-inputs.md) unterstützt geeignete VW-PQ-Signale über eine zugängliche SocketCAN-Schnittstelle oder einen kompatiblen USB-Empfänger. Die Kompatibilität mit einem bestimmten Fahrzeug oder Radio ist nicht bestätigt.

## Fahrzeuge in 3D

Seit Version 2.19.0 hat jedes der zehn Modelle **sechs Lackierungen**. Unter **Fahrt & Daten → Fahrzeug** kannst du Modell und Lackierung auch bei laufender Navigation wechseln. PrioCar merkt sich die Auswahl für jedes Auto auf diesem Gerät. Sie gilt auch für die animierte Nahansicht und für Android Auto. [Alle Farben ansehen](docs/vehicles.md#lackierungen)

Nachts leuchten die Scheinwerfer die Fahrbahn aus. Beim Fahren und im Rundblick folgt der simulierte Fernlichtkegel der Ausrichtung des Autos und trifft auf nahe Gebäudefassaden. Seit Version 2.21.0 leuchten die [Bremslichter](docs/vehicles.md#bremslicht) beim Verzögern auch ohne Verbindung zum Auto auf. PrioCar nutzt dafür das Fahrzeugtempo oder GPS. Meldet das Auto den Zustand der Bremslichter, übernimmt das Modell ihn direkt.

Seit Version 2.17.0 gibt es den [VW Golf 6 R](docs/vehicles.md#vw-golf-6-r) als Dreitürer mit blauer Standardlackierung, silbernen Talladega-Felgen und mittigem Doppelendrohr.

**360° auch ohne Route.** Wähle ein 3D-Modell und tippe am Handy oder Android-Radio auf den Rundpfeil **Fahrzeug ansehen**. In [PrioCar Navi auf Android Auto](docs/android-auto.md#nahansicht) heißt die Taste **360°**. Im Stand braucht die Kamera rund 72 Sekunden für eine Runde. Sie dreht sich ohne Zeitlimit weiter, bis du anfährst, die Ortung veraltet oder du die Ansicht schließt. Bei einer Standardroute startet der Rundblick im Stand auch automatisch zu Beginn und am Ende. Eine während der Fahrt manuell geöffnete Nahansicht dauert bei gültigen Standort- und Tempodaten höchstens zehn Sekunden.

**Blickwinkel wählen.** Ziehe in der Nahansicht mit einem Finger seitlich zum Drehen oder nach oben und unten zum Neigen. Nach dem Loslassen bleibt der Winkel erhalten. Ein Tipp auf die Karte oder **Zur Karte** in Android Auto bringt dich sanft zurück zur Fahransicht. Die Bedienung in Android Auto hängt vom Fahrzeugdisplay ab. Zum Ausprobieren im geparkten Auto eignet sich **Hamburg ausprobieren** auf dem Handy.

Die Räder drehen sich passend zur gemessenen Geschwindigkeit. Beim Bremsen kann die Kamera schon vor dem Halt näherkommen. Den automatischen Rundblick [bei Rot und das Warten bis zum Anfahren](docs/vehicles.md#an-einer-roten-ampel) kannst du einzeln einstellen.

<img src="assets/garage/gt3rs.webp" width="23%" alt="Porsche 911 GT3 RS"> <img src="assets/garage/spider.webp" width="23%" alt="Offener Ferrari 458 Spider"> <img src="assets/garage/lc70.webp" width="23%" alt="Toyota Land Cruiser 70 mit Schnorchel"> <img src="assets/garage/golf6r.webp" width="23%" alt="Blauer VW Golf 6 R">

## Offline navigieren ab 2.11.0

Öffne **Fahrt & Daten → Offlinekarten → Bereich auswählen**. Suche einen Ort oder verschiebe und zoome die Karte. Eine Bestätigung lädt den gesamten gewählten Ausschnitt, die Ortssuche und das Straßennetz für Autorouten. Bei der Installation ist die Liste leer. Du kannst jeden Bereich pausieren, umbenennen, aktualisieren oder löschen.

Die [Anleitung für Offlinekarten](docs/offline.md) erklärt Größenangaben, Datenstand, Downloadgrenzen und die Nutzung in Android Auto. Hamburger Live-Ampeln und aktuelle Verkehrsmeldungen brauchen weiterhin eine Verbindung.

## Fahransicht

Unter **Fahrt & Daten → Grafik & GPS → Kartenansicht** wählst du **Standard**, **Satellit** oder **Gelände**. Online siehst du weltweite Satellitenbilder von EOX für die nicht kommerzielle Nutzung. In Hamburg kommen Luftbilder mit Dachfarben für nahe 3D-Gebäude hinzu. In der geneigten Geländeansicht folgt die Karte dem Höhenprofil. [Kartenquellen und Lizenzen](docs/map-layers.md#verbindung-und-datenquellen)

Auf der Hauptkarte zeigt **Kartenebenen → Verkehrslage** verfügbare Straßenmessungen und ihren Stand. Fehlen Farben, findest du dort einen Hinweis zur Abdeckung, zum Zoom oder zum letzten Abruf. Google Routes liefert Verkehr für geprüfte Routenabschnitte. In der Routenvorschau schaltet das Ampelsymbol die [stadtweiten Verkehrsfarben](docs/map-layers.md#verkehrslage) ein und aus. Für diese Kartenebene auf Handy und Android Auto kannst du unter **Fahrt & Daten → Grafik & GPS → Verkehrsdaten** einen eigenen [TomTom Traffic API-Schlüssel](docs/map-layers.md#international-mit-tomtom) speichern. Dann kommen die Farben ausschließlich von TomTom. Je nach Nutzung und Tarif können Kosten entstehen. Die Verkehrsschätzung für die gewählte Route lässt sich getrennt einstellen.

Dein [eigenes Tempo](docs/vehicle-inputs.md#tempoquelle) stammt bevorzugt aus einer aktuellen, ausreichend genauen GPS-Messung, ersatzweise aus dem Fahrzeug. Das Schild mit dem [Tempolimit](docs/planner.md#tempolimits) zeigt den Wert aus OpenStreetMap. Ein bekanntes niedrigeres Limit begrenzt die Ampelprognose. Schilder vor Ort haben Vorrang.

Die Spitze der **roten Nadel** markiert den gewählten Ort in der Vorschau, im Routenvergleich und auf der Standardkarte. Ein blauer Pfeil zeigt deine Fahrtrichtung. Bei eingeschalteter Kameraanzeige hebt PrioCar den nächsten festen Blitzer mit einem goldenen Hintergrund hervor. [Alle Kartenzeichen bei Tag und Nacht](docs/design.md#kartenmarkierungen).

**Ampel, Entfernung, Zeit und Tempo** stehen in einer Zeile. Die Stoppuhr zählt bei Rot bis zum geschätzten Beginn des Grünfensters, bei Grün bis zu dessen Ende. Das Wiederholungszeichen steht für das nächste Grün. Die Lampen zeigen die zuletzt gemeldete Farbe. Ohne zugeordnete Ampel entfällt die Zeile.

Die Standardkarte und die Bedienelemente übernehmen das helle oder dunkle Design von Android. Tippe in der Zielvorschau auf den **Ortsnamen**, um mehr von der Karte zu sehen. Ein zweiter Tipp holt die Routentasten zurück. Unter **Ziel suchen** erscheinen gespeicherte, häufige und letzte Ziele in einer gemeinsamen Liste.

Das Reglersymbol öffnet **Fahrt & Daten**. Während einer Standardroute findest du Ziel, Einstellungen und Kartendaten unter **⋮**. Die Reststrecke und Ankunftszeit bleiben sichtbar. Die [Ampelsymbole](docs/design.md#ampel-im-detail) zeigen die letzte Meldung und die Prognose an.

Die folgenden drei Aufnahmen zeigen die frühere Oberfläche aus Dezember 2026 mit Beispieldaten.

<img src="docs/screens/phone-search.png" width="31%" alt="Zielsuche mit Vorschlägen in Hamburg"> <img src="docs/screens/phone-settings.png" width="31%" alt="Fahrt und Daten mit Abschnitten für Navigation und Ampeln"> <img src="docs/screens/phone-report.png" width="31%" alt="Fahrtrückblick vor der ersten Fahrt">

[Tag und Nacht](docs/design.md#tag-und-nacht) · [Zielvorschau verkleinern](docs/design.md#zielvorschau-verkleinern)

## Von der Zielwahl bis zum Rückblick

* **Vor der Fahrt** kannst du auf der Standardkarte [Routen vergleichen](docs/route-options.md). Für den Arbeitsweg lässt sich ein [Kurzbefehl zur Einfahrt](docs/commute.md) auf dem Startbildschirm ablegen.
* **Unterwegs** siehst du, ob dein aktuelles Tempo voraussichtlich [für Grün reicht](docs/arrival.md). Bei stockendem Verkehr pausiert die Einschätzung. Auf einer Standardroute zeigt das Handy zusätzlich die Ankunftszeit und bei passenden Schaltungen einen gemeinsamen Tempobereich für bis zu drei Ampeln.
* **Nach der Fahrt** findest du im [Fahrtrückblick](docs/reports.md) alle gespeicherten Fahrten, auch freie Fahrten ohne Ziel. **Ton bei Grün**, **Fahrzeiten lokal speichern** und **Lernen auf diesem Gerät** kannst du unter **Fahrt & Daten** unabhängig voneinander schalten. Speicherung und Lernen sind anfangs aktiv. Der Ton ist zunächst aus.

## Fahransicht und Google Maps

PrioCar behält seine 3D-Karte und die eigene Routenführung auf Handy und Android Auto. Das eingebettete Google Navigation SDK wurde entfernt. Die Navigation funktioniert ohne Google-Schlüssel. Die anfangs aktiven **offenen Verkehrsdaten** ergänzen die Schätzung für passende Straßenabschnitte in Hamburg, Köln, Nantes, Bordeaux und Barcelona. Außerhalb dieser Abdeckung bleiben Streckenzeiten und gegebenenfalls eigene frühere Fahrzeiten verfügbar.

Unter **Fahrt & Daten → [Verkehr & Routes API](docs/navigation.md#verkehr-und-routes-api-einrichten)** kannst du automatische Prognosen von Google Maps einschalten. Dazu brauchst du einen eigenen Schlüssel und bestätigst die möglichen Kosten. Das Gerät zählt anfangs bis zu **96 Einheiten pro Tag**. Dort änderst du auch das Limit, die Mindestersparnis für einen Umweg (anfangs fünf Minuten), Antrieb, Verbrauch und Energiepreis. Die Vorgaben für die Fahrkosten sind Beispielwerte.

Auf dem Handy startet die Navigation in **3D**. Sobald die Fahrtrichtung bekannt ist, dreht sich die Karte mit und die Positionsmarkierung rückt in den unteren Teil des Bildschirms. Der Zoom passt sich an Tempo und nächste Abbiegung an. Wenn du selbst zoomst, folgt die Karte deiner Position in der gewählten Vergrößerung. Auch ohne Ziel funktioniert die Fahransicht.

Mit **2D** wechselst du beim Folgen zur [Nordansicht](docs/screens/nav-north.png), mit **3D** zurück. Verschiebe oder drehe die Karte zum Erkunden. Das Fadenkreuz folgt wieder deinem Standort. Die Kompassnadel richtet den Ausschnitt nach Norden aus. Über das Ebenensymbol änderst du die [Kartenansicht](docs/map-layers.md) auch während der Navigation.

Wenn eine Adresse neben der Straße liegt, zeigen [gepunktete Bögen](docs/planner.md#von-der-haustür-zur-straße) die Verbindung zur Autoroute. Ein Ring markiert den Anschluss. Der Bogen ist eine Orientierungshilfe ohne Auskunft über begehbare Wege. Mit **Mit Anfahrt starten** erreichst du auch einen weiter entfernten, selbst gewählten Start.

Die beiden Tasten **Gesamte Route** und **Restliche Route** zeigen die Strecke ab dem Start oder ab dem aktuellen Fortschritt. Der Navigationspfeil führt zur Fahransicht zurück. In PrioCar Navi auf Android Auto wechselst du mit der Routentaste durch die drei Ansichten.

**In Google Maps starten** übergibt das ausgewählte Ziel an Google Maps. Bei laufender Route findest du den Befehl unter **⋮**. Google Maps berechnet seine eigene Route. Für Ampeldaten im Hintergrund tippe in der Zielvorschau auf den Pfeil neben **In Google Maps starten** und wähle [Fahrtanzeige vor Maps starten](docs/commute.md#fahrtanzeige-vor-maps-starten). [Details zu den Karten und zur Einrichtung](docs/navigation.md)

<img src="docs/screens/phone-landscape.png" width="85%" alt="Querformat mit Karte links, Abbiegehinweis und Ampel rechts">

## Dokumentation auf dem Gerät

Öffne **Fahrt & Daten → Dokumentation** oder tippe oben auf das Buch. Die Suche findet auch Begriffe innerhalb der Kapitel, etwa „Photon“, „FOSSGIS“ und „Grünfenster“. Das Fragezeichen in der Planung, in den Routenoptionen und beim lokalen Lernen öffnet direkt das passende Kapitel. Die Texte und Rechenbeispiele funktionieren offline.

<p>
  <img src="docs/screens/destination-search.png" width="31%" alt="Zielsuche mit geöffneter Tastatur und eigenen Zeilen für gespeicherte Orte und Verlauf">
  <img src="docs/screens/guide-chapters.png" width="31%" alt="Suche in den Kapiteln der Dokumentation">
  <img src="docs/screens/guide-learning.png" width="31%" alt="Die Formel zum mittleren absoluten Prognosefehler im Kapitel Lokales Lernen">
</p>

PrioCar 2.30 im Android-16-Emulator am 25. Dezember 2026 mit leerem Zielverlauf.

## Ziele speichern und wiederfinden

<img src="docs/screens/places-search.png" width="31%" alt="Zielsuche mit Zuhause, Arbeit, häufigen und zuletzt verwendeten Orten"> <img src="docs/screens/places-edit.png" width="31%" alt="Ort unter eigenem Namen als Favorit, Zuhause oder Arbeit speichern"> <img src="docs/screens/places-history.png" width="31%" alt="Zielverlauf auf dem Handy verwalten">

Die Aufnahmen der Ortsverwaltung zeigen Version 2.7.0 mit Beispieldaten auf einem Android-16-Emulator.

* Öffne **Ziel suchen**. Die Tastatur öffnet sich sofort. Tippe auf **Zuhause** oder **Arbeit**, um ein Ziel für die Schnellwahl festzulegen. Beim nächsten Mal öffnet ein Tipp die Vorschau. Die Route startet erst nach deiner Bestätigung.
* Wähle **Ort auf der Karte auswählen**. Schiebe die Karte unter der festen Spitze in der Mitte hindurch. Mit zwei Fingern kannst du die Karte vergrößern. **Punkt übernehmen** wählt genau die Stelle unter der Spitze aus.
* Unter **Deine Favoriten** erscheinen bis zu drei gespeicherte Orte, die du häufig oder kürzlich benutzt hast. **Zuletzt verwendet** zeigt bis zu drei weitere Ziele aus dem Verlauf. Zuhause und Arbeit bleiben in der Schnellwahl. Die vollständigen Listen erreichst du über **Gespeicherte Orte** und **Verlauf**.
* Tippe auf das Lesezeichen neben einem Suchtreffer oder in der Zielvorschau. Du kannst einen eigenen Namen eingeben, etwa „Sporthalle“. Auch ein durch langes Drücken auf der Hauptkarte gewählter Punkt, ein geteiltes Ziel aus Google Maps und eingegebene Koordinaten lassen sich ohne Routenstart speichern. **Standort speichern** übernimmt die aktuelle GPS-Position.
* Beim Tippen durchsucht PrioCar die Namen, Adressen und Koordinaten deiner Orte direkt auf dem Handy. „Müllerstraße“ findest du auch mit „Muellerstrasse“. Online ergänzt die App ab zwei Zeichen nach einer kurzen Pause Vorschläge von Photon. Für Koordinaten und Maps-Links drücke **Suchen**.
* Unter **Gespeicherte Orte** kannst du Orte umbenennen, neu zuordnen oder entfernen. In **Verlauf** kannst du nach **Zuletzt** oder **Häufig** sortieren, einzelne Ziele löschen, den gesamten Verlauf leeren oder die Aufzeichnung neuer Ziele pausieren. Die gespeicherten Orte bleiben dabei erhalten.

Auch [PrioCar Navi in Android Auto](docs/android-auto.md) bietet die Vorschläge unter **Ziel suchen** an. Wähle einen Ort und dann **Route starten** oder **Routen vergleichen**. Im Vergleich startet ein Tipp auf einen der bis zu drei Vorschläge direkt die gewählte Route. Bei einem gespeicherten Ort mit bevorzugter [Einfahrt](docs/commute.md#eine-einfahrt-statt-der-hausadresse-wählen) ist diese das Ziel.

## Ausprobieren

1. **Hamburg ausprobieren** öffnet die Willy-Brandt-Straße mit simulierter Position und 30 km/h. Im Stand kann man damit beobachten, wie sich die Anzeige mit den echten Ampelmeldungen ändert. Gold markiert eine unsichere Schätzung, Grau ein Vergleichstempo ohne Grünprognose.
2. **Standort verwenden** mit genauer Position erlaubt die freie Fahrt. Die App braucht Bewegung für die Fahrtrichtung. In PrioCar Navi und während der Fahrtanzeige kann GPS auch bei gesperrtem Handy weiterlaufen.
3. Über das Reglersymbol rechts in der Suche **Fahrt & Daten → Ampeln → Obergrenze der Temposchätzung** öffnen und das gewünschte Tempo zwischen 20 und 100 km/h in Einerschritten wählen. Voreingestellt sind 30 km/h. Ein niedrigeres [Kartenlimit](docs/planner.md#tempolimits) begrenzt die Schätzung zusätzlich.
4. Für eine Route ein Ziel suchen oder auf der Hauptkarte lange drücken. In [Google Maps einen Ort teilen](https://support.google.com/maps/answer/7101463?hl=de&co=GENIE.Platform%3DAndroid) und **PrioCar** auswählen, um ein vorhandenes Ziel zu übernehmen. Den markierten Ort prüfen und **Route starten** antippen. Bei einem Ortsnamen die Suche mit dem übernommenen Text bestätigen. Auch Koordinaten wie `53.55, 9.99` lassen sich direkt ins Suchfeld einfügen. PrioCar öffnet dafür die Vorschau ohne Adresssuche. Ein undurchsichtiger Ortscode allein reicht nicht aus.
5. Auf der Standardkarte folgen die blaue Linie und der Abbiegehinweis der Route. Nach einer Abweichung kann man sie neu berechnen. Mit **×** endet die Route. Ein in Google Maps geöffnetes Ziel ist für PrioCar erst nach dem Teilen sichtbar. Die berechnete Route kann von Google Maps abweichen.

**Verkehr und Ampeln vor Ort haben Vorrang.** Die Daten können verspätet sein oder ausfallen. Nie beschleunigen, um eine Ampel noch zu erreichen. Die App kann Warteschlangen und kurzfristige Eingriffe in die Steuerung übersehen. [§ 3 StVO](https://www.gesetze-im-internet.de/stvo_2013/__3.html) und [§ 37 StVO](https://www.gesetze-im-internet.de/stvo_2013/__37.html) beachten.

## Android Auto

**PrioCar Navi** öffnet die [Karte in Android Auto](docs/android-auto.md) mit freier Fahrt, Zielsuche, Abbiegehinweisen und optionalen deutschen Ansagen. Auf dem Handy den genauen Standort erlauben. Im Auto **PrioCar Navi** im App-Menü wählen. Musik kann dabei weiterlaufen. Die Karte verwendet OpenFreeMap und je nach Routenoptionen OSRM oder Valhalla ohne API-Schlüssel.

<img src="docs/screens/projection-800x480.png" width="70%" alt="Kartenfläche im Emulator mit Testwerten für die Ampel und Kamera">

Die Aufnahme zeigt die Kartenfläche mit simulierten Werten. Die Bedienelemente kommen vom Fahrzeug. [Android Auto verlangt eine vertrauenswürdige Installation](https://developer.android.com/training/cars/testing#unknown-sources) für die Navigations-App. Bei einer direkt installierten APK kann nur der Medieneintrag sichtbar sein.

**Auf dem Handy ohne Auto** unter **Fahrt & Daten → Android Auto → Fahrtanzeige starten** den genauen Standort und Benachrichtigungen erlauben. In der kompakten Benachrichtigung siehst du die Ampelprognose und die Entfernung zum Blitzer. Klappe sie für die Live-Grafik auf. So kann dein Musikplayer weiterspielen. Tippe auf **Medienkarte**, um sie auch im [Medienplayer des Handys](docs/android-auto.md#auf-dem-handy-ohne-android-auto) zu sehen. **Pause** kehrt zur normalen Anzeige zurück. **Beenden** stoppt die Sitzung.

**Widget und Medienkarte** bleiben separat verfügbar. Über **Fahrt & Daten → Android Auto** die Vorschau ansehen und die Fahrtanzeige starten. Der linke Bereich zählt bis zum nächsten geschätzten Farbwechsel auf Grün oder Rot. Rechts steht bei Rot die rechnerische Höchstgeschwindigkeit, bei Grün die Mindestgeschwindigkeit bis zum Beginn von Gelb. Der untere Bereich erscheint nur bei aktivierter Kameraquelle mit einer passenden Meldung.

<img src="docs/screens/widget-red.png" width="49%" alt="Rote Ampel mit Zeit bis Grün, Höchsttempo und Kamerahinweis"> <img src="docs/screens/widget-green.png" width="49%" alt="Grüne Ampel mit Zeit bis Rot und Mindesttempo">

Die Bilder zeigen Testwerte im Widget-Format. Die App prüft die Anzeige alle 500 ms. Neue Messungen, verfügbare Widgets und die Aktualisierung auf dem Fahrzeugdisplay hängen von den Datenquellen und dem Host ab. [Einrichtung, Einschränkungen und Medienkarte](docs/android-auto.md)

## Abdeckung

Unter **Fahrt & Daten → Abdeckung prüfen** lassen sich Stadt, Straße oder Kreuzungsnummer suchen. Die Suche läuft lokal. Tippe auf die Kreuzung und dann auf **Abrufen**, um für eine Signalgruppe die letzte gemeldete Farbe mit Uhrzeit zu sehen. Das geht auch ohne GPS. Die Momentaufnahme wird nur auf erneuten Abruf aktualisiert.

Der Hamburger Datenstrom umfasst in PrioCar **6.370 Kfz-Fahrbeziehungen an 522 Kreuzungen** mit kürzlich beobachteten Signalen beim Katalogabruf am 21.12.2026. Darin enthalten sind zwei Grenzkreuzungen bei Norderstedt und eine bei Schenefeld. [Welche anderen Städte liefern Daten?](docs/signals.md) Einzelne Meldungen können jederzeit fehlen. Außerhalb der Abdeckung bleiben Karte, Suche, Routenführung und die optionale Kameraanzeige verfügbar.

Bei einer passenden Zufahrt in bis zu 250 m Entfernung fragt PrioCar die letzten 24 Signalwechsel direkt bei Hamburg ab. Die App empfängt Änderungen zusätzlich per MQTT und gleicht die nächste Ampel bei guter Verbindung alle 500 ms ab. Die App berücksichtigt Fahrtrichtung, Haltelinie und bei aktiver Route die Ausfahrt. Bei konkurrierenden Signalgruppen wird keine Richtung geraten. Der angezeigte Zustand ist die letzte Meldung der Stadt. Für die [Grüne Welle](docs/route-options.md#grüne-welle) kann die App zwei weitere Ampeln bis 500 m voraus abrufen. Für den Routenvergleich und zur späteren [Bestätigung eines Wechsels](docs/reports.md#ampeln-auswerten) sind weitere, begrenzte Abfragen möglich.

| Anzeige auf dem Handy | Bedeutung |
|---|---|
| Dunkle Zahl auf heller Karte, helle Zahl auf dunkler Karte | Die letzten drei vollständigen Umläufe ergeben ein ausreichend großes gemeinsames Grünfenster. |
| Gold mit Warndreieck | Die App schätzt z. B. aus der bisherigen Wartezeit bei Rot. **Ø inkl. Halt** zählt auch die Wartezeit mit. Ein niedriger Wert ist kein Tempo zum Kriechen. **Nur bei 70 m** bedeutet, dass schon die Ortungsungenauigkeit das Ergebnis ändern kann. |
| Grau | Vergleichstempo ohne Grünprognose. Fehlt eine verlässliche Geschwindigkeitsmessung, kann die Zahl entfallen. |

Ampeln und Schilder vor Ort haben Vorrang. Nie für Grün beschleunigen. [Beispiel, Rechenweg und Vergleich mit Hamburger Messwerten](docs/forecast.md)

## Kameras

**Bei einer Neuinstallation ist die Offline-Karte aktiviert.** In Deutschland dürfen Fahrzeugführende Blitzerwarnungen während der Fahrt nicht verwenden. Für die Planung im Stand einschalten und vor der Fahrt wieder ausschalten. [§ 23 Abs. 1c StVO](https://www.gesetze-im-internet.de/stvo_2013/__23.html)

Tippe im Stand auf der Hauptkarte auf das Ebenensymbol und aktiviere **Blitzer**. Du kannst ohne Route und ohne Standortfreigabe nachsehen. Die Karte behält beim Umschalten den gewählten Ausschnitt, das Ziel und die Route. Die Karte zeigt alle bekannten festen Positionen aus OpenStreetMap und, wenn das persönliche Datenmodul installiert ist, aus Blitzer.de. Bei gewähltem Direktabruf kommen aktuelle mobile Meldungen aus dem lokalen Speicher dazu. Verschieben und Zoomen lesen nur die lokalen Bestände des Ausschnitts. Bei der Auswahl eines Direktabrufs bleibt dieser an den Gerätestandort gebunden.

Unter **Fahrt & Daten → Kameras → Blitzer auf der Karte** findest du denselben Schalter. Bestätige die Quelle beim Einschalten im Stand. Ausschalten ist jederzeit möglich und beendet auch die Warnungen. In der öffentlichen Version steht nur die Offline-Karte zur Verfügung. In der persönlichen Version gibt es zusätzlich **Blitzer.de direkt** und bei aktiver Anzeige **Datenquelle wechseln**. Im Stand ohne Route sieht man den nächsten Punkt im Umkreis. Auf der Route prüft die App den Abstand entlang der Strecke.

Die [Routenvorschau und die Übersicht](docs/planner.md#kameras-entlang-der-route) zeigen bekannte Standorte bis zu 350 m links und rechts der angezeigten Wege. Dazu können Nebenstraßen und die Gegenrichtung gehören. PrioCar wählt die Punkte auf deinem Gerät aus. Der Direktabruf aktualisiert Daten am aktuellen Standort.

* **Nur Offline-Karte** enthält 78.079 feste Punkte aus mehreren Regionen. Die Daten können veraltet sein, fehlen oder für eine andere Fahrtrichtung gelten.
* **Blitzer.de direkt** ist nur in der persönlichen Android-Version mit dem separat bereitgestellten Datenmodul verfügbar. PrioCar aktualisiert selbstständig feste Standorte wöchentlich und mobile Meldungen alle fünf Minuten bei aktivem Standort in der App, in PrioCar Navi oder während der Fahrtanzeige. PrioCar benötigt dafür keine weitere App. Im Beispielmodus pausiert der Direktabruf. Ohne Netz bleiben gespeicherte feste Standorte verfügbar. Zehn Minuten nach dem letzten erfolgreichen Mobilabruf blendet PrioCar mobile Punkte aus. Im Direktmodus verwendet PrioCar für Fahrwarnungen und Streckenauswertung ausschließlich diese Quelle. Die Hauptkarte zeigt beide lokalen Bestände. Auswahl, Abstand und Zeitpunkt der Anzeige berechnet PrioCar selbst.

Beim Update bleiben gültige Einstellungen erhalten. Ist eine zuvor gewählte Quelle nicht mehr verfügbar, schaltet PrioCar die Anzeige aus. Erst nach erneuter Auswahl werden Kameras angezeigt.

## Daten und Datenschutz

PrioCar speichert Einstellungen, Kartenkacheln und deine Orte lokal auf dem Gerät. Die App zeichnet keine GPS-Spuren auf und benötigt kein Konto. [Zielvorschläge](docs/navigation.md#vorschläge-beim-tippen) verbinden lokale Treffer je nach Einstellung mit der Online-Suche. Es gibt keine Synchronisierung mit einem Google-Konto. Die Liste der Suchtreffer bleibt im Arbeitsspeicher. Netzbetreiber und angefragte Dienste können die jeweiligen Anfragen sehen.

* **Fahrtrückblick** speichert [Fahrtstatistiken](docs/reports.md#zeitvergleiche-und-datenschutz) standardmäßig auf dem Gerät. Es gibt keine automatische Löschung nach Anzahl oder Alter. Du kannst einzelne Fahrten oder den ganzen Verlauf löschen und die Speicherung ausschalten. Der Verlauf enthält keine GPS-Spuren und keine Google-Fahrzeiten.
* **[Lernen auf diesem Gerät](docs/reports.md#lernen-an-kreuzungen)** ist anfangs aktiv. Die Beobachtungen zu einzelnen Zufahrten bleiben gespeichert, bis du sie löschst. Neuere Werte zählen stärker. Die freiwillige JSON-Sicherung enthält die Beobachtungen im Klartext. Aus Kreuzungen und Besuchstagen lassen sich Wege ableiten.
* **[Kartenansichten und Verkehrslage](docs/map-layers.md#verbindung-und-datenquellen)** laden je nach Auswahl Kartenbereiche von EOX, dem Hamburger LGV oder Mapzen auf AWS. Für die städtischen Verkehrsfarben erhält Hamburg einen gerundeten Kartenausschnitt. In Köln, Bordeaux, Nantes und Barcelona ruft PrioCar die jeweilige Übersicht ohne Standortkoordinaten ab. Bei Nutzung von TomTom gehen Anfragen für die Kartenkacheln mit deinem Schlüssel an TomTom. Für die routenbezogene Schätzung kann PrioCar die städtischen Daten auch bei ausgeblendeter Verkehrsebene abrufen.
* **[Google Maps Routes API](docs/navigation.md#verkehr-und-routes-api-einrichten)** erhält nach Aktivierung auch unterwegs die genaue Startposition, Ziele, Zwischenpunkte und je nach Funktion Fahrtrichtung, Abfahrtszeit, Routenwünsche, Antrieb und Mautpassart. Google kann [pro Routenanfrage oder Matrixelement abrechnen](https://developers.google.com/maps/documentation/routes/usage-and-billing). Der bisherige Schlüssel für einen [einmaligen Fahrzeitvergleich](docs/reports.md#google-fahrzeit-mit-verkehr) bleibt auf ausdrücklich bestätigte Einzelabrufe beschränkt. Eine Dauer kannst du auch von Hand eintragen.
* **Gespeicherte Orte** enthalten den Namen des Ziels, seine Koordinaten sowie optional einen eigenen Namen, eine Einfahrt, die Zuordnung zu Zuhause oder Arbeit und die Auswahl für den Kurzbefehl. Persönliche Ortsnamen bleiben bei der Routes-Anfrage auf dem Gerät. Der Android-Auto-Bildschirm kann die Namen der Orte anzeigen.
* **Fahrt fortsetzen und Parkplatz** verwenden denselben Schalter wie der Zielverlauf. Die letzte unterbrochene Route einschließlich der offenen Stopps und der letzte Parkplatz haben kein Zeitlimit. Sie werden bei einer neuen Fahrt ersetzt oder bei Ankunft bzw. Abfahrt entfernt. Du kannst beide einzeln in der Suche verwerfen. Beim Ausschalten oder Löschen des Verlaufs entfernt die App beide Einträge nach Bestätigung.
* **Tankstellen, Ladepunkte und Parkplätze** sucht PrioCar auf Wunsch über Photon mit einem gerundeten Strecken- oder Zielpunkt. Für Preise erhält [Tankerkönig](https://creativecommons.tankerkoenig.de/) auf Wunsch den persönlichen Schlüssel, die Kartenmitte und den Radius. Die Stations- und Preisdaten stammen von Tankerkönig über die MTS-K unter [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.de). Beim Zeitvergleich können die Koordinaten mehrerer Kandidaten an die eingerichteten Routendienste gehen. Die Reichweitenprüfung für eine Station verwendet die berechnete Zufahrt und die vom Fahrzeug gemeldete Reichweite.
* Für **Rastplatz suchen** erhält die Autobahn GmbH die Autobahnnummer für [Stellplätze](https://verkehr.autobahn.de/o/autobahn/A7/services/parking_lorry) und [Ladepunkte](https://verkehr.autobahn.de/o/autobahn/A7/services/electric_charging_station). Der Routendienst erhält die Fahrtpunkte und bei der Zufahrtsprüfung auch die gewählte Anlage.
* **Zielverlauf** ist standardmäßig aktiv. Er merkt sich unterschiedliche Ziele bis zum Löschen mit Name, Koordinaten, Anzahl, letztem Startzeitpunkt und einem Wert für die Sortierung. Das Löschen des Verlaufs lässt Favoriten unverändert. Gezählt werden erfolgreiche Routenstarts und die erfolgreiche Übergabe an die externe Maps-App. Das bestätigt keine Ankunft. Die Vorschau, eine abgebrochene Anfrage, eine Neuberechnung und das Hamburg-Beispiel zählen nicht. Ab zwei Starts kann ein Ort unter **Häufig** erscheinen. Das Gewicht eines Starts halbiert sich alle 30 Tage. Unter **Ziel suchen → Verlauf** kannst du den Verlauf pausieren oder löschen.

* **Hamburg** erhält die ID der angefragten Ampel. Quellen sind [Traffic Lights Data Hamburg](https://suche.transparenz.hamburg.de/dataset/traffic-lights-data-hamburg6) und [Lichtsignalanlagen Hamburg](https://suche.transparenz.hamburg.de/dataset/lichtsignalanlagen-hamburg46) der Freien und Hansestadt Hamburg, zuständige Behörde – Landesbetrieb Straßen, Brücken und Gewässer. [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0). Kfz-Fahrbeziehungen wurden gefiltert, vereinfacht und mit Kreuzungsnamen verknüpft. [Leitfaden zu den Messwerten](https://www.daten-hamburg.de/tlf_public/TLD_UsageGuide_V1.2.pdf)
* **Android Auto** kann bei laufender Verbindung die Karte, die gewählte Route, den Standort und aktivierte Hinweise anzeigen. Sprachanweisungen verwenden eine auf dem Handy installierte deutsche Offline-Stimme. [Einrichtung und Datenschutz](docs/android-auto.md)
* **Karte und Routing** verwenden standardmäßig Daten von [© OpenStreetMap contributors](https://www.openstreetmap.org/copyright) unter ODbL. Die App lädt die Vektorkarte über [OpenFreeMap](https://openfreemap.org/) und [© OpenMapTiles](https://openmaptiles.org/). [Photon von komoot](https://photon.komoot.io/) erhält bei Online-Vorschlägen nach einer Tipppause von 280 ms den Suchtext ab zwei Zeichen und ggf. den auf 0,1° gerundeten Standort. Für eine Online-Route erhält je nach [Routenoptionen](docs/route-options.md) [OSRM](https://routing.openstreetmap.de/about.html) oder [Valhalla](https://valhalla.github.io/valhalla/start/introduction/#public-demo-server) von FOSSGIS Start, Stopps und Ziel. Für Tempolimits erhält Valhalla online auf 0,001° gerundete Kartenpunkte der Umgebung und gegebenenfalls vorausliegender Straßen. Bei [Offlinekarten](docs/offline.md) gehen die Kachelanfragen an OpenFreeMap und die Namen der Straßendateien an BRouter. Die lokale Suche und Routenberechnung laufen auf dem Gerät. [Kartenfehler melden](https://www.openstreetmap.org/fixthemap). Google-Kurzlinks werden über Google aufgelöst. Bei „In Google Maps starten“ werden die Koordinaten des Ziels und verbleibender Stopps an Google übergeben.
* **Offline-Kameradaten** stammen aus [hvdwolf / SpeedAlert Databases](https://github.com/hvdwolf/SpeedAlert_Databases) unter [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) auf Basis von OpenStreetMap. Koordinaten wurden gerundet, zusammengeführt und von Duplikaten bereinigt. [Datenstände und Regionen](assets/drive/camera_sources.json). Straßennamen aus dem [Geofabrik-Auszug Hamburg](https://download.geofabrik.de/europe/germany/hamburg.html) sind separat unter ODbL verfügbar. Fehlende Straßennamen kann Android mit der Kameraposition online ermitteln.
* **Blitzer.de direkt** speichert seine Datenbanken auf dem Gerät. Erst nach Auswahl dieser Quelle gehen Position, Tempo, Fahrtrichtung, App-Version und eine Installationskennung an den Originaldienst. Im Beispielmodus sind Position und Bewegung simuliert. Die Freigabe lässt sich über den Schalter für die Kameraanzeige widerrufen.

Die öffentlichen Dienste eignen sich für gelegentliche persönliche Nutzung. Vor breiter Verteilung eigene Kapazitäten einplanen und die Bedingungen der Karten-, Such- und Routingdienste prüfen.

## Entwicklung

PrioCar setzt den [PrioBike-Fork](https://github.com/priobike/priobike-flutter-app) als eigenständige Android-App mit der Paketkennung `de.nabil.priocar` fort. Die früheren Radverkehrsdienste, das alte Oberflächendesign und die Deployment-Workflows sind in [legacy](legacy/) archiviert. Der ursprüngliche vollständige Stand ist im Commit `d8c1f0c6` verfügbar. Der aktive Build benötigt weder Mapbox-Token noch Firebase-Konfiguration. Der Dart-Paketname bleibt `priobike`.

Getestet mit Flutter 3.35.7, Dart 3.9.2, JDK 17, Android SDK 36, NDK 27.0.12077973 und CMake 3.22.1. Mindestversion Android 8 (API 26).

```sh
flutter pub get
flutter analyze
flutter test
dart run tools/live_probe.dart 2421
flutter run
```

Für eine signierte APK die eigene lokale `android/key.properties` nach dem Beispiel anlegen und `flutter build apk --release` ausführen. Schlüssel und Zugangsdaten gehören nicht ins Repository. Der öffentliche Build enthält die Offline-Karte für feste Kameras. Das private Datenmodul und seine Datenbanken sind hier nicht enthalten. Die Integration lässt sich mit `flutter test --dart-define=PRIOCAR_ORIGINAL=true` anhand simulierter Antworten prüfen.

### Lite und Full bauen

Nach `flutter pub get` erstellt [tools/build_apks.sh](tools/build_apks.sh) nacheinander `build/priocar/PrioCar-Lite.apk` und `build/priocar/PrioCar-Full.apk`. Das Skript [prüft beide Pakete](tools/verify_buildings.py) vor der Ausgabe. Ohne lokale Signierkonfiguration sind die APKs unsigniert.

Für Lite allein genügt `flutter build apk --release --dart-define=PRIOCAR_LITE=true`. Der normale Build bleibt Full. Beide Einzelbefehle schreiben dieselbe Ausgabedatei `app-release.apk`. Beide Ausgaben verwenden dieselbe Paketkennung. Bei gleicher Signatur und gleicher oder höherer Versionsnummer kannst du die Ausgabe per Update wechseln. Die andere Ausgabe wird dabei ersetzt.

Beim ersten Android-Build lädt [Gradle](android/brouter.gradle) die festgelegten BRouter-Quellen, prüft die SHA-256-Prüfsumme und bindet das Fahrprofil mit der MIT-Lizenz ein. [Entwicklerhinweise zu Offlinekarten](docs/offline.md#entwicklung)

Die Kataloge sind im Repository enthalten. Zum Aktualisieren dienen `python3 tools/hamburg_catalog.py`, `python3 tools/cameras.py` mit curl und 7z sowie [tools/camera_streets.py](tools/camera_streets.py) mit einem passenden Hamburg-Auszug. Anschließend die Datenänderungen und Referenztests prüfen. Der [Prüfbericht](docs/checks.md) beschreibt die Grenzen der Tests. Der Quellcode steht unter der [MIT-Lizenz](LICENSE). Die gesonderten Datenlizenzen bleiben bestehen.

[Ankunft an der Tür](docs/planner.md#ankunft-an-der-tür) ergänzt die Autofahrt um Suche, Ausstieg und Fußweg. Frühere Besuche kannst du freiwillig bestätigen und auf dem Gerät löschen.

[Hamburger Parkscheinautomaten](docs/planner.md#parkscheinautomaten) zeigen Tarifzeiten und Höchstdauer. Die optionale Erinnerung öffnet die Android-Uhr und zieht den Fußweg zum Auto ab.

[Parkplätze vergleichen](docs/planner.md#parkplätze-vergleichen) stellt Straßenrand, Parkhaus und P+R gegenüber. Eigene Angaben zu Kosten, Termin und Verzögerungen bleiben auf der Vergleichsseite.

[Weiter mit StadtRAD](docs/planner.md#weiter-mit-stadtrad) zeigt ab dem Parkplatz die Radfahrt und den Ersatzweg, falls das letzte Rad vergriffen ist.

[Luft am Fußweg](docs/planner.md#luft-am-fußweg) zeigt den Hamburger Stationsindex mit Ortszeit und Abstand zum gerouteten Weg.

[P+R mit Anschluss](docs/planner.md#pr-mit-anschluss) sucht Hamburger Regional- und S-Bahn-Fahrten in GTFS.de mit optionalem Umstieg und Rückkehr zum Auto. Eigene Fahrten aus der HVV-Auskunft bleiben möglich.

Die freiwillige [Fahrzeugdiagnose](docs/planner.md#fahrzeugdiagnose) prüft im Stand die tatsächlich gewährten Berechtigungen und erfasst Signalabstände und Latenzen für höchstens 60 Sekunden.

[Lokale Fahrzeugprofile](docs/planner.md#fahrzeugprofile) verbinden eigene Fahrzeugangaben mit einer bestätigten Kartendarstellung. Android Auto kann beim Zuordnen helfen.

[Kilometer vergleichen](docs/planner.md#kilometer-vergleichen) verbindet die Fahrtdetails mit einem freiwilligen Vergleich von Kilometerstand, Tempo und Kartenstrecke.

[Positionsvergleich](docs/planner.md#positionsvergleich) prüft in der freiwilligen Diagnose Alter, Genauigkeit und Übereinstimmung der horizontalen Telefon- und Fahrzeugposition.

[Beifahrer · Stopp vorschlagen](docs/planner.md#beifahrer) vergleicht bei verbundener Projektion zwei Wege am Telefon. Die Zielführung im Auto läuft bis zur bestätigten Übernahme weiter.

[Parkdeck und Rückweg](docs/planner.md#parkdeck-und-rückweg) merkt auf Wunsch einen Punkt mit Notiz. Die örtliche Rückrichtung funktioniert ohne Fahrplan- und Routenabruf. Bei passenden Sensoren lässt sich die relative Ebene abschätzen.

[Luft am Zielweg](docs/planner.md#luft-am-zielweg) ordnet einem selbst markierten Fußweg bundesweit nahe Stationen des Umweltbundesamts zu.

[Eine frühere Einfahrtszeit prüfen](docs/planner.md#einfahrtszeit-aus-parkdeck) erleichtert die freiwillige Bestätigung eines abgeschlossenen Besuchs.

[Der Parkplatzvergleich mit Bahn](docs/planner.md#bahnfahrten-im-parkplatzvergleich) übernimmt auf Wunsch einen geprüften Fahrplan und berücksichtigt den nächsten erreichbaren Anschluss in beiden Richtungen.
