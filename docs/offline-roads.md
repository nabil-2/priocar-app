# Hamburger Straßenverzeichnisse

## Bedienung in Lite und Full

Im Stand unter **Route ansehen → Details anzeigen** eine Hamburger Route öffnen. Auf einer Offline-Route, bei deaktivierten offenen Verkehrsdaten oder nach einem fehlgeschlagenen Abruf stehen lokale Planungshilfen bereit. **Jetzt prüfen** wertet die Route auf dem Gerät aus. Der ältere der beiden Kamerastände wird angezeigt. Ein unbekannter Prüfzeitpunkt und ein Alter ab 24 Stunden werden kenntlich gemacht. Die Zeit bezieht sich auf den jeweiligen Abruf beim Dienst. Einzelne Erhebungen können viel älter sein.

- Unter **Busspuren in Hamburg** stehen mögliche betroffene Straßen. Die gespeicherten Angaben ändern die Spurführung für die Fahrt nicht. Zeiten, Richtung und Pkw-Zulassung vor Ort prüfen.
- **Verkehrskameras in Hamburg** zeigt zusammengeführte Standorte bis 90 m neben der Strecke. Bei Ausfall beider Onlineverzeichnisse verwendet PrioCar die lokale Ausgabe. Antwortet nur eines, ist das Onlineergebnis als unvollständig markiert. Es werden weder Bilder noch Blickrichtungen gespeichert. Die Offline-Ausgabe enthält keine Verkehrslage.
- Unter **Baustellen in Hamburg** prüft PrioCar die geschätzte Durchfahrt bei Abfahrt jetzt gegen Bauzeitraum und erkennbare Zeitfenster in Hamburger Ortszeit. Für die Durchfahrt gilt eine Unsicherheit von zwei Minuten in beide Richtungen. Unklare Zeitfenster und alte Änderungen bleiben gekennzeichnet. Die Tageskopie beeinflusst weder die Reisezeit noch Warnungen während der Fahrt. Für letztere bleibt die bisherige 30-Minuten-Grenze des separaten aktuellen Abrufs bestehen. Ein leeres Ergebnis lässt keine Aussage über freie Durchfahrt zu.
- Für **Verkehrszeichen in Hamburg** im Stand den Bereich an der Route auswählen. Beim manuellen Online-Abruf erhält Hamburg einen gerundeten Bereich von ungefähr 265 × 335 m. Eine Speicherung erfolgt erst durch **Diesen Ausschnitt offline speichern**. Es gibt einen Platz. **Gespeicherten Ausschnitt ersetzen** überschreibt ihn. **Gespeicherten Ausschnitt löschen** entfernt ihn auch ohne Netz. Beim erneuten Prüfen denselben Bereich wählen. Mit **Nur gespeicherten Ausschnitt verwenden** kann man auch auf einer Online-Route ohne weiteren Abruf nachsehen. Fehlende Bereiche werden bei der lokalen Prüfung nie nachgeladen.

Die App speichert für diesen Ausschnitt den gerundeten Bereich, den Abrufstand, ein Unvollständigkeitsmerkmal und die ausgewählten öffentlichen Schilderdaten mit Erfassungsdatum. Der Bereich kann Rückschlüsse auf einen gewählten Ort zulassen. Höchstens 300 Schilder und 192 KiB verbleiben in den privaten App-Einstellungen, bis der Ausschnitt ersetzt, gelöscht oder der App-Speicher geleert wird. Das Android-Backup ist deaktiviert. Die Speicherung enthält weder den genauen Auswahlpunkt noch den Routenverlauf. Bei geändertem Ausschnitt, geänderter Route oder Widerruf verschwindet das bisherige Ergebnis. Für die Fahrt gilt die örtliche Beschilderung.

## Aktualisierung und Datenherkunft

Der gemeinsame Worker darf bei Freigabe einmal täglich das Verzeichnis `roads` erneuern. Der Konverter `HamburgRoads.build(output, nowMs, fetch, cancelled)` bekommt eine eigene Zieldatei und verwendet nur die folgenden festen HTTPS-Abfragen. Je Ebene zunächst einmal mit dem Suffix `&resultType=hits`, danach einmal ohne Suffix. Keine Route, Position, Bilder oder Verkehrszeichenabfrage im Worker.

```text
https://geodienste.hamburg.de/{service}?service=WFS&version=2.0.0&request=GetFeature&typeNames=de.hh.up:{layer}&srsName=EPSG:4326
```

| Dienst | Ebene | Treffer am 26.12.2026 | Größe in Byte ohne Zählung |
| --- | --- | ---: | ---: |
| wfs_hh_busfahrstreifen | busfahrstreifen | 526 | 659.891 |
| wfs_verkehrskameras | verkehrskameras | 22 | 16.080 |
| wfs_verkehrskameras | verkehr_kameras_internet | 18 | 14.588 |
| hh_wfs_baustellen | baustelle | 125 | 402.899 |

Die acht Antworten umfassten insgesamt 1.094.860 Byte. Die vier Zählungen ergänzen die regulären Antworten, die trotz ausgegebener Daten `numberMatched="unknown"` und `numberReturned="0"` melden. Die Zählung muss mit der Zahl eindeutiger Mitglieder übereinstimmen. Änderungen zwischen beiden Abfragen können deshalb eine Aktualisierung verwerfen. Plausibilitätsgrenzen, Aufbau, Zeitstempel, EPSG:4326, Reihenfolge der Achsen, Hamburger Koordinaten, Pflichtfelder und Zeiträume werden geprüft. Die veröffentlichte Baustellenauswahl erfordert sowohl `istfreigegeben` als auch `iststoerung`. Die erste Angabe betrifft die Veröffentlichung der Meldung.

Der Worker begrenzt Downloads, unterbindet Umleitungen, bereinigt Eingabedateien, prüft die Freigabe und aktiviert nur eine vollständig gebaute neue Ausgabe. Der Konverter prüft erneut maximal 2 MiB je Datenantwort, 64 KiB je Zählantwort, 15 MiB in Summe und 8 MiB für die Ausgabe. Er gibt die Anzahl gespeicherter Einträge zurück. Bei Abbruch oder Fehler muss die bisher aktive Datei samt Prüfzeit erhalten bleiben. Das kompakte UTF-8-JSON in Version 1 trägt Quellen, Lizenz, Bearbeitung, Zeit und je Ebene den WFS-Zeitstempel sowie die ausgewählten Werte. Die beiden Kameraverzeichnisse werden erst beim Routenvergleich räumlich zusammengeführt. Bei der Stichprobe waren es 691 Einträge vor dieser Zusammenführung.

`CatalogData.read('roads')` und `CatalogData.checked('roads')` liefern lokal die Datei und ihren Prüfzeitpunkt. Falls dieser während des Lesens wechselt, gilt er als unbekannt. Bei fehlender oder fehlerhafter Datei greift PrioCar auf die mitgelieferte Erstausgabe zurück. Diese enthält nur Busfahrstreifen und Kamerastandorte. Temporäre Arbeiten gibt es erst nach einem erfolgreichen Download. Pegelstände, Radar, Echtzeitfahrten, Brückenstellungen und Ampelphasen gehören zu keinem dieser Bestände.

Die [Hamburger Metadaten für Verkehrszeichen](https://suche.transparenz.hamburg.de/api/3/action/package_show?id=verkehrszeichen-hamburg2) wiesen am 26.12.2026 bereits für das CSV-Archiv 21.663.154 Byte aus. Auch GeoJSON-ZIP mit 35.308.779 Byte und GeoPackage mit 43.020.288 Byte liegen über dem vorgesehenen Budget. Die Einzelabfrage verwendet den bestehenden Dienst `wfs_verkehrszeichen`, Ebene `verkehrszeichen`, mit Begrenzung auf einen gerundeten Ausschnitt und maximal 1 MiB pro manueller Antwort.

### Quelle und Bearbeitung

Freie und Hansestadt Hamburg, Behörde für Verkehr und Mobilitätswende, [Datenlizenz Deutschland – Namensnennung – Version 2.0](https://www.govdata.de/dl-de/by-2-0). Ausgewählte Felder für die örtliche Routenplanung, kompakt zusammengefasst und den Straßen zugeordnet. Kataloge für [Busfahrstreifen](https://suche.transparenz.hamburg.de/dataset/busfahrstreifen-hamburg1), [Verkehrskameras](https://suche.transparenz.hamburg.de/dataset/verkehrskameras-hamburg36), [Baustellen](https://suche.transparenz.hamburg.de/dataset/baustellen-hamburg8) und [Verkehrszeichen](https://suche.transparenz.hamburg.de/dataset/verkehrszeichen-hamburg2).

## Erstausgabe reproduzieren

Die acht Antworten einer gemeinsamen erfolgreichen Prüfung privat unter `$INPUT` als `{layer}.hits` und `{layer}.xml` ablegen. Die Abrufzeit in UTC als `$CAPTURE` angeben, bei der Erstausgabe `2026-12-26T10:34:47Z`. Dieselben Dateien ergeben dieselbe Ausgabe. Ein späterer Abruf enthält neue Zeitstempel und möglicherweise andere Daten. Das Werkzeug nutzt den Produktionskonverter, entfernt die Baustellen samt Quellenadresse und setzt als Ausgabezeit den jüngsten verbliebenen WFS-Zeitstempel. Kotlin 2.2.10, JDK 17 und die vorhandene Gson-Bibliothek 2.10.1 unter `$GSON` genügen.

```bash
kotlinc -jvm-target 17 -classpath "$GSON" \
  android/app/src/main/kotlin/de/nabil/priocar/HamburgRoads.kt \
  tools/RoadsSeed.kt -include-runtime -d "$INPUT/roads-seed.jar"
java -cp "$INPUT/roads-seed.jar:$GSON" de.nabil.priocar.RoadsSeedKt \
  "$INPUT" "$CAPTURE" assets/drive/roads.json
sha256sum assets/drive/roads.json
```

Die Erstausgabe vom 26.12.2026 umfasst 99.493 Byte mit SHA-256 `998b9d58d8ac8625c1d64d942d16f856cb09f4dcd88d17ba58dd53dca09a9fc8`. Nur die bearbeitete Erstausgabe gehört ins Repository.

## Geräteprüfung nach der Integration

1. In Lite und Full ohne Download bei ausgeschaltetem Netz eine Hamburger Offline-Route öffnen. Im Stand Busspuren und Kameras mit „Jetzt prüfen“ ansehen. Auf „Mitgelieferter Bestand“ und die fehlenden Baustellen achten.
2. Nach Freigabe und erfolgreicher Aktualisierung bei weiterhin gespeicherter Datei die App ohne Netz neu starten. „Offline-Bestand“, Quellenstand, Prüfzeit und mögliche Bauzeitfenster prüfen. Einen abgebrochenen Download und einen Bestand über 24 Stunden prüfen. Ein älterer Bestand muss als solcher erkennbar bleiben.
3. Online gezielt Schilder abrufen und speichern. Nach Neustart ohne Netz denselben und einen benachbarten Bereich prüfen. Auf Alter, Erfassungsdatum und fehlende Zuordnung achten. Löschen und erneut prüfen. Während der Fahrt dürfen weder Abfrage noch Speicherung angeboten werden.
4. Eine Aufnahme der datierten Baustellenplanung und eine der Schilderprüfung mit synthetischer Route eignen sich für das Handbuch. Keine privaten Wege oder Ziele veröffentlichen.
