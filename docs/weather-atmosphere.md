# Tageslicht und Wetter auf der Karte

## Bedienung

Öffne **Einstellungen → Grafik & GPS → Tageslicht & Wetter** im Stand. Das Tageslicht folgt dem GPS-Ort und der Gerätezeit. Beim Verschieben der Karte bleibt der Standort unverändert. Die Blickrichtung folgt der jeweiligen Kamera auf dem Handy und in Android Auto. Das helle oder dunkle Design bleibt wie eingestellt. Bei senkrechter Draufsicht gibt es keinen Horizont.

**DWD automatisch aktualisieren** ist anfangs ausgeschaltet. Erst **Aktivieren** im Hinweisfenster erlaubt den wiederkehrenden Abruf, auch ohne Ziel. Voraussetzung sind eine geöffnete App oder aktives Android Auto, die Freigabe der offenen Verkehrsdaten, eine Internetverbindung und eine aktuelle Position im Radargebiet. Im Beispielmodus und bei lokaler Netzwerkeinstellung ruht der automatische Abruf. **Bewegung reduzieren** zeigt ruhende Partikel. Die Android-Einstellung für ausgeschaltete Animationen wird ebenfalls berücksichtigt.

Der DWD erhält die IP-Adresse. Die Anfragen enthalten weder Standort noch Ziel oder Route. Beide Anzeigen nutzen gemeinsam höchstens einen automatischen Abruf je fünf Minuten. Pro Abruf sind es bis zu **2,125 MiB Nutzdaten**, bei zwölf Abrufen bis zu **25,5 MiB je Stunde** plus Verbindungsdaten, auch im Mobilfunknetz. Die App speichert die Einstellungen und den frühesten nächsten Abruf. Messwerte und Raster bleiben im Arbeitsspeicher. Ausschalten des automatischen Abrufs löscht die Wetterdaten. Bei einmalig geladenen Werten ist auch **Abruf stoppen und Wetterdaten löschen** verfügbar.

**Route ansehen → Details anzeigen → Wetter auf der Strecke → Jetzt abrufen** bleibt eine separate, einmalige Abfrage mit Vorschau für die Strecke und bis zu 19 MiB. Aktuelle Raster und Stationswerte stehen anschließend auch der Karte zur Verfügung. Der automatische Abruf verwendet für die Intensität nur den Anfang des RV-Archivs. Antwortet der Server ohne gültigen Teilbereich, verzichtet die App auf diesen neuen Messwert.

## Daten und Grenzen

| Quelle | Verwendung | Altersgrenze |
| --- | --- | --- |
| [DWD HYMEC NG](https://opendata.dwd.de/weather/radar/composite/hymecng/) | Geschätzte Niederschlagsart je Rasterzelle, bis 1 MiB automatisch | 15 Minuten |
| [DWD RV](https://opendata.dwd.de/weather/radar/composite/rv/) | Letzte Fünfminutensumme als Rate in mm/h, bis 1 MiB automatisch | 15 Minuten |
| [DWD Station Hamburg-Fuhlsbüttel](https://opendata.dwd.de/weather/weather_reports/poi/10147-BEOB.csv) | Bewölkung, Wind und Sichtweite im Umkreis von 25 km, bis 128 KiB | 90 Minuten |
| [NOAA-Sonnenmodell](https://gml.noaa.gov/grad/solcalc/calcdetails.html) | Geometrische Sonnenposition aus GPS und UTC, atmosphärische Brechung für die Anzeige | Lokale Berechnung |

Das Radar schätzt den Niederschlag für eine Fläche. Die Stationswerte können vom Wetter am Fahrzeug abweichen. Fehlende Partikel bedeuten unter anderem fehlende Daten, Trockenheit oder eine Überdeckung. Fehlt nur die Intensität, bleibt die bestätigte Art dezent sichtbar. Die Grafik ersetzt keine amtliche Warnung.

Auf der Route werden bekannte Tunnel aus der Streckengeometrie und den Anbieterdaten berücksichtigt. Ergänzend prüft die Karte auch in freier Fahrt ab Zoom 14 bei Niederschlag die eingeblendeten Straßen am Fahrzeug. Das funktioniert nur bei eindeutigen Tunnel- oder Überdeckungsmerkmalen. Bei übereinanderliegenden Straßen, fehlenden Kartendaten und außerhalb des sichtbaren Ausschnitts kann eine Überdeckung unerkannt bleiben. Die Erkennung anhand der Kartenmerkmale wirkt lokal auf die Darstellung.

## Übergabe an Android

`RoadScene` verwaltet getrennte Änderungen pro Anzeige. Ein fehlender Schlüssel behält den letzten Wert. Ein leeres `Float64List` unter `weather` löscht ihn. Jede Szene erneuert die Sonnenposition nach spätestens 30 Sekunden bei laufender Positionsversorgung. `RoadWeather.current` sperrt eine über 90 Sekunden alte Szene und deutliche Uhrsprünge in die Zukunft. Die simulierte Android-Auto-Routenprüfung verwirft echte Wetterwerte.

| Index | Einheit und Bedeutung |
| --- | --- |
| 0 | UTC der Szene in Millisekunden seit 1970 |
| 1–3 | Azimut im Uhrzeigersinn ab Norden, geometrische Höhe in Grad, aufsteigend als 1 |
| 4 | −1 unbekannt, 0 trocken, 1 Regen, 2 Schneeregen, 3 Schnee, 4 Graupel, 5 Hagel, 6 großer Hagel |
| 5–9 | mm/h, Wolkenanteil 0 bis 1, Wind in m/s, Herkunft in Grad, Sicht in km. −1 bedeutet fehlend |
| 10–12 | Exklusive UTC-Ablaufzeiten für Art, Intensität und Stationswerte in Millisekunden. 0 bedeutet fehlend |
| 13–14 | Bestätigte Überdeckung auf der Route und reduzierte Bewegung als 0 oder 1 |

Folgefunktionen lesen `RoadFrame.weather?.kindAt(nowMillis)`, `rateAt(nowMillis)` und `stationAt(nowMillis)`. Die Sonne bleibt unabhängig von der Verfügbarkeit der Wetterdaten. `SkyModel` mischt Tagesfarben in linearem RGB. Der Canvas zeichnet die Palette in sRGB. Die lokale Ebene `drive-atmosphere` liegt unter `footprints`, Straßen, Beschriftungen, Route und Signalen. Bei Globusansicht, Pause, Abschalten oder Szenenverlust wird sie entfernt. Bei einem Stilwechsel wird sie neu aufgebaut.

Die Partikel nutzen die monotone Gerätezeit. Zellwechsel blenden über 1,6 Sekunden über. Im Tunnel verschwinden Partikel direkt. Die längste Bildseite ist auf 512 Pixel begrenzt, im Sparbetrieb oder bei Wärmestufe 1 auf 368, bei Stufe 2 auf 288. Bewegte Bilder werden frühestens nach 45 beziehungsweise 80 ms erneuert. Bei Stufe 2 bleibt das Wetter statisch. Eine ruhende Szene ohne Kamerabewegung wartet auf eine Änderung oder das nächste Ablaufdatum.

## Scheibenwischer am 3D-Auto

Wähle ein 3D-Auto, öffne im Stand die Nahansicht und drehe die Kamera schräg vor die Frontscheibe. Auf dem Handy und in Android Auto bewegen sich die beiden Frontwischer bei Regen, Schneeregen, Schnee, Graupel und Hagel. Sie zeigen eine Simulation mit den bereits verfügbaren DWD-Daten. Die App fragt dafür keine weiteren Daten ab und steuert keine Fahrzeugfunktion. Ein ruhender Wischer ist kein Beleg für eine trockene Straße.

Die Niederschlagsart und die Intensität bestimmen, wie schnell die Wischer über die Scheibe laufen und wie lange sie unten warten. Schneeregen löst bei gleicher Rate früher Dauerwischen aus als Schnee. Fehlt nur die Intensität, gilt ein langer Intervallbetrieb. Eine gemessene Nullrate, Trockenheit, fehlende oder abgelaufene Niederschlagsart und erkannte Tunnel oder Überdeckungen führen zurück in die Parkstellung. Beim Löschen der Daten, mit **Bewegung reduzieren**, bei abgeschalteten Android-Animationen und unter hoher Wärmelast ruhen die Wischer sofort.

`WeatherAtmosphere.weather` enthält auch die lokal erkannte Überdeckung. `NativeRoad` übergibt das Ergebnis je Anzeige über `RoadAvatar.place` an `AvatarView`. `WiperMotion` prüft die Gültigkeit gegen UTC und nutzt für die Bewegung die monotone Gerätezeit. Ein Hin- und Rückweg dauert je nach Stufe 0,84 bis 1,44 Sekunden. Die Pause reicht bis 5,5 Sekunden. Ein Wechsel der Geschwindigkeit greift nach dem laufenden Wischzug. Der Sparbetrieb und Wärmestufe 1 verringern die Zahl der Zwischenbilder bei unveränderter Wischdauer.

Unter 144 Pixeln Fahrzeugdurchmesser ohne Lichtkegel wird keine Wischerbewegung angefordert. Während der Intervalle schläft die Animation bis zum nächsten Wischzug. Bei ausgeblendeter oder pausierter Anzeige entfallen die Rückrufe. `AvatarPose.wiperPhase` reicht von 0 am Scheibenfuß bis 1 am oberen Umkehrpunkt. Der gemeinsame OpenGL-Renderer zeichnet die undurchsichtigen Teile vor dem Glas mit Tiefentest. Pro Renderkontext verwendet er einen einzigen zusätzlichen Vertexpuffer, auch beim Fahrzeugwechsel. Bei unveränderter Stellung entfällt das erneute Hochladen.

Die [Wischerberechnung](../tools/garage/wipers.py) liest die fertigen Scheiben aus den Fahrzeugnetzen. Nach Änderungen an diesen Netzen in der App-Wurzel `python3 -B tools/garage/wipers.py` ausführen und mit `python3 -B tools/garage/check_wipers.py` prüfen. Die gemeinsame Geometrie liegt in `garage/wipers.wit`, die Bewegungsdaten je Modell in `garage/<id>.wip`. Fehlen die Daten eines Modells oder sind sie beschädigt, bleibt das Auto ohne Wischer sichtbar.

## Licht auf 3D-Gebäuden

Bei aktiven 3D-Gebäuden ab Kartenzoom 13 folgt das Licht dem gleichen GPS-Sonnenstand wie der Himmel. Die beleuchtete Fassadenseite bleibt beim Drehen der Karte ortsfest. In der Dämmerung werden warme Töne sichtbar. Bewölkung mildert Kontraste und Glanz. Niederschlag verändert die Farbwerte leicht. Die Darstellung enthält keine Aussage über Schnee auf einem bestimmten Dach. Die Auswahl von hellem oder dunklem Design bleibt unabhängig. Die Beleuchtung braucht keine weiteren Abrufe.

`BuildingLight.sample(weather, now, night)` liest die vorhandene Szene. Die Sonnenhöhe berücksichtigt die gleiche atmosphärische Brechung wie `SkyModel.light`. Wolken, Niederschlagsart und Rate verfallen einzeln. Ist die Art gültig und die Rate unbekannt, gilt wie bei den Partikeln eine schwache Intensität von 0,22. Die Stärke für eine gültige positive Rate r in mm/h ist `0,17 + 0,83 × min(1, ln(1+r)/ln(26))`. Eine gemessene Nullrate, eine unbekannte Art oder eine Überdeckung im Wetterpaket ergibt keinen Niederschlagseffekt. Bei fehlenden Wettermessungen bleibt der lokale Sonnenstand nutzbar. Ohne Freigabe für Tageslicht, bei fehlendem Paket oder nach mehr als 90 Sekunden gilt die ursprüngliche Beleuchtung des Stils.

Die Funktion liefert mit `asUniforms()` eine Momentaufnahme. Die Felder 0 bis 2 sind die normierte Richtung **zur** Sonne in Ost, Nord und Oben. Der Azimut A läuft im Uhrzeigersinn ab Norden. Der Vektor ist `(sin A cos h, cos A cos h, sin h)` für die scheinbare Höhe h. Der Direktanteil ist `smoothstep(−1°, 5°, h) × (1 − 0,85 C) × (1 − 0,35 P)` bei Wolkenanteil C und Niederschlagsstärke P. Die Wärme folgt `SkyModel.light(...).twilight × (1 − 0,75 C)`. Die Himmelsfarbe und die ursprünglichen Materialtöne verbleiben in ihren bisherigen Farbräumen.

| Vierergruppe | RGB oder Richtung | Vierter Wert |
| --- | --- | --- |
| 0 | Ost, Nord, Oben | Stärke der Glanzlichter |
| 1 | Indirekte Beleuchtung des Materials | Wolkenanteil C |
| 2 | Direkte Beleuchtung des Materials | Niederschlagsstärke P |

Pro Ansicht veröffentlicht `FlagFrames.daylight` das vollständige Array in einem Schritt. Das GL-Programm in `city.cpp` bindet die Werte einmal vor dem ersten sichtbaren Modell. `district.cpp` nutzt dasselbe Programm für Übersicht, Detail und Fensterflächen. Die Nachtbeleuchtung der Fenster, Signallichter und der separate Fahnenpass bleiben eigenständig. Das Standardgebäude erhält das [MapLibre-Licht](https://maplibre.org/maplibre-style-spec/light/) mit Kartenbezug, Azimut A und Polarwinkel `max(0°, min(90°, 90° − h))`. Für diesen Stil gibt es eine gemeinsame Lichtfarbe und Intensität. Bei Abschalten wird der vorherige Anker mit Position, Farbe und Intensität wiederhergestellt. Ein Timer pro sichtbarer Ansicht prüft den jeweils nächsten Ablauf auch bei ruhender Karte. Es gibt keinen zusätzlichen Animationstakt.

## Prüfung auf dem Gerät

1. **Handy und Android Auto** mit gleicher Position und verschiedener Blickrichtung öffnen. Morgens Richtung Sonne und dann entgegen der Sonne drehen. Das warme Streulicht soll der Blickrichtung folgen. Abends den Farbunterschied prüfen. In der Draufsicht und auf dem Globus darf kein Horizont erscheinen.
2. **Freie Fahrt** ohne Route öffnen, die Zustimmung zunächst abbrechen und dann erteilen. Zeitstempel im Wetterabschnitt prüfen. App schließen, Projektion trennen und die ausbleibende Übertragung kontrollieren. Nach einem Neustart innerhalb von fünf Minuten darf kein zweiter automatischer Abruf entstehen.
3. **Gerätetests** mit `WeatherModelTest` und `WeatherCanvasTest` durchführen. Synthetische Niederschläge in Aufnahmen als Simulation kennzeichnen. Regenlinien, Schneeflocken, Mischform, Graupel und beide Hagelgrößen bei wechselnder Neigung prüfen. Namen, Fahrspurhinweise, Route, Ampeln und Bremsinformationen müssen frei bleiben.
4. **Übergänge** am Elbtunnel, beim Verlust des GPS-Signals und bei abgelaufenem Radar kontrollieren. Nach dem Wechsel von Standardkarte auf Satellit oder Gelände, nach Pause und nach Neuanbindung von Android Auto darf jeweils nur eine Wetterebene erscheinen. Leistungsmodus, reduzierte Bewegung, Android-Animationen und Wärmestufen getrennt prüfen.

### Scheibenwischer in Lite und Full

1. `WiperMotionTest`, `WipersTest`, `AvatarViewTest` und `RoadAvatarTest` ausführen. Für den Sichtvergleich `de.nabil.priocar.AvatarFilmTest` mit `-e wiperPreview true -e car golf6r` aufrufen. Der Test verwendet die Hamburg-Karte und simuliert Regen mit 10 mm/h. Den automatischen Wetterabruf dafür ausgeschaltet lassen. Aufnahmen als Simulation kennzeichnen.
2. Unter `cache/wiper-preview/golf6r-day-portrait/` zeigen `000.jpg` bis `004.jpg` dieselbe Ansicht in Schritten von 250 ms. Die beiden Wischer beginnen unten, erreichen im dritten Bild den oberen Umkehrpunkt und stehen im fünften wieder unten. Zweites und viertes Bild sollen die gleiche Stellung der Arme zeigen. Auf doppelte Blätter, sichtbare Lücken zur Scheibe und Überdeckung durch die A-Säulen achten. Mit `-e film night -e landscape true` und anderen Modell-IDs wiederholen.
3. Im Stand auf beiden Anzeigen bei fester Kamera den Wechsel zwischen Intervall und Dauerwischen prüfen. Bei Überdeckung, Datenverlust, Pause und Rückkehr in die Übersicht darf kein Wischer in der Scheibenmitte stehen bleiben. Danach Nahansicht, Modellwechsel, deaktivierte Animationen, Türen und Beleuchtung prüfen.

### Gebäude in Lite und Full

1. `BuildingLightTest` und `WeatherModelTest` ausführen. Für Aufnahmen den bestehenden Android-Instrumentierungstest `de.nabil.priocar.LandmarksTest` mit `-e landmarks true -e cityDaylight true` starten. Die übrigen Film-, Blatt- und Galerieoptionen weglassen. Der Test verwendet simulierte Wetterwerte am Kontorhausviertel und schreibt `city-light-*.png` in den App-Cache. Aufnahmen entsprechend kennzeichnen.
2. `base`, `dawn`, `day`, `turn`, `cloudy`, `rain`, `snow` und `dusk` bei gleicher Gebäudeauswahl vergleichen. Die Schattenseite muss bei bedecktem Himmel etwas heller und der Glanz schwächer sein. Die Drehung um 90° darf das Licht nicht mitnehmen. Glas und Backstein müssen erkennbar bleiben. Fotos der Dächer, Beschriftungen und Routenfarben dürfen keinen zusätzlichen Farbfilter erhalten.
3. `stale` und `expiry` prüfen ein bereits abgelaufenes und ein ohne weitere Eingabe ablaufendes Paket. `flat` schaltet die 3D-Darstellung aus. `night`, `override` und `reset` prüfen die Eigenbeleuchtung der Fenster, Tageslicht bei manuell gewähltem Nachtdesign und das Zurücksetzen nach einem leeren Paket. Die Standardgebäude sollen wieder das ursprüngliche Licht des jeweiligen Stils verwenden.
4. Auf Handy und Projektion mit unterschiedlichen Blickrichtungen prüfen. Standardgebäude, Tourmodelle und in Full auch Stadtviertel bei Zoomwechseln ansehen. 3D aus- und einschalten, Tag und Nacht manuell wechseln, Wetter deaktivieren, pausieren und Projektion neu verbinden. Die zweite Anzeige behält ihre eigene Lichtstimmung. Mit `FlagMotionTest` die Fahnenbewegung und bei ausgeschalteten Animationen die ruhenden Materialien prüfen.
