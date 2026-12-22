# Ideen für die Verbindung zum Auto

Stand 2.16.0. Die [Übersicht der Fahrzeugdaten](vehicle-inputs.md) erklärt den aktuellen Funktionsumfang. Die Punkte 1, 2 und 9 sind mit passenden Datenquellen verfügbar. Bei 5 pausieren die Nahansicht und der Ampelton. Bei 6 lassen sich die zwei Navigationstasten verwenden, wenn das Radio sie an Android weitergibt. Bei 10 reagieren die Leuchten der neun vorhandenen Modelle auf geeignete VW-PQ-Signale. Die übrigen Vorschläge sind offen.

Bei **Android Auto** läuft die App auf dem Handy. Das Radio entscheidet mit, welche Daten es an Android Auto liefert. Bei **direkter Installation** läuft die App auf dem Android-Radio. Ein eingebauter CAN-Decoder kann Werte für die vorinstallierte Fahrzeuganzeige liefern, ohne anderen Apps Zugriff zu geben. Ein Android-Radio mit Android Auto ist auch nicht automatisch ein Fahrzeug mit Android Automotive OS.

## Was zuerst ausprobieren?

| Vorschlag | Über Android Auto | Direkt auf dem Android-Radio |
|---|---|---|
| 1. **Verfügbare Signale prüfen.** Im Stand eine Liste mit Quelle, Berechtigung und Alter der letzten Messung anzeigen. Fehlende Werte klar von null unterscheiden. | Auf dem Handy beim verbundenen Fahrzeug die unterstützten Werte der Car App Library prüfen. | Android-Sensoren, verfügbare Tasten und eine dokumentierte Schnittstelle des Herstellers prüfen. |
| 2. **Halt und Anfahren genauer erkennen.** Kriechen in einer Schlange von Stillstand trennen. Ampelton, Radbewegung und Zoom auf dasselbe Tempo abstimmen. | Fahrzeugtempo, falls vom Radio freigegeben. | Fahrzeugtempo über eine Schnittstelle des Radios oder einen passenden Adapter. |
| 3. **Blinker als Hinweis auf die richtige Ampel.** Bei zwei plausiblen Fahrbeziehungen die Abbiegeabsicht berücksichtigen, besonders ohne Ziel. Route, Spur und Signalgruppe müssen weiterhin zusammenpassen. Warnblinker ignorieren. | Kein standardisierter Blinkerwert. Eigene Datenquelle am Handy nötig. | Blinker werden bei geeigneten CAN-Daten bereits am Modell angezeigt. Die Zuordnung zur Ampel bleibt offen. |
| 4. **Kurze GPS-Lücken überbrücken.** In Tunneln die Position entlang der Route mit Tempo und Drehrate kurz fortschreiben. Bei Abzweigen oder wachsender Unsicherheit keine Ampel zuordnen. | Falls geeignete Fahrzeugdaten verfügbar sind. | Mit passender Geschwindigkeit und fest eingebauten, kalibrierten Sensoren. |
| 5. **Ruhe beim Einparken.** Beim Rückwärtsfahren Ampelton und Nahansicht pausieren, der Kamera des Radios Vorrang lassen. Danach die Route weiterführen. | Kein standardisierter Rückwärtsgang. Eigene Datenquelle nötig. | Falls das Radio den Rückwärtsgang meldet. |
| 6. **Lenkradtaste für die Fahrt.** Auf Knopfdruck die letzte Ansage wiederholen oder die Karte zentrieren. Bestehende Musik- und Telefontasten erhalten. | Nur die vom Host unterstützten Bedienaktionen. Keine freie Belegung über die Standard-API. | Wenn eine freie Taste der App als Android-Tastenereignis zugestellt wird. |
| 7. **Fahrt automatisch fortsetzen.** Beim erneuten Verbinden die letzte unerledigte Route anbieten und beim Trennen die Parkposition lokal vormerken. | Verbindung als Hinweis verwenden. Eine getrennte Verbindung allein belegt kein Parken. | Start oder Aufwachen des Radios auswerten, sofern die Firmware das erlaubt. |
| 8. **Reichweite bis zum Ziel.** Vor dem Start einen Tankstopp entlang der Route vorschlagen, falls die verfügbare Reichweite knapp ist. | Bei Freigabe von Restreichweite oder Tankstand. | Mit freigegebenen Fahrzeugdaten. Für eine Reichweitenschätzung aus dem Tankstand werden weitere Daten benötigt. |
| 9. **Tag und Nacht synchronisieren.** Kartenfarben an Licht oder Displaydimmung koppeln. | Der vom Host vorgegebene Modus wird bereits verwendet. | Innenraumsensor oder empfangenes Abblendlicht können das Systemdesign ergänzen. |
| 10. **Eigenes Auto als 3D-Modell.** Blinker, Bremslicht und Scheinwerfer nach den tatsächlichen Signalen anzeigen. Im Stand kann die Radio-App zusätzlich offene Türen zeigen. | Modell wählbar. Echte Lichtsignale brauchen eine eigene Datenquelle. Die Regeln des Hosts für die Fahransicht bleiben bestehen. | Wenn der Decoder die jeweiligen Signale liefert. |

## Grenzen und Vorbereitung

* Zuerst im geparkten Fahrzeug Modell, Firmware, MCU-Version und Decoder-Typ prüfen. Beobachten, welche Werte die Fahrzeug-App bei Licht, Blinker oder offener Tür anzeigt. Für die App anschließend die dokumentierten Leserechte prüfen. Fahrzeugkonfiguration und Verkabelung bleiben unverändert.
* Nur aktuelle Messwerte auswerten. Bei Ausfall der Zusatzquelle zur Android-Ortung zurückkehren. Ein Blinker allein entscheidet nie, welche Ampel gilt.
* Eine weitere Möglichkeit ist ein kompatibler, nur lesend verwendeter Adapter am Gerät, auf dem PrioCar läuft. Vor der Anschaffung prüfen, ob der Adapter den benötigten Wert für das konkrete Fahrzeug tatsächlich unterstützt.

[Übersicht der Fahrzeugdaten für Android Auto](https://developer.android.com/training/cars/apps/library/car-hardware-api) · [Tag- und Nachtmodus](https://developer.android.com/reference/androidx/car/app/CarContext#isDarkMode()) · [Android Auto in PrioCar](android-auto.md)
