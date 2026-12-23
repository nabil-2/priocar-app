# Was der Hamburger Versuch für PrioCar 2.23.0 gebracht hat

**Die deutlichste Verbesserung betrifft die Wartezeit in einer simulierten Schlange.** Die Schätzung der Schaltzeit selbst verbessert sich im Mittel nur wenig. Für kürzere Fahrzeiten liefert der Versuch keinen Nachweis.

PrioCar enthält die [Startwerte fürs Anfahren](../lib/drive/initial_learning.dart) und zwei [trainierte Modelle für die Schaltzeiten](../lib/drive/timing_model.dart). Dafür ist kein Download nötig. Wer [Lernen auf diesem Gerät](reports.md#lernen-an-kreuzungen) abschaltet, pausiert auch diese Anpassungen. Simulierte Fahrten erscheinen weder als eigene Besuche noch in persönlichen Sicherungen. Am Anfang ist die Liste leer.

## Abstand zur Haltelinie

Wer 30 m vor der Linie in einer Schlange wartet, fährt üblicherweise später an als das erste Auto. Im Hamburger Modell ergibt sich für einen gemessenen Abstand von 30 m eine Anfahrverzögerung von rund 8 s. Für 5 m sind es rund 2,5 s. Das sind Modellwerte. Bei Rot bezeichnet der Ampelzähler weiterhin den geschätzten Beginn der Grünphase. Der zusätzliche Zeitbedarf fließt in die Wartezeit und unter geeigneten Bedingungen in die Ankunftszeit ein.

Die [Simulation](../tools/hamburg_sim/README.md) verwendete 47.726 beobachtete Rot-Grün-Paare aus 747 Signalgruppen an 491 Kreuzungen. Acht Szenarien je Paar ergaben 381.808 Durchläufe und 6.082.415 simulierte Fahrzeugzufahrten. Die gleichen Fahrzeuge fuhren jeweils ohne Empfehlung, mit der bisherigen Berechnung und mit Korrektur. Das sind keine sechs Millionen unabhängigen Ampelmessungen.

Verkehrsdichte, Fahrzeugfolge, Reaktion, Bremsen, GPS-Abweichungen und die Befolgung der Empfehlung sind simuliert. Die Ampelschaltungen und die Geometrie der Zufahrten stammen aus Hamburg. Aus 127.492 geeigneten simulierten Halten im gesamten Versuch wurde nur der Trainingsanteil für die Startparameter verwendet. Von 491 Kreuzungen dienten 280 zum Anpassen, 110 zum Vergleichen der Gewichtungen und 101 zum Prüfen. Alle Richtungen derselben Kreuzung blieben in derselben Gruppe.

| Situation an den 101 aus dem Training ausgeschlossenen Kreuzungen | Fälle | Fehler ohne Schlangenmodell | Fehler mit Schlangenmodell |
|---|---:|---:|---:|
| Bereits stehend, keine eigene Vorgeschichte | 1.331 | 5,80 s | 1,67 s |
| Bereits stehend, alle Fälle | 19.509 | 5,92 s | 1,73 s |
| Noch in Bewegung, genau ein früherer Halt mit Abstand | 1.135 | 3,65 s | 3,06 s |
| Noch in Bewegung, mindestens ein früherer Halt mit Abstand | 14.415 | 4,26 s | 3,28 s |

Die Zeilen überschneiden sich. Gemessen wird der mittlere absolute Fehler. Bei stehenden Fahrzeugen geht es um die Zeit bis zur Weiterfahrt, bei fahrenden um die Dauer eines künftigen Halts. Die Referenz verwendet dieselbe Schaltprognose ohne den Beitrag der Warteschlange. Im Originalversuch wurden erste Ergebnisse schon zur Entwicklung betrachtet. An 78 Prüfknoten außerhalb der ersten Stichprobe sank der Fehler nach genau einem Halt von 3,42 auf 2,89 s. [Messwerte und Streuung](study/fleet.json) · [Zusatzprüfung](study/unseen.json)

Die [Berechnung](../lib/drive/queue_delay.dart) verwendet einen robusten Zusammenhang zwischen Abstand und Anfahrzeit. Sie beginnt mit 1,46 s plus 0,217 s pro Meter und begrenzt die modellierte Anfahrzeit auf 16 s. Bei der Anfahrt berücksichtigt sie die Geschwindigkeit und den Bremsvorgang. Der erste passende eigene Abstand bekommt ein Viertel Gewicht, bei drei gleich gewichteten Beobachtungen ist es die Hälfte. Die App verwendet keine angenommene Schlange für die erste noch fahrende Annäherung.

Eine erreichbare Grünphase garantiert keine freie Durchfahrt. Unter 6.055 rechnerisch passenden Ankünften im Test gab es 3.237 Unterbrechungen durch einen Halt oder eine ausbleibende Überfahrt im beobachteten Grün. Die neue Regel kennzeichnete 497 Fälle als unsicher, darunter 464 mit einer Unterbrechung. Viele Hindernisse bleiben also unerkannt.

## Wann die Ampel wechselt

Am 23. Dezember 2026 lieferte die [Abfrage](../tools/hamburg_study/capture.py) für 766 von 815 ausgewählten Gruppen frische Daten. 1.072.400 Beobachtungen an 498 Kreuzungen wurden in Empfangsreihenfolge abgespielt. Pro Prognose standen höchstens die letzten 24 Meldungen zur Verfügung. 479.360 Wechsel ließen sich nachträglich prüfen. Bei 294.311 davon lieferte die bestehende Logik eine Punktschätzung. Das Modell korrigiert nur bestehende Schätzungen. Es ergänzt keine fehlenden Signalfarben. [Zählung](study/timing.json)

Zwei kleine Ensembles aus je 48 Entscheidungsbäumen bewerten getrennt, ob eine Korrektur um eine oder drei Sekunden in der vorsichtigen Richtung sinnvoll ist. Eingaben sind unter anderem die letzten Phasenlängen, deren Streuung und der Abstand zum geschätzten Umlauf. Für das [Training](../tools/hamburg_study/fit.py) wurden 138.929 Prognosen verwendet, zur Auswahl der Schwelle 51.031 weitere. Die Zielwechsel mussten vor 05:45 Uhr MEZ liegen. Der räumliche Test verwendet ganze Kreuzungen, die weder für das Training noch zur Schwellenwahl vorgesehen waren. Die ersten Probeauswertungen dienten auch der Entwicklung.

| Testmenge | Prognosen | Korrigiert | Ø Fehler vorher | Ø Fehler nachher |
|---|---:|---:|---:|---:|
| Spätere Prognosen ab 05:45 Uhr | 55.493 | 1.332 | 2,670 s | 2,647 s |
| Vom Training getrennte Kreuzungen | 60.057 | 1.015 | 3,203 s | 3,191 s |
| Beide Bedingungen zusammen | 11.417 | 268 | 2,405 s | 2,389 s |

Von den 1.332 späteren Änderungen verbesserten sich 999, 326 verschlechterten sich und 7 blieben im Fehlerbetrag gleich. Nur bei diesen geänderten Prognosen sank die Abweichung von 10,68 auf 9,73 s. Zu frühes Grün oder zu spätes Gelb kam darunter 648 statt 1.023 Mal vor. Für alle übrigen Prognosen blieb die Zeit unverändert. [Auswertung mit Intervallen aus wiederholten Stichproben ganzer Kreuzungen](study/validation.json)

In einer zusätzlichen [Live-Prüfung](../tools/hamburg_study/forward.dart) wurden [102 Prognosen](study/live.json) um 07:51 Uhr MEZ vor dem zugehörigen Wechsel gespeichert. Alle 102 ließen sich später prüfen. Der mittlere Fehler lag bei 5,93 s ohne und 5,92 s mit Modell. Zwei Korrekturen halfen, eine verschlechterte das Ergebnis. In einem Fall lag die Schätzung des Grünendes trotz Korrektur **87 Sekunden daneben**. Die kleine Stichprobe belegt keine allgemeine Verbesserung. Maßstab ist die Schaltmeldung der Stadt, keine unabhängige Messung an der Ampel.

## Warum der erste Halt früher hilft als ein einzelner Zeitfehler

Der [Morgenvergleich](../tools/hamburg_study/commutes.py) umfasste 69.865 Meldungen vom 16., 17., 18., 21., 22. und 23. Dezember zwischen 06:30 und 06:55 Uhr MEZ. 19.250 Zeitprognosen aus 197 Datenströmen ließen sich für [simulierte Pendler](../tools/hamburg_study/sparse.dart) verwenden. Je Profil wurde pro Werktag ein verfügbarer Wechsel ausgewählt. Die 160 Wiederholungen pro Datenstrom verwenden teils dieselben Schaltungen.

Eine unabhängige persönliche Korrektur nach nur drei sehr ähnlichen Tageswerten war in 22 Fällen möglich. Zehn verbesserten sich. Im Mittel wurde der Fehler um 0,05 s größer. Das reicht nicht, um die Prüfung zu verkürzen. Deshalb kann eine einzelne Erfahrung eine unpassende Startkorrektur unterdrücken. Drei übereinstimmende Tage können eine vom Modell unterstützte Korrektur abschwächen. Eigenständige größere Änderungen brauchen weiter mehr Nachweise. Beim Halteabstand zeigte schon der erste Messwert einen Vorteil.

## Fahrten über mehrere Kreuzungen

Auf acht [Straßenrouten](../tools/hamburg_study/streets.dart) in Hamburg erkannte die App 123 von 127 zugeordneten Haltelinien eindeutig. Die Routen kamen über OSRM von [FOSSGIS](https://routing.openstreetmap.de/) mit Daten von [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright). Für jede Strecke wurden 2.000 Fahrten mit unterschiedlichen Startzeiten, Geschwindigkeiten, Reaktionszeiten, Befolgung der Empfehlung und GPS-Fehlern durchgerechnet. Die Ankunft an einer Kreuzung hängt von der Wartezeit an der vorigen ab. Fehlende Schaltungen bleiben unbewertet.

Die 16.000 simulierten Fahrten ergaben im Mittel 6,80 Halte ohne Empfehlung und 6,62 mit beiden Varianten der Empfehlung. Die mittlere Reisezeit lag in allen drei Varianten bei rund 20 Minuten und 10 Sekunden. In der detaillierten Flottensimulation unterschied sich die Zahl der Halte zwischen bisheriger und korrigierter Empfehlung nur um sieben. Daraus lässt sich keine Zeitersparnis im Straßenverkehr ableiten. [Streckenwerte](study/trips.json) · [Rechenmodell](../tools/hamburg_study/trips.py)

## Nächste Auswertung

Für die [Winterstichprobe](../tools/hamburg_calendar/README.md) wurden 103 weitere Zeitpunkte bis zum 17. Januar 2027 eingeplant. Die Auswertung trennt nach Hamburger Ortszeit, Wochentag, Schulferien, Heiligabend, Silvester und Feiertagen. Überlappende Aufzeichnungen desselben Wechsels zählen einmal. Die Ergebnisse dienen einer späteren Prüfung. Sie verändern keine installierte App automatisch.

[Werkzeuge für die Wiederholung](../tools/hamburg_study/README.md) · [Einstellungen und Sicherung](reports.md#lernen-an-kreuzungen)

Signal- und Knotendaten von der Freien und Hansestadt Hamburg, Landesbetrieb Straßen, Brücken und Gewässer, [Traffic Lights Data Hamburg](https://suche.transparenz.hamburg.de/dataset/traffic-lights-data-hamburg6) und [Lichtsignalanlagen Hamburg](https://suche.transparenz.hamburg.de/dataset/lichtsignalanlagen-hamburg46). Bearbeitete Auswertung unter [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0).
