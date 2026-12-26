# Fahrzeuge in PrioCar

Öffne über das Reglersymbol **Fahrt & Daten → Fahrzeug** und wähle eines der zehn Modelle. PrioCar speichert die Auswahl auf dem Gerät und übernimmt sie auch in Android Auto. Mit **Navigationspfeil** wechselst du zurück zur gewohnten Anzeige. Alle Modelle sind in der App enthalten.

## Größe auf der Karte

Die Standardkarte zeichnet das Fahrzeug an seinem Kartenpunkt im selben Bild wie die Gebäude. Beim Verschieben folgt es dem Boden. Steht ein Gebäude im Blickfeld, verdeckt es das Fahrzeug ganz oder teilweise. In der 360°-Nahansicht bleibt das Modell sichtbar.

Beim [Hineinzoomen](navigation.md#zoom-und-routenübersicht) vergrößert PrioCar alle zehn 3D-Modelle gleichmäßig in Länge, Breite und Höhe. Bei den üblichen Maßstäben soll das Auto auch im Abstand gut zu erkennen sein. Bei sehr starkem Zoom nähert sich die Anzeige kontinuierlich den hinterlegten Modellmaßen. Dabei können Teile des Autos über den Bildschirmrand hinausreichen. Die blaue Route folgt bei kurzem Abstand ungefähr der Breite eines gezeichneten Fahrstreifens. Daraus lässt sich weder die tatsächliche Spurbreite noch deine Position in der Spur ablesen.

In der laufenden Navigation siehst du unter dem 3D-Auto die Straßenoberfläche. Kurz vor dem vorderen Stoßfänger bleibt die Straße noch frei. Dann gewinnt die Routenlinie über mehrere Meter an Farbe. Das gilt auch beim Drehen der Kamera und für die Farben der Verkehrslage. Wie weit der Übergang reicht, richtet sich nach der Größe des dargestellten Autos. Bei der Routenplanung, in der Übersicht und mit dem Navigationspfeil bleibt die ganze Linie sichtbar.

Die beiden Aufnahmen zeigen eine simulierte Fahrt auf der Willy-Brandt-Straße in Hamburg.

<img src="screens/route-orbit-day.jpg" width="48%" alt="Der Golf auf dem Asphalt mit der Routenlinie vor der Motorhaube"> <img src="screens/route-orbit-night.jpg" width="48%" alt="Weicher Beginn der Routenlinie im Scheinwerferlicht">

Simulierte Fahrt auf der Willy-Brandt-Straße in Hamburg. Android-16-Emulator, Entwicklungsstand vom 26. Dezember 2026. Kartendaten von [OpenFreeMap](https://openfreemap.org/), © [OpenMapTiles](https://openmaptiles.org/) und © [OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

Das Fahrzeug wächst auf dem Handy, auf Android-Radios mit direkt installierter App und in PrioCar Navi auf Android Auto mit dem Maßstab. Der Navigationspfeil behält seine Größe. Beim Übergang zur 360°-Nahansicht wählt PrioCar den Abstand so, dass du das ganze Modell betrachten kannst.

## Innenraum und Türen

In der [Nahansicht](#nahansicht-auf-handy-und-android-radio) siehst du durch die Scheiben Sitze, Lenkrad und Armaturen. Je nach Blickwinkel spiegeln die Scheiben stärker oder geben den Blick ins Fahrzeug frei. Beim offenen Ferrari 458 Spider kannst du von oben ins Cockpit schauen. Zum Ausprobieren der Kamerafahrt genügt **Hamburg ausprobieren**.

Mit aktuellen [Türsignalen](vehicle-inputs.md#türen-und-heckklappe) öffnen und schließen sich im Stand die entsprechenden Teile am Modell. Das funktioniert auf dem Handy und auf der Karte von **PrioCar Navi** in Android Auto. Der Öffnungswinkel ist eine Animation. Bei ausgeschalteten Systemanimationen wechselt das Modell direkt zwischen offen und geschlossen.

| Modell | Bewegliche Teile |
|---|---|
| Porsche 911 GT3 RS, Ferrari 458 Spider, BRABUS BODO | Beide Vordertüren |
| VW Golf 6 R | Beide Vordertüren und die Heckklappe des Dreitürers |
| Audi RS 3, RS 6 und RS 7, Mercedes-AMG S 63 | Vier Seitentüren und Heckklappe bzw. Kofferraumdeckel |
| Mercedes-AMG G 63 | Vier Seitentüren und die seitlich angeschlagene Hecktür mit Reserverad |
| Toyota Land Cruiser 70 | Vier Seitentüren und zwei Heckflügel, die auf dasselbe Signal reagieren |

Die Anzeige richtet sich nach dem gewählten Modell. Meldet das Auto zum Beispiel eine offene hintere Tür, bleibt der dreitürige Golf unverändert. Unter **Fahrt & Daten → Android Auto → Fahrzeugdaten** kannst du die empfangenen Meldungen unabhängig vom Modell prüfen. **Bei fehlenden Daten zeigt das Modell geschlossene Türen. Das bestätigt nicht, dass die Türen am Auto geschlossen sind.**

## Lackierungen

Tippe auf eines der sechs Farbfelder beim gewählten Modell. Die Vorschau und das Auto auf der Karte übernehmen die Farbe sofort. Der Haken markiert die Auswahl. PrioCar merkt sich die Lackierung für jedes Modell einzeln auf diesem Gerät. Sie gilt auch für die 360°-Ansicht und Android Auto. Beim Wechsel zum Navigationspfeil bleiben die Farben gespeichert.

<img src="screens/paint-ferrari.png" width="32%" alt="Der offene Ferrari 458 Spider mit ausgewählter gelber Lackierung."> <img src="screens/paint-golf.png" width="32%" alt="Beim Golf 6 R ist Rot ausgewählt.">

<img src="screens/paint-landscape.png" width="82%" alt="Farbwahl für den roten Golf im Querformat. Der Ferrari bleibt gelb.">

Aufnahmen aus PrioCar 2.19.0 im Android-16-Emulator. Die erste Farbe in jeder Reihe ist die ursprüngliche Lackierung. Sie bleibt nach einem Update erhalten, bis du sie änderst.

| Modell | Original | 2 | 3 | 4 | 5 | 6 |
|---|---|---|---|---|---|---|
| Porsche 911 GT3 RS | <img src="../assets/garage/gt3rs.webp" width="116" alt="Porsche 911 GT3 RS in Weiß"><br>Weiß | <img src="../assets/garage/gt3rs-black.webp" width="116" alt="Porsche 911 GT3 RS in Schwarz"><br>Schwarz | <img src="../assets/garage/gt3rs-red.webp" width="116" alt="Porsche 911 GT3 RS in Rot"><br>Rot | <img src="../assets/garage/gt3rs-blue.webp" width="116" alt="Porsche 911 GT3 RS in Blau"><br>Blau | <img src="../assets/garage/gt3rs-yellow.webp" width="116" alt="Porsche 911 GT3 RS in Gelb"><br>Gelb | <img src="../assets/garage/gt3rs-lime.webp" width="116" alt="Porsche 911 GT3 RS in Limette"><br>Limette |
| Ferrari 458 Spider | <img src="../assets/garage/spider.webp" width="116" alt="Ferrari 458 Spider in Rot"><br>Rot | <img src="../assets/garage/spider-black.webp" width="116" alt="Ferrari 458 Spider in Schwarz"><br>Schwarz | <img src="../assets/garage/spider-white.webp" width="116" alt="Ferrari 458 Spider in Weiß"><br>Weiß | <img src="../assets/garage/spider-blue.webp" width="116" alt="Ferrari 458 Spider in Blau"><br>Blau | <img src="../assets/garage/spider-yellow.webp" width="116" alt="Ferrari 458 Spider in Gelb"><br>Gelb | <img src="../assets/garage/spider-green.webp" width="116" alt="Ferrari 458 Spider in Grün"><br>Grün |
| Toyota Land Cruiser 70 | <img src="../assets/garage/lc70.webp" width="116" alt="Toyota Land Cruiser 70 in Sand"><br>Sand | <img src="../assets/garage/lc70-black.webp" width="116" alt="Toyota Land Cruiser 70 in Schwarz"><br>Schwarz | <img src="../assets/garage/lc70-white.webp" width="116" alt="Toyota Land Cruiser 70 in Weiß"><br>Weiß | <img src="../assets/garage/lc70-red.webp" width="116" alt="Toyota Land Cruiser 70 in Rot"><br>Rot | <img src="../assets/garage/lc70-ocean.webp" width="116" alt="Toyota Land Cruiser 70 in Tiefblau"><br>Tiefblau | <img src="../assets/garage/lc70-green.webp" width="116" alt="Toyota Land Cruiser 70 in Grün"><br>Grün |
| Mercedes-AMG G 63 | <img src="../assets/garage/g63.webp" width="116" alt="Mercedes-AMG G 63 in Graphit"><br>Graphit | <img src="../assets/garage/g63-black.webp" width="116" alt="Mercedes-AMG G 63 in Schwarz"><br>Schwarz | <img src="../assets/garage/g63-white.webp" width="116" alt="Mercedes-AMG G 63 in Weiß"><br>Weiß | <img src="../assets/garage/g63-red.webp" width="116" alt="Mercedes-AMG G 63 in Rot"><br>Rot | <img src="../assets/garage/g63-blue.webp" width="116" alt="Mercedes-AMG G 63 in Blau"><br>Blau | <img src="../assets/garage/g63-green.webp" width="116" alt="Mercedes-AMG G 63 in Grün"><br>Grün |
| Mercedes-AMG S 63 | <img src="../assets/garage/s63.webp" width="116" alt="Mercedes-AMG S 63 in Silber"><br>Silber | <img src="../assets/garage/s63-black.webp" width="116" alt="Mercedes-AMG S 63 in Schwarz"><br>Schwarz | <img src="../assets/garage/s63-white.webp" width="116" alt="Mercedes-AMG S 63 in Weiß"><br>Weiß | <img src="../assets/garage/s63-wine.webp" width="116" alt="Mercedes-AMG S 63 in Bordeaux"><br>Bordeaux | <img src="../assets/garage/s63-navy.webp" width="116" alt="Mercedes-AMG S 63 in Nachtblau"><br>Nachtblau | <img src="../assets/garage/s63-green.webp" width="116" alt="Mercedes-AMG S 63 in Grün"><br>Grün |
| BRABUS BODO | <img src="../assets/garage/bodo.webp" width="116" alt="BRABUS BODO in Carbon"><br>Carbon | <img src="../assets/garage/bodo-silver.webp" width="116" alt="BRABUS BODO in Silber"><br>Silber | <img src="../assets/garage/bodo-white.webp" width="116" alt="BRABUS BODO in Weiß"><br>Weiß | <img src="../assets/garage/bodo-wine.webp" width="116" alt="BRABUS BODO in Bordeaux"><br>Bordeaux | <img src="../assets/garage/bodo-blue.webp" width="116" alt="BRABUS BODO in Blau"><br>Blau | <img src="../assets/garage/bodo-green.webp" width="116" alt="BRABUS BODO in Grün"><br>Grün |
| Audi RS 3 | <img src="../assets/garage/rs3.webp" width="116" alt="Audi RS 3 in Limette"><br>Limette | <img src="../assets/garage/rs3-black.webp" width="116" alt="Audi RS 3 in Schwarz"><br>Schwarz | <img src="../assets/garage/rs3-white.webp" width="116" alt="Audi RS 3 in Weiß"><br>Weiß | <img src="../assets/garage/rs3-red.webp" width="116" alt="Audi RS 3 in Rot"><br>Rot | <img src="../assets/garage/rs3-blue.webp" width="116" alt="Audi RS 3 in Blau"><br>Blau | <img src="../assets/garage/rs3-purple.webp" width="116" alt="Audi RS 3 in Violett"><br>Violett |
| Audi RS 6 | <img src="../assets/garage/rs6.webp" width="116" alt="Audi RS 6 in Tiefblau"><br>Tiefblau | <img src="../assets/garage/rs6-black.webp" width="116" alt="Audi RS 6 in Schwarz"><br>Schwarz | <img src="../assets/garage/rs6-white.webp" width="116" alt="Audi RS 6 in Weiß"><br>Weiß | <img src="../assets/garage/rs6-red.webp" width="116" alt="Audi RS 6 in Rot"><br>Rot | <img src="../assets/garage/rs6-silver.webp" width="116" alt="Audi RS 6 in Silber"><br>Silber | <img src="../assets/garage/rs6-green.webp" width="116" alt="Audi RS 6 in Grün"><br>Grün |
| Audi RS 7 | <img src="../assets/garage/rs7.webp" width="116" alt="Audi RS 7 in Violett"><br>Violett | <img src="../assets/garage/rs7-black.webp" width="116" alt="Audi RS 7 in Schwarz"><br>Schwarz | <img src="../assets/garage/rs7-white.webp" width="116" alt="Audi RS 7 in Weiß"><br>Weiß | <img src="../assets/garage/rs7-red.webp" width="116" alt="Audi RS 7 in Rot"><br>Rot | <img src="../assets/garage/rs7-blue.webp" width="116" alt="Audi RS 7 in Blau"><br>Blau | <img src="../assets/garage/rs7-green.webp" width="116" alt="Audi RS 7 in Grün"><br>Grün |
| VW Golf 6 R | <img src="../assets/garage/golf6r.webp" width="116" alt="VW Golf 6 R in Blau"><br>Blau | <img src="../assets/garage/golf6r-black.webp" width="116" alt="VW Golf 6 R in Schwarz"><br>Schwarz | <img src="../assets/garage/golf6r-white.webp" width="116" alt="VW Golf 6 R in Weiß"><br>Weiß | <img src="../assets/garage/golf6r-red.webp" width="116" alt="VW Golf 6 R in Rot"><br>Rot | <img src="../assets/garage/golf6r-silver.webp" width="116" alt="VW Golf 6 R in Silber"><br>Silber | <img src="../assets/garage/golf6r-green.webp" width="116" alt="VW Golf 6 R in Grün"><br>Grün |

## Dachschrift des Land Cruiser

Wähle unter **Fahrt & Daten → Fahrzeug** den **Toyota Land Cruiser 70**. Der arabische Schriftzug ist die [Schahāda von der saudi-arabischen Flagge](https://commons.wikimedia.org/wiki/File:الشهادة_في_علم_السعودية.svg). Die Schrift verläuft mittig in Längsrichtung über das gerippte Dach. Das Motiv ist im Modell 2,34 m lang und 78 cm breit. An beiden Enden bleiben rund 9 cm frei. Auf Sand und Weiß erscheint die Schrift in Anthrazit, auf Schwarz, Rot, Tiefblau und Grün in Warmweiß. Das funktioniert auch offline.

Tippe auf **Fahrzeug ansehen** und ziehe mit einem Finger nach unten. Drehe die Ansicht, bis die Motorhaube nach links zeigt. So siehst du die Schrift aufrecht. In Android Auto öffnet **360°** die Nahansicht.

<img src="screens/lc70-roof-sand.jpg" width="46%" alt="Sandfarbener Land Cruiser mit dunkler Schahāda, von hinten und oben gesehen."> <img src="screens/lc70-roof-green.jpg" width="46%" alt="Grüner Land Cruiser mit heller Schrift und eingeschalteten Scheinwerfern bei Nacht.">

Aufnahmen des Entwicklungsstands von PrioCar 2.29.1 im Android-16-Emulator. Die Aufnahmen zeigen die Kartenfläche mit simuliertem Standort und Licht. [Alle sechs Lackierungen bei Tag und bei Nacht vergleichen](screens/lc70-roof-comparison.jpg).

<img src="screens/lc70-roof-auto.png" width="82%" alt="Der rote Land Cruiser mit der hellen Schahāda auf dem Dach bei einem Ampelstopp in der Android-Auto-Karte.">

Android-Auto-Kartenfläche der signierten Version 2.29.1 im [Projektionstest](../tools/projection_test/). Der Halt an der Ampel und die Meldungen sind simuliert.

## Licht bei Nacht

<img src="screens/vehicle-light-front.jpg" width="31%" alt="Der Golf mit beiden Lichtkegeln auf der Hamburger Straße."> <img src="screens/vehicle-light-turn.jpg" width="31%" alt="Der linke Blinker leuchtet orange."> <img src="screens/vehicle-light-rear.jpg" width="31%" alt="Roter Lichtschein hinter dem Golf beim Bremsen.">

Drei Bilder aus der Nachtfahrt mit [simulierten Fahrzeugdaten](../android/app/src/androidTest/java/de/nabil/priocar/AvatarFilmTest.kt) in der Hamburger Kartenansicht, Version 2.18.0. Fahrposition und Ampelphase sind simuliert.

Zwei Lichtkegel folgen den Scheinwerfern beim Drehen und Zoomen. Je nach Blickwinkel siehst du die hellen Leuchtflächen von vorn oder den roten Schein auf der Fahrbahn hinter dem Auto. Bei geneigter Karte prüft PrioCar während der Fahrt und beim Rundblick die Umrisse naher Gebäude. Beim Abbiegen folgt der Lichtschein der ausgerichteten Fahrzeugfront. Andere Wände und offene Durchfahrten beeinflussen die beleuchtete Fläche. Trifft der Lichtkegel auf eine sichtbare Wand, zeichnet PrioCar dort einen abgestuften Lichtschein. Reichweite, Reflexionen und Helligkeit sind grafische Annäherungen.

Die [Fahrzeugdaten](vehicle-inputs.md) haben Vorrang. Bei einem gemeldeten Abschalten erlischt der Lichtkegel. Nachts ergänzt die Simulation den Lichtkegel um Fernlicht, sofern das Fahrzeug kein ausgeschaltetes Licht meldet. PrioCar steuert keine Fahrzeugleuchten. Blinker folgen dem Signal des Autos. Der gewählte Navigationspfeil bleibt unverändert.

<img src="screens/vehicle-wall-off.png" width="46%" alt="Der Golf mit ausgeschaltetem Abblendlicht vor einer dunklen Hauswand."> <img src="screens/vehicle-wall-on.png" width="46%" alt="Scheinwerferlicht auf der Straße und an der Gebäudefassade.">

[Vergleich mit demselben Golf](../android/app/src/androidTest/java/de/nabil/priocar/FacadeMapTest.kt) in der Kartenansicht des Android-Emulators, Version 2.22.1. Die simulierte Position liegt vor einer Fassade der Hamburger Karte. Links ist das Licht ausgeschaltet, rechts ist der simulierte Fernlichtkegel sichtbar.

## Bremslicht

Bei allen zehn Autos leuchten die Bremslichter beim Verzögern auf. Die Funktion ist auf dem Handy, auf dem Android-Radio und in Android Auto automatisch aktiv, sobald du ein 3D-Modell ausgewählt hast.

Wenn das Auto den Zustand der Bremslichter meldet, gilt dieser auch beim Ausrollen oder im Stand. Ohne dieses Signal wertet PrioCar eine deutliche Abnahme des [GPS-Tempos oder ersatzweise des Fahrzeugtempos](vehicle-inputs.md#tempoquelle) aus. Das kann auch bei Motorbremsung passieren. Das Modell blendet die Lichter beim Beschleunigen oder nach 1,4 Sekunden ohne weitere Verzögerung wieder aus. Kleine Schwankungen, ungenaue Messungen und der Wechsel der Geschwindigkeitsquelle sollen kein Aufleuchten auslösen.

<img src="screens/brake-before.png" width="48%" alt="Rücklicht des Golf bei Nacht."> <img src="screens/brake-slowing.png" width="48%" alt="Bremsleuchten des Golf mit rotem Licht auf der Straße.">

Links das Rücklicht, rechts das Bremslicht bei unverändertem Abblendlicht. [Simulierte Beleuchtung](../android/app/src/androidTest/java/de/nabil/priocar/AvatarFilmTest.kt) in der Hamburger Kartenansicht des Android-Emulators, Version 2.21.0.

## VW Golf 6 R

Wähle **VW Golf 6 R** am Ende der Liste. Das Modell zeigt den Dreitürer mit schwarzen Spiegeln, silbernen 19-Zoll-Talladega-Felgen und zwei mittigen Endrohren. Zum Ausprobieren reicht **Hamburg ausprobieren**. Die Animation funktioniert auch ohne Verbindung zum Auto.

<img src="screens/golf-picker.png" width="31%" alt="Der Golf 6 R ist im Fahrzeugmenü ausgewählt."> <img src="screens/golf-demo.png" width="31%" alt="Kamerafahrt um den Golf in der Hamburger Demo, schräg von vorn.">

<img src="screens/golf-landscape.png" width="82%" alt="Der Golf von schräg hinten in der Handyansicht im Querformat.">

PrioCar 2.17.0 im Android-16-Emulator. Die Demo simuliert Standort und Tempo. Bei diesen Aufnahmen lag keine aktuelle Ampelfarbe vor. Deshalb bleibt das Signal dunkel. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## Weitere Modelle

| Porsche 911 GT3 RS | Ferrari 458 Spider mit offenem Verdeck | Toyota Land Cruiser 70 mit Schnorchel |
|---|---|---|
| ![GT3 RS](../assets/garage/gt3rs.webp) | ![458 Spider](../assets/garage/spider.webp) | ![Land Cruiser 70](../assets/garage/lc70.webp) |
| **Mercedes-AMG G 63** | **Mercedes-AMG S 63** | **BRABUS BODO** |
| ![G 63](../assets/garage/g63.webp) | ![S 63](../assets/garage/s63.webp) | ![BODO](../assets/garage/bodo.webp) |
| **Audi RS 3** | **Audi RS 6** | **Audi RS 7** |
| ![RS 3](../assets/garage/rs3.webp) | ![RS 6](../assets/garage/rs6.webp) | ![RS 7](../assets/garage/rs7.webp) |

## Nahansicht auf Handy und Android-Radio

Der [Leistungsmodus](design.md#grafik-und-gps) gilt für die Handykarte und Android Auto. Bei aktiver Einstellung folgen Kamerafahrt und Raddrehung der Bildwiederholrate des Displays. Bei ausgeschalteter Einstellung strebt die App rund 30 Bilder pro Sekunde an und zeichnet große Modelle mit geringerer Auflösung. Der Rundblick dauert gleich lang. Räder, Licht, Schatten und Türen bleiben animiert.

Wähle unter **Fahrt & Daten → Fahrzeug** ein 3D-Modell. Tippe auf der Karte auf den Rundpfeil **Fahrzeug ansehen**. Das funktioniert auch ohne Route. In [PrioCar Navi auf Android Auto](android-auto.md#nahansicht) heißt die Taste **360°**.

* **Im Stand** dreht sich die Kamera langsam um das Auto. Eine Runde dauert rund 72 Sekunden. Bei einer Standardroute startet der Rundblick auch automatisch, wenn du beim Start oder am Ende der Route stehst. Die Ansicht hat kein Zeitlimit. Sie endet, wenn du anfährst, die Ortung veraltet oder du sie schließt.
* **Während der Fahrt** dauert eine manuell geöffnete Nahansicht höchstens zehn Sekunden. Dafür müssen eine aktuelle, genaue Position und ein verlässliches Tempo vorliegen. Fällt die Ortung aus, kehrt die Kamera früher zurück. Eine verpasste Startansicht holt PrioCar unterwegs nicht nach.
* **Bei Rot** gelten eigene [Einstellungen für den Ampelstopp](#an-einer-roten-ampel). Die vergrößerte Ampel zeigt die letzte verfügbare Meldung. Fehlt die Farbinformation, leuchtet keine Lampe. Maßgeblich ist die Ampel auf der Straße.

**Blickwinkel wählen.** Ziehe in der Nahansicht mit einem Finger nach links oder rechts, um das Auto von einer anderen Seite zu sehen. Mit einer Bewegung nach oben oder unten änderst du die Neigung. Nach dem Loslassen hält die Kamera diesen Blickwinkel, bis du erneut ziehst oder die Nahansicht endet. Ein kurzer Tipp auf die Karte oder **×** bringt dich mit einem weichen Übergang zurück zur Fahransicht. Probiere die Gesten im geparkten Auto aus.

<img src="screens/orbit-start.png" width="48%" alt="Langsame Rundfahrt mit dem G 63 bei Nacht von hinten."> <img src="screens/orbit-drag.png" width="48%" alt="Nach der Wischbewegung ist der G 63 von der Seite und von oben zu sehen.">

Kartenansicht von PrioCar 2.21.0 im Android-Emulator mit simuliertem Standort und Licht in Hamburg. Beide Bilder zeigen dasselbe Fahrzeug vor und nach einer Wischbewegung.

<img src="screens/vehicle-idle.png" width="31%" alt="Der Golf in der 3D-Ansicht im Stand ohne laufende Navigation.">

Ohne Route und mit simuliertem GPS in PrioCar 2.21.0. Das Kreuz über dem 2D-Schalter beendet den Rundblick.

Zum Ausprobieren ohne GPS wähle **Hamburg ausprobieren**. Die Demo zeigt eine kurze Kamerafahrt, die du mit dem Rundpfeil wiederholen kannst. Die folgenden Aufnahmen mit dem 458 Spider stammen aus Version 2.15.0, noch vor der manuellen Winkelwahl.

<img src="screens/vehicle-picker.png" width="31%" alt="Auswahl der Fahrzeuge"> <img src="screens/vehicle-stop.png" width="31%" alt="Beide Einstellungen für den Halt bei Rot sind aktiv"> <img src="screens/vehicle-demo.png" width="31%" alt="Die Kamera zeigt den offenen Ferrari mit einer Ampel im Hamburg-Beispiel">

<img src="screens/vehicle-landscape.png" width="82%" alt="Roter Spider beim Rundblick im Querformat. Rechts oben bleibt das aktuelle Signal zu sehen.">

Im Querformat richtet sich der Ausschnitt nach der freien Kartenhöhe. Beim Heranzoomen passt sich das Modell dem Maßstab der Straße an. In der normalen Navigation bleibt es auch aus der Entfernung gut erkennbar. Die Räder drehen sich entsprechend dem gemessenen Tempo und ihrem Radius. Bleiben die Messungen aus, halten sie an. Bremssättel und Reserveräder bleiben fest.

Die Aufnahmen zeigen den Android-16-Emulator. Im Hamburg-Beispiel sind Standort und Tempo simuliert, die Schaltmeldungen kommen aus Hamburg. Die App dreht die tatsächliche Karte um die angezeigte Position. Die Standardkarte verwendet auch offline verfügbare Gebäudeumrisse und vereinfachte Höhen. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## An einer roten Ampel

Beim Abbremsen auf höchstens 8 km/h kann die Kamera in den letzten zwölf Metern vor der roten Ampel oder dem Routenziel schon etwas näherkommen. Der automatische Rundblick beginnt erst im Stand. Beim langsamen Anrollen bleibt das Fahrzeug kurz groß im Bild, bei schnellerer Fahrt kehrt die Karte zügiger zur normalen Ansicht zurück.

Öffne im Fahrzeugmenü **Automatische 3D-Ansicht**. Beide Schalter sind nach der ersten Fahrzeugwahl eingeschaltet.

* **Bei Rot einblenden** startet die Ansicht einmal pro Halt. Dafür muss PrioCar die Zufahrt erkennen, eine aktuelle Rotmeldung haben und mindestens zwei Sekunden Stillstand zwischen 1 und 60 Metern vor der Haltelinie messen. Bei erkannter Warteschlange bleibt die normale Karte sichtbar.
* **Bis zum Anfahren zeigen** hält die Ansicht auch über Rot-Gelb und Grün hinweg offen, solange du stehst und die Daten aktuell bleiben. Schaltest du diese Option aus, endet die automatische Nahansicht bei Rot nach spätestens zehn Sekunden. Bei einem Wechsel der Zufahrt, veralteten Daten oder einer unerwarteten Signalfolge endet sie früher.

## Android Auto

<img src="screens/auto-orbit.png" width="82%" alt="Roter Golf von der Seite nach einer Wischbewegung auf der projizierten Karte mit grüner Ampel und Blitzerhinweis.">

PrioCar 2.21.0 im [Projektionstest](../tools/projection_test/) mit simulierten Fahrdaten. Nach dem Ziehen blieb der Golf auch über zwölf Sekunden später im gewählten Winkel sichtbar.

Auf der [Karte von PrioCar Navi](android-auto.md#nahansicht) dreht sich die Kamera auch beim automatischen Ampelstopp. Mit **Zur Karte** beendest du die Nahansicht. Welche Tasten und Gesten verfügbar sind, hängt vom Fahrzeugdisplay ab. Zum Ändern des Blickwinkels muss Android Auto die Wischbewegungen an PrioCar weitergeben. Bei wenig Platz haben die Fahrhinweise Vorrang.

Bei direkter Installation auf einem Android-Radio gilt die Handybedienung. Bei ausgeschalteten Systemanimationen bleibt die automatische Kamerafahrt aus.

### Frühere Ansichten

Die folgenden Aufnahmen zeigen frühere Versionen. Damals blieb der Blickwinkel bei Rot fest und die Kamerafahrt setzte eine Parkfreigabe voraus.

<img src="screens/cabin-auto-day.png" width="48%" alt="3D-Fahrzeug mit modelliertem Innenraum auf der Tageskarte von PrioCar Navi."> <img src="screens/cabin-auto.png" width="48%" alt="3D-Fahrzeug in der Nachtansicht von PrioCar Navi.">

PrioCar 2.20.0 im [Projektionstest](../tools/projection_test/) mit simulierten Fahrdaten. Links siehst du den Halt an einer roten Ampel in 800 × 480 Pixeln, rechts die Nachtansicht in 1280 × 720 Pixeln. Je nach Lichteinfall und Blickwinkel sind die Sitze hinter den getönten Scheiben unterschiedlich gut sichtbar.

<img src="screens/paint-auto-day.png" width="48%" alt="Roter Golf 6 R beim simulierten Ampelstopp in Android Auto."> <img src="screens/paint-auto.png" width="48%" alt="Roter Golf 6 R mit Abblendlicht bei Nacht in der Android-Auto-Kartenfläche.">

Der [Projektionstest](../tools/projection_test/) der signierten Version 2.19.0 zeigt den rot lackierten Golf bei Tag und bei Nacht. Position und Ampeln sind simuliert.

<img src="screens/golf-light-drive.png" width="48%" alt="Der Golf mit Abblendlicht auf der nächtlichen Route."> <img src="screens/golf-light.png" width="48%" alt="Der Golf mit zwei Lichtkegeln in der 3D-Nahansicht bei Nacht.">

Die beiden Nachtansichten aus Version 2.18.0 zeigen die Fahrt und die Nahansicht mit simulierter Parkfreigabe. Der Projektionstest verwendet eine simulierte Route und Ampelphase. Ohne Messwerte leuchtet am Modell das simulierte Abblendlicht.

<img src="screens/golf-drive.png" width="32%" alt="Der Golf auf der Route in Hamburg in der normalen Fahransicht."> <img src="screens/golf-red.png" width="32%" alt="Der blaue Golf 6 R beim Halt vor einer roten Ampel."> <img src="screens/golf-auto.png" width="32%" alt="Nahansicht des Golf 6 R bei Nacht mit simulierter Parkfreigabe.">

Die drei älteren Golf-Aufnahmen stammen aus 2.17.0. Die Beispiele mit dem 458 Spider zeigen 2.15.0.

<img src="screens/vehicle-auto-day.png" width="48%" alt="Helle Android-Auto-Karte mit dem roten Ferrari vor einer roten Ampel"> <img src="screens/vehicle-auto.png" width="48%" alt="Nachtkarte mit dem 458 Spider und einer grünen Ampel">

<img src="screens/vehicle-auto-focus.png" width="48%" alt="Halt bei Rot aus einem festen Blickwinkel"> <img src="screens/vehicle-auto-parked.png" width="48%" alt="Geparkter 458 Spider bei Nacht aus der 360°-Ansicht">

Die Aufnahmen zeigen die Kartenfläche der signierten App im [Projektionstest](../tools/projection_test/) mit simulierten Fahrdaten. Bedienelemente ergänzt das Fahrzeug. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## Wie die Modelle entstehen

Die [Modellbauwerkzeuge](../tools/garage/) erzeugen die zehn eigenen Nachbildungen. Formen, Abmessungen und Ausstattung sind angenähert. Lack, Glas, Metall, Reifen und Leuchten reagieren unterschiedlich auf das Licht. Beim Drehen ändern sich Reflexe und Lichtkanten.

PrioCar berechnet die Schatten aus der Form des jeweiligen Fahrzeugs. An den Auflageflächen der Reifen ist der Schatten besonders dicht. Unter der Karosserie laufen die Ränder weicher aus. Auch offene Türen verändern den Schatten. Bei Nacht tritt der seitliche Schlagschatten zurück. Die Beleuchtung folgt dem Kartendesign. Der tatsächliche Sonnenstand und die Umgebung vor Ort werden nicht gemessen.
