# Wann reicht das Tempo für Grün?

Die [Fahransicht](design.md#ampel-im-detail) zeigt die Entfernung, die verfügbaren Sekunden und das Tempo direkt neben dem Ampelsymbol. Die angezeigte Zeit bis zum Beginn oder Ende eines gepufferten Fensters kann vom tatsächlichen Umschaltzeitpunkt abweichen.

Die folgenden Messungen und Bilder dokumentieren Version 2.4.0 vom 22. Dezember 2026. Ab 2.8.0 kommen die [Ankunft bei aktuellem Tempo und Stop-and-go](arrival.md), die [Grüne Welle](route-options.md#grüne-welle) und das optionale [Lernen an Kreuzungen](reports.md#lernen-an-kreuzungen) hinzu. Die früheren Messwerte bewerten diese Funktionen nicht.

Öffne über das Reglersymbol **Fahrt & Daten → Ampeln**. Dort kannst du **Live-Ampeln** einschalten und die **Obergrenze der Temposchätzung** in Schritten von 1 km/h zwischen 20 und 100 km/h einstellen. Voreingestellt sind 30 km/h. Die Einstellung begrenzt nur die Schätzung. Ist für die aktuelle Straße ein niedrigeres [Tempolimit](planner.md#tempolimits) bekannt, gilt für die Rechnung dieser niedrigere Wert. Das Beispiel findest du unter **Hilfe & Datenschutz → Hamburg ausprobieren**.

Die Geschwindigkeitsanzeige von PrioCar 2.4.0 gehört zur erkannten Zufahrt. Für freie Fahrt und Navigation gilt dieselbe Rechnung. Die Farbe der Ampel stammt aus der letzten Messung. Die Stadt liefert mit diesem Datenstrom keine Garantie für den nächsten Wechsel. **Die echte Ampel und die Verkehrsregeln haben Vorrang. Nie für Grün beschleunigen.**

<img src="screens/estimate.png" width="31%" alt="Bei Grün erscheint der unsichere Bereich 20 bis 30 km/h"> <img src="screens/estimate-red.png" width="31%" alt="Bei Rot steht der Durchschnitt einschließlich Halt in Gold"> <img src="screens/estimate-offline.png" width="31%" alt="Ohne Netz bleiben 30 km/h in Grau und die Fahrzeit zur Linie">

Die Bilder stammen aus **Hamburg ausprobieren** auf einem Android-16-Emulator. Die Position und 30 km/h sind simuliert. Links und in der Mitte sind die Meldungen echt, rechts wurde die Verbindung getrennt. [Ansicht mit aktiver Route](screens/estimate-route.png) · [Android Auto](android-auto.md) · Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

## Warum früher trotz Ampeldaten kein Tempo erschien

An der Willy-Brandt-Straße am Kleinen Burstah dauerten einige Umläufe rund 90 Sekunden, andere rund 180 Sekunden. Außerdem fehlte vor einem Grün die Rot-Gelb-Meldung. Die frühere Auswertung verlangte drei vollständige, fast gleich lange Umläufe. Auch bei einer gleichmäßigen Ampel konnte an der nur 70 m entfernten Linie der gesamte rechnerische Bereich unterhalb des Mindesttempos für die Fahrt liegen.

Die Zeit von Rot bis Grün lag in diesem Beispiel trotzdem wiederholt zwischen 36 und 38 Sekunden. Am 22. Dezember 2026 um 05:27:13 UTC war es bereits 18 Sekunden rot. Die neue Auswertung schätzte noch 19 Sekunden bis Grün. Die nächste Grünmeldung galt ab 05:27:33 UTC, die nächste Gelbmeldung ab 05:28:22 UTC. Das ist ein [einzelner nachspielbarer Fall](../test/hamburg_replay_test.dart).

## So liest du die Zahlen

* **Dunkle Tempozahlen im Tagesmodus und helle im Nachtmodus** stehen seit 2.10.0 für den enger geprüften Bereich aus mindestens drei vollständigen Umläufen. Umlauf und Grünzeit dürfen jeweils höchstens vier Sekunden schwanken. Für die Ankunft bleiben vier Sekunden Abstand zum spätesten Grünbeginn und fünf Sekunden zum frühesten Grünende. Die Rechnung berücksichtigt GPS-Genauigkeit und drei Meter zusätzlichen Abstand.
* **Gold und Unsicher** kennzeichnen einen weniger gut abgesicherten Bereich oder einen theoretischen Durchschnitt. Die App prüft getrennt, wie lange Rot und Grün dauern und wie regelmäßig ein neuer Umlauf beginnt. Sie berücksichtigt bis zu fünf abgeschlossene Intervalle je Messgröße. Ein wiederholter Wechsel zwischen zwei Längen und ein Wechsel auf einen neuen Takt können die Zeitschätzung verändern. Auch bei stark schwankender Dauer gibt es manchmal einen gemeinsamen Ankunftsbereich. Dann kann das Tempo ohne genaue Restzeit erscheinen.
* **Ø inkl. Halt** zählt auch die Wartezeit. Für 70 m in 42 Sekunden ergibt sich ein Durchschnitt von 6 km/h. Dazu kann man einen Teil der Zeit stehen. Dieser Wert ist keine Aufforderung, mit 6 km/h zur Ampel zu rollen. Bei knappem Grün kann die Berechnung ausdrücklich das **nächste Grün** betreffen.
* **Nur bei 70 m** bedeutet, dass der angenommene Abstand für das Ergebnis entscheidend ist. PrioCar prüft die Ankunft mit dem tatsächlich angezeigten Zahlenwert. Für niedrige Durchschnitte kann eine Nachkommastelle nötig sein. Beträgt der kleinste zeitliche Abstand zum Rand des Grünfensters unter Einbezug der Ortungsungenauigkeit weniger als zwei Sekunden, ist der Wert nur ein Rechenbeispiel für die angezeigte Entfernung. Diese Durchschnitte werden nicht als Min.- oder Max.-Tempo an Android Auto gesendet.
* **Grau** zeigt bei fehlenden, zu alten oder widersprüchlichen Daten die Fahrzeit bis zur Linie beim abgerundeten aktuellen Tempo, höchstens bis zur gewählten Obergrenze. Im Stand steht dort 0 km/h. Fehlt ein verwertbares [Tempo](vehicle-inputs.md#tempoquelle), können die Ampelfarbe und der Countdown bei guter Ortung sichtbar bleiben. Die App kennzeichnet das fehlende Tempo und berechnet keine Ankunft an der Haltelinie. Ohne zugeordnete Zufahrt gibt es keine Ampelberechnung.

## Wann sieht PrioCar einen Wechsel?

Seit 2.22.1 empfängt PrioCar Änderungen an der erkannten Zufahrt über [MQTT](../lib/drive/signal_push.dart). Zusätzlich prüft die App für **diese eine Signalgruppe** alle 500 ms bis zu 24 Meldungen per HTTPS. Läuft eine Abfrage noch, wartet die nächste. Nach Fehlern wächst die Pause von einer auf bis zu acht Sekunden. Die [Grüne Welle](route-options.md#grüne-welle) hat einen eigenen, langsameren Abfragetakt.

Der [Abgleich](../lib/drive/signal_monitor.dart) schützt vor verspäteten Antworten. Eine ältere Meldung kann den angezeigten Wechsel weder zurücknehmen noch seine Gültigkeit verlängern. Melden HTTPS und MQTT zum selben Schaltzeitpunkt verschiedene Farben, blendet PrioCar die Phase aus. Erst eine danach gestartete Abfrage oder ein neuerer Wechsel kann die Anzeige wieder freigeben. Nach einem Fehler entfällt die Schätzung, sofern inzwischen kein neuerer Wechsel eingetroffen ist. Ohne erneute Bestätigung verfallen die Daten nach neun Sekunden.

Zwischen den Meldungen zählt die App lokal weiter. Die Stadt kann einen Wechsel erst Sekunden nach der Schaltung melden. Der [Ton bei Grün](arrival.md#optionaler-ton-bei-grün) erfordert eine bestätigte Grünmeldung, die noch keine drei Sekunden alt ist.

In den 41.023 unten beschriebenen Meldungen betrug die Differenz zwischen `phenomenonTime` und `resultTime` im Median 1,61 Sekunden. Bei fünf Prozent lag sie über rund 5,18 Sekunden. Das sind Zeitstempel im Datensatz. Sie messen weder die Übertragung zum Handy noch die tatsächliche Schaltung vor Ort.

Ein separater Test mit dem [Hamburger MQTT-Dienst](https://www.daten-hamburg.de/tlf_public/TLD_UsageGuide_V1.2.pdf#page=6) am 23. Dezember 2026 empfing an der Willy-Brandt-Straße am Kleinen Burstah zwei Grünmeldungen 1,71 und 1,74 Sekunden nach der gemeldeten Schaltung. Eine Rotmeldung traf erst nach 5,47 Sekunden ein. Die Stichprobe zeigt die mögliche Verzögerung an dieser einzelnen Zufahrt. Version 2.22.0 fragte die Daten noch alle vier Sekunden ohne MQTT ab.

## Vergleich mit gespeicherten Meldungen aus Hamburg

Der [Replay-Test](../tools/forecast_replay.dart) nutzt 41.023 verschiedene Beobachtungen aus 29 Datenströmen. Er spielt sie chronologisch ab. Jede Prognose sieht nur die bis dahin eingetroffenen Werte. Spätere Änderungen dienen zur Bewertung. Die Stichprobe enthält die Beispielampel und 28 weitere Signalgruppen. Die Abrufe vom 21. und 22. Dezember enthalten vereinzelt ältere Beobachtungen. Die Auswertung diente auch der Entwicklung des Verfahrens.

### Zeitpunkt des nächsten Wechsels

Prognose bei Eingang einer Meldung für Rot oder Grün. Ziel ist der Beginn von Grün bzw. Gelb. Der frühere Vergleichswert ergibt sich aus dem alten Zeitfenster vor Abzug der Puffer. Von 19.425 auswertbaren Wechseln wurden 8.385 von beiden Verfahren geschätzt.

| Auswahl | Frühere Berechnung | Version 2.4.0 |
|---|---:|---:|
| Anteil mit Zeitschätzung | 43,5 % | 74,8 % |
| Mittlerer absoluter Fehler für dieselben 8.385 Wechsel | 0,95 s | 0,78 s |
| Mittlerer absoluter Fehler aller jeweiligen Schätzungen | 1,08 s | 1,68 s |
| Anteil mit höchstens 4 s Abweichung unter allen jeweiligen Schätzungen | 97,7 % | 94,4 % |

Die zusätzliche Abdeckung umfasst schwierigere Ampeln. Bei unsicher geschätzten Grünenden lag die mittlere absolute Abweichung bei 6,15 Sekunden. Besonders variable Grünphasen können viel früher oder später enden. Bei unsicher geschätzten Wechseln von Rot auf Grün waren es 1,31 Sekunden.

### Ankunft in der beobachteten Grünphase

Für jeden Fall wird eine feste Entfernung angenommen. Bei einem Bereich müssen beide Geschwindigkeiten ab Grünbeginn und vor Gelbbeginn zur Ankunft führen. Bei Grün müssen für die Bewertung sowohl das laufende als auch das nächste Grün vollständig beobachtet sein. Bei Rot genügt das nächste. Der Testzeitpunkt ist das angegebene Phasenalter oder der spätere Eingang der Meldung. Die Ausgangsgeschwindigkeit ist zugleich die gewählte Obergrenze.

| Entfernung · Tempo · Phasenalter | Fälle | Mit Tempo aus Signaldaten früher | Mit Tempo aus Signaldaten 2.4.0 | Davon bei Grün | Davon für den gesamten Bereich ±6 m |
|---|---:|---:|---:|---:|---:|
| 70 m · 30 km/h · 5 s | 17.698 | 20,4 % | 87,5 % | 99,1 % | 93,7 % |
| 150 m · 50 km/h · 15 s | 17.004 | 11,8 % | 84,9 % | 98,5 % | 98,0 % |
| 50 m · 30 km/h · 25 s | 12.029 | 10,4 % | 86,8 % | 99,0 % | 95,9 % |
| 225 m · 40 km/h · 5 s | 17.698 | 13,9 % | 84,3 % | 98,3 % | 98,0 % |

Im ersten Szenario gab es 15.480 signalbezogene Geschwindigkeiten und 2.218 reine Vergleichswerte. Von den Geschwindigkeiten trafen 15.338 bei der angenommenen Entfernung das beobachtete Grün. Das alte Verfahren traf in allen 3.610 Fällen, in denen es einen Bereich anzeigte. Bei den 1.326 besonders entfernungsabhängigen Beispielen der neuen Version trafen 96,7 % bei exakt 70 m, aber nur 37,0 % im gesamten Bereich von 64 bis 76 m. Bei den übrigen 14.154 Geschwindigkeiten waren es 99,3 % und 99,0 %.

**Diese Zahlen sind keine Trefferquote im Straßenverkehr.** Es sind Modellrechnungen mit bekannten Signalgruppen und festen Entfernungen. Sie erfassen keine Warteschlangen, Fahrstreifenfehler, Beschleunigung, Bremswege oder zusätzliche Verzögerungen beim mobilen Abruf. Die Szenarien verwenden teils dieselben Beobachtungen.

## Selbst prüfen

Die folgenden Befehle verwenden den öffentlichen [Hamburger Datenstrom 2421](https://tld.iot.hamburg.de/v1.1/Datastreams%282421%29/Observations). Je nach Aufbewahrungsdauer und Abrufzeit können andere Beobachtungen vorliegen.

```sh
dart run tools/live_probe.dart 2421
curl -fsS 'https://tld.iot.hamburg.de/v1.1/Datastreams(2421)/Observations?$top=800&$orderby=resultTime%20desc&$select=phenomenonTime,resultTime,result' > 2421.json
dart run tools/forecast_replay.dart 2421.json
dart run -DMETERS=150 -DKMH=50 -DAGE=15 tools/forecast_replay.dart 2421.json
```

Der Test nimmt mehrere Dateien entgegen. Für die Tabelle wurden je Datenstrom bis zu 800 Einträge mit Ergebniszeit vor dem 21.12.2026 um 17:00 UTC und bis zu 800 weitere beim Abruf am 22.12.2026 gegen 05:29 UTC verwendet. Überschneidungen wurden entfernt. Die Dateien heißen `<ID>.day.json` und `<ID>.json`.

```text
2421 17624 12955 47137 41357 75399 7042 73213 68593 1720
42844 7975 1327 8258 50937 11879 29500 60756 55338 46960
56434 22066 18510 27832 45339 64776 58555 57984 54399
```

Datenquelle [Traffic Lights Data Hamburg](https://suche.transparenz.hamburg.de/dataset/traffic-lights-data-hamburg6), Freie und Hansestadt Hamburg, Landesbetrieb Straßen, Brücken und Gewässer. [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0). [Beschreibung der Meldungen](https://www.daten-hamburg.de/tlf_public/TLD_UsageGuide_V1.2.pdf).
