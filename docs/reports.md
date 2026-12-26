# Fahrtrückblick

Öffne **Fahrt & Daten → Auswertung → Fahrtrückblick**. Die neueste Fahrt steht oben. Beim Scrollen lädt PrioCar weitere Fahrten. Tippe auf einen Eintrag, um die Statistik zu sehen. Mit dem Stift kannst du der Fahrt einen eigenen Namen geben. Die Beispiele in der folgenden Reihe zeigen PrioCar 2.34.0 am 26. Dezember 2026 im Android-16-Emulator mit **simulierten Fahrten**.

<img src="screens/trips.png" width="32%" alt="Fahrtrückblick mit gespeicherten Beispielfahrten"> <img src="screens/trip-detail.png" width="32%" alt="Zeit, Entfernung und Geschwindigkeit einer Beispielfahrt"> <img src="screens/trip-comparison.png" width="32%" alt="Persönlicher Zeitvergleich und Angaben zur Messqualität">

## Eine Fahrt abschließen

PrioCar beginnt die Zeitmessung ab 4 km/h. Wartezeiten unterwegs gehören zur Fahrzeit. Auf einer Standardroute müssen für die automatische Ankunft noch höchstens 15 m Strecke verbleiben. Der Standort muss bei höchstens 12 m gemeldeter Ungenauigkeit innerhalb von 20 m um das Routenende liegen. Die App wartet auf sechs Sekunden unter 2 km/h ohne erkannte Haltelinie in den nächsten 30 m. Sie wertet dann den Beginn des Halts als Ankunft.

Der Rückblick funktioniert mit und ohne Ziel, ohne Verkehrseingabe, ohne API-Schlüssel und unabhängig von früheren Fahrten. Eine echte Bewegung mit GPS ist nötig. Das Hamburg-Beispiel und eine bloße Routenplanung erzeugen keinen Eintrag.

Bei freier Fahrt oder nach Übergabe an eine externe App kannst du am Ziel **Rückblick abschließen** wählen. Mit **Ankunft bestätigen** meldest du, dass du das Ziel auf der geplanten Strecke erreicht hast. Wähle im Zweifel **Hier beenden**. Du bekommst in beiden Fällen eine Auswertung. Die Navigation und die Standortanzeige laufen weiter. Die Taste **Pause** der Medienkarte beendet keine Fahrt.

Bei freier Fahrt endet die Messung nach 15 Minuten Stillstand außerhalb einer erkannten Ampel am Beginn der Pause. Bleibt die Position mindestens 15 Minuten aus, endet sie beim nächsten Aufruf oder beim Beginn einer neuen Fahrt mit der letzten bekannten Messzeit. Bei eingeschalteter Speicherung sichert die App regelmäßig einen Zwischenstand. Wird sie unerwartet beendet, kann der Verlauf deshalb auch eine unterbrochene Fahrt bis zur letzten Sicherung enthalten.

## Schon die erste Fahrt ansehen

Die Fahrtdetails zeigen, was sich tatsächlich bestimmen lässt. Dazu gehören Abfahrt, Ende, Dauer, geschätzte Entfernung, Zeit in Bewegung und im Stand, Anzahl und Dauer der Halte, Durchschnitts- und Höchstgeschwindigkeit, Tempoverteilung, Verkehr und Messqualität. Die App schätzt die Entfernung aus den gemessenen Geschwindigkeiten. Messlücken über zehn Sekunden zählen zur verstrichenen Zeit. Sie zählen weder als Stillstand noch als gefahrene Strecke. Bei kurzen oder unvollständigen Messungen fehlen deshalb unter Umständen einzelne Werte.

## Ampeln auswerten

Öffne eine Fahrt, um die verfügbaren **Ampelprognosen** zu sehen. Die Statistik bleibt mit der Fahrt erhalten. Für die letzte Fahrt kann **Prognosen im Detail** zusätzlich einzelne Beobachtungen zeigen, solange sie noch im Arbeitsspeicher sind.

Die Auswertung vergleicht den erwarteten Zeitpunkt mit dem später gemeldeten Schaltzeitpunkt. Für die nächste Grünphase zählt der Grünbeginn. Bei Grün bewertet die App den Gelbbeginn und den Countdown bis Rot getrennt. Bei gleichzeitiger Anzeige desselben Wechsels auf Handy und Auto hat die Zeitprognose am Handy Vorrang.

* Je Wechsel und Vorlauf von höchstens 10 s, über 10 bis 30 s und über 30 s zählt höchstens eine Schätzung. Die Zahl der Schätzungen kann deshalb größer sein als die Zahl der Kreuzungen.
* **auf 4 s genau** schließt vier Sekunden Abweichung ein. **Mittlere Abweichung** ist der Mittelwert der Fehlerbeträge. Ein reines Grünfenster ohne vorhergesagten Wechselzeitpunkt zählt nicht als Punktprognose.
* **Ohne Prognose** bedeutet, dass ein Wechsel bestätigt wurde, aber keine Zeitprognose vorlag. **Ohne spätere Bestätigung** bedeutet, dass der tatsächliche Wechsel offenblieb. Nach dem Wechsel der Zufahrt kann PrioCar bei weiter aktiver Fahrt noch bis zu drei Mal innerhalb von 35 Sekunden den bisherigen Hamburger Datenstrom abrufen. Eine unterbrochene Schaltfolge bleibt offen.
* Die Ankunft bei gleichbleibendem Tempo ist ein Rechenbeispiel. Die App prüft, ob die erwartete Ankunft ab Grünbeginn und vor Gelbbeginn lag. Sie misst damit keine tatsächliche Überfahrt.

## Zeitvergleiche und Datenschutz

Bei einer Zielankunft auf der geplanten Route kannst du schon die erste gemessene Zeit der anfänglichen Schätzung gegenüberstellen. Nach einem Umweg, einem erkannten längeren Zwischenstopp, einer größeren Messlücke oder ohne bestätigte Ankunft kann dieser Vergleich entfallen. Die übrigen Messwerte bleiben sichtbar.

Eine passende frühere Fahrt auf derselben Strecke reicht für einen ersten persönlichen Vergleich. PrioCar bevorzugt Fahrten in derselben Zweistundengruppe an einem ähnlichen Tag (Montag bis Freitag oder Wochenende) und mit ähnlichem Verkehr. Wenn möglich vergleicht es mit Fahrten ohne Hinweise. Ein Wechsel der Hinweise unterwegs schließt die Fahrt als Vergleichswert aus. Wenige oder abweichende Vergleichsfahrten sind als unsicher gekennzeichnet. Die Differenz zum mittleren Wert beweist keine Zeitersparnis durch die Hinweise. Die [Vorhersage vor der Fahrt](route-options.md#ankunftszeit-am-ziel) verwendet persönliche Zeiten weiterhin erst ab fünf passenden Fahrten.

**Fahrzeiten lokal speichern** ist standardmäßig eingeschaltet. Eine vorhandene Einstellung bleibt beim Update erhalten. Früher gespeicherte Vergleichsfahrten erscheinen mit den noch verfügbaren Werten und einem Zeitfenster. Bereits gelöschte oder nie gespeicherte Daten lassen sich nicht nachtragen.

PrioCar begrenzt weder das Alter noch die Anzahl der Fahrten. Voraussetzung ist freier Speicher auf dem Gerät. Die lokale Datenbank ist von Android-Backups ausgenommen. Sie enthält Datum, Zeit, eine abgeleitete Streckenkennung, Fahrtdauer, Messwerte, statistische Auswertungen und selbst vergebene Namen. Daraus können sich Gewohnheiten ableiten lassen. Die App schreibt keine GPS-Spur, Zieladressen oder Google-Fahrzeiten in den Verlauf. Wenn du die Speicherung ausschaltest, bleiben ältere Einträge erhalten. Neue Berichte bleiben dann nur für die aktuelle und die letzte Fahrt im Arbeitsspeicher.

## Verkehr bei Abfahrt

<img src="screens/trip-departure.png" width="32%" alt="Freiwillige Angaben mit Start und Ziel der ausgewählten Beispielroute">

Die Angaben gehören zur gerade gestarteten Route. Im Stand siehst du **Fahrtrückblick · optionale Angaben** oder öffnest **⋮ → Angaben bei Abfahrt**. Prüfe Start und Ziel. Bei Bedarf kannst du den Verkehr selbst einschätzen. Sobald du losfährst, ist die Eingabe geschlossen.

PrioCar verwendet automatisch die zur Route passenden Verkehrsdaten und wertet langsame Abschnitte, Stau und die Abweichung von der Referenzzeit aus. Dafür löst der Rückblick keine zusätzliche Online-Anfrage aus. Fehlen Daten, kann bei guter Messabdeckung die tatsächliche Dauer im Vergleich zum Plan einen groben Hinweis geben. Ampeln und andere Halte können den Unterschied ebenfalls erklären. Deshalb zeigt die App die Herkunft der Einschätzung an und lässt die Verkehrslage bei unzureichenden Daten offen. Ein erst aus der Dauer abgeleiteter Hinweis beeinflusst die Auswahl ähnlicher Vergleichsfahrten nicht.

## Google-Fahrzeit mit Verkehr

Bei den freiwilligen Angaben zur gestarteten Route kannst du im Stand **Google-Fahrzeit eintragen** wählen, die Dauer in Minuten eingeben und auf **Übernehmen** tippen. Google Maps gibt über den Ziel-Link keine Dauer zurück. Die Vergleichszeit steht nur für die letzte Fahrt zur Verfügung, solange die App läuft.

Mit aktivierter [Routes API](navigation.md#verkehr-und-routes-api-einrichten) kann PrioCar für eine direkte Fahrt eine zum gewählten Streckenverlauf passende Google-Schätzung beim Start übernehmen. Die Zeit im Rückblick bleibt von den späteren Verkehrsaktualisierungen getrennt. Ein Routenwechsel macht den Vergleich ungültig.

### Bisheriger Einzelabruf

Ein vor dem Update gespeicherter Schlüssel für den Einzelabruf (lokal v1) erlaubt weiterhin nur den ausdrücklich bestätigten Vergleich. Für automatische Anfragen musst du **Routes API einrichten** öffnen und die neue Verwendung bestätigen. Die Einrichtung findest du auch ohne aktive Route unter **Fahrt & Daten → Verkehr & Routes API**. Mit **Aktivieren** ersetzt du den bisherigen Schlüssel.

1. Starte eine direkte Route ohne Zwischen-, Tank- oder Ladestopp. Öffne im Stand **⋮ → Angaben bei Abfahrt**. Für den Einzelabruf muss die erste Vergleichszeit noch fehlen und die GPS-Position zum Start passen.
2. Wähle **Google-Fahrzeit mit Verkehr → Einmal abrufen**. Google erhält den genauen Start und das Ziel. Das kann [Kosten](https://developers.google.com/maps/documentation/routes/usage-and-billing) verursachen. Die App fragt nur Dauer und Entfernung ab.
3. Über **Fahrt & Daten → Verkehr & Routes API → Routes-Schlüssel löschen** entfernst du den alten Schlüssel auch ohne Standortfreigabe vom Gerät. In Google Cloud bleibt er gültig, bis du ihn dort sperrst.

Google kann für den Einzelabruf einen anderen Weg wählen. Die [App](../lib/drive/routes_comparison.dart) verwirft diesen Vergleich bei stark abweichender Streckenlänge, veraltetem Standort oder nach der Abfahrt. Das gilt auch bei mehr als 15 m Abstand zur angefragten Startposition oder mehr als zwölf Sekunden Wartezeit. Auch bei ähnlicher Länge können sich die Wege unterscheiden. Der Einzelabruf ändert die Navigation nicht.

## Lernen an Kreuzungen

<img src="screens/learning-start.png" width="32%" alt="Lokales Lernen vor der ersten Fahrt"> <img src="screens/phone-learning.png" width="32%" alt="Vier Halte mit durchschnittlich 20 m Abstand und 5,8 Sekunden bis zum Anfahren">

PrioCar 2.23.0 im Android-16-Emulator. Die Werte am Kleinen Burstah sind eine simulierte Beispielsicherung. Deine Liste startet leer. Das [Hamburger Startmodell](hamburg-study.md) ist bereits in der App enthalten.

**Ab 2.21.0 bleiben Lerndaten auf diesem Gerät, bis du sie löschst.** Beim Update übernimmt PrioCar die noch vorhandenen Werte und die Einstellung einmalig in eine lokale [SQLite-Datenbank](../android/app/src/main/kotlin/de/nabil/priocar/LearningStore.kt). Die automatische Übernahme kann bereits gelöschte Werte nicht wiederherstellen.

Unter **Fahrt & Daten** in der Gruppe **Auswertung** öffnet **Lernen auf diesem Gerät** die Seite **Lokales Lernen**. Bei der ersten Einrichtung ab 2.22.1 ist der Schalter eingeschaltet. Ein Update behält deine bisherige Auswahl bei. Die Speicherung von Fahrten kannst du unabhängig davon schalten. **Wie lernt PrioCar?** erklärt die Prüfung einer Korrektur. Die Auswertung verwendet nur echte Fahrten mit einer eindeutig zugeordneten Zufahrt und frischen Live-Daten. Eine unveränderte Meldung oder das Anfahren des Autos belegt keinen Signalwechsel.

Für dieselbe Kreuzung und Signalgruppe zählt eine Schaltung auch bei mehrfachen Anzeigeaktualisierungen und mehreren Datenströmen nur einmal je Vorlauf. Fürs Lernen wird höchstens eine bestätigte Stichprobe je Richtung, Wechselart, Vorlauf, Zeitfenster und Kalendertag übernommen. Morgen und Abend, Abbieger und Wochentagsgruppen bleiben getrennt. Die Übersicht zählt alle gespeicherten Tageswerte je Kreuzung ohne Gewichtung.

Für die [Berechnung](../lib/drive/report_learning.dart) zählen je Gruppe die jüngsten 18 passenden Tageswerte des aktuellen Schaltplans oder alle passenden Werte, falls es weniger sind. Die neueste Beobachtung hat volles Gewicht. Ein 30 Tage älterer Wert zählt halb, ein 60 Tage älterer zu einem Viertel. Eine längere Pause allein ändert die Schätzung nicht. Das gilt auch für die Wahrscheinlichkeit eines Halts und die übliche Wartezeit.

### Wie PrioCar die Zeit korrigiert

1. Aus frischen Meldungen berechnet die App zuerst die normale Prognose. In Hamburg erkennt ein [trainiertes Modell](../lib/drive/timing_model.dart) wiederkehrende Abweichungen. Bei hinreichend deutlichem Muster kann es sofort eine oder drei Sekunden korrigieren.
2. Schon nach dem ersten passenden Tag macht die [persönliche Berechnung](../lib/drive/timing_learning.dart) einen abgeschwächten Vorschlag für spätere Vergleiche. Eine widersprechende Erfahrung kann die Startkorrektur unterdrücken. Nach drei sehr ähnlichen Tageswerten mit zwei erfolgreichen Proben kann die persönliche Schätzung eine bestehende Korrektur abschwächen.
3. Ohne Bestätigung durch das Startmodell sind weiterhin mindestens acht passende Tageswerte nötig. Mindestens vier spätere Wechsel müssen den vorab festgehaltenen Vorschlag geprüft haben. Mehr als die Hälfte müssen sich verbessern, im gewichteten Mittel um mehr als eine Viertelsekunde. Bei einer Verschlechterung am letzten Tag bleibt die eigene Korrektur aus. Die dargestellten Fehler vergleichen die ursprüngliche Prognose und den persönlichen Vorschlag, auch wenn dieser erst im Hintergrund geprüft wurde.
4. Eine Korrektur darf Grün nur später und Gelb nur früher ansetzen. Sie bleibt auf sechs Sekunden begrenzt. Die App addiert die Modelle nicht. Bei großer Streuung oder einem erkannten Planwechsel setzt sie die Anpassung aus. Ohne frische Schaltmeldung ersetzt das Modell keine echte Ampel.

### Wie weit vor der Linie hast du gehalten?

Die App muss die Zufahrt spätestens 35 m vor der Linie erkennen und die Weiterfahrt bei Grün bis auf 12 m verfolgen. Für einen Abstand braucht sie mindestens drei verschiedene zuverlässige GPS-Messungen über mindestens zwei Sekunden unter 2 km/h bei Rot. Die gemeldete Genauigkeit darf höchstens 10 m betragen. PrioCar nimmt den Median am ersten bestätigten Halt. Ein später eintreffendes Grün kann die schon beobachtete Weiterfahrt bestätigen. Bei mehrdeutiger Richtung, schlechten Messungen und im Hamburg-Beispiel entfällt der Eintrag.

Der Abstand ist keine gemessene Zahl wartender Autos. Hältst du bereits, hat dein aktueller Abstand Vorrang. Beim nächsten Anfahren an dieselbe Kreuzung in derselben Richtung und im gleichen Zeitfenster bekommt der erste persönliche Messwert höchstens ein Viertel Gewicht für die zusätzliche Wartezeit. Eine mögliche Warteschlange kann eine Ankunft im Grünfenster als unsicher markieren. Die gemessene Ampelfarbe und der Standort der Haltelinie bleiben unverändert.

Unter stabilen Bedingungen berücksichtigt die Standardnavigation schon beim ersten Halt die Zeit bis zur Weiterfahrt in der Ankunftszeit. Die App zieht die vom Routenplaner bereits angesetzte Zeit durch die Kreuzung ab. Der Zuschlag bleibt auf 60 Sekunden begrenzt. Ab vier vollständigen Tageswerten gibt es außerdem eine persönliche Haltwahrscheinlichkeit und eine mittlere Wartezeit einschließlich Fahrten ohne Halt.

Die lokale Speicherung enthält Kennungen für Kreuzung, Signalgruppe und Fahrtrichtung, Kalendertag und Zweistundenfenster, Vorlaufgruppe, Zeitfehler, Vergleichskorrektur, Umlaufdauer, Haltewerte und gemessene Abstände zur Linie. Aus Kreuzungskennungen lassen sich Orte ableiten. Es werden keine Adressen, exakten Tageszeiten oder GPS-Spuren in die Lerndaten geschrieben. Die Datenbank ist von Android-Backups ausgenommen. Es gibt keine automatische Löschung nach Alter oder Anzahl. Das Abschalten pausiert die Erfassung und Nutzung.

## Lerndaten sichern und übertragen

Öffne **Fahrt & Daten → Lernen auf diesem Gerät → Sicherung & Import**. Wähle **Exportieren** und im Android-Dateidialog einen privaten Speicherort. Die Datei `PrioCar-Lerndaten-JJJJ-MM-TT.json` enthält die gespeicherten Tageswerte. Das mitgelieferte Modell, Einstellungen, Ziele, Routen und Vergleichsfahrten bleiben außen vor. Ältere Sicherungen bleiben lesbar. Verwende für Sicherungen mit Halteabständen mindestens Version 2.23.0. **Die Datei ist unverschlüsselt.** Aus Kreuzungen und Besuchstagen können sich Wege ableiten lassen. Bei einem Cloud-Speicher erhält der gewählte Dienst die Datei.

Auf dem Zielgerät wählst du **Importieren** und öffnest die Datei. PrioCar ergänzt fehlende Werte auch für frühere Tage. Bei Überschneidungen behält es den zuerst gespeicherten Messwert. Die Einstellung für lokales Lernen bleibt erhalten. Der [Import](../lib/drive/learning_backup.dart) prüft die gesamte Datei, bevor er Werte übernimmt. Für Export und Import gilt eine Grenze von 16 MiB.

## Daten löschen

* Einzeln unter **Fahrt & Daten → Fahrtrückblick** die Fahrt öffnen und **Diese Fahrt löschen → Löschen** wählen.
* Den ganzen Verlauf unter **Fahrt & Daten → Fahrtrückblick → Speicherung & Löschen → Alle Fahrten löschen → Löschen** entfernen.
* **Fahrt & Daten → Lernen auf diesem Gerät** öffnen. Bei einem Eintrag **Kreuzung vergessen → Löschen** wählen oder über **Alle Lerndaten löschen → Löschen** sämtliche Stichproben und die daraus berechneten Korrekturen entfernen.

Die Schalter zum Erfassen bleiben beim Löschen unverändert. Zum dauerhaften Beenden auch den jeweiligen Schalter ausschalten. Ausschalten allein lässt gespeicherte Werte bestehen. Gespeicherte Ziele bleiben von beidem unberührt. Exportierte Dateien musst du am gewählten Speicherort gesondert löschen.

[Tests für die Auswertung](../test/reports_test.dart) und [Tests für die Korrekturen](../test/report_learning_test.dart) verwenden simulierte Fahrten. Sie messen keine Genauigkeit im Straßenverkehr.
