# Fahrtrückblick

Unter **Fahrt & Daten → Fahrtrückblick** kannst du vor der Abfahrt eine Vergleichszeit eintragen und nach der Fahrt die Schätzungen prüfen. Der Rückblick entsteht bei der Fahrt mit echter GPS-Position, auch ohne Ziel. Das Hamburg-Beispiel bleibt außen vor.

## Eine Fahrt abschließen

PrioCar beginnt die Zeitmessung ab 4 km/h. Wartezeiten unterwegs gehören zur Fahrzeit. Auf einer Standardroute müssen für die automatische Ankunft noch höchstens 15 m Strecke verbleiben. Der Standort muss bei höchstens 12 m gemeldeter Ungenauigkeit innerhalb von 20 m um das Routenende liegen. Die App wartet auf sechs Sekunden unter 2 km/h ohne erkannte Haltelinie in den nächsten 30 m. Sie wertet dann den Beginn des Halts als Ankunft. Die integrierte Google-Navigation kann die Ankunft selbst melden.

Bei freier Fahrt oder nach Übergabe an eine externe App im Stand **Rückblick abschließen** wählen. Nur bei gleicher Strecke ohne Umweg und Zwischenstopp die Ankunft bestätigen. Bei Unsicherheit **Ohne Zeitvergleich** wählen. Der Rückblick beendet weder die Navigation noch die Standortanzeige. Die Taste **Pause** der Medienkarte beendet keine Fahrt.

## Ampeln auswerten

Die Auswertung vergleicht den erwarteten Zeitpunkt mit dem später gemeldeten Schaltzeitpunkt. Für die nächste Grünphase zählt der Grünbeginn. Bei Grün bewertet die App den Gelbbeginn und den Countdown bis Rot getrennt. Bei gleichzeitiger Anzeige desselben Wechsels auf Handy und Auto hat die Zeitprognose am Handy Vorrang.

* Je Wechsel und Vorlauf von höchstens 10 s, über 10 bis 30 s und über 30 s zählt höchstens eine Schätzung. Die Zahl der Schätzungen kann deshalb größer sein als die Zahl der Kreuzungen.
* **Auf 4 s genau** schließt vier Sekunden Abweichung ein. Die mittlere Abweichung verwendet die Beträge der Fehler. Ein reines Grünfenster ohne vorhergesagten Wechselzeitpunkt zählt nicht als Punktprognose.
* **Ohne Prognose** bedeutet, dass ein Wechsel bestätigt wurde, aber keine Zeitprognose vorlag. **Ohne spätere Bestätigung** bedeutet, dass der tatsächliche Wechsel offenblieb. Nach dem Wechsel der Zufahrt kann PrioCar bei weiter aktiver Fahrt noch bis zu drei Mal innerhalb von 35 Sekunden den bisherigen Hamburger Datenstrom abrufen. Eine unterbrochene Schaltfolge bleibt offen.
* Die Ankunft bei gleichbleibendem Tempo ist ein Rechenbeispiel. Die App prüft, ob die erwartete Ankunft ab Grünbeginn und vor Gelbbeginn lag. Sie misst damit keine tatsächliche Überfahrt.

## Zeitvergleiche und Datenschutz

Die erste OSRM-Zeit und eine verfügbare Google-Zeit bleiben von der laufenden Ankunftsschätzung getrennt. Externes Google Maps liefert über den Ziel-Link keine Dauer zurück. Du kannst im Stand die ursprüngliche Dauer in Minuten für eine Fahrt eintragen. Bei einer geänderten Route, einem erkannten längeren Zwischenstopp, einer größeren Messlücke oder unbestätigter Ankunft entfällt der Vergleich. Nicht jeder Zwischenstopp ist erkennbar.

Nur der aktuelle und der letzte Rückblick bleiben im Arbeitsspeicher. **Rückblick verwerfen** löscht die letzte Auswertung. Die Google-Zeit wird nie dauerhaft gespeichert. Die [Zielhistorie](../README.md#daten-und-datenschutz) ist unabhängig davon.

**Fahrtzeiten lokal speichern** ist anfangs aus. Für eine Vergleichsfahrt aktivierst du die Option und wählst vor jeder Abfahrt die Verkehrslage. Verwende für einige Fahrten derselben Standardroute ausgeschaltete Ampelhinweise. Ändere die Einstellung während der Fahrt nicht. Ab drei vergleichbaren Fahrten ohne Hinweise zeigt der Rückblick für eine Fahrt mit Hinweisen den Median und eine typische Spanne. Ein Unterschied beweist keine Zeitersparnis durch die App.

Für diesen Vergleich zählen dieselbe aus der Route abgeleitete Streckenkennung, Werktag von Montag bis Freitag oder Wochenende, dasselbe lokale Zweistundenfenster und dieselbe gewählte Verkehrslage. Die Kennung entsteht aus gerundeten Kartenpunkten. Auch kleine Änderungen am Routenverlauf können eine Zuordnung verhindern. Sie ist kein Anonymitätsschutz.

Lokal gespeichert werden höchstens 240 Zusammenfassungen mit Kennung, Kalendertag, Zeitfenster, Verkehrslage, Dauer, OSRM-Schätzung und Einstellung der Ampelhinweise. Werte über 180 Tage werden beim Laden und bei neuen Einträgen verworfen. Es werden keine Ortsnamen oder GPS-Spuren in diese Liste geschrieben. Ausschalten pausiert die Erfassung. **Vergleichsfahrten löschen** entfernt die Zusammenfassungen.

[Tests für die Auswertung](../test/reports_test.dart) verwenden simulierte Fahrten. Sie messen keine Genauigkeit im Straßenverkehr.
