# Offlinekarten in PrioCar

Die Modelle für [Hamburg in 3D](hamburg-3d.md) sind bereits in der App gespeichert. Für Straßen und Ortsnamen vor Ort brauchst du die jeweilige Offlinekarte. Das Löschen eines Kartenbereichs lässt die Gebäudemodelle in der App.

## Einen Bereich speichern

1. Im Stand das Reglersymbol öffnen. Unter **Fahrt & Daten → Offlinekarten** auf **Bereich auswählen** tippen. Bei einem ausgewählten Ziel führt das Downloadsymbol in der Zielvorschau direkt zur Auswahl.
2. Mit der Lupe einen Ort suchen oder die Karte verschieben und zoomen. Mit Standortfreigabe startet die Auswahl an deiner Position. Ohne Ziel und Standort beginnt sie auf der Weltkarte. Bei der Installation ist die Downloadliste leer.
3. Den Rahmen so wählen, dass Start, Ziel und mögliche Umleitungen hineinpassen. Bei Bedarf über den Stift den Namen ändern. Die Vorschau zeigt Kachelzahl, geschätzte Übertragung für Karte und Straßendaten sowie freien Speicher.
4. **Laden** einmal antippen. Der Auftrag bleibt in **Meine Karten** sichtbar. PrioCar lädt die benötigten Zoomstufen, Schriftzeichen und Straßendaten und erstellt einen lokalen Suchindex. Du kannst den Bildschirm verlassen und den Download später pausieren oder fortsetzen.
5. Vor der Abfahrt **Offline verfügbar** abwarten. Die gespeicherten Gebiete erscheinen zusammen in der normalen Fahransicht. Die Route darf Grenzen zwischen direkt angrenzenden oder überlappenden Gebieten überqueren.

<img src="screens/offline-select.png" width="31%" alt="Kartenausschnitt mit 1.933 Kacheln und geschätzter Downloadgröße"> <img src="screens/offline-ready.png" width="31%" alt="Gespeicherte Karte mit Datenständen und Einstellungen"> <img src="screens/offline-drive.png" width="31%" alt="Offline-Route zum Hamburger Hauptbahnhof im Flugmodus">

Die Aufnahmen zeigen PrioCar 2.11.0 auf einem Android-16-Emulator mit simulierter Position und echten Kartendaten. Die Auswahl ist nur ein Beispiel. Die App hat keine voreingestellte Stadt. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## Größe und Speicher

* **Karte** umfasst Vektorkacheln von OpenFreeMap, die den Rahmen auf den Zoomstufen 0 bis 14 schneiden. Randkacheln reichen über den Rahmen hinaus. PrioCar legt die Kacheln selbst fest. Es lädt weder einen Weltbestand noch ein Bundesland als Kartenpaket.
* **Straßendaten** enthalten das für die Routenberechnung benötigte Wegenetz von [BRouter](https://brouter.de/brouter/segments4/). Eine Datei deckt 5 × 5 Grad ab. An einer Grenze können mehrere Dateien nötig sein. Überlappende Karten verwenden vorhandene Straßendateien gemeinsam.
* **Gesamtverbrauch** enthält zusätzlich den lokalen Suchindex, laufende Downloads und temporäre Kopien bei Aktualisierungen. Die Größenangabe bei einer einzelnen Karte umfasst ihre Kacheln und den Suchindex. Die gemeinsam genutzten Straßendaten zählen einmal zum Gesamtverbrauch. Löschen der letzten zugehörigen Karte gibt diese Daten wieder frei.

Im Test um Hamburg ergaben rund 52 × 54 km **1.933 Kacheln**. Die Vorschau schätzte 131 MB Karte und 309 MB zusätzliche Straßendaten. Tatsächlich wurden rund 54 MB Kartenressourcen und 309 MB Straßendaten übertragen. Mit Suchindex waren anschließend 374 MB belegt. Dichte Bebauung, Zoomstufen und die Lage an Dateigrenzen beeinflussen diese Werte. Bei einem zweiten Test in Berlin reichte eine der vorhandenen Straßendateien aus. Für den gewählten Berliner Ausschnitt kamen rund 28 MB für Karte und Suchindex hinzu.

Die [öffentlichen Bedingungen von OpenFreeMap](https://openfreemap.org/tos/) erlauben je einzeln gestartetem Download höchstens 50 MB und 3.000 Kacheln. Bei gesonderter Freigabe für automatische Großdownloads verarbeitet PrioCar die Auswahl in aufeinanderfolgenden Gruppen mit einem gemeinsamen Fortschritt. Technische Obergrenzen sind 150 km je Seite und 60.000 Kartenkacheln. Die tatsächliche Größe hängt auch vom Breitengrad und vom verfügbaren Speicher ab. Der Rahmen kann die Datumsgrenze nicht überschreiten.

## Offline fahren

Mit Internet nutzt die Standardnavigation Photon bereits für [Vorschläge beim Tippen](navigation.md#vorschläge-beim-tippen). Den Weg berechnet FOSSGIS in der Voreinstellung mit [OSRM](https://routing.openstreetmap.de/about.html). Änderst du die [Routenoptionen](route-options.md#routenoptionen-festlegen), gehen Start und Ziel an den [Valhalla-Dienst von FOSSGIS](https://valhalla.github.io/valhalla/start/introduction/#public-demo-server). Fehlt die Verbindung, wechselt PrioCar bei vorhandenen Karten zur lokalen Suche und Routenberechnung. Auch wenn der Onlinedienst ausfällt, versucht PrioCar die lokale Berechnung.

Mit **Nur offline suchen und routen** bleiben Suchvorschläge, Ortssuche und Berechnung der Standardroute auch bei aktiver Verbindung auf dem Gerät. Für eine Online-Suche außerhalb gespeicherter Gebiete den Schalter wieder ausschalten.

<img src="screens/offline-search.png" width="32%" alt="Lokale Suchergebnisse für Hamburg Hauptbahnhof mit Luftlinienentfernungen im Flugmodus">

Die Suche fasst nahe beieinanderliegende, gleichnamige Kartenbeschriftungen zusammen. Die Entfernung neben einem Treffer ist die Luftlinie. Die Streckenlänge ergibt sich erst bei der Routenberechnung.

* **Ziel suchen** findet beschriftete Straßen, Orte und Einrichtungen aus den Kacheln. Die Abdeckung variiert. Es gibt kein vollständiges Hausnummernverzeichnis. Bei unklarer Adresse kannst du **Ort auf der Karte auswählen** verwenden, auf der Hauptkarte lange drücken oder eine gespeicherte Einfahrt wählen. Ein Google-Maps-Kurzlink braucht eine Internetverbindung zum Auflösen.
* **Route starten** berechnet eine Autoroute. Start und Ziel müssen an erreichbaren Straßen liegen. Der gesamte berechnete Weg muss im gespeicherten Gebiet bleiben. Verläuft er außerhalb, schlägt die App eine Erweiterung des Gebiets vor. Auch [selbst geplante Zwischenstopps](planner.md) sind offline möglich. Parkplätze kannst du selbst auf der Karte markieren. Mit **Ladepunkte offline ansehen → Laderegister Deutschland** findest du [Standorte, Anschlüsse und Nennleistungen](charging-register.md) rund um deinen Besuch. Für den Umweg mit Fußwegen, die Belegung, Parkplätze und Tankstellen benötigst du Internet.
* **PrioCar Navi** in [Android Auto](android-auto.md) verwendet dieselben Downloads wie das Telefon. Verwaltung und Aktualisierung erfolgen auf dem Telefon. Für gesprochene Hinweise im Auto muss dort eine deutsche Offline-Stimme installiert sein.
* **[Tempolimits](planner.md#tempolimits)** fragt PrioCar im Offline-Modus nicht neu ab. Bereits geladene Straßendaten können bis zu 15 Minuten im Arbeitsspeicher bleiben.
* **[Kartenansicht](map-layers.md)** wechselt auf die Straßenkarte. Satellitenbilder, Geländedaten und Verkehrsfarben sind im Download nicht enthalten. Die Auswahl unter **Grafik & GPS** bleibt für die nächste Online-Nutzung gespeichert.
* **Live-Dienste** wie Ampelmeldungen und aktuelle Kamerameldungen benötigen weiterhin Internet. Die Option zur Offline-Suche schaltet diese Dienste nicht aus.
* **[Abfahrt planen](planner.md#abfahrt-planen)** rechnet offline mit Streckenzeiten und gegebenenfalls früheren Vergleichsfahrten. Aufenthalte, Puffer und fixierte Stopps bleiben in der Planung nutzbar. Die automatischen Google-Anfragen und die städtische Verkehrsschätzung pausieren im Offline-Modus.

## Routenoptionen offline

Wähle im Stand unter **Fahrt & Daten → Routenoptionen** die **Schnellste Route** oder die **Kürzeste Strecke**. Die Auswahl gilt auch beim Wechsel zur lokalen Berechnung. PrioCar verwendet dafür [BRouter](https://brouter.de/brouter/) mit einer passenden Variante des [Autoprofils `car-vario`](https://github.com/abrensch/brouter/blob/ddceb13809a78ed8e0305f6ccf7b9dfa9bef2b68/misc/profiles2/car-vario.brf). Es gibt einen Vorschlag. Auch bei der kürzesten Strecke berechnet BRouter die geschätzte Fahrzeit. Live-Verkehr fließt in keine der beiden Varianten ein.

Wenn du **Mautstraßen**, **Autobahnen** oder **Fähren** meiden möchtest, schließt BRouter entsprechend gekennzeichnete Wege aus. Fehlen Angaben in den gespeicherten Straßendaten, kann ein solcher Abschnitt trotzdem vorkommen. Gibt es etwa zu einer Insel nur eine Fährverbindung, kann die Berechnung mit ausgeschlossenen Fähren scheitern. Prüfe dann deine Auswahl und den Kartenausschnitt. PrioCar setzt die Optionen nicht selbstständig zurück.

Die lokalen Abbiegehinweise nennen die Richtung. Die Straßendateien liefern dafür keine verlässlichen Straßennamen und keine [Spurpfeile](route-options.md#spurwahl). Das gilt auch für eine offline berechnete Route in Android Auto.

## Aktualisieren und löschen

Bei überlappenden Ausschnitten prüft PrioCar zuerst die Karte mit dem jüngsten OpenFreeMap-Datum. Fehlt dort eine Kachel, sucht die App sie in den anderen gespeicherten Gebieten. Bei gleichem Datenstand entscheidet der letzte Download. Karten ohne erkennbares Ausgabedatum kommen zuletzt.

**Nur über WLAN** ist voreingestellt und wartet auf eine von Android als ungetaktet eingestufte Verbindung. Ohne diese Einschränkung können große Mobilfunkübertragungen anfallen.

Über **⋮** neben dem Namen kannst du eine Karte umbenennen, aktualisieren oder löschen. Um die Grenzen zu ändern, speichere einen neuen Bereich und entferne bei Bedarf die bisherige Karte. Bei einer Aktualisierung bleibt der bisherige Kartenausschnitt bis zum erfolgreichen Abschluss verfügbar. Abbrechen verwirft den angefangenen Auftrag. Pausieren erhält den Fortschritt. Android kann Hintergrundaufträge bei Verbindungsverlust oder Energiesparmaßnahmen unterbrechen.

<img src="screens/offline-shared.png" width="31%" alt="Zwei gespeicherte Gebiete in Hamburg und Berlin mit 355 MB Gesamtverbrauch"> <img src="screens/offline-deleted.png" width="31%" alt="Nach dem Entfernen von Hamburg bleibt Berlin mit den gemeinsam verwendeten Straßendaten verfügbar">

In diesem Beispiel waren zwei kleinere Bereiche gespeichert. Nach dem Löschen von Hamburg sank der Gesamtverbrauch von 355 auf 154 MB. Die für Berlin noch benötigten Straßendaten blieben erhalten.

**Automatisch aktualisieren** ist bei freigeschalteten Großdownloads optional und zunächst aus. Die Intervalle sind täglich, wöchentlich oder alle 30 Tage. PrioCar prüft im Hintergrund bei ausreichendem Akkustand und ungetakteter Verbindung, welche Karten fällig sind. Android bestimmt die genaue Ausführungszeit. Auch bei einer täglichen Prüfung kann der Anbieter noch denselben Datenstand liefern.

**Geladen am** ist der Zeitpunkt der lokalen Installation. **OpenFreeMap** nennt die Kartenversion aus der Adresse des Anbieters. **BRouter** zeigt den ältesten vom Server gemeldeten Änderungsstand aller beteiligten Straßendateien. Einzelne Wege können älter sein. Karten und Suchindex liegen im privaten Speicher der App. Entfernen der App löscht diese Daten.

## Entwicklung

Der normale Android-Build enthält einen einzigen Downloadablauf. Die Berechtigung für größere automatische Downloads gehört zur jeweiligen Nutzung. Nur bei vorliegender gesonderter Freigabe von OpenFreeMap wird `priocar.openfreemap.bulk=true` in der lokalen, von Git ignorierten Datei `android/local.properties` gesetzt. Ohne Eintrag gelten die öffentlichen Grenzen. Die Downloadquelle ist in beiden Fällen OpenFreeMap. Der Client beschränkt parallele Zugriffe, verwendet eine App-Kennung, berücksichtigt `Retry-After` und behält bei einer Fortsetzung die Kartenversion bei.

[BRouter 1.7.11](https://github.com/abrensch/brouter/tree/ddceb13809a78ed8e0305f6ccf7b9dfa9bef2b68) steht unter der [MIT-Lizenz](https://github.com/abrensch/brouter/blob/ddceb13809a78ed8e0305f6ccf7b9dfa9bef2b68/LICENSE). Der Android-Build prüft die Quellversion und den SHA-256-Wert. Für lokale Builds kann `BROUTER_SOURCE_ZIP` auf das unveränderte Quellarchiv zeigen. Die Größenliste in `road-sizes.properties` enthält nur Byte-Schätzungen.

Für den [JVM-Test](../tools/brouter_test/run.sh) dem Skript ein Verzeichnis mit `E5_N50.rd5` und `E10_N50.rd5` übergeben. Die Android-Tests simulieren große Kachelübertragungen. Der optionale Gerätetest mit echten Straßen braucht diese beiden Dateien im privaten App-Verzeichnis `files/offline-fixture/` und den Instrumentierungsparameter `-e segments true`. [Prüfstand](checks.md#version-2110)
