# Fahrzeugdaten in PrioCar 2.16.0

PrioCar wählt die Datenquelle automatisch. Am Gerät kannst du unter **Fahrt & Daten → Android Auto → Fahrzeugdaten** im Stand nachsehen, welche Signale ankommen. Dieser Eintrag funktioniert auch direkt auf einem Android-Radio, ohne Android Auto. Es gibt keinen Schalter für die Betriebsart.

<img src="screens/vehicle-source.png" width="32%" alt="Der simulierte USB-Empfang zeigt Tempo, Licht und Rückwärtsgang."> <img src="screens/vehicle-gps.png" width="32%" alt="Nach dem Trennen zeigt die App GPS als Quelle und blendet die Leuchten aus.">

Die Aufnahmen zeigen denselben [Test im Android-16-Emulator](../android/app/src/androidTest/java/de/nabil/priocar/VehicleReplayTest.kt). Position und VW-PQ-Signale sind simuliert. Links meldet das Fahrzeug 0 km/h und eingeschaltetes Abblend- und Bremslicht. Rechts ist die Verbindung getrennt. Das Tempo kommt jetzt aus der Ortung. Die Zuordnung zu einem tatsächlichen Auto erfordert einen Test mit dessen Hardware.

## Welche Verbindung verwendet die App?

| Betrieb | Datenquelle und Verhalten |
|---|---|
| Handy oder Tablet | Android-Ortung und Systemdesign. Ein kompatibler CAN-Empfänger am selben Gerät kann zusätzliche Daten liefern. |
| Direkt auf einem Android-Radio | Wie auf dem Handy. Wenn das Radio Androids Navigationstasten weiterreicht, zentriert **Navigate In** die freie Karte in Fahrtrichtung und **Navigate Out** nach Norden. Musik- und Telefontasten bleiben unverändert. |
| [Android Auto](android-auto.md) | Die App läuft auf dem Handy. Im verbundenen Hauptfenster von **PrioCar Navi** kann sie ab Car App API 3 das vom Fahrzeug gemessene Tempo verwenden. Das Fahrzeug gibt das Kartenfarbschema vor. Eine Medienkarte allein öffnet diese Schnittstelle nicht. Ein zusätzlicher CAN-Empfänger muss für das Handy erreichbar sein. |
| Android Automotive OS | Auf unterstützten Geräten ab Android 10 liest die direkt installierte App die freigegebenen Eigenschaften für Tempo, Rückwärtsgang und dunklen Innenraum einzeln aus. Ein Autoradio mit normalem Android kann Android Auto anzeigen, ohne selbst Android Automotive OS zu verwenden. |

Die App braucht weiterhin eine aktuelle, ausreichend genaue Position. Für die Ortung, das Fahrzeugtempo oder einen angeschlossenen USB-Adapter kann Android eine Berechtigung anfordern. Bei einer Ablehnung bleibt die Karte mit den übrigen verfügbaren Daten nutzbar. Änderungen an den Android-Berechtigungen gelten bei der nächsten Verbindung oder beim erneuten Öffnen der App.

Das aktuelle Tempo des Fahrzeugdienstes hat Vorrang. Bleibt es für 2,2 Sekunden aus, verwendet PrioCar eine gültige CAN-Messung oder die Android-Ortung. CAN-Messungen verfallen spätestens nach einer halben Sekunde. Eine fehlende Meldung zählt nie als neuer Stillstand. Deutliche Bewegung laut Ortung verhindert den Ampelton und die Nahansicht auch bei einem fälschlich gemeldeten Fahrzeugtempo von null.

## Was ändert sich während der Fahrt?

* **Tempo** fließt in die Ampelprognose, Stopperkennung und Raddrehung ein. Fahrzeugdaten erzeugen keine neuen GPS-Punkte. Die App setzt eine Strecke bei Positionsverlust nicht blind fort.
* **Rückwärtsgang** oder ein entsprechendes Rückfahrsignal unterdrückt die automatische Nahansicht und den Ampelton. PrioCar schaltet keine Kamera und greift nicht in die Steuerung des Autos ein.
* **Licht** kann die direkt installierte App abdunkeln. Bei fehlendem Innenraumsignal nutzt PrioCar dafür, sofern vorhanden, das Abblendlicht. Das dunkle Systemdesign bleibt auch bei ausgeschaltetem Abblendlicht erhalten.
* **Blinker, Bremslicht und Abblendlicht** sind bei passenden Signalen am gewählten [3D-Modell](vehicles.md) zu sehen. Blinken allein bestimmt keine Fahrspur oder Ampel. Die tatsächliche Ampel und die Anzeigen im Fahrzeug sind maßgeblich.

## Experimenteller CAN-Empfang für VW PQ

Der Leser in PrioCar kommt ohne Software des Radioherstellers aus. Er benötigt einen tatsächlichen Zugang zu den passenden CAN-Telegrammen. Der [Golf VI verfügt über getrennte Datenbusse](https://esperformance.net/ssp/vw/SSP_423_DE.pdf#page=66). Ein Adapter für die Lenkradtasten, der Infotainment-Bus oder eine Diagnosebuchse allein garantieren keinen Empfang auf dem Antriebsbus.

* **SocketCAN** funktioniert mit einer bereits aktiven und für die App freigegebenen Linux-Schnittstelle `can0` oder `can1`. Der Leser ändert keine Systemeinstellungen, konfiguriert keinen Bus und hat keine Sendefunktion.
* **USB** unterstützt einen einzelnen einkanaligen, kompatiblen [candleLight-Empfänger](https://github.com/candle-usb/candleLight_fw) mit der USB-Kennung `1d50:606f`, klassischem CAN und 500 kbit/s. Das Android-Gerät muss USB-Host sein. Die App prüft die unterstützten Funktionen und fordert am Adapter ausschließlich den Mithörmodus an. Fehlt dieser Modus, bricht sie ab. Das Verhalten der Hardware hängt von deren Firmware ab. Ein generischer OBD-Bluetooth-Adapter ist dafür ungeeignet.
* Die App verwendet weder Root-Rechte noch Diagnoseabfragen. Sie sendet keine CAN-Nachrichten. Die USB-Steueranfragen dienen der lokalen Adaptereinrichtung. Es gibt keine Aufzeichnung von Rohtelegrammen und keinen Upload von Busdaten. Bestehende lokal aktivierte Fahrtberichte können das ausgewählte Tempo berücksichtigen.
* Ist keine Schnittstelle sichtbar, bleibt die normale Ortung aktiv. Ob der jeweilige Fahrzeugtyp und die vorliegende Ausstattung diese Signale liefern, muss für das konkrete Fahrzeug geprüft werden. Der Leser ist mit simulierten Telegrammen getestet. Die App bietet keine Anleitung zum Eingriff in die Fahrzeugverkabelung.

### So prüft der Leser die Daten

Der [Decoder](../android/app/src/main/kotlin/de/nabil/priocar/PqSignals.kt) verwendet die veröffentlichten [VW-PQ-Signaldefinitionen](https://github.com/commaai/opendbc/blob/master/opendbc/dbc/vw_pq.dbc) für `Bremse_1`, `Bremse_3` und `Gate_Komf_1`. Er nimmt nur Standard-Datenframes mit acht Nutzbytes an. Vor der ersten Anzeige müssen der fortlaufende Zähler und mehrere unabhängige Messungen von Fahrzeug- und Raddrehzahl über mindestens 160 ms zusammenpassen. Diagnose-, Ersatz- und unplausible Werte werden verworfen. Licht und Rückfahrsignal erfordern außerdem wiederholte Gateway-Nachrichten. Die Erkennung ist eine Plausibilitätsprüfung und bestätigt keinen bestimmten Fahrzeugtyp.

[Android-Auto-Fahrzeugdaten](https://developer.android.com/training/cars/apps/library/car-hardware-api) · [Android Automotive OS](https://developer.android.com/reference/android/car/VehiclePropertyIds) · [Android-USB-Host](https://developer.android.com/develop/connectivity/usb/host) · [SocketCAN](https://docs.kernel.org/networking/can.html) · [USB-Protokoll](https://github.com/torvalds/linux/blob/master/drivers/net/can/usb/gs_usb.c) · [Tests](checks.md#version-2160)
