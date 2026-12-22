# PrioCar auf dem zweiten Bildschirm

<img src="screens/panel-red.png" width="38%" alt="Rote Ampel, 18 Sekunden bis Grün und höchstens 32 km/h, Kamera in 240 Metern Richtung Nordost"> <img src="screens/panel-green.png" width="38%" alt="Grüne Ampel, 14 Sekunden bis Rot und mindestens 23 km/h">

So liefert PrioCar das Bild an die Mediensitzung. Die Werte stammen aus einem Test mit Beispieldaten. Die folgenden breiten Bilder verwenden dieselbe Zeichenfunktion wie das Widget. Wie viel davon im Fahrzeug sichtbar bleibt, bestimmt Android Auto.

<img src="screens/widget-red.png" width="49%" alt="Breites Widget mit Zeit, Tempo und Kamerahinweis"> <img src="screens/widget-green.png" width="49%" alt="Breites Widget ohne Kamerahinweis">

## Im Stand einrichten

[Ansicht auf dem Handy](screens/auto-preview.png)

1. **Fahrt & Daten → Android Auto** öffnen. Zwischen **Rot** und **Grün** wechseln, um die beiden Anzeigen anzusehen. Die Vorschau läuft ohne Internet und sendet keine Beispielwerte ans Auto.
2. Falls das Hamburg-Beispiel aktiv ist, zuerst beenden. Den genauen Standort erlauben, die Obergrenze für die Temposchätzung prüfen und **Fahrtanzeige starten** wählen. Die Fahrtanzeige ist nach jeder neuen Sitzung zunächst ausgeschaltet.
3. Wenn Android Auto eine Widget-Auswahl anbietet und PrioCar darin erscheint, **PrioCar** auswählen. Das [Widget für Autos](https://developer.android.com/design/ui/cars/guides/flows/widgets) kann auch auf dem Android-Startbildschirm platziert werden. Im Widget gibt es keine Wiedergabetasten.
4. Alternativ die **Medienkarte** verwenden. Auf dem Handy **Medienkarte starten** antippen oder im Fahrzeug **PrioCar → Fahrt → Live-Anzeige** wählen und Play drücken. Falls Google Maps im Vollbild läuft, über die Schaltfläche für die geteilte Ansicht in der Android-Auto-Leiste zum [Dashboard](https://support.google.com/androidauto/answer/6348063?hl=de) wechseln. Die Medienkarte ist stumm und kann den Platz der Musik-App belegen. Android Auto entscheidet über Aufteilung, Zuschnitt, Steuerelemente und Aktualisierungsrate. Manche Fahrzeuge zeigen die Grafik klein, unscharf als Hintergrund oder gar nicht. Deshalb liefert PrioCar zusätzlich zwei Textzeilen.
5. Die Medientaste **Pause** löscht die Medienkarte. Das separate Widget und GPS bleiben aktiv. Um die Fahrtanzeige ganz zu stoppen, **Fahrtanzeige beenden** auf dem Handy oder **Beenden** in der Benachrichtigung wählen. Die Benachrichtigung erfordert gegebenenfalls eine Freigabe. Bei geöffneter Handy-App läuft die normale Standortanzeige weiter.

Bei selbst installierten APKs kann Android Auto die Medien-App ausblenden. Google beschreibt den [Test mit unbekannten Quellen](https://developer.android.com/training/cars/testing#unknown-sources) in den Android-Auto-Entwicklereinstellungen. Diese Option betrifft auch andere Apps. Nach dem Test wieder ausschalten. Die Medienkarte ist ein experimenteller Weg für den privaten Build. Die Darstellung in einem echten Fahrzeug ist noch ungeprüft.

## So liest du die Anzeige

| Feld | Bedeutung |
|---|---|
| Punkt | Die zuletzt gemeldete Ampelfarbe. Die Meldung kann mehrere Sekunden alt sein. |
| Bis Grün | Geschätzte verbleibende Zeit bis zum Beginn der nächsten Grünphase. |
| Max. km/h | Größtes theoretisches Durchschnittstempo, mit dem man voraussichtlich frühestens bei Grün an der Haltelinie ankommt. |
| Bis Rot | Geschätzte Zeit bis Rot einschließlich Gelb. |
| Min. km/h | Rechnerisch nötiges Durchschnittstempo, um die Haltelinie noch vor Beginn von Gelb zu erreichen. |
| Kamera | Nur bei aktivierter Kameraquelle und passender Meldung. Entfernung in Metern, verfügbarer Straßenname und gegebenenfalls die überwachte Fahrtrichtung. „NO“ steht für Nordost. |

Ein goldenes **≈** kennzeichnet unsichere Zeiten und Geschwindigkeiten. Beispiel bei Rot mit unterschiedlich langen Grünphasen und ähnlichen Wartezeiten bis zum nächsten Grün.

<img src="screens/widget-uncertain.png" width="57%" alt="PrioCar schätzt 20 Sekunden bis Grün und höchstens 11 km/h">

Das Bild stammt aus dem Android-Test mit vorgegebenen Werten. Die Anzeige im Fahrzeug braucht eine berechenbare Ober- oder Untergrenze. Das [Vergleichstempo und der Durchschnitt einschließlich Halt](forecast.md) bleiben auf dem Handy.

**Die echte Ampel und die Verkehrsregeln haben Vorrang.** Die Zeiten sind Schätzungen aus den letzten Schaltungen. Nie beschleunigen, um eine Ampel noch zu erreichen. Bei Grün entfällt das Tempo unter anderem, wenn eine Beschleunigung nötig wäre oder weniger als sechs Sekunden bis zum geschätzten Gelbbeginn bleiben. Zu alte, widersprüchliche oder ungenaue Daten ergeben einen Strich. Auch die eingestellte Obergrenze kann eine Anzeige verhindern. Die App erkennt keine Tempolimits.

PrioCar prüft die Anzeige alle 500 ms und sendet sichtbare Veränderungen weiter. GPS wird mit einem gewünschten Intervall von 500 ms angefordert. Ganze Sekunden können über zwei Takte gleich bleiben. Der städtische Datenstrom wird bei einer passenden Zufahrt regulär alle vier Sekunden abgefragt. PrioCar zählt dazwischen lokal weiter. Mobile Kameradaten haben ihren eigenen Aktualisierungsrhythmus.

Während der Fahrtanzeige bleibt der Standortdienst auch im Hintergrund aktiv. Die gewählten Datenquellen laufen weiter. Widget, Mediensitzung und Systemoberflächen können Rückschlüsse auf den Standort erlauben. Die ursprünglichen Bilder werden nur im Arbeitsspeicher bereitgestellt. [Kameradaten und Datenschutz](../README.md#kameras)

In Deutschland dürfen Fahrzeugführende die Kamerawarnung während der Fahrt nicht verwenden. Vor der Fahrt ausschalten. [§ 23 Abs. 1c StVO](https://www.gesetze-im-internet.de/stvo_2013/__23.html)
