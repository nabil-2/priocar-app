# Hamburger Winterstichprobe 2026/27

Die 103 geplanten Abrufe liegen zwischen dem 23. Dezember 2026 um 12:15 Uhr und dem 17. Januar 2027 um 20:30 Uhr. Alle Uhrzeiten sind Hamburger Ortszeit (MEZ). Jedes der 24 einstündigen Zeitfenster eines Tages ist mindestens einmal vertreten. Die Uhrzeit bezeichnet den geplanten **Abruf**. Die abgerufenen Signalwechsel liegen in der Vergangenheit.

| Zeitraum | Geplante Abrufe |
| --- | ---: |
| Montag bis Freitag nach den Ferien | 40 |
| Wochenende außerhalb der Feiertage | 28 |
| Übrige Tage von Montag bis Freitag in den Weihnachtsferien | 15 |
| Heiligabend und Silvester | 8 |
| 25. und 26. Dezember sowie Neujahr | 12 |

Die [Hamburger Ferien- und Feiertagsübersicht](https://www.hamburg.de/leben-in-hamburg/ferien-feiertage-termine-378818) nennt den 21. Dezember bis einschließlich 1. Januar als Weihnachtsferien. Jeder Eintrag enthält zusätzlich zum Zeitraum den Wochentag, den Ferienstatus, den Namen eines Feiertags oder einen Hinweis auf Heiligabend bzw. Silvester. Der zweite Weihnachtstag ist zum Beispiel ein Samstag in den Ferien und zählt hier zu den Feiertagen.

## Ablauf

Der Kalender verwendet Slurm und Python ab 3.9. Im gemeinsamen Arbeitsverzeichnis `$STUDY` liegen die vorbereiteten Werkzeuge und das Startskript `campaign/run.sh`. Der Aufruf erfolgt im Projektverzeichnis. Das Skript erhält als Argumente das neue Ausgabeverzeichnis, die geplante Unix-Zeit in Sekunden und den Zeitraum. Bei einem Fehler muss es mit einem Fehlercode enden. Eingabedaten und Ergebnisse bleiben außerhalb des Repositorys.

```sh
python3 -B -m unittest discover -s tools/hamburg_calendar
python3 -B tools/hamburg_calendar/winter.py "$STUDY" plan
python3 -B tools/hamburg_calendar/winter.py "$STUDY" submit --partition allcpu
python3 -B tools/hamburg_calendar/winter.py "$STUDY" status
```

Der Befehl `submit` reserviert keine festen Startzeiten. Er meldet für jeden noch mindestens eine Minute entfernten Termin einen Auftrag mit zwei CPUs, 4 GiB Speicher und 30 Minuten Laufzeit an. Bereits erfasste Termine werden übersprungen. Slurm verwaltet die Aufträge unabhängig von einer Anmeldung. Nach dem letzten Termin ist das Ende der Frist **17. Januar 2027 um 21:30 Uhr MEZ**. Bei mehr als 30 Minuten Wartezeit entfällt ein Abruf. Ausfälle des Clusters oder der Datenquelle können Lücken verursachen.

* `jobs/<Termin>.json` enthält Auftragsnummer, Termin, Beginn, Verzögerung und bei regulärem Ende den Rückgabewert. `status` fasst diese Dateien zusammen. Abgebrochene oder nie gestartete Aufträge können nach der Frist als `overdue` erscheinen. Prüfe sie mit `sacct -j <Auftragsnummer>`.
* `logs/<Termin>-<Auftragsnummer>.log` enthält die Konsolenausgabe. Teilergebnisse unterbrochener Aufträge vor einem erneuten Start liegen unter `interrupted/`.
* Für die spätere Auswertung nur `results/<Termin>/` mit Status `complete` und ausreichenden, plausiblen Messwerten verwenden. Der Prozessstatus allein bewertet keine Prognosequalität. Bei sich überschneidenden Stichproben jeden Signalwechsel pro Datenstrom nur einmal zählen. Für die zeitliche Zuordnung gilt der lokale Messzeitpunkt. Für die Prognose sind nur die damals schon verfügbaren Meldungen zulässig.

Die Aufträge sammeln und vergleichen Daten. Sie ändern weder die App noch die persönlichen Lernaufzeichnungen. Eine Übernahme setzt eine getrennte Auswertung auf zurückgehaltenen Daten voraus.

## Zusammenführen

```sh
python3 -B tools/hamburg_calendar/aggregate.py "$STUDY"
```

Der lokale Auswerter erstellt `winter.sqlite` zunächst auf dem temporären Datenträger und ersetzt die bisherige Datei erst nach einem erfolgreichen Durchlauf. Er überspringt unvollständige Aufträge und bricht bei einem abweichenden Modellverzeichnis ab. Die Datenbank enthält drei Ansichten.

* `timing` ordnet gemeldete Phasen nach Zeitpunkt des Phasenbeginns in Hamburg ein. Der Wochentag reicht von 1 für Montag bis 7 für Sonntag. Rot hat den Phasencode 1, Grün den Code 3. Pro Datenstrom und Phasenbeginn zählt der erste Abruf, dessen Meldung vor dem Zielwechsel ankam. Widersprüche über Phase oder Ziel werden ausgeschlossen. Ohne beide Prognosen bleibt der Fehler leer.
* `scores` vergleicht dieselben Fälle vor und nach der Anpassung. Berücksichtigt werden Phasen ab dem ersten vorgesehenen Abruf (`prospective = 1`). Fehler und mittlere absolute Fehler sind in Sekunden angegeben. Ein positiver Fehler bedeutet zu früh erwartetes Grün oder zu spät erwartetes Gelb. Die Aufteilung nach Kreuzungen in `train`, `validation` und `test` entspricht dem [Training](../hamburg_study/fit.py).
* `episodes` enthält die simulierten Anfahrten einschließlich der Warteschlangen. Pro Datenstrom, Rotbeginn und Replikat zählt höchstens eine Simulation. Der Wert `cars` zählt jedes simulierte Auto einmal für alle drei Strategien gemeinsam. Fehlende Werte des [Simulators](../hamburg_sim/fleet.py) werden als `NULL` gespeichert. Der Zufallsstartwert wechselt mit dem Abruf. Gleiche Replikatnummern aus unterschiedlichen Abrufen stehen daher für verschiedene simulierte Fahrer.
