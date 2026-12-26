# Hamburg offline

Im Stand lässt sich das Ortsverzeichnis in der Fahrtplanung auch für eine Offline-Route öffnen. Im Bereich **Parken am Ziel**, bei den Parkscheinautomaten und bei StadtRAD führt **… offline ansehen** zur jeweiligen Kategorie. Das funktioniert auch nach einem fehlgeschlagenen Online-Abruf. Die Anzeige ist in Lite und Full gleich.

1. Wähle bei mehreren Besuchen das gewünschte Ziel. Beim Öffnen ist der letzte Besuch gewählt. Für die Suche zählt die Zieladresse, sofern sie vom Anfahrpunkt abweicht.
2. Tippe auf **Parkhäuser**, **P+R**, **Parkscheinautomaten** oder **StadtRAD**. Die Treffer sind nach Luftlinie geordnet. Mit **Auf 35 km erweitern** erreichst du auch weiter entfernte Anlagen. Der normale Umkreis beträgt 2 km.
3. Suche nach Name, Straße oder Automatennummer. Mehrere Wörter können zusammen vorkommen. Klappe einen Eintrag auf, um Standort, Zufahrt, Höhe und verfügbare Hinweise zu sehen.
4. Achte auf **App-Ausgabe** oder **Lokales Update** und den Abrufzeitpunkt in UTC. Das Alter bezieht sich auf den ältesten Abruf der vier Datenbestände. Die Angaben selbst können älter sein. Auch ein heute abgerufener Tarif kann überholt sein.

Das Verzeichnis ist eine Orientierungshilfe. Vor Ort gelten die Beschilderung, die aktuellen Preise und die Nutzungsbedingungen des Anbieters. Fehlende Zeiträume und Nullbeträge bei P+R belegen keine Kostenfreiheit. Bei unbekannter Einfahrtshöhe die Durchfahrt prüfen. StadtRAD-Stationen geben keinen Aufschluss über verfügbare Räder oder Rückgabemöglichkeiten. Die Ansicht zeigt keine Belegung, berechnet keinen Parkpreis und löst weder Parken, Buchung noch eine Änderung der Reise aus. Wenn das Fahrzeug in Bewegung ist, sperrt die App die Ansicht.

## Daten und Nutzungsrechte

Auszüge der Freien und Hansestadt Hamburg unter der [Datenlizenz Deutschland – Namensnennung – Version 2.0](https://www.govdata.de/dl-de/by-2-0). Für PrioCar ausgewählt, gekürzt, auf plausible Ortsangaben geprüft und in ein gemeinsames Format umgewandelt. Einzelne Zeitfenster mit gleichen Uhrzeiten sind zusammengefasst.

| Quelle im Transparenzportal | Herausgeber | WFS-Pfad auf geodienste.hamburg.de | Orte in der App-Ausgabe vom 26.12.2026 |
| --- | --- | --- | ---: |
| [Parkhäuser](https://suche.transparenz.hamburg.de/dataset/parkhaeuser-hamburg6) | Behörde für Verkehr und Mobilitätswende (BVM) | `/wfs_parkhaeuser` | 133 |
| [Park + Ride Anlagen](https://suche.transparenz.hamburg.de/dataset/park-ride-anlagen-hamburg32) | Behörde für Verkehr und Mobilitätswende (BVM) | `/HH_WFS_P_und_R` | 37 |
| [Parkscheinautomaten](https://suche.transparenz.hamburg.de/dataset/parkscheinautomaten-hamburg10) | Landesbetrieb Verkehr | `/HH_WFS_Parkscheinautomaten` | 2.001 |
| [StadtRAD-Stationen](https://suche.transparenz.hamburg.de/dataset/stadtrad-stationen-hamburg37) | Behörde für Verkehr und Mobilitätswende (BVM) | `/HH_WFS_Stadtrad` | 357 |

Der Abruf ergab 2.530 Datensätze. Ein Automat ohne Punkt und eine Station mit Nullkoordinaten entfallen. Die mitgelieferten 2.528 Orte benötigen 517.138 Byte. Der älteste Zeitstempel der vier GML-Antworten ist der 26.12.2026 um 09:52:07 UTC.

## Aktualisierung und Datenschutz

Die Suche verwendet ausschließlich die lokale Datei. Bei jedem Öffnen fragt die Ansicht über `CatalogData.read('facilities')` die lokale Aktualisierung ab. Bei fehlender, fehlerhafter oder beschädigter Datei lädt sie `assets/drive/facilities.pcf` aus der App. Die App-Ausgabe bleibt als solche erkennbar. Ein aktuell geöffneter Bildschirm behält bis zum nächsten Aufruf denselben Datenstand.

Für die tägliche Aktualisierung ruft der gemeinsame Dienst die vier Hamburger WFS-Dienste per HTTPS ab. Alle Anfragen gelten für das gesamte Stadtgebiet. Die festen URLs enthalten weder Standort noch Ziel noch Suchbegriffe. Andere, ausdrücklich gewählte Online-Suchen können eigene Ortsabfragen auslösen.

Je Dienst prüft der Konverter zuerst die Zahl der Ergebnisse über WFS 2.0.0 mit `resultType=hits` (maximal 16 KiB). Anschließend liest er die vollständige GML-Datei in EPSG 4326 (Breite vor Länge). Für Automaten sind bis 8 MiB erlaubt, für jede andere Datei bis 1 MiB. Hamburg meldet im zweiten Abruf teils `numberMatched="unknown"` und `numberReturned="0"` trotz vorhandener Daten. Daher muss die Zahl der tatsächlich gelesenen, eindeutig identifizierten Datensätze vor dem Filtern genau dem ersten Abruf entsprechen. Der Konverter folgt keinen Folgeseiten, verarbeitet keine DTDs und verwirft veraltete, unplausible oder unvollständige Lieferungen. Eine neue Ausgabe braucht alle vier Quellen. Daten ohne brauchbare Position sowie inaktive Automaten werden ausgelassen. Mindestens 98 Prozent je Quelle müssen nutzbar bleiben. Die Vorprüfung erfasst keine fachlichen Fehler, die bereits in den Quelldaten stehen.

Der Dienst übergibt `HamburgFacilities.build` einen neuen Ausgabepfad und stellt bei jedem `fetch` die zum URL gehörende Datei bereit. Die jeweils vorige Eingabedatei kann dann gelöscht werden. Nur nach erfolgreicher Rückkehr und fortbestehender Freigabe darf der Dienst die neue Ausgabe aktivieren. Bei Abbruch oder Fehler bleibt das bestehende Verzeichnis erhalten.

## App-Ausgabe erzeugen

Vom Projektstamm mit JDK 17 und Kotlin 2.2.10. Das Hilfsprogramm verwendet denselben Konverter wie Android. Das temporäre Eingabedokument wird nach dem Durchlauf gelöscht. Einen neuen Ausgabepfad verwenden.

```bash
work=$(mktemp -d)
kotlinc -jvm-target 17 \
  android/app/src/main/kotlin/de/nabil/priocar/HamburgFacilities.kt \
  tools/hamburg_facilities.kt -include-runtime -d "$work/facilities.jar"
java -Xmx32m -jar "$work/facilities.jar" "$work/facilities.pcf"
sha256sum "$work/facilities.pcf"
```

Die Quellen ändern sich laufend. Auch bei gleichen Orten ändern sich mit dem Abrufzeitpunkt die Prüfsummen. Bei identischen Eingabedateien ist die Ausgabe reproduzierbar. Die Prüfsumme SHA-256 der oben beschriebenen Erstausgabe lautet `3826d5ff12dc5f935e1c2175f70f7c9b0393953d1909189c316b4c83ba31ff8a`. Nach Prüfung der neuen Ausgabe die Datei unter `assets/drive/facilities.pcf` ersetzen, die Angaben in dieser Anleitung aktualisieren und die Tests in beiden Editionen ausführen.

```bash
flutter test --no-pub --concurrency=1 test/facility_browser_test.dart
flutter test --no-pub --concurrency=1 --dart-define=PRIOCAR_LITE=true test/facility_browser_test.dart
```

Das Binärformat PCF1 ist maximal 4 MiB groß. Alle Zahlen verwenden Big Endian. Auf die vier ASCII-Zeichen `PCF1` folgen der älteste WFS-Zeitstempel in Unix-Millisekunden (64 Bit) und vier Gruppen in Tabellenreihenfolge. Jede beginnt mit der Anzahl (32 Bit). Ein Ort enthält Breite und Länge in Millionstel Grad (je 32 Bit) sowie Name, Adresse, Hinweise und Tariftext (je 16 Bit Byteanzahl und bis zu 2.048 Byte UTF-8). Abschließend folgt die CRC-32 der vorangehenden Bytes. Der Test `HamburgFacilitiesTest` prüft die Umwandlung mit synthetischen Eingaben und Fehlerfällen.
