# Fahrtrückblick

Öffne **Fahrt & Daten** über das Reglersymbol in der Suchleiste oder bei laufender Standardroute über **⋮**. Wähle in der Gruppe **Auswertung** den **Fahrtrückblick**. Hier kannst du vor der Abfahrt eine Vergleichszeit eintragen und nach der Fahrt die Schätzungen prüfen. Der Rückblick entsteht bei der Fahrt mit echter GPS-Position, auch ohne Ziel. Das Hamburg-Beispiel bleibt außen vor.

## Eine Fahrt abschließen

PrioCar beginnt die Zeitmessung ab 4 km/h. Wartezeiten unterwegs gehören zur Fahrzeit. Auf einer Standardroute müssen für die automatische Ankunft noch höchstens 15 m Strecke verbleiben. Der Standort muss bei höchstens 12 m gemeldeter Ungenauigkeit innerhalb von 20 m um das Routenende liegen. Die App wartet auf sechs Sekunden unter 2 km/h ohne erkannte Haltelinie in den nächsten 30 m. Sie wertet dann den Beginn des Halts als Ankunft. Die integrierte Google-Navigation kann die Ankunft selbst melden.

Bei freier Fahrt oder nach Übergabe an eine externe App im Stand **Rückblick abschließen** wählen. **Ankunft bestätigen** gilt für dieselbe Strecke ohne Umweg und Zwischenstopp. Bei Unsicherheit **Ohne Zeitvergleich** wählen. Der Rückblick beendet weder die Navigation noch die Standortanzeige. Die Taste **Pause** der Medienkarte beendet keine Fahrt.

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

Die erste OSRM-Zeit und eine verfügbare Google-Zeit bleiben von der laufenden Ankunftsschätzung getrennt. Externes Google Maps liefert über den Ziel-Link keine Dauer zurück. Du kannst im Stand die ursprüngliche Dauer in Minuten für eine Fahrt eintragen. Bei einer geänderten Route, einem erkannten längeren Zwischenstopp, einer größeren Messlücke oder unbestätigter Ankunft entfällt der Vergleich. Nicht jeder Zwischenstopp ist erkennbar.

Nur der aktuelle und der letzte Rückblick bleiben im Arbeitsspeicher. **Rückblick verwerfen** löscht die letzte Auswertung. Die Google-Zeit wird nie dauerhaft gespeichert. Die [Zielhistorie](../README.md#daten-und-datenschutz) ist unabhängig davon.

Unter **Eigene Vergleichsfahrten** ist **Fahrtzeiten lokal speichern** anfangs aus. Wenn du es einschaltest, wähle vor jeder Fahrt unter **Verkehr bei Abfahrt** eine Stufe. Ohne Auswahl wird die Fahrt nicht gespeichert. Schalte für einige Fahrten derselben Standardroute **Live-Ampeln** unter **Fahrt & Daten** aus. Ändere die Einstellung während der Fahrt nicht. Ab drei vergleichbaren Fahrten ohne Hinweise zeigt der Rückblick für eine Fahrt mit Hinweisen den Median und eine typische Spanne. Ein Unterschied beweist keine Zeitersparnis durch die App.

Für diesen Vergleich zählen dieselbe aus der Route abgeleitete Streckenkennung, Werktag von Montag bis Freitag oder Wochenende, dasselbe lokale Zweistundenfenster und dieselbe gewählte Verkehrslage. Die Kennung entsteht aus gerundeten Kartenpunkten. Auch kleine Änderungen am Routenverlauf können eine Zuordnung verhindern. Sie ist kein Anonymitätsschutz.

Lokal gespeichert werden höchstens 240 Zusammenfassungen mit Kennung, Kalendertag, Zeitfenster, Verkehrslage, Dauer, OSRM-Schätzung und Einstellung der Ampelhinweise. Werte über 180 Tage werden beim Laden und bei neuen Einträgen verworfen. Es werden keine Ortsnamen oder GPS-Spuren in diese Liste geschrieben. Ausschalten pausiert die Erfassung. **Vergleichsfahrten löschen** entfernt die Zusammenfassungen.

## Google-Fahrzeit mit Verkehr

Für einen Vergleich ohne Schlüssel wähle im Abschnitt **Vor der Abfahrt** die Taste **Google-Fahrzeit eintragen**. Gib die Dauer in Minuten ein und tippe auf **Übernehmen**. Die externe Google-Maps-App gibt beim Öffnen eines Ziels keine Fahrzeit an PrioCar zurück. Bei der [integrierten Google-Navigation](navigation.md) übernimmt PrioCar die erste verfügbare Dauer beim Start aus dem [Navigation SDK](https://developers.google.com/maps/documentation/navigation/android-sdk/reference/com/google/android/libraries/navigation/Navigator). Ein späterer Routenwechsel macht den Vergleich ungültig.

Auf einer Standardroute kannst du stattdessen eine einzelne Fahrzeit mit Verkehr von Google abrufen.

1. Starte im Stand auf der Standardkarte eine Route und bleibe am Start. Öffne **⋮ → Fahrt & Daten → Fahrtrückblick**. **Routes API einrichten** erscheint bei genauer aktueller Position vor dem Losfahren, solange noch keine Vergleichszeit vorliegt.
2. Richte in Google Cloud einen separaten Schlüssel für die Routes API ein. Prüfe [Kosten und Kontingente](https://developers.google.com/maps/documentation/routes/usage-and-billing) und die [Beschränkungen für die Android-App](https://developers.google.com/maps/api-security-best-practices#secure-direct-mobile). Paketname und SHA-1 der installierten App stehen im Dialog. Prüfe, dass andere Apps abgewiesen werden. Verwende keinen Serverschlüssel. Der Schlüssel für die integrierte Navigation bleibt getrennt.
3. Füge den Schlüssel ein und wähle **Lokal speichern**. Er wird verschlüsselt auf dem Gerät abgelegt. Damit wird noch keine Fahrzeit angefordert.
4. Wähle **Google-Fahrzeit mit Verkehr → Einmal abrufen**. Google erhält den genauen Start und das Ziel. Die Anfrage kann Kosten verursachen. Die App fordert nur Dauer und Entfernung an. Sie wiederholt den Abruf weder während der Fahrt noch bei einem Fehler automatisch.
5. Mit **Routes-Schlüssel löschen** entfernst du den Schlüssel vom Gerät. In Google Cloud bleibt er gültig, bis du ihn dort sperrst.

Google kann einen anderen Weg wählen. Die [App](../lib/drive/routes_comparison.dart) verwirft bei stark abweichender Entfernung, veraltetem Standort oder verspäteter Antwort den Vergleich. Auch bei ähnlicher Länge können sich die Wege unterscheiden. Ein manueller Vergleich bleibt möglich, wenn kein Wert übernommen wurde.

## Lernen an Kreuzungen

<img src="screens/junction-learning.png" width="32%" alt="Lokales Lernen ist vor der ersten Aktivierung ausgeschaltet">

Unter **Fahrt & Daten** in der Gruppe **Auswertung** öffnet **Lernen auf diesem Gerät** die Seite **Lokales Lernen**. Der Schalter ist anfangs aus und unabhängig von den Vergleichsfahrten. **Wie lernt PrioCar?** erklärt die Prüfung einer Korrektur. Die Auswertung verwendet nur echte Fahrten mit einer eindeutig zugeordneten Zufahrt und frischen Live-Daten. Eine unveränderte Meldung oder das Anfahren des Autos belegt keinen Signalwechsel.

Für dieselbe Kreuzung und Signalgruppe zählt eine Schaltung auch bei mehrfachen Anzeigeaktualisierungen und mehreren Datenströmen nur einmal je Vorlauf. Fürs Lernen wird höchstens eine bestätigte Stichprobe je Richtung, Wechselart, Vorlauf, Zeitfenster und Kalendertag übernommen. Morgen und Abend, Abbieger und Wochentagsgruppen bleiben getrennt. Die Anzeige fasst die Tageswerte je Kreuzung zusammen.

1. Nach vier passenden Tagen ermittelt PrioCar aus den vorangegangenen Fehlern einen gewichteten Median. Nach 30 Tagen halbiert sich das Gewicht eines Werts. Die Korrektur startet abgeschwächt und bleibt auf sechs Sekunden begrenzt.
2. Der Vorschlag läuft zunächst nur zum Vergleich mit. Frühestens nach vier weiteren bestätigten Tagen kommt eine Korrektur infrage. Die mittlere absolute Abweichung muss für dieselben neuen Prognosen um mehr als eine Viertelsekunde sinken. Zu früh erwartetes Grün und zu spät erwartetes Gelb dürfen jeweils nicht häufiger werden.
3. Die Korrektur kann Grün nur später und Gelb nur früher ansetzen. Bei großer Streuung, einer Verschlechterung oder einem erkennbaren Wechsel des Schaltplans hat die Live-Schätzung Vorrang. Beim Ausfall der Live-Meldung gibt es keine persönliche Ersatzprognose. Die Ampel vor Ort entscheidet.

Für die Haltestatistik muss die Zuordnung spätestens 35 m vor der Linie beginnen und bis auf 12 m reichen. Ein Halt zählt ab zwei Sekunden unter 2 km/h bis zur Weiterfahrt mit mindestens 4 km/h. Der Abstand zwischen Grün und Anfahren wird gesondert berechnet. Ab vier vollständigen Tageswerten stehen der Anteil mit Halt und die mittlere Wartezeit einschließlich Fahrten ohne Halt zur Verfügung. Weder der Grund für einen Stopp noch die Länge einer möglichen Schlange ist damit bekannt.

Die lokale Speicherung enthält Kennungen für Kreuzung, Signalgruppe und Fahrtrichtung, Kalendertag und Zweistundenfenster, Vorlaufgruppe, Zeitfehler, Vergleichskorrektur, Umlaufdauer und Haltewerte. Aus Kreuzungskennungen lassen sich Orte ableiten. Es werden keine Adressen, exakten Tageszeiten oder GPS-Spuren in die Lerndaten geschrieben. Die App schließt ihre Daten von Android-Backups aus. Beim Laden und bei neuen Beobachtungen verwirft PrioCar Werte, die älter als 90 Tage sind. Es bleiben höchstens 18 Tageswerte pro Kategorie und insgesamt höchstens 1.800 Stichproben.

## Daten löschen

* **Fahrt & Daten → Fahrtrückblick → Rückblick verwerfen** entfernt den letzten Bericht aus dem Arbeitsspeicher.
* **Fahrt & Daten → Fahrtrückblick → Vergleichsfahrten löschen → Löschen** entfernt alle gespeicherten Fahrtzeiten.
* **Fahrt & Daten → Lernen auf diesem Gerät** öffnen. Bei einem Eintrag **Kreuzung vergessen → Löschen** wählen oder über **Alle Lerndaten löschen → Löschen** sämtliche Stichproben und die daraus berechneten Korrekturen entfernen.

Die Schalter zum Erfassen bleiben beim Löschen unverändert. Zum dauerhaften Beenden auch den jeweiligen Schalter ausschalten. Ausschalten allein lässt gespeicherte Werte bestehen. Gespeicherte Ziele bleiben von beidem unberührt.

[Tests für die Auswertung](../test/reports_test.dart) und [Tests für die Korrekturen](../test/report_learning_test.dart) verwenden simulierte Fahrten. Sie messen keine Genauigkeit im Straßenverkehr.
