# Ladepunkte in Deutschland finden

Öffne **Ladepause prüfen**, wähle den geplanten Besuch und tippe auf **Laderegister Deutschland**. Die Suche liest die mitgelieferten Daten auf dem Gerät. Sie fragt weder deinen Standort noch ein Netzwerk ab.

1. Wähle eine Entfernung von 500 m bis 5 km. Die Entfernung ist die Luftlinie zum Besuch. Einfahrt, Gehweg und tatsächliche Fahrzeit können abweichen.
2. Filtere nach Steckertyp und Nennleistung. Prüfe Adresse und Einrichtungsnummer. Mehrere Stecker mit derselben Ladepunktnummer sind Alternativen. Sie ergeben keinen zusätzlichen Stellplatz.
3. Beachte beide Leistungsangaben. Die Nennleistung des Steckers gilt für diesen Anschluss. Die Nennleistung der Einrichtung kann sich auf mehrere Fahrzeuge verteilen. Wie viel dir zugeteilt wird, geht aus dem Register nicht hervor.
4. Wähle **Zuteilung prüfen** und gib deine Annahme in kW mit höchstens einer Nachkommastelle ein. Sie muss positiv sein und darf keinen der beiden Nennwerte überschreiten. Bei einer Einrichtung mit 50 kW und zwei Steckern mit je 50 kW ist eine Aufteilung zu je 25 kW nur eine mögliche Annahme. Der Akku und das Fahrzeug können die tatsächliche Ladeleistung weiter begrenzen.
5. Mit **Annahme anzeigen** prüfst du den Wert für diese Ansicht. Ist der Ladeplan angeschlossen, kannst du ihn mit **Annahme übernehmen** zur weiteren Prüfung übergeben. Bei Wartung, aktuell belegtem Anschluss oder uneindeutiger Leistungsangabe gibt es keine Auswahl.

**Vor Ort prüfen** · Die Liste kann Lücken enthalten. Ein Betriebseintrag zum Stichtag sagt nichts darüber aus, ob der Anschluss gerade frei ist. Preise, Öffnungszeiten, Zugänglichkeit, Wartezeit und Aufteilung der Leistung fehlen im Paket. Es gibt keine Reservierung. Ein freier Parkplatz garantiert keinen freien Ladepunkt.

## Hamburger Statusmeldungen

Das Register startet keine Statusabfrage. Wenn du bereits die Hamburger Suche ausgelöst hast, kann die aufrufende Seite diese Meldungen für einen Abgleich mitgeben. **Nur in Hamburg frei gemeldet** setzt eine passende Meldung innerhalb der letzten fünf Minuten voraus. Bei fehlender oder veralteter Meldung bleibt die Verfügbarkeit unbekannt. Die Messzeit steht in UTC.

Nur eine eindeutige EVSE-Kennung des Ladepunkts, ein passender Steckertyp und höchstens 25 m Abstand erlauben die Zuordnung. Die SensorThings-Nummer und die bundesweite Einrichtungsnummer sind unterschiedliche Kennungen. Sammeltypen, Mehrfachkennungen und widersprüchliche Angaben bleiben getrennt. Der Abgleich unterstützt die Typ-2-Steckdose und CCS Combo 2. Die Entfernungsschwelle ist eine zusätzliche Plausibilitätsprüfung.

## Quellen und Bearbeitung

- [Bundesnetzagentur.de · Ladesäulenregister](https://www.bundesnetzagentur.de/DE/Fachthemen/ElektrizitaetundGas/E-Mobilitaet/Ladesaeulenkarte/start.htm), [CSV vom 08.12.2026](https://data.bundesnetzagentur.de/Bundesnetzagentur/DE/Fachthemen/ElektrizitaetundGas/E-Mobilitaet/Ladesaeulenregister_BNetzA_2026-12-08.csv), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Die Bundesnetzagentur schließt die Haftung für Richtigkeit und Vollständigkeit aus. Erläuterungen zu gemeinsam genutzten Steckersystemen im [Handbuch zur Meldung](https://www.bundesnetzagentur.de/DE/Fachthemen/ElektrizitaetundGas/E-Mobilitaet/_DL/HandbuchMeldeportal.pdf?__blob=publicationFile&v=6), Abschnitt 3.1.4.
- Optionale Statusmeldungen aus [Elektro Ladestandorte Hamburg](https://suche.transparenz.hamburg.de/dataset/elektro-ladestandorte-hamburg40), Freie und Hansestadt Hamburg, SensorThings, [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0). Diese Meldungen sind nicht im Registerpaket enthalten.

Das Paket enthält gekürzte und räumlich indizierte Daten aus allen 16 Bundesländern. Es umfasst 120.105 Einrichtungen, darunter 33 im Status Wartung, mit zusammen 216.454 Ladepunkten. Die Aufbereitung fasst 122 in den genutzten Feldern gleiche Wiederholungen zusammen. Drei Einträge mit Koordinaten außerhalb des Prüfrechtecks von 47,2 bis 55,1 Grad Nord und 5,8 bis 15,1 Grad Ost entfallen. Die Prüfung ersetzt keine Kontrolle der einzelnen Standorte.

Steckersysteme und Leistungen werden je Ladepunkt in Listenreihenfolge gepaart. Bei 562 Punkten mit unterschiedlich langen Listen, wiederholten Steckertypen oder mehr als drei Einträgen bleiben die Typen sichtbar und die Leistung offen. Die Anzahl der Stecker kann deshalb von der Zahl der Ladepunkte abweichen. Betreibernamen, freie Zusatztexte und Messschlüssel werden ausgelassen. Nur für den Hamburger Abgleich bleiben 4.315 einzelne, im Register eindeutig zuordenbare EVSE-Kennungen erhalten. Das Paket enthält keine dynamische Stromzuteilung und keine geprüfte Gruppenzuordnung über einzelne Einrichtungen hinaus.

## Paket neu erstellen

Die lokale Quelldatei bleibt außerhalb des Projekts. Das Skript benutzt ausschließlich die Python-Standardbibliothek und fordert keine Daten im Netz an. Für die folgende Anleitung im Wurzelverzeichnis des Klons beginnen. Im geteilten Arbeitsbereich die Befehle mit der vereinbarten Testhilfe ausführen.

```bash
workdir="$(mktemp -d)"
curl --fail --proto '=https' --max-filesize 75000000 --output "$workdir/register.csv" \
  'https://data.bundesnetzagentur.de/Bundesnetzagentur/DE/Fachthemen/ElektrizitaetundGas/E-Mobilitaet/Ladesaeulenregister_BNetzA_2026-12-08.csv'
python3 -B tools/charging_register_test.py
python3 -B tools/charging_register.py "$workdir/register.csv" "$workdir/charging.pcr"
cmp "$workdir/charging.pcr" assets/drive/charging.pcr
flutter test --no-pub --concurrency=1 test/charge_register_test.dart test/charge_register_page_test.dart
```

Der geprüfte CSV-Download hat 59.818.584 Bytes und die SHA-256-Prüfsumme `99a321c3ae6014b97be267282f8d15a98333d47d9bf373b8fefd4248135ae43d`. Das mit zlib 1.3 erzeugte Paket hat 2.357.679 Bytes und die SHA-256-Prüfsumme `b87b9c533d43b8e5ccee514bee28b2337474a93a2c13239fd6a6e898cd498e9e`. Andere zlib-Versionen können bei gleichen Inhalten andere komprimierte Bytes liefern.

Die Datei unter `assets/drive/` gehört zum gemeinsamen Flutter-Paket beider Editionen. Der Index enthält 4.128 belegte Rasterzellen mit 0,1 Grad Kantenlänge. Die App sucht passende Zellen per binärer Suche und entpackt nur diese Zellen. Anschließend prüft sie die Entfernung jedes Treffers. Koordinaten sind in Millionstel Grad und Leistungswerte in Zehntel-kW gespeichert. Der Wert null im Leistungsfeld bedeutet eine unklare Zuordnung.

Bei einem neuen Stand die amtliche Downloadseite, Lizenz, Spalten, Statuswerte und Steckertypen erneut prüfen. Erst danach Datum und Prüfsumme im Generator, Versionsprüfung und Anzeige im Loader sowie Testzahlen und Quellen aktualisieren. Das Register aktualisiert sich ausschließlich mit einem neuen Paket.
