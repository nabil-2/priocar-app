# Ideen für PrioCar

Diese Liste sammelt Vorschläge für künftige Versionen. Alle aufgeführten Funktionen sind Ideen. Der Entwicklungsstand der App ist in der [README](../README.md) beschrieben.

## 1. Grüne Welle

**Komme ich mit einem gleichmäßigen Tempo über mehrere Kreuzungen?** PrioCar könnte die geschätzten Grünfenster der nächsten zwei oder drei Ampeln entlang der Route vergleichen. Auf dem Bildschirm genügt eine Zeile wie **26–29 km/h · 3 Ampeln**.

Der Bereich müsste zur aktuellen Geschwindigkeit, zur gewählten Obergrenze und zu jeder einzelnen Haltelinie passen. Wenn die Zeitfenster nicht zusammenpassen oder die Abbiegerichtung unklar ist, bleibt die Anzeige auf die nächste Ampel beschränkt.

## 2. Ton beim Wechsel auf Grün

**Wenn ich an einer roten Ampel stehe, möchte ich den Wechsel bemerken.** Auf Wunsch könnte einmal ein leiser Ton erklingen, sobald eine frische Meldung den Wechsel auf Grün für die eigene Fahrtrichtung bestätigt.

Die Funktion wäre standardmäßig ausgeschaltet. Bei Bewegung, unklarer Zuordnung, verspäteten Daten oder einer bloßen Prognose bleibt sie stumm. Nach einer Meldung wird der Ton erst nach einem erneuten Halt bei Rot wieder aktiviert. Der Ton erinnert daran, die Ampel und die Kreuzung zu prüfen.

## 3. Rückblick nach der Fahrt

**Wie gut waren die Schätzungen auf meiner Strecke?** PrioCar könnte nach der Fahrt die Vorhersagen mit den später gemeldeten Signalwechseln vergleichen. Ein Beispiel für die Auswertung wäre **8 von 10 Wechseln auf vier Sekunden genau · im Mittel 2,3 s Abweichung**.

Der Rückblick könnte zeigen, an welchen Kreuzungen die Prognose meist zu früh oder zu spät lag. Fehlende Messungen würden getrennt gezählt. Für die Auswertung genügen lokale Werte pro Signalgruppe. Die gefahrene Strecke müsste nicht gespeichert werden.

### Wie viel Zeit habe ich gespart?

Der Rückblick könnte die gemessene Fahrzeit mit zwei Werten vergleichen. Ein Beispiel mit erfundenen Zahlen zeigt den Unterschied.

| Vergleich | Dauer | Ergebnis bei 25 min Fahrzeit |
|---|---:|---|
| Google Maps bei Abfahrt | 28 min | 3 min früher als erwartet |
| Eigene vergleichbare Fahrten ohne Ampelhinweise | 27 min | Geschätzt 2 min gespart |

**Vergleich mit Google Maps.** Bei der Abfahrt die verkehrsabhängige Fahrzeit für dieselbe Strecke festhalten und bei Ankunft die tatsächlich vergangene Zeit einschließlich der Rotphasen abziehen. Eine unterwegs aktualisierte Ankunftszeit würde bereits Teile der Fahrt berücksichtigen. Bei einer anderen Route, einem Zwischenstopp oder einer fehlenden Startprognose entfällt der Vergleich. Ändert sich der Verkehr, kann die Fahrt auch ohne Ampelhinweise kürzer oder länger ausfallen.

[Google Maps öffnen](https://developers.google.com/maps/documentation/urls/get-started) liefert PrioCar keine Fahrzeit zurück. Für eine automatische Abfrage käme die [Google Routes API mit Verkehrsdaten](https://developers.google.com/maps/documentation/routes/config_trade_offs) infrage. Dafür müsste die [Abrechnung aktiviert](https://developers.google.com/maps/documentation/routes/usage-and-billing) sein. Diese Option wäre freiwillig. Alternativ könnte man die angezeigte Dauer vor der Fahrt im Stand eingeben.

**Persönlicher Vergleich ohne Google-Schlüssel.** Auf häufig gefahrenen Strecken könnte man vor der Abfahrt freiwillig zwischen Fahrten mit und ohne Ampelhinweise wechseln. Die Ampeln selbst bleiben natürlich Teil beider Fahrten. Als Vergleich dient die mittlere Fahrzeit (Median) ohne Hinweise bei ähnlicher Verkehrslage, gleichem Streckenverlauf, vergleichbarem Wochentag und ähnlicher Abfahrtszeit. Der Bericht würde die Zahl der Vergleichsfahrten und ihre typische Zeitspanne nennen. So ließe sich auch erkennen, ob die Abweichung im normalen Schwankungsbereich liegt.

Bei längeren Fahrten als erwartet wird die zusätzliche Zeit ausgewiesen. Fehlen passende Vergleichsfahrten, erscheint **Noch keine Vergleichsbasis**. Die beiden Ergebnisse werden getrennt angezeigt und nie addiert. Für den persönlichen Vergleich würden nur nach Zustimmung lokale, löschbare Fahrtzusammenfassungen mit Streckenkennung gespeichert.

### Optionalen API-Schlüssel später in der App eintragen

Unter **Fahrt & Daten → Google-Dienste → API-Schlüssel eingeben** soll sich ein eigener Schlüssel nachtragen, prüfen, ersetzen und löschen lassen. Dafür soll weder ein neuer Build noch eine Neuinstallation nötig sein. Die schlüssellose Karte, der persönliche Vergleich und die manuelle Zeitangabe bleiben auch ohne Schlüssel verfügbar.

* **Beim Einrichten** zeigt die App getrennt an, ob die Google-Karte und die Fahrzeitabfrage verfügbar sind. Der Kartenschlüssel allein belegt keinen Zugriff auf die Routes API. Vor der ersten Abfrage erklärt die App, welche Daten an Google gehen und wann Kosten entstehen können. Die automatische Abfrage bei Abfahrt ist zunächst aus.
* **Bei einer fehlenden Freischaltung, einem ungültigen Schlüssel oder einem erschöpften Kontingent** bleibt die Fahrtanzeige aktiv. Der Bericht weist auf den fehlenden Google-Vergleich hin und bietet die manuelle Eingabe an.
* **Für die Umsetzung** nur passend eingeschränkte Schlüssel akzeptieren, die Eingabe verdecken, lokale Schlüssel mit dem Android Keystore schützen und aus Protokollen, Backups und Exporten ausschließen. Wenn ein Dienst einen geheimen Serverschlüssel erfordert, soll dieser auf einem geschützten Server bleiben. In der App würde man dann den Zugang zu diesem Dienst einrichten. [Sicherheitshinweise von Google](https://developers.google.com/maps/api-security-best-practices)

## 4. Reicht mein jetziges Tempo?

**Bei 30 km/h in 12 s an der Linie · voraussichtlich Grün** wäre die kurze Antwort bei 100 m Abstand. PrioCar könnte die Ankunft bei unverändertem Tempo mit dem Grünfenster vergleichen. Wenn es knapp wird, würde **Wechsel möglich** die Unsicherheit deutlich machen. Bei Rot wäre besonders hilfreich, wie lange man bei gleichbleibendem Tempo voraussichtlich noch warten müsste.

Das würde die Geschwindigkeitsanzeige ergänzen. Ein Durchschnitt einschließlich Halt kann sehr niedrig sein, obwohl es sinnvoll ist, einen normalen Stopp einzuplanen. Bei schlechtem GPS, während eines Halts und bei stark wechselndem Tempo wäre keine genaue Ankunftszeit sinnvoll.

### Dezente Hintergrundfarbe auf der Android-Auto-Medienkarte

Der **Hintergrund** könnte auf einen Blick zeigen, ob das aktuelle Tempo für Grün reicht. Der kleine **Ampelpunkt** zeigt weiterhin die zuletzt gemeldete Farbe. So kann der Punkt gerade rot sein und der Hintergrund bereits leicht grün, wenn die Ampel voraussichtlich vor der Ankunft umschaltet.

| Dezente Tönung | Was die Karte damit sagen würde |
|---|---|
| Grün | Bei gleichbleibendem Tempo liegt die Ankunft samt Zeit- und Entfernungspuffer im geschätzten Grünfenster. |
| Gelb bis Bernstein | Es wird knapp. Kleine Abweichungen könnten die Ankunft aus dem Grünfenster verschieben. |
| Orange | Das aktuelle Tempo passt voraussichtlich nicht zum Grünfenster. Bei einer zu frühen Ankunft könnte ruhiges Ausrollen helfen. Bei einer zu späten Ankunft einen Halt einplanen. |
| Neutral | Für eine Aussage fehlen frische Daten, eine eindeutige Zufahrt oder ein ausreichend gleichmäßiges Tempo. |

Die Tönung wäre ein Hinweis zur **Ankunft an der nächsten Haltelinie**, keine Aufforderung zum Beschleunigen und keine Freigabe zur Weiterfahrt. Bei 100 m und 30 km/h wären es etwa zwölf Sekunden bis zur Linie. Beginnt das geschätzte Grün in fünf Sekunden und dauert noch lange genug an, könnte die Karte bereits einen grünen Hintergrund zeigen. Endet es ungefähr bei Ankunft, wäre der Hintergrund bernsteinfarben.

Die Tönung sollte nur den Ampelbereich der Grafik betreffen. Zahlen, Kamerabereich und der goldene Hinweis **≈** bleiben lesbar. Ein kleines Formzeichen könnte die Aussage auch ohne Farberkennung vermitteln. Bei einer knappen Grenze verhindert ein kurzer stabiler Verlauf ein Flackern. Bei Datenverlust verschwindet die Tönung sofort. Für die spätere Umsetzung müsste man prüfen, wie die Medienvorschau im jeweiligen Fahrzeug die Farben wiedergibt.

## 5. Mit einem Tipp in den Arbeitsweg starten

Ein Kurzbefehl **Zur Arbeit** auf dem Startbildschirm könnte die PrioCar-Fahrtanzeige starten und das gespeicherte Ziel an Google Maps übergeben. So würde eine Zieleingabe reichen. Für die Heimfahrt gäbe es einen zweiten Kurzbefehl.

Wenn Google Maps einen anderen Weg wählt, kennt PrioCar diese Abweichung nicht automatisch. Die App sollte sich an der tatsächlich gefahrenen Strecke orientieren und bei unklarer Abbiegerichtung keine Ampel raten.

## 6. Stop-and-go erkennen

**Grün, aber die Schlange steht noch.** Wer 80 m vor der Linie steht und bereits mehrfach kurz angefahren ist, braucht eine andere Einschätzung als bei freier Fahrt. PrioCar könnte an den eigenen Geschwindigkeitsänderungen erkennen, wann eine Rechnung mit konstanter Geschwindigkeit wenig aussagt.

Bis die Fahrt wieder gleichmäßig läuft, würden die letzte Ampelfarbe, die Entfernung und ein klar gekennzeichneter Vergleichswert im Vordergrund stehen. Aus dem eigenen GPS lässt sich die Zahl der wartenden Fahrzeuge nicht sicher bestimmen.

## 7. Die ruhigere Route wählen

Schon vor der Abfahrt zwei Wege vergleichen. Ein Beispiel wäre **22 min · etwa 5 Stopps** gegenüber **23 min · etwa 2 Stopps**. So könnte man bei fast gleicher Fahrzeit die Strecke mit weniger Anhalten wählen.

Für die erste Kreuzung könnte die aktuelle Meldung einfließen. Für weiter entfernte Ampeln wären typische Wartezeiten zur jeweiligen Tageszeit hilfreicher. Damit der Weg mit weniger Messstellen nicht automatisch besser aussieht, müsste die Abdeckung beider Strecken sichtbar sein.

## 8. Ankunftszeit am Ziel mit Ampelwartezeiten

PrioCar könnte aus der Dauer der geplanten Route eine eigene Ankunftsspanne ableiten, etwa **08:31–08:34 Uhr**. Das funktioniert auch ohne Google-Schlüssel, sofern der verwendete Routendienst Fahrzeiten liefert. Die App müsste sie beim Einlesen der Route übernehmen.

Bei jeder nächsten Ampel würde PrioCar prüfen, ob der erwartete Halt länger oder kürzer als üblich ausfällt. Nur diese Differenz würde die Ankunftszeit verändern. Dadurch würden Wartezeiten, die schon in der Fahrzeit enthalten sind, nicht doppelt zählen. Wenn die übliche Wartezeit unbekannt ist, bleibt die ursprüngliche Fahrzeit bestehen. Die Schätzung bei Abfahrt bleibt für den [Rückblick](#3-rückblick-nach-der-fahrt) separat erhalten.

## 9. Aus früheren Fehlprognosen lernen

**An dieser Kreuzung endet Grün morgens oft früher.** PrioCar könnte je Fahrtrichtung und Tageszeit lokal vergleichen, was es erwartet hat und wann die Ampel tatsächlich umgeschaltet hat. Bei wiederholten Abweichungen könnte es den angezeigten Zeitbereich vergrößern oder die Prognose als unsicher kennzeichnen.

Ein Beispiel sind Ampeln mit kurzen und verlängerten Grünphasen. Wenn bei einem frischen Abruf die kurze Variante bereits vorüber ist und weiterhin Grün gemeldet wird, könnten frühere lange Phasen die verbleibende Zeit besser beschreiben. Bei ausbleibenden Meldungen darf die App keine Verlängerung annehmen. Alte Erfahrungswerte sollten nach einem Wechsel des Schaltplans verfallen.

### Lokale Datenbank für wiederkehrende Fahrten

**Ein Beispiel vom Arbeitsweg.** An derselben Ampel sagt PrioCar morgens wiederholt Grün in 20 Sekunden voraus. Die tatsächlichen Wechsel liegen nach 24, 23, 25, 24 und 24 Sekunden. Der typische Fehler beträgt hier vier Sekunden. Wenn sich das Muster bei weiteren Fahrten bestätigt, könnte die App ihre Prognose für diese Zufahrt am Morgen vorsichtig nach hinten verschieben. Für die Gegenrichtung, die Linksabbiegerspur und den Abend gilt daraus noch keine Korrektur.

**Was ein Besuch beitragen könnte**

| Beobachtung | Verwendung |
|---|---|
| Kreuzung, Signalgruppe, Zufahrt und Fahrtrichtung | Verschiedene Ampeln und Abbieger getrennt auswerten. |
| Wochentagsgruppe und Zeitfenster | Berufsverkehr, Abend und Wochenende auseinanderhalten. |
| Gemeldete Phase, bisherige Dauer und Prognose beim Annähern | Später überprüfen, welche Vorhersage tatsächlich vorlag. |
| Tatsächlicher Wechsel laut nachfolgender Meldung und Alter der Daten | Fehler je Wechselrichtung in Sekunden bestimmen. Eine fehlende Meldung bleibt unbekannt. |
| Eigene Wartezeit, Stopps und Zeit zwischen Grün und Anfahren | Verzögerungen beim Anfahren getrennt untersuchen. Sie können etwa durch eine Warteschlange entstehen. |

**Wie das Lernen funktionieren könnte**

1. Bei einer eindeutig erkannten Zufahrt die Ausgangsprognose und die angepasste Prognose festhalten. Pro Besuch und Signalwechsel nur eine vergleichbare Vorhersage je Vorlaufzeit werten. Die laufende Aktualisierung der Anzeige darf aus einem Halt keine hundert Beobachtungen machen.
2. Erst nach einem bestätigten Wechsel die Prognose mit dem gemeldeten Schaltzeitpunkt vergleichen. Den Empfangszeitpunkt nur zur Prüfung der Datenqualität verwenden. Die Bewegung des Autos allein verrät nicht, wann die Ampel grün wurde. Simulierte Fahrten, unklare Zuordnungen und veraltete Daten ausschließen.
3. Anfangs die bisherige Live-Prognose weiterverwenden. Bei genügend unabhängigen Besuchen den typischen vorzeichenbehafteten Fehler je Signalgruppe und Zeitfenster mit einem robusten Median bestimmen. Neue Erfahrungen stärker gewichten. Eine kleine Stichprobe darf das Ergebnis nur wenig beeinflussen.
4. Beide Verfahren bei späteren Besuchen parallel bewerten. Eine Korrektur nur übernehmen, wenn sie bei neuen Fahrten den absoluten Zeitfehler senkt und die Zahl zu früh angekündigter Grünwechsel nicht erhöht. Bei stark streuenden Fehlern lieber die Unsicherheit sichtbar erhöhen. Ein geänderter Schaltplan oder anhaltend schlechtere Ergebnisse setzen die Korrektur zurück.
5. Die lokalen Werte ergänzen frische Meldungen. Bei einem Ausfall des Datenstroms kann aus früheren Arbeitswegen keine aktuelle Ampelfarbe abgeleitet werden.

**Bedienung und Datenschutz.** Gedacht ist eine freiwillige, zunächst ausgeschaltete Funktion unter **Fahrt & Daten → Lernen auf diesem Gerät**. Eine lokale Datenbank, etwa SQLite, könnte pro Zufahrt die Zahl der verwertbaren Besuche, die typische Abweichung und die Wirkung der Korrektur anzeigen. Zum Beispiel **18 Besuche · mittlerer Fehler von 5 auf 3 s gesunken**. Einzelne Kreuzungen oder alle Lerndaten ließen sich löschen. Die App sollte keine vollständigen GPS-Spuren, Adressen oder genauen Pendelzeiten dauerhaft ablegen. Die Daten bleiben auf dem Gerät, werden von Backups ausgeschlossen und veralten automatisch.
