# Wo zeigt PrioCar Ampelphasen?

Stand 21. Dezember 2026

PrioCar bezieht Live-Meldungen aus [Traffic Lights Data Hamburg](https://suche.transparenz.hamburg.de/dataset/traffic-lights-data-hamburg6). Der [Katalog](../assets/drive/hamburg.json) enthält **522 Kreuzungen**. Die Meldungen können sich um mehrere Sekunden verzögern oder ausfallen. Das nächste Grünfenster schätzt PrioCar selbst.

Öffne über das Reglersymbol in der Suchleiste **Fahrt & Daten**. Tippe unter **Ampeln** auf **Abdeckung prüfen**. Wähle eine Stadt oder suche nach einem Straßennamen. Tippe auf die Kreuzung und dann bei der gewünschten Signalgruppe auf **Abrufen**. Jede Abfrage zeigt eine Momentaufnahme. Die Suche selbst läuft offline.

<img src="screens/coverage.png" width="31%" alt="Verzeichnis der angebundenen Kreuzungen"> <img src="screens/norderstedt.png" width="31%" alt="Abruf am Krohnstieg bei Norderstedt"> <img src="screens/schenefeld.png" width="31%" alt="Abruf am Engelbrechtweg bei Schenefeld">

Die Aufnahmen aus PrioCar 2.1.0 vom 21. Dezember 2026 zeigen echte Einzelabfragen auf einem Android-16-Emulator. Die Messdaten stammen von der Freien und Hansestadt Hamburg, zuständige Behörde – Landesbetrieb Straßen, Brücken und Gewässer, unter der [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0).

Auch an der Landesgrenze lieferten drei geprüfte Datenströme Signalwechsel. Die Links zeigen jeweils die letzten vier Meldungen einer Signalgruppe.

| Grenzbereich | Kreuzung | Knoten und Live-Daten |
|---|---|---|
| Norderstedt | Niendorfer Straße / Zu- und Abfahrt UFU | [2256](https://tld.iot.hamburg.de/v1.1/Datastreams%2871436%29/Observations?$top=4&$orderby=phenomenonTime%20desc&$select=phenomenonTime,resultTime,result) |
| Norderstedt | Krohnstieg / Niendorfer Straße / Busanlage | [1738](https://tld.iot.hamburg.de/v1.1/Datastreams%2871673%29/Observations?$top=4&$orderby=phenomenonTime%20desc&$select=phenomenonTime,resultTime,result) |
| Schenefeld | Luruper Hauptstraße / Engelbrechtweg | [783](https://tld.iot.hamburg.de/v1.1/Datastreams%2820906%29/Observations?$top=4&$orderby=phenomenonTime%20desc&$select=phenomenonTime,resultTime,result) |

Diese drei Knoten zählen zu den 522. Für weitere Stadtgebiete konnte kein frei abrufbarer Live-Datenstrom mit passender Fahrspurzuordnung bestätigt werden.

## Andere Dienste

Düsseldorf dokumentiert [Audis Ampelinfo Online](https://www.duesseldorf.de/medienportal/pressedienst-einzelansicht/pld/jetzt-kommt-die-ampelinfo-online). Für ausgewählte Ampeln in [Hannover](https://www.trafficpilot.eu/post/trafficpilot-in-hannover-eingefuhrt) und [Lübeck](https://www.luebeck.de/de/stadtentwicklung/viaaflow) gibt es Prognosen von [trafficpilot](https://www.trafficpilot.eu/faq). PrioCar hat über diese Dienste keinen Zugang zu den Signalen. [Berlin](https://www.berlin.de/weniger-dicke-luft/projekte-und-massnahmen/veloflow/) nutzt Anzeigen für den Radverkehr. [PrioBike Dresden](https://github.com/priobike/priobike-traffic-lights-dresden) beschreibt simulierte Schaltungen und Testampeln.

## Weitere Datenquellen anbinden

Die geprüften Angebote der Mobilithek erfordern für den automatischen Abruf ein freigegebenes Abonnement.

* [Düsseldorf](https://mobilithek.info/offers/969262322266595328) beschreibt [OCIT-C-Prozessdaten](https://mobilithek.info/mdp-api/files/aux/969262322266595328/TrafficLightData_00-01-00.pdf) im typischen Abstand von zwei Sekunden.
* [Leipzig](https://mobilithek.info/offers/867382417992605696), [Hessen Mobil](https://mobilithek.info/offers/110000000002867001), [Düsseldorf](https://mobilithek.info/offers/110000000002040001) und [Kassel](https://mobilithek.info/offers/110000000002321000) bieten minütliche Schaltzeitprognosen an.
* [München](https://mobilithek.info/offers/110000000002832000) liefert abgeschlossene Umläufe im Abstand von rund 90 Sekunden. Aktuelle Signalzustände fehlen.

Nach einer Freigabe müssen die Signalgruppen den Haltelinien und Fahrtrichtungen zugeordnet werden, etwa mit den [Leipziger Haltelinien](https://mobilithek.info/offers/867380643583909888). Vor der Anzeige sind Zeitstempel, Verzögerungen und Ausfälle zu prüfen. Prognosen und gemessene Schaltungen müssen unterscheidbar bleiben.
