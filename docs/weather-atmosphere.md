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

## Prüfung auf dem Gerät

1. **Handy und Android Auto** mit gleicher Position und verschiedener Blickrichtung öffnen. Morgens Richtung Sonne und dann entgegen der Sonne drehen. Das warme Streulicht soll der Blickrichtung folgen. Abends den Farbunterschied prüfen. In der Draufsicht und auf dem Globus darf kein Horizont erscheinen.
2. **Freie Fahrt** ohne Route öffnen, die Zustimmung zunächst abbrechen und dann erteilen. Zeitstempel im Wetterabschnitt prüfen. App schließen, Projektion trennen und die ausbleibende Übertragung kontrollieren. Nach einem Neustart innerhalb von fünf Minuten darf kein zweiter automatischer Abruf entstehen.
3. **Gerätetests** mit `WeatherModelTest` und `WeatherCanvasTest` durchführen. Synthetische Niederschläge in Aufnahmen als Simulation kennzeichnen. Regenlinien, Schneeflocken, Mischform, Graupel und beide Hagelgrößen bei wechselnder Neigung prüfen. Namen, Fahrspurhinweise, Route, Ampeln und Bremsinformationen müssen frei bleiben.
4. **Übergänge** am Elbtunnel, beim Verlust des GPS-Signals und bei abgelaufenem Radar kontrollieren. Nach dem Wechsel von Standardkarte auf Satellit oder Gelände, nach Pause und nach Neuanbindung von Android Auto darf jeweils nur eine Wetterebene erscheinen. Leistungsmodus, reduzierte Bewegung, Android-Animationen und Wärmestufen getrennt prüfen.
