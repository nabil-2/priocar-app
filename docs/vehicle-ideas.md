# Verbindung zum Auto

Stand 2.21.0. PrioCar prüft die verfügbaren Signale automatisch. Die zehn Vorschläge sind je nach Hardware und Betriebsart nutzbar. Die [Übersicht der Fahrzeugdaten](vehicle-inputs.md) beschreibt Voraussetzungen, Grenzen und die Darstellung im Stand.

Bei **Android Auto** läuft die App auf dem Handy. Das Radio entscheidet mit, welche Daten es an Android Auto liefert. Bei **direkter Installation** läuft die App auf dem Android-Radio. Ein eingebauter CAN-Decoder kann Werte für die vorinstallierte Fahrzeuganzeige liefern, ohne anderen Apps Zugriff zu geben.

## Welche Funktionen stehen zur Verfügung?

| Funktion | Über Android Auto | Direkt auf dem Android-Radio |
|---|---|---|
| 1. **Messwerte prüfen** | Im Stand unter **Fahrzeugdaten** am Handy Quelle, Berechtigungen und Alter der Daten prüfen. | Dieselbe Übersicht am Radio, auch ohne Android Auto. Fehlende Messwerte bleiben von null unterscheidbar. |
| 2. **Halt und Anfahren** | Bei fehlendem GPS-Tempo kann der Host eine [Ersatzmessung](vehicle-inputs.md#tempoquelle) für Stopperkennung und Raddrehung liefern. | GPS-Tempo oder ersatzweise freigegebenes Fahrzeugtempo. Ein Widerspruch zur Ortung sperrt Ampelton und Nahansicht. |
| 3. **Blinker als Ampelhinweis** | Ein VW-PQ-Empfänger am Handy kann bei mehrdeutiger Zuordnung in der freien Fahrt helfen. | Dieselbe Auswertung am Radio. Eine aktive Route hat Vorrang. Warnblinker zählen nicht. |
| 4. **Kurze GPS-Lücken** | Bei aktuellem Tempo und gemessener Drehrate kann die Karte die Position auf der Standardroute kurz schätzen. | Dieselben Grenzen. Der VW-PQ-Empfänger muss auch die Drehrate liefern. |
| 5. **Ruhe beim Einparken** | Rückfahrsignal über Zusatzquelle. Hinweise und Nahansicht pausieren, die Route bleibt erhalten. | Rückfahrsignal über VW PQ oder unterstütztes Android Automotive OS. Das Radio behält die Kontrolle über die Kamera. |
| 6. **Navigationstasten** | Die Bedienung erfolgt über die vom Host angebotenen Aktionen. | Mit durchgereichten Navigationstasten die Karte zentrieren oder einen Abbiegehinweis wiederholen. Musik- und Telefontasten bleiben frei. |
| 7. **Fahrt fortsetzen und Parkplatz** | Offenes Ziel in der Suche anbieten. Nach Fahrt und Halt beim Trennen die Parkposition lokal vormerken. | Dieselbe Funktion mit erkennbarer Verbindung. Der Zielverlauf steuert beide Vorschläge. |
| 8. **Reichweite bis zum Ziel** | Bei knapper gemeldeter Reichweite einen Tank- oder Ladestopp prüfen und vor dem Start bestätigen. | Bei verfügbarer Restreichweite über Android Automotive OS. Mehrere Stationen und Fahrstrecken lassen sich vor der Auswahl prüfen. |
| 9. **Tag und Nacht** | Der Host gibt das Farbschema vor. | Systemdesign, Innenraumhelligkeit oder empfangenes Abblendlicht. |
| 10. **Licht am 3D-Modell** | [Beleuchtete Modelle](vehicles.md#licht-bei-nacht) mit festem Blickwinkel beim Ampelstopp. Die Rundfahrt setzt eine Parkfreigabe voraus. | Lichtkegel, Rücklichter und bei passenden Signalen Blinker. Die App zeigt gemeldete offene Türen im Stand an. |

Die Bremsleuchten am [Modell](vehicles.md) folgen auf beiden Anzeigen dem gemeldeten Schaltzustand. Fehlt das Signal, leuchten sie kurz auf, wenn Fahrzeugtempo oder GPS eine deutliche Verzögerung zeigen.

## Grenzen und Vorbereitung

* Zuerst im geparkten Fahrzeug Modell, Firmware, MCU-Version und Decoder-Typ prüfen. Beobachten, welche Werte die Fahrzeug-App bei Licht, Blinker oder offener Tür anzeigt. Für die App anschließend die dokumentierten Leserechte prüfen. Fahrzeugkonfiguration und Verkabelung bleiben unverändert.
* Nur aktuelle Messwerte auswerten. Bei Ausfall der Zusatzquelle zur Android-Ortung zurückkehren. Ein Blinker allein entscheidet nie, welche Ampel gilt.
* Eine weitere Möglichkeit ist ein kompatibler, nur lesend verwendeter Adapter am Gerät, auf dem PrioCar läuft. Vor der Anschaffung prüfen, ob der Adapter den benötigten Wert für das konkrete Fahrzeug tatsächlich unterstützt.

[Übersicht der Fahrzeugdaten für Android Auto](https://developer.android.com/training/cars/apps/library/car-hardware-api) · [Tag- und Nachtmodus](https://developer.android.com/reference/androidx/car/app/CarContext#isDarkMode()) · [Android Auto in PrioCar](android-auto.md)
