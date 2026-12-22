# Ideen für PrioCar

Diese Liste sammelt Vorschläge für künftige Versionen. Die drei Funktionen sind noch offen.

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
