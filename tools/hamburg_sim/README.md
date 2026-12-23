# Warteschlangen an Hamburger Ampeln

Die [Dart-Wiedergabe](../hamburg_study/replay.dart) berechnet die Prognosen der App aus empfangenen Hamburger Schaltmeldungen. Dieses Werkzeug simuliert Fahrzeuge und vergleicht Warteschätzungen an denselben Zufahrten. Die Ampelzeiten und die Lage der Haltelinien stammen aus öffentlichen Daten. Es gibt hier keine gemessenen Fahrzeugtrajektorien und keine persönlichen Fahrten.

## Aufruf

Benötigt werden Python ab 3.9 mit der Zeitzone `Europe/Berlin` und ein C++17-Compiler. Alle Befehle laufen vom Projektverzeichnis aus. `$RUN` enthält die vom Replay erzeugte `predictions.csv`. Die Simulation führt keine eigenen Netzabrufe aus.

```sh
python3 -B -m unittest tools.hamburg_sim.test_fleet
g++ -std=c++17 -O3 tools/hamburg_sim/fleet.cpp -o "$RUN/fleet"
python3 -B tools/hamburg_sim/fleet.py --input "$RUN" --output "$RUN/fleet.json" \
    --binary "$RUN/fleet" --seed 20261223 --cycles 64 --replicas 8 --workers 4 \
    --records "$RUN/episodes.txt"
```

Ohne `--binary` übersetzt das Skript den Rechenkern vorübergehend mit g++. Es verarbeitet standardmäßig bis zu 24 vollständige Phasenpaare je Datenstrom und vier Verkehrsszenarien auf einer CPU. Bei einem Vergleich mit einer bereits ausgelieferten Version fixiert `--prior INTERCEPT SLOPE BRAKE` die drei Koeffizienten für die Bewertung. `fitted` enthält das unabhängige Ergebnis aus der neuen Trainingsstichprobe. `scoredPrior` zeigt die tatsächlich bewerteten Werte.

## Was ein Durchlauf abbildet

* Die Eingabe enthält den Datenstrom, Beginn und Eingang einer Phase, die zu diesem Zeitpunkt geschätzten Wechsel mit und ohne Korrektur, die zugehörigen gepufferten Grünfenster und den später beobachteten Wechsel. Zu spät erhaltene Meldungen entfallen. Auf eine rote Phase muss exakt am gemeldeten Grünbeginn eine passende grüne Phase folgen. Pro Strom zählen die jüngsten vollständigen Paare mit 5 bis 120 Sekunden Rot und 5 bis 300 Sekunden Grün.
* Die [Hamburger Fahrbeziehungen](../../assets/drive/hamburg.json) liefern Haltelinie, Anfahrtsrichtung und Ausfahrtsrichtung. Eine passende vorgelagerte Ausfahrt begrenzt die Länge, maximal sind es 240 Meter. Zwischen den gemessenen Abschnitten wird die letzte Anfahrtsrichtung verlängert. Der Rechenkern simuliert pro Phase eine Spur mit leerer Anfangswarteschlange bis zum Gelbbeginn. Fahrstreifenwechsel, Rückstau aus einem früheren Umlauf und Rückwirkungen auf andere Knoten fehlen.
* Jeder Durchlauf hat einen reproduzierbaren Zufallsstart aus Datenstrom, Zeitpunkt und Szenario. Das angenommene Fahrzeugaufkommen schwankt mit dem Anteil von Grün in den vorherigen Umläufen. Die Szenarien wechseln zwischen normalem Aufkommen, hoher Auslastung, längeren Reaktionszeiten und stärkerer GPS-Streuung. Die Höchstwerte 30 und 50 km/h sind Annahmen im Versuch. Nachfrage, Fahrstil, Fahrzeuglängen, Abstand, Reaktion, Anfahrbeschleunigung, Bremsung und GPS-Fehler sind simuliert.
* Alle 250 Millisekunden aktualisiert der Rechenkern Position und Geschwindigkeit. Fahrzeuge beachten den tatsächlichen Signalzustand und das vorausfahrende Fahrzeug. Ein Teil der Fahrer reagiert mit Verzögerung auf eine erreichbare niedrigere Reisegeschwindigkeit aus dem Grünfenster. Sie beschleunigen nicht für Grün. GPS-Werte kommen alle 500 Millisekunden mit einer für die jeweilige Fahrt anhaltenden Abweichung und zusätzlicher Streuung. Zur gemessenen Meldeverzögerung kommt eine simulierte Übertragungszeit.
* `noAdvice`, `baseline` und `corrected` verwenden dieselbe Gruppe von Fahrzeugen. Sie unterscheiden sich nur bei der Reaktion auf die Tempoanzeige ohne Empfehlung, mit ursprünglicher oder mit korrigierter Prognose. Identische Rechnungen verwenden dasselbe Ergebnis. Die Summen zählen jede Gruppe je Verfahren einmal. Eine unvollständige Wartezeit am Ende der Beobachtung geht nicht als null Sekunden in den Mittelwert ein.
* Vor der Bewegung wird ein Fahrzeug je Gruppe als wiederkehrender Pendler ausgewählt. Die Eigenschaften des Fahrers und seines Fahrzeugs bleiben ähnlich, die übrigen Verkehrsteilnehmer wechseln. Für denselben Datenstrom und dasselbe lokale Zweistundenfenster an Werktagen oder am Wochenende stellt jeder aufeinanderfolgende Versuch einen weiteren **simulierten** Besuchstag dar. Das ist ein Test der Lernkurve. Reale Kalendertage und Feiertage für spätere Auswertungen ergeben sich aus dem Zeitstempel der Meldung.

## Lernen und Kontrolle

Die Trennung erfolgt für ganze Knoten mit `crc32(junctionId) % 5`. Der Wert 0 bleibt der Prüfung vorbehalten, 1 dient dem Vergleich von Gewichtungen, die Werte 2 bis 4 dem Training. Andere Abbiegerichtungen und Wiederholungen eines Knotens bleiben in derselben Gruppe. Ortsbezogene Korrekturen verwenden nur frühere Besuche. Erst nach der Bewertung eines Besuchs kann sein stabiler Halt bei Rot samt später bestätigter Weiterfahrt in die nächste Berechnung eingehen. Keine simulierte Begegnung landet in der persönlichen Datenbank.

Aus den Trainingsfahrten entsteht eine robuste Gerade für die Verzögerung zwischen Grünbeginn und Anrollen mit mindestens 4 km/h. Pro Sieben-Meter-Bereich werden die Mediane von Abstand und Verzögerung ermittelt. Die Steigung ist der Median der paarweisen Steigungen zwischen ausreichend weit auseinanderliegenden Bereichen. Hinzu kommt ein aus den Trajektorien geschätzter Geschwindigkeitsfaktor für die Zeit, die während des Bremsens vor dem Stillstand verstreicht. Die [App](../../lib/drive/queue_delay.dart) begrenzt die Korrekturen und gibt jüngeren Beobachtungen mehr Gewicht.

* `stopped` vergleicht die Zeit bis zur tatsächlichen Weiterfahrt eines bereits stehenden simulierten Fahrzeugs mit der Prognose bis Grün und der um die Anfahrverzögerung ergänzten Prognose. `stoppedFirst` umfasst die Fälle ohne eigene frühere Beobachtung. `stoppedPriorOnly` verwendet ausschließlich die drei gemeinsamen Parameter.
* `movingReturning` vergleicht die prognostizierte mit der simulierten Dauer eines Halts bei einer noch fahrenden Person mit mindestens einer früheren Messung. `moving1` beschränkt die Auswertung auf genau eine frühere Messung. `movingRounded` berücksichtigt die Rundung auf ganze Sekunden. Verglichen werden immer dieselben Fälle vor und nach der Anpassung. Der vorhergesagte Ampelwechsel bleibt bei diesem Vergleich identisch.
* `greenFit` zählt mögliche Ankünfte im Grünfenster bei gleichbleibendem Tempo. Als Unterbrechung zählt hier ein Halt oder die fehlende Überfahrt bis Gelbbeginn. `downgraded` bedeutet, dass die Warteschlange eine mögliche Ankunft unsicherer erscheinen lässt. Die Simulation bewertet den ersten passenden Zeitpunkt vor der zusätzlichen Bestätigung in der Benutzeroberfläche.
* `mae` ist der mittlere absolute Fehler in Sekunden, `p90` das 90. Perzentil der absoluten Fehler und `meanError` der Mittelwert aus beobachteter Zeit minus Prognose. `pairedGain95` zeigt die mittleren 95 Prozent von 1.000 erneuten Ziehungen ganzer Testknoten mit Zurücklegen. Positive Werte stehen für weniger absoluten Fehler. Die Intervalle beschreiben die Streuung zwischen simulierten Gruppen. Sie erfassen keine systematischen Fehler des Fahrzeugmodells.

## Rohdaten für spätere Auswertungen

Die optionale Datei `episodes.txt` enthält eine durch Leerzeichen getrennte Zeile je Datenstrom, Szenario und ursprünglichem Rotbeginn (Unix-Mikrosekunden). Danach folgen die Fahrzeugzahl und für jedes der drei Verfahren fünf Werte in der Reihenfolge Überfahrten, Halte, Reaktionen, beobachtete Anfahrten und Summe der abgeschlossenen Wartezeiten. `Case` in [fleet.py](fleet.py) benennt die restlichen Spalten. `-999` markiert nicht verfügbare Werte. Vor dem Zusammenführen mehrerer Abrufe müssen überschnittene Phasen nach Strom, Szenario und Rotbeginn dedupliziert werden. Wiederholungen sind keine zusätzlichen realen Messungen.

Quelle der Signal- und Knotendaten ist die Freie und Hansestadt Hamburg, Landesbetrieb Straßen, Brücken und Gewässer, [Traffic Lights Data Hamburg](https://suche.transparenz.hamburg.de/dataset/traffic-lights-data-hamburg6) und [Lichtsignalanlagen Hamburg](https://suche.transparenz.hamburg.de/dataset/lichtsignalanlagen-hamburg46), [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0). Signale und Geometrien wurden ausgewählt, zeitlich zugeordnet und für die beschriebenen Modellversuche verarbeitet.
