# Fahrzeugdaten in PrioCar

PrioCar wählt die Datenquelle automatisch. Unter **Fahrt & Daten → Android Auto → Fahrzeugdaten** siehst du im Stand, welche Signale ankommen und wie aktuell sie sind. Die Übersicht funktioniert auch direkt auf einem Android-Radio. Es gibt keinen Schalter für die Betriebsart.

<img src="screens/vehicle-signals.png" width="32%" alt="Fahrzeugdaten mit USB-Tempo, offener Fahrertür, Beleuchtung und Restreichweite."> <img src="screens/vehicle-range.png" width="32%" alt="Bei 184 km Reichweite für 289 km Strecke stehen drei Tankstellen zur Auswahl."> <img src="screens/vehicle-detour.png" width="32%" alt="Vor dem Start zeigt die App die Fahrstrecke über die ausgewählte Tankstelle.">

Die Aufnahmen aus PrioCar 2.18.0 zeigen den [Android-Test](../android/app/src/androidTest/java/de/nabil/priocar/VehicleReplayTest.kt) mit simulierter Position in Hamburg, simulierten VW-PQ-Signalen und einer simulierten Reichweite über Android Auto. Die Suche und die Streckenberechnung nach Berlin liefen über Photon und OSRM. Die tatsächliche Zufahrt kann erheblich länger sein als der seitliche Abstand zur Route.

## Welche Verbindung verwendet die App?

| Betrieb | Datenquelle und Verhalten |
|---|---|
| Handy oder Tablet | Android-Ortung und Systemdesign. Ein kompatibler CAN-Empfänger am selben Gerät kann zusätzliche Daten liefern. |
| Direkt auf einem Android-Radio | Wie auf dem Handy. Wenn das Radio Androids Navigationstasten weiterreicht, zentriert **Navigate In** die Karte in Fahrtrichtung und **Navigate Out** nach Norden. **Navigate Next** liest den aktuellen Abbiegehinweis der Standardroute mit einer verfügbaren lokalen deutschen Stimme vor. Musik- und Telefontasten bleiben unverändert. |
| [Android Auto](android-auto.md) | Die App läuft auf dem Handy. Im verbundenen Hauptfenster von **PrioCar Navi** kann sie ab Car App API 3 freigegebenes Tempo und [Restreichweite](https://developer.android.com/reference/androidx/car/app/hardware/info/EnergyLevel) verwenden. Der Host gibt das Kartenfarbschema vor. Eine Medienkarte allein öffnet diese Schnittstelle nicht. Ein zusätzlicher CAN-Empfänger muss für das Handy erreichbar sein. |
| Android Automotive OS | Auf unterstützten Geräten liest die direkt installierte App die freigegebenen Eigenschaften für Tempo, Rückwärtsgang, Reichweite und dunklen Innenraum einzeln aus. Ein Autoradio mit normalem Android kann Android Auto anzeigen, ohne selbst Android Automotive OS zu verwenden. |

Die App braucht weiterhin eine aktuelle, ausreichend genaue Position. Für die Ortung, das Fahrzeugtempo, die Reichweite oder einen angeschlossenen USB-Adapter kann Android eine Berechtigung anfordern. Bei einer Ablehnung bleibt die Karte mit den übrigen verfügbaren Daten nutzbar. Änderungen an den Android-Berechtigungen gelten bei der nächsten Verbindung oder beim erneuten Öffnen der App.

## Tempoquelle

Das gemessene Tempo beschreibt deine Bewegung. Das rot umrandete Schild in der Fahransicht zeigt das [Tempolimit aus Kartendaten](planner.md#tempolimits). Der [Leistungsmodus](design.md#grafik-und-gps) bestimmt, wie oft PrioCar eine GPS-Messung anfordert.

Ab 2.22.1 hat das GPS-Tempo Vorrang. Dafür muss die Position aktuell sein und die gemeldete Unsicherheit der Geschwindigkeit darf höchstens 2 m/s betragen. Fehlt nur der Geschwindigkeitswert oder ist er zu ungenau, kann das Fahrzeug einspringen. Meldungen des Fahrzeugdienstes verfallen nach 2,2 Sekunden, CAN-Messungen spätestens nach einer halben Sekunde. Unter **Fahrzeugdaten** siehst du die aktive Quelle und gegebenenfalls die Ersatzquelle.

Fehlen beide Werte, zeigt die App **Tempo nicht verfügbar**. Eine fehlende Messung zählt nie als Stillstand. Zeigt eine Quelle deutliche Bewegung, reicht eine Null der anderen Quelle weder für den Ampelton noch für die automatische Nahansicht.

## Was ändert sich während der Fahrt?

* **Tempo** fließt in Ampelprognose, Stopperkennung und Raddrehung ein. Bei der freien Fahrt ohne aktive Zielführung kann ein einzelner Blinker zwei plausible Fahrbeziehungen desselben Knotens unterscheiden. Dafür müssen die Fahrtrichtung und eine Ortungsgenauigkeit von höchstens 12 m vorliegen. Eine solche Zuordnung bleibt ein Hinweis. Sie löst weder Ampelton noch Nahansicht noch Lernen aus.
* **Kurze GPS-Lücken** kann die Standardkarte bei laufender Route, aktuellem Fahrzeugtempo und gemessener Drehrate überbrücken. Zwischen 2,2 und 7 Sekunden nach dem letzten genauen Standort bewegt sich nur das geschätzte Kartensymbol, höchstens 85 m weit und bis 25 m vor einem Manöver oder Ziel. Die Schätzung endet bei unplausibler Richtung, über 18 m Unsicherheit oder nach 500 ms ohne aktuelle Messung. Damit werden weder der Routenfortschritt noch Ampeln oder Warnungen fortgeschrieben.
* **Rückwärtsgang** pausiert Fahrhinweise, Ampelton und Nahansicht. Die Route bleibt erhalten. Die App steuert weder die Rückfahrkamera noch das Fahrzeug.
* **Licht** kann die direkt installierte App abdunkeln. Fehlt ein Innenraumsignal, nutzt sie dafür nach Möglichkeit das Abblendlicht. Das dunkle Systemdesign bleibt auch bei ausgeschaltetem Abblendlicht erhalten. In der [3D-Ansicht](vehicles.md#licht-bei-nacht) ändern gemeldete Blinker, Bremse und Abblendlicht die Beleuchtung. Bei Nacht simuliert das Modell das Abblendlicht, solange keine Messung vorliegt. Eine ausdrückliche Aus-Meldung hat Vorrang. Fehlt der Lampenstatus, kann das [Bremslicht](vehicles.md#bremslicht) am Modell bei sinkender Geschwindigkeit aufleuchten. Diese Schätzung betrifft nur die Darstellung. Sie liefert keine Information über das Bremspedal.

## Türen und Heckklappe

PrioCar liest über den [VW-PQ-Empfänger](#experimenteller-can-empfang-für-vw-pq) die Schalter für Fahrertür, Beifahrertür, beide hinteren Türen und Heckklappe. Eine Verbindung zu Android Auto allein liefert diese Daten nicht. Unter **Fahrzeugdaten → Türen** siehst du die gemeldeten offenen Türen oder **Geschlossen** und das Alter der Meldung. Fehlt eine gültige Meldung, entfällt die Zeile.

Auf der Karte bewegt sich nur, was am [gewählten Modell](vehicles.md#innenraum-und-türen) vorhanden ist. Die Fahrertür liegt am Modell vorn links. Die Schalter melden offen oder geschlossen. Den Öffnungswinkel stellt PrioCar schematisch dar. Die App betätigt keine Türen oder Schlösser.

Für die Anzeige auf der Karte braucht PrioCar eine aktuelle Ortung mit höchstens 12 m Unsicherheit und ein gemessenes Tempo von höchstens 1,5 km/h. Bei Bewegung, Rückwärtsgang, widersprüchlichem Tempo oder fehlenden Daten verschwindet der Hinweis. Bleibt die Aktualisierung aus, verwirft die Kartenansicht den letzten Türzustand nach 600 ms. Auch dann kehrt das Modell in die geschlossene Stellung zurück. **Prüfe die Türen am Fahrzeug selbst.** Im Hamburg-Beispiel gibt es keine Türanimation.

## Weiterfahren und Parkplatz

Mit aktivem Zielverlauf merkt sich PrioCar bei einer Unterbrechung das Ziel und die noch offenen [Zwischenstopps](planner.md#unterwegs) ohne Zeitlimit auf dem Gerät. In der App und in der Android-Auto-Suche kannst du es erneut auswählen. Die Route wird von der aktuellen Position berechnet. Für die Fortsetzung wird kein Fahrtverlauf gespeichert.

Nach einer Fahrt mit mindestens 8 km/h und einem bestätigten Halt von mindestens drei Sekunden kann das Trennen einer erkannten Fahrzeugverbindung den letzten Parkplatz ohne Zeitlimit vormerken. Ein Verbindungsabbruch während der Fahrt genügt nicht. Das Löschen oder Pausieren des Verlaufs entfernt beide Vorschläge.

## Reichweite und Zwischenstopp

PrioCar prüft beim Start der Standardroute im Stand eine vom Auto gemeldete Restreichweite, die jünger als 60 Sekunden ist. Die Planungsreserve beträgt 10 % der Strecke, mindestens 20 km. Ist die Reserve knapp, kannst du direkt fahren oder einen Tank- oder Ladestopp prüfen. Ohne bekannte Antriebsart stehen beide Suchen zur Wahl. Die App rechnet einen Tankstand in Prozent nicht in Kilometer um.

Mit **Tankstopp hinzufügen** kannst du am Handy auch mit weiteren Zwischenstopps oder ohne Reichweitenwarnung die [Tankstellenkarte](planner.md#tankstellen-auf-der-karte) öffnen. Bei knapper Reichweite führt auch **Tankstellen auf der Karte** dorthin.

Die getrennte Suche **Tankstellen suchen** oder **Ladepunkte suchen** bei knapper Reichweite ist auf die Route ohne weitere Zwischenstopps ausgelegt. Erst auf Wunsch erhält Photon einen auf 0,02° gerundeten Streckenpunkt. Die App berücksichtigt Stationen bis 1,5 km seitlich der Route. Am Handy lassen sich bis zu vier Treffer prüfen. Android Auto schlägt nach der Suchentscheidung einen Stopp vor. Zur Prüfung der Fahrstrecke erhält je nach [Routenoptionen](route-options.md#routenoptionen-festlegen) OSRM oder Valhalla bei FOSSGIS den Start, den gewählten Zwischenstopp und das ursprüngliche Ziel. Erst nach Bestätigung beginnt die Fahrt über die Station. Im Offlinebetrieb bleibt der direkte Start möglich. Öffnung, Kraftstoff, Stecker und Verfügbarkeit sind ungeprüft.

Auf dem Handy ordnet **Gesamtzeit vergleichen** die Stationen nach der Zusatzzeit für die gesamte Fahrt. Unter **Tanken und Warten** oder **Laden und Warten** kannst du die erwarteten Minuten je Station eintragen. Das ändert die Sortierung ohne weitere Abfrage. Für den Vergleich können Start, Stationen und Ziel an Google Maps bei [aktivierter Routes API](navigation.md#verkehr-und-routes-api-einrichten) oder an den jeweiligen Online-Router gehen. Die Prüfung vor dem Start verwendet die tatsächlich berechnete Zufahrt zur gewählten Station.

## Experimenteller CAN-Empfang für VW PQ

Der Leser in PrioCar kommt ohne Software des Radioherstellers aus. Er benötigt einen tatsächlichen Zugang zu den passenden CAN-Telegrammen. Der [Golf VI verfügt über getrennte Datenbusse](https://esperformance.net/ssp/vw/SSP_423_DE.pdf#page=66). Ein Adapter für die Lenkradtasten, der Infotainment-Bus oder eine Diagnosebuchse allein garantieren keinen Empfang auf dem Antriebsbus.

* **SocketCAN** funktioniert mit einer bereits aktiven und für die App freigegebenen Linux-Schnittstelle `can0` oder `can1`. Der Leser ändert keine Systemeinstellungen, konfiguriert keinen Bus und hat keine Sendefunktion.
* **USB** unterstützt einen einzelnen einkanaligen, kompatiblen [candleLight-Empfänger](https://github.com/candle-usb/candleLight_fw) mit der USB-Kennung `1d50:606f`, klassischem CAN und 500 kbit/s. Das Android-Gerät muss USB-Host sein. Die App prüft die unterstützten Funktionen und fordert am Adapter ausschließlich den Mithörmodus an. Fehlt dieser Modus, bricht sie ab. Das Verhalten der Hardware hängt von deren Firmware ab. Ein generischer OBD-Bluetooth-Adapter ist dafür ungeeignet.
* Die App verwendet weder Root-Rechte noch Diagnoseabfragen. Sie sendet keine CAN-Nachrichten. Die USB-Steueranfragen dienen der lokalen Adaptereinrichtung. Es gibt keine Aufzeichnung von Rohtelegrammen und keinen Upload von Busdaten. Bestehende lokal aktivierte Fahrtberichte können das ausgewählte Tempo berücksichtigen.
* Ist keine Schnittstelle sichtbar, bleibt die normale Ortung aktiv. Ob der jeweilige Fahrzeugtyp und die vorliegende Ausstattung diese Signale liefern, muss für das konkrete Fahrzeug geprüft werden. Der Leser ist mit simulierten Telegrammen getestet. Die App bietet keine Anleitung zum Eingriff in die Fahrzeugverkabelung.

### So prüft der Leser die Daten

Der [Decoder](../android/app/src/main/kotlin/de/nabil/priocar/PqSignals.kt) verwendet die veröffentlichten [VW-PQ-Signaldefinitionen](https://github.com/commaai/opendbc/blob/master/opendbc/dbc/vw_pq.dbc) für `Bremse_1`, `Bremse_3`, `Bremse_5` und `Gate_Komf_1`. Er nimmt nur Standard-Datenframes mit acht Nutzbytes an. Vor der ersten Anzeige müssen der fortlaufende Zähler und mehrere unabhängige Messungen von Fahrzeug- und Raddrehzahl über mindestens 160 ms zusammenpassen. Diagnose-, Ersatz- und unplausible Werte werden verworfen. Die Drehrate erfordert einen gültigen Zähler und eine passende Prüfsumme. Licht, Türzustand und Rückfahrsignal erfordern wiederholte Gateway-Nachrichten. Die Erkennung ist eine Plausibilitätsprüfung und bestätigt keinen bestimmten Fahrzeugtyp.

[Android-Auto-Fahrzeugdaten](https://developer.android.com/training/cars/apps/library/car-hardware-api) · [Android Automotive OS](https://developer.android.com/reference/android/car/VehiclePropertyIds) · [Android-USB-Host](https://developer.android.com/develop/connectivity/usb/host) · [SocketCAN](https://docs.kernel.org/networking/can.html) · [USB-Protokoll](https://github.com/torvalds/linux/blob/master/drivers/net/can/usb/gs_usb.c) · [Tests](checks.md#version-2180)
