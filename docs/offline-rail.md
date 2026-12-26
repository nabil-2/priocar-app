# Regionalfahrplan ohne Netz

## Im Stand nachsehen

* **Route ansehen → Details anzeigen → Bahnübergang Koppeldamm → Jetzt prüfen** verwendet das gespeicherte Paket auch auf einer Offline-Route und bei ausgeschalteten „Offenen Verkehrsdaten“. Die geschätzte Wartezeit beruht auf öffentlichen Regionalzügen mit unmittelbar aufeinanderfolgenden Halten in Tornesch und Elmshorn. Gleisbelegung, Güterzüge, Fernverkehr und Schrankenstellung bleiben unbekannt. Eine Lücke im Fahrplan ist keine Freigabe. Örtliche Signale beachten.
* **Offlinekarten → Regionalbahn · Offline-Fahrplan** öffnet nach Einbindung der Anschlussansicht die gespeicherten Hamburger Halte. Einstieg und Zielhalt wählen, optional einen Umstieg und die geprüfte Mindestzeit für beide Richtungen. Die Auskunft zeigt die nächsten vier Stunden. Parkhausbelegung, Fußwege, Stufenfreiheit und aktuelle Ausfälle sind damit nicht geprüft. Für die vollständige P+R-Planung mit Wegen werden weitere Online-Dienste benötigt.
* Online bleibt der manuelle Abruf mit „Offene Verkehrsdaten“ ohne heruntergeladenes Paket möglich. Für GTFS.de werden weder Position noch gewählte Halte oder Fahrtziel versendet. Die separate Echtzeitabfrage setzt Netz und Freigabe voraus und wird nie als Offline-Bestand gespeichert.

## Stand und Herkunft

[GTFS.de Schienenregionalverkehr](https://gtfs.de/de/feeds/de_rv/) auf Grundlage des NeTEx-Datensatzes von DELFI e.V., [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Die App verwendet die [unveränderte ZIP](https://download.gtfs.de/germany/rv_free/latest.zip), wählt örtliche Fahrten aus und schätzt Durchfahrtszeiten. Die [Echtzeitmeldungen](https://gtfs.de/de/realtime/) stehen separat unter [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Fahrplan und Echtzeitauskunft können lückenhaft sein.

Der gemeinsame Aktualisierungsdienst prüft die statische Ausgabe bei freigegebenem Abruf täglich. ETag oder Last-Modified sparen unveränderte Downloads. Bei HTTP 304 muss die letzte intakte Datei vorhanden sein. **Ausgabe** stammt aus dem Fahrplan, **geprüft** aus der letzten erfolgreichen Kontrolle. Nach 24 Stunden, bei fehlender oder zukünftiger Prüfzeit sowie bei einer Ausgabe vor dem Vortag oder nach heute erscheint „Stand veraltet oder ungeklärt“. Solange der Verkehrstag abgedeckt ist, bleiben diese Planzeiten als Orientierung nutzbar. Fehlendes Paket, Lesefehler und fehlender Verkehrstag haben eigene Meldungen.

## Paketprüfung und Tests

`RailSnapshot.validate` prüft die neun Tabellen des aktuellen Basisfeeds, lokale und zentrale ZIP-Pfade, Größen, Prüfsummen, Herausgeber, Ausgabetag, Zeitzone, Verweise und die Abdeckung von heute und morgen. Es entpackt keine Dateien auf die Festplatte. Höchstens 16 MiB Download, 80 MiB für die Haltzeiten, je 8 MiB für andere Tabellen und 96 MiB entpackt insgesamt. Die Schutzgrenzen sind auf diesen Feed zugeschnitten. Bei einer Formatänderung oder stark sinkender Abdeckung bleibt bis zur Prüfung der letzte gültige Stand erhalten. Erst der gemeinsame Dienst aktiviert die Datei.

Die Kalenderauswertung verwendet Berliner Verkehrstage samt Zeitumstellung, Spätfahrten nach Mitternacht und hinzugefügten oder entfernten Diensten. Die am 26.12.2026 geprüfte Ausgabe umfasste 87.796 Fahrten. Davon erfüllten 85 an diesem Tag das Haltekriterium für den Koppeldamm.

* `flutter test --no-pub --concurrency=1 test/passage_test.dart test/offline_rail_test.dart` prüft unter anderem Offline-Zugang, Freigabeentzug, Datenstand und Zeitfenster.
* Mit der Anschlussansicht zusätzlich `test/regional_timetable_test.dart` und `test/offline_connections_test.dart` ausführen. Hin- und Rückfahrt über Mitternacht, Ausfälle, Haltausfälle und unterdrückte Echtzeit prüfen.
* `RailSnapshotTest` prüft mit synthetischen ZIPs die Paketgrenzen, Abbruch, Herkunft, Kalendertage und Ausnahmen. Auf Android anschließend nach einem erfolgreichen Download die App ohne Netz neu öffnen und beide Zugänge testen. Ein abgebrochener Folgeabruf muss die vorherige Ausgabe erhalten.
