# Ankunft an der nächsten Ampel

**Passt das aktuelle Tempo zum Grünfenster?** Auf dem Handy öffnet ein Tipp aufs Ampelfeld die Einschätzung und die geschätzte Zeit bis zur Haltelinie. Dafür genügt eine eindeutig erkannte Zufahrt, auch ohne aktives Navigationsziel. Die Anzeige setzt freie Fahrt bis zur Haltelinie und gleichbleibendes Tempo voraus. Die Ampel vor Ort und der Verkehr entscheiden. Für Grün nie beschleunigen.

Bei 100 m Abstand und 30 km/h dauert es rund zwölf Sekunden bis zur Linie. Beginnt das geschätzte Grün in 20 Sekunden, zeigt das Handy etwa acht Sekunden Wartezeit an. Beginnt Gelb bereits in zehn Sekunden, kommt **Halt einplanen** infrage, auch wenn der Countdown noch 13 Sekunden bis Rot zeigt.

## Farben und Zeichen

Auf der [Medienkarte und im Widget](android-auto.md) ist nur der Ampelbereich der Grafik leicht getönt. Der kleine Punkt zeigt weiterhin die zuletzt gemeldete Ampelfarbe. Ein roter Punkt auf grünlicher Fläche bedeutet, dass die Ampel zuletzt Rot gemeldet hat und die Ankunft voraussichtlich ins nächste Grün fällt.

| Grafik | Hinweis | Bedeutung bei gleichem Tempo |
|---|---|---|
| Grün und Haken | Passt voraussichtlich | Die gesamte Ankunftsspanne liegt innerhalb des gepufferten Grünfensters. |
| Bernstein und gegenläufige Pfeile | Wechsel möglich | Die Ankunft liegt nahe einer Grenze oder die Einschätzung stabilisiert sich noch. |
| Orange und Pausezeichen | Halt einplanen | Die Ankunft liegt vor oder hinter dem gepufferten Grünfenster. |
| Ohne Tönung | Keine Einschätzung | Zum Beispiel fehlen aktuelle Meldungen oder das Tempo schwankt. |

PrioCar Navi zeigt das Zeichen und den kurzen Hinweis am Ampelfeld. In der Fahrtanzeige auf dem Handy und den Mediendaten hat eine Kamerameldung Vorrang vor dem kurzen Text. Android und das Fahrzeug bestimmen die Darstellung der Medienkarte und können das Bild beschneiden. Goldene Zahlen mit **≈** kennzeichnen weiterhin die Unsicherheit der [Schaltzeit und Tempogrenze](forecast.md).

## Stockender Verkehr

Erkennt PrioCar vor derselben Haltelinie zweimal ein kurzes Anfahren mit anschließendem Halt, erscheint **Stockender Verkehr**. Das Handy zeigt das gemessene Tempo grau als Vergleichswert. Die Entfernung und die zuletzt gemeldete Farbe bleiben bei ausreichender Datenqualität sichtbar. Die Tönung und der Ton setzen aus.

Die [Bewegungserkennung](../lib/drive/approach_motion.dart) prüft dafür Geschwindigkeit und Fortschritt zur Linie. Ein einzelner GPS-Sprung genügt nicht. Zwischen den beiden Halten nach dem Anfahren dürfen höchstens 75 Sekunden liegen. Nach sechs Sekunden gleichmäßiger Weiterfahrt kann die App die Ankunft wieder einschätzen. Bei einem Wechsel der Zufahrt oder einer GPS-Lücke verwirft sie das Bewegungsmuster. Es bleibt im Arbeitsspeicher. Eine Schlangenlänge lässt sich daraus nicht bestimmen.

## Optionaler Ton bei Grün

Öffne **Fahrt & Daten** über das Reglersymbol in der Suchleiste. Schalte in der Gruppe **Ampeln** zuerst **Live-Ampeln** und dann **Ton bei Grün** ein. Der Ton ist anfangs aus. Er erinnert daran, die Kreuzung zu prüfen. Am Steuer ist weiterhin der Blick auf die Ampel nötig.

- Das Fahrzeug muss bei Rot mindestens zwei Sekunden vor derselben eindeutig zugeordneten Ampel stehen. Die Linie darf höchstens 60 m entfernt sein.
- Der [Ton](../lib/drive/green_chime.dart) erfordert einen neuen gemeldeten Grünbeginn vor weniger als drei Sekunden und eine Standortmessung, die auch danach noch Stillstand zeigt. Der Countdown löst keinen Ton aus.
- Bei der ersten Meldung Grün, veralteten Daten, unklarer Zuordnung, stockendem Verkehr und im Hamburg-Beispiel bleibt es still. Ein neuer Ton erfordert einen weiteren Halt bei Rot. Handy und Android Auto nutzen dieselbe Erkennung.
- Die Abfrage erfolgt üblicherweise etwa alle vier Sekunden. Dadurch kann auch bei funktionierender Verbindung ein Wechsel zu spät eintreffen. Der Ton wird dann ausgelassen.
- Der [kurze Hinweiston](../android/app/src/main/kotlin/de/nabil/priocar/GreenTone.kt) folgt der Benachrichtigungslautstärke des Handys. Im Lautlos- oder Vibrationsmodus, bei „Nicht stören“ und während eines Telefonats bleibt er aus. Welcher Lautsprecher den Ton wiedergibt, hängt von Android und dem verbundenen Fahrzeug ab.
