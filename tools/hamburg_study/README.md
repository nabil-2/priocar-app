# Hamburger Ampelstudie

Die [Ergebnisse](../../docs/hamburg-study.md) beschreiben den Stand vom 23. Dezember 2026. Die App enthält nur die Modellparameter. Die Messreihen liegen getrennt vom Quelltext. Für einen neuen Durchlauf ein neues Verzeichnis außerhalb des Projekts verwenden. Die Datenquelle hat eine begrenzte Historie. Aktuelle Abrufe reproduzieren die Versuchsanordnung mit anderen Beobachtungen.

## Eingaben und Wiedergabe

Vom Projektverzeichnis aus arbeiten. Die Wiedergabe benötigt die Dart-Abhängigkeiten der App. Die Aufzeichnung benötigt nur Python ab 3.9 und Internetzugang. Die Befehle mit `capture.py`, `streets.dart`, `forward.dart` und `commutes.py` greifen auf öffentliche Dienste zu. Fahrzeuge teilen sich jeweils eine Aufzeichnung.

```sh
export STUDY=$(mktemp -d)
python3 tools/hamburg_study/capture.py "$STUDY/now" --streams 815 --limit 1400
dart compile exe tools/hamburg_study/replay.dart -o "$STUDY/replay"
"$STUDY/replay" "$STUDY/now" --features
dart run tools/hamburg_study/forward.dart "$STUDY/forward"
```

Die Auswahl mischt erst die Kreuzungen und dann ihre Signalgruppen. Je Signalgruppe wird nur ein Datenstrom angefragt. Die Beispielampel 2421 ist immer dabei. Die Abfrage erfolgt nacheinander in Fünfergruppen. Nur eine zum Abrufzeitpunkt innerhalb der letzten 15 Minuten bestätigte Gruppe kommt in die Wiedergabe. Die einzelnen Datensätze durchlaufen zusätzlich die Zeitprüfungen der App.

`predictions.csv` enthält je Datenstrom und Phase die gemeldete Schaltzeit, den frühesten Eingang, die beiden Punktschätzungen, den später beobachteten Zielwechsel und die gepufferten Zeitfenster. Leere Felder bedeuten keine Schätzung. Die Zeitwerte sind Unix-Sekunden. `features.csv` enthält keine Überschrift. Die ersten vier Spalten sind Datenstrom, Eingang, Zielzeit und Vorhersagefehler in Richtung einer vorsichtigeren Schätzung. Die nächsten 20 Werte liefert [timingFeatures](../../lib/drive/forecast.dart). Am Ende steht die Restzeit bis zum prognostizierten Wechsel. Die Modelle sehen nur die 20 Merkmale.

`forward.dart` speichert Schätzungen und spätere Zielzeiten getrennt. Das Programm wartet nach den ersten Abrufen 160 Sekunden und prüft dann nur die Datenströme mit einer Prognose. Einen neuen Ordner auf derselben Ebene wie `now` verwenden.

## Training und Prüfung

Der Versuch verwendete Python 3.11 mit NumPy 1.26.3 und scikit-learn 1.4.0. Der Export benutzt die internen Knoten dieser Version. Einen zeitlichen Schnitt innerhalb des eigenen Beobachtungszeitraums wählen. Ganze Kreuzungen bleiben in derselben Teilmenge.

```sh
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=2
python3 tools/hamburg_study/fit.py "$STUDY/now" --cutoff 2026-12-23T04:45:00+00:00 --export "$STUDY/candidate.dart"
dart format "$STUDY/candidate.dart"
```

Die erzeugte Datei zunächst separat mit der eingebauten Version vergleichen. Für die endgültige Wiedergabe in einer Arbeitskopie `lib/drive/timing_model.dart` durch den Kandidaten ersetzen und die Wiedergabe neu kompilieren. Anhand der tatsächlichen Dart-Ausgabe die Fehler im späteren Zeitraum nachrechnen. Die [Flottensimulation](../hamburg_sim/README.md) arbeitet auf derselben `predictions.csv`. Ihre drei geschätzten Werte für Anfahrverzögerung, Abstand und Bremsen stehen in `fleet.json` unter `fitted`. Für die aktuelle Version sind sie in [initial_learning.dart](../../lib/drive/initial_learning.dart) und [queue.tsv](queue.tsv) identisch.

## Zusatzversuche

```sh
python3 tools/hamburg_study/commutes.py "$STUDY/daily"
"$STUDY/replay" "$STUDY/daily" --features
dart run tools/hamburg_study/sparse.dart "$STUDY/daily"
dart run tools/hamburg_study/streets.dart "$STUDY"
python3 tools/hamburg_study/capture.py "$STUDY/paths" --routes "$STUDY/streets.json" --limit 700
"$STUDY/replay" "$STUDY/paths"
python3 tools/hamburg_study/trips.py "$STUDY"
```

Der Pendlervergleich und die Streckenfahrt verwenden die im Bericht genannten Dezembertermine. Für spätere Aufzeichnungen die entsprechenden Zeitfenster anpassen. `sparse.dart` prüft den persönlichen Vorschlag isoliert, auch wenn ihn die App ohne Zustimmung des Startmodells verwirft. Die Streckenfahrt ist ein vereinfachter Vergleich der Abhängigkeiten über mehrere Kreuzungen hinweg. Für Fahrzeugabstände, GPS und Bremsvorgänge ist die getrennte Flottensimulation maßgeblich.

## Zeitlich verteilte Läufe

`bash tools/hamburg_study/freeze.sh "$STUDY/campaign"` erzeugt eine feste Kopie der Komponenten und Prüfsummen für einen neuen [Slurm-Kalender](../hamburg_calendar/README.md). Der Lauf benötigt Linux x86-64, Python 3.13 und Gzip. Die Aufträge übergeben die mitgelieferten Koeffizienten explizit, sodass eine Neuschätzung auf dem späteren Material den Vergleich nicht beeinflusst. Das Ausführen der Programme verändert keine installierte App.
