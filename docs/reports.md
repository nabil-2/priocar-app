# Fahrtrückblick

Öffne **Fahrt & Daten** über das Reglersymbol in der Suchleiste oder bei laufender Standardroute über **⋮**. Wähle in der Gruppe **Auswertung** den **Fahrtrückblick**. Hier kannst du vor der Abfahrt eine Vergleichszeit eintragen und nach der Fahrt die Schätzungen prüfen. Der Rückblick entsteht bei der Fahrt mit echter GPS-Position, auch ohne Ziel. Das Hamburg-Beispiel bleibt außen vor.

## Eine Fahrt abschließen

PrioCar beginnt die Zeitmessung ab 4 km/h. Wartezeiten unterwegs gehören zur Fahrzeit. Auf einer Standardroute müssen für die automatische Ankunft noch höchstens 15 m Strecke verbleiben. Der Standort muss bei höchstens 12 m gemeldeter Ungenauigkeit innerhalb von 20 m um das Routenende liegen. Die App wartet auf sechs Sekunden unter 2 km/h ohne erkannte Haltelinie in den nächsten 30 m. Sie wertet dann den Beginn des Halts als Ankunft. Die integrierte Google-Navigation kann die Ankunft selbst melden.

Bei freier Fahrt oder nach Übergabe an eine externe App am Ziel **Rückblick abschließen** wählen. **Ankunft bestätigen** gilt für dieselbe Strecke ohne Umweg und Zwischenstopp. Bei Unsicherheit **Ohne Zeitvergleich** wählen. Der Rückblick beendet weder die Navigation noch die Standortanzeige. Die Taste **Pause** der Medienkarte beendet keine Fahrt.

Nach 15 Minuten ohne verwertbare Position endet eine freie Messung beim nächsten Aufruf oder bei einer neuen Fahrt mit der letzten bekannten Messzeit. Sie erhält keine bestätigte Ankunft. So bleibt die Eingabe für die nächste Fahrt frei.

<img src="screens/report-finished.png" width="32%" alt="Abgeschlossene Fahrt ohne bestätigte Ankunft und ohne Zeitvergleich">

Beide Bilder in dieser Anleitung zeigen PrioCar 2.8.0 vom 22. Dezember 2026. Die simulierte freie Fahrt im Android-16-Emulator dauerte 37 Sekunden und endete ohne Zeitvergleich. Es lag kein bestätigter Signalwechsel vor.

## Ampeln auswerten

Unter **Letzte Fahrt** stehen die gemessene Fahrzeit und die **Ampelprognosen**. Wenn Messwerte vorliegen, öffne **Prognosen im Detail** für die einzelnen Wechsel und fehlende Bestätigungen.

Die Auswertung vergleicht den erwarteten Zeitpunkt mit dem später gemeldeten Schaltzeitpunkt. Für die nächste Grünphase zählt der Grünbeginn. Bei Grün bewertet die App den Gelbbeginn und den Countdown bis Rot getrennt. Bei gleichzeitiger Anzeige desselben Wechsels auf Handy und Auto hat die Zeitprognose am Handy Vorrang.

* Je Wechsel und Vorlauf von höchstens 10 s, über 10 bis 30 s und über 30 s zählt höchstens eine Schätzung. Die Zahl der Schätzungen kann deshalb größer sein als die Zahl der Kreuzungen.
* **auf 4 s genau** schließt vier Sekunden Abweichung ein. **Ø Abweichung** ist der Mittelwert der Fehlerbeträge. Ein reines Grünfenster ohne vorhergesagten Wechselzeitpunkt zählt nicht als Punktprognose.
* **Ohne Prognose** bedeutet, dass ein Wechsel bestätigt wurde, aber keine Zeitprognose vorlag. **Ohne spätere Bestätigung** bedeutet, dass der tatsächliche Wechsel offenblieb. Nach dem Wechsel der Zufahrt kann PrioCar bei weiter aktiver Fahrt noch bis zu drei Mal innerhalb von 35 Sekunden den bisherigen Hamburger Datenstrom abrufen. Eine unterbrochene Schaltfolge bleibt offen.
* Die Ankunft bei gleichbleibendem Tempo ist ein Rechenbeispiel. Die App prüft, ob die erwartete Ankunft ab Grünbeginn und vor Gelbbeginn lag. Sie misst damit keine tatsächliche Überfahrt.

## Zeitvergleiche und Datenschutz

Die erste Fahrzeitschätzung der Standardroute und eine verfügbare Google-Zeit bleiben von der laufenden Ankunftsschätzung getrennt. Externes Google Maps liefert über den Ziel-Link keine Dauer zurück. Die ursprüngliche Dauer kannst du vor der Abfahrt in Minuten eintragen. Sobald die Messung läuft, bleiben Vergleichszeit und Verkehrslage für diese Fahrt fest. Bei einer geänderten Route, einem erkannten längeren Zwischenstopp, einer größeren Messlücke oder unbestätigter Ankunft entfällt der Vergleich. Nicht jeder Zwischenstopp ist erkennbar.

Nur der aktuelle und der letzte Rückblick bleiben im Arbeitsspeicher. **Rückblick verwerfen** löscht die letzte Auswertung. Die Google-Zeit wird nie dauerhaft gespeichert. Die [Zielhistorie](../README.md#daten-und-datenschutz) ist unabhängig davon.

Unter **Eigene Vergleichsfahrten** ist **Fahrtzeiten lokal speichern** anfangs aus. Wenn du es einschaltest, wähle vor jeder Fahrt unter **Verkehr bei Abfahrt** eine Stufe. Ohne Auswahl wird die Fahrt nicht gespeichert. Schalte für einige Fahrten derselben Standardroute **Live-Ampeln** unter **Fahrt & Daten** aus. Ändere die Einstellung während der Fahrt nicht. Ab drei vergleichbaren Fahrten ohne Hinweise zeigt der Rückblick für eine Fahrt mit Hinweisen den Median und eine typische Spanne. Ein Unterschied beweist keine Zeitersparnis durch die App.

Für diesen Vergleich zählen dieselbe aus der Route abgeleitete Streckenkennung, Werktag von Montag bis Freitag oder Wochenende, dasselbe lokale Zweistundenfenster und dieselbe gewählte Verkehrslage. Die Kennung entsteht aus gerundeten Kartenpunkten. Auch kleine Änderungen am Routenverlauf können eine Zuordnung verhindern. Sie ist kein Anonymitätsschutz.

Lokal gespeichert werden höchstens 240 Zusammenfassungen mit Kennung, Kalendertag, Zeitfenster, Verkehrslage, Dauer, anfänglicher Fahrzeitschätzung und Einstellung der Ampelhinweise. Werte über 180 Tage werden beim Laden und bei neuen Einträgen verworfen. Es werden keine Ortsnamen oder GPS-Spuren in diese Liste geschrieben. Ausschalten pausiert die Erfassung. **Vergleichsfahrten löschen** entfernt die Zusammenfassungen.

## Google-Fahrzeit mit Verkehr

Für einen Vergleich ohne Schlüssel wähle im Abschnitt **Vor der Abfahrt** die Taste **Google-Fahrzeit eintragen**. Gib die Dauer in Minuten ein und tippe auf **Übernehmen**. Die externe Google-Maps-App gibt beim Öffnen eines Ziels keine Fahrzeit an PrioCar zurück. Bei der [integrierten Google-Navigation](navigation.md) übernimmt PrioCar die erste verfügbare Dauer beim Start aus dem [Navigation SDK](https://developers.google.com/maps/documentation/navigation/android-sdk/reference/com/google/android/libraries/navigation/Navigator). Ein späterer Routenwechsel macht den Vergleich ungültig.

Bei einer Standardroute ohne Zwischenstopp kannst du eine einzelne Fahrzeit mit Verkehr von Google abrufen. Google erhält nur Start und Ziel. Bei mehreren Etappen oder einem geplanten Tank- oder Ladestopp kannst du die Vergleichszeit für die gesamte Fahrt von Hand eingeben.

1. Starte eine Standardroute direkt zum Ziel. Öffne vor der Abfahrt **⋮ → Fahrt & Daten → Fahrtrückblick**. **Routes API einrichten** erscheint, solange die erste Vergleichszeit noch fehlt. Die aktuelle GPS-Position muss höchstens 50 m vom Routenstart entfernt sein und die gemeldete Ungenauigkeit darf höchstens 12 m betragen.
2. Richte in Google Cloud einen separaten Schlüssel für die Routes API ein. Prüfe [Kosten und Kontingente](https://developers.google.com/maps/documentation/routes/usage-and-billing) und die [Beschränkungen für die Android-App](https://developers.google.com/maps/api-security-best-practices#secure-direct-mobile). Paketname und SHA-1 der installierten App stehen im Dialog. Prüfe, dass andere Apps abgewiesen werden. Verwende keinen Serverschlüssel. Der Schlüssel für die integrierte Navigation bleibt getrennt.
3. Füge den Schlüssel ein und wähle **Lokal speichern**. Er wird verschlüsselt auf dem Gerät abgelegt. Damit wird noch keine Fahrzeit angefordert.
4. Wähle **Google-Fahrzeit mit Verkehr → Einmal abrufen**. Google erhält den genauen Start und das Ziel. Die Anfrage kann Kosten verursachen. Die App fordert nur Dauer und Entfernung an. Sie wiederholt den Abruf weder während der Fahrt noch bei einem Fehler automatisch.
5. Mit **Routes-Schlüssel löschen** entfernst du den Schlüssel vom Gerät. In Google Cloud bleibt er gültig, bis du ihn dort sperrst.

Google kann einen anderen Weg wählen. Die [App](../lib/drive/routes_comparison.dart) verwirft den Vergleich bei stark abweichender Streckenlänge, veraltetem Standort oder nach der Abfahrt. Das gilt auch bei mehr als 15 m Abstand zur angefragten Startposition oder mehr als zwölf Sekunden Wartezeit. Auch bei ähnlicher Länge können sich die Wege unterscheiden. Ein manueller Vergleich bleibt möglich, wenn kein Wert übernommen wurde.

## Lernen an Kreuzungen

<img src="screens/learning-start.png" width="32%" alt="Lokales Lernen vor der ersten Fahrt"> <img src="screens/phone-learning.png" width="32%" alt="Vier Halte mit durchschnittlich 20 m Abstand und 5,8 Sekunden bis zum Anfahren">

PrioCar 2.23.0 im Android-16-Emulator. Die Werte am Kleinen Burstah sind eine simulierte Beispielsicherung. Deine Liste startet leer. Das [Hamburger Startmodell](hamburg-study.md) ist bereits in der App enthalten.

**Ab 2.21.0 bleiben Lerndaten auf diesem Gerät, bis du sie löschst.** Beim Update übernimmt PrioCar die noch vorhandenen Werte und die Einstellung einmalig in eine lokale [SQLite-Datenbank](../android/app/src/main/kotlin/de/nabil/priocar/LearningStore.kt). Die automatische Übernahme kann bereits gelöschte Werte nicht wiederherstellen.

Unter **Fahrt & Daten** in der Gruppe **Auswertung** öffnet **Lernen auf diesem Gerät** die Seite **Lokales Lernen**. Bei der ersten Einrichtung ab 2.22.1 ist der Schalter eingeschaltet. Ein Update behält deine bisherige Auswahl bei. Die Speicherung von Vergleichsfahrten bleibt davon unabhängig und anfangs aus. **Wie lernt PrioCar?** erklärt die Prüfung einer Korrektur. Die Auswertung verwendet nur echte Fahrten mit einer eindeutig zugeordneten Zufahrt und frischen Live-Daten. Eine unveränderte Meldung oder das Anfahren des Autos belegt keinen Signalwechsel.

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

Die lokale Speicherung enthält Kennungen für Kreuzung, Signalgruppe und Fahrtrichtung, Kalendertag und Zweistundenfenster, Vorlaufgruppe, Zeitfehler, Vergleichskorrektur, Umlaufdauer, Haltewerte und gemessene Abstände zur Linie. Aus Kreuzungskennungen lassen sich Orte ableiten. Es werden keine Adressen, exakten Tageszeiten oder GPS-Spuren in die Lerndaten geschrieben. Die Datenbank ist von Android-Backups ausgenommen. Es gibt keine automatische Löschung nach Alter oder Anzahl. Das Abschalten pausiert die Erfassung und Nutzung. Die Frist von 180 Tagen betrifft nur die [Vergleichsfahrten](#zeitvergleiche-und-datenschutz).

## Lerndaten sichern und übertragen

Öffne **Fahrt & Daten → Lernen auf diesem Gerät → Sicherung & Import**. Wähle **Exportieren** und im Android-Dateidialog einen privaten Speicherort. Die Datei `PrioCar-Lerndaten-JJJJ-MM-TT.json` enthält die gespeicherten Tageswerte. Das mitgelieferte Modell, Einstellungen, Ziele, Routen und Vergleichsfahrten bleiben außen vor. Ältere Sicherungen bleiben lesbar. Verwende für Sicherungen mit Halteabständen mindestens Version 2.23.0. **Die Datei ist unverschlüsselt.** Aus Kreuzungen und Besuchstagen können sich Wege ableiten lassen. Bei einem Cloud-Speicher erhält der gewählte Dienst die Datei.

Auf dem Zielgerät wählst du **Importieren** und öffnest die Datei. PrioCar ergänzt fehlende Werte auch für frühere Tage. Bei Überschneidungen behält es den zuerst gespeicherten Messwert. Die Einstellung für lokales Lernen bleibt erhalten. Der [Import](../lib/drive/learning_backup.dart) prüft die gesamte Datei, bevor er Werte übernimmt. Für Export und Import gilt eine Grenze von 16 MiB.

## Daten löschen

* **Fahrt & Daten → Fahrtrückblick → Rückblick verwerfen** entfernt den letzten Bericht aus dem Arbeitsspeicher.
* **Fahrt & Daten → Fahrtrückblick → Vergleichsfahrten löschen → Löschen** entfernt alle gespeicherten Fahrtzeiten.
* **Fahrt & Daten → Lernen auf diesem Gerät** öffnen. Bei einem Eintrag **Kreuzung vergessen → Löschen** wählen oder über **Alle Lerndaten löschen → Löschen** sämtliche Stichproben und die daraus berechneten Korrekturen entfernen.

Die Schalter zum Erfassen bleiben beim Löschen unverändert. Zum dauerhaften Beenden auch den jeweiligen Schalter ausschalten. Ausschalten allein lässt gespeicherte Werte bestehen. Gespeicherte Ziele bleiben von beidem unberührt. Exportierte Dateien musst du am gewählten Speicherort gesondert löschen.

[Tests für die Auswertung](../test/reports_test.dart) und [Tests für die Korrekturen](../test/report_learning_test.dart) verwenden simulierte Fahrten. Sie messen keine Genauigkeit im Straßenverkehr.
