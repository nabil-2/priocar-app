# Medientest für PrioCar

Die separate Test-APK prüft den Medienbrowser von PrioCar, Wiedergabe und Pause, die angezeigten Texte und das über den Content Provider gelieferte Bild. Synthetische Daten simulieren eine rote Ampel mit Kamera, eine unsichere Prognose, eine grüne Ampel ohne Kamera und eine lange Straßenbezeichnung. Bei der unsicheren Prognose prüft der Test den Titel „Grün in ca. 20 s · max. ca. 11 km/h“ und die goldene Farbe beider Werte auf dem Cover. Nach 3,25 Sekunden ohne neue Daten müssen die Anzeige leer und die vorherigen Bildadressen ungültig sein.

Für den Build werden JDK 17, Android SDK 36, Build Tools 36.0.0, zip und Python 3 benötigt. `ANDROID_HOME` verweist auf das SDK. `PRIOCAR_TEST_KEYSTORE` verweist auf den lokalen Keystore mit einem Schlüssel und `PRIOCAR_TEST_PASSWORD_FILE` auf die zugehörige Passwortdatei. Bewahre beide Dateien außerhalb des Repositories auf. Die installierte PrioCar-APK und die Test-APK brauchen dieselbe Signatur.

```bash
tools/auto_test/run.sh --build-only
tools/auto_test/run.sh
```

Der erste Aufruf erstellt und prüft die Test-APK ohne Gerätezugriff. Der zweite installiert die Test-APK ausschließlich auf dem Testemulator `PrioSolo` mit der Seriennummer `emulator-5592` am lokalen ADB-Port 15039. Die Instrumentierung startet den Prozess von PrioCar neu.

Jeder Lauf hat ein eigenes Verzeichnis unter `build/auto_test/`. Die Dateien `*-cover.png` stammen aus der aktiven Mediensitzung. Für `*-wide.png` zeichnet der Widget-Renderer dieselben Daten mit 640 × 240 Pixeln. Wie Android Auto die Medienkarte im Auto zuschneidet und anordnet, lässt sich mit diesem Test nicht beurteilen.

## Fahrtanzeige auf dem Telefon

Für den separaten Test ab Android 13 (API 33) muss der Testemulator wach und entsperrt sein. Der Test erteilt PrioCar auf diesem Emulator die Berechtigungen für den genauen Standort und für Benachrichtigungen. Sie bleiben nach dem Lauf gesetzt. Der Kanal „Fahrtanzeige“ muss aktiviert sein.

```bash
tools/auto_test/run.sh --trip
tools/auto_test/run.sh --trip --shade
```

`TripCheck` öffnet die sichtbare PrioCar-Aktivität und startet darüber den echten Standortdienst. Dieser muss den Mediendienst selbst starten. Die Instrumentierung übergibt synthetische Fahrdaten über `TripService.publish` an `PanelHub`. Sie benötigt weder einen zweiten Medienplayer noch Android Auto.

- Die Benachrichtigung 9510 zeigt Ampel, Geschwindigkeit und Kameradaten als Kurztext. Der Test prüft die ausgeklappte Grafik, die Bildbeschreibung und die ausgeblendete Vorschau. Die öffentliche Version und der Zustand nach Ablauf der Daten enthalten weder diese Angaben noch das Bild.
- Die Aktion „Medienkarte“ ersetzt die normale Anzeige durch die Benachrichtigung 9512 mit `MediaStyle`. Der Test vergleicht die Daten mit der zugehörigen aktiven Android-Mediensitzung. Ein Wechsel zu Grün ohne Kamera muss die alte Straße und Entfernung entfernen.
- Pause über den Android-Mediencontroller stellt die normale Fahrtanzeige 9510 wieder her. Beim Wechsel der IDs darf Android kurz beide Benachrichtigungen führen. Spätestens nach zwei Sekunden muss genau die erwartete Anzeige übrig sein.
- Nach erneutem Start lässt der Test die Daten veralten. Die Anzeige muss nach rund 2,2 Sekunden ohne Aktualisierung geleert werden. Der Test betätigt „Beenden“ einmal aus der normalen Fahrtanzeige und einmal direkt aus der Medienkarte. Danach müssen beide IDs verschwunden sein.

Mit `--shade` öffnet ADB zusätzlich die Android-Benachrichtigungsleiste und speichert fünf Bildschirmfotos im Laufverzeichnis als `shade-basic.png`, `shade-estimate.png` für die längste unsichere Prognose, `shade-media.png`, `shade-paused.png` und `shade-expired.png`. Die Fotos enthalten den gesamten Emulatorbildschirm, gegebenenfalls auch fremde Benachrichtigungen. Der Test schiebt PrioCar in den Hintergrund und prüft bei jedem Schritt über die Bedienungshilfen, ob Android den erwarteten Titel in der Systemoberfläche tatsächlich anzeigt. Die Bildschirmfotos dienen zusätzlich der Sichtprüfung. Das Protokoll `status.log` enthält bei Erfolg `PRIOCAR_TRIP_PASSED`.
