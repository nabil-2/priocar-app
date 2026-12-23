# Wo zeigt PrioCar Ampelphasen?

Katalogstand 22. Dezember 2026

PrioCar bezieht Live-Meldungen aus [Traffic Lights Data Hamburg](https://suche.transparenz.hamburg.de/dataset/traffic-lights-data-hamburg6). Der [Katalog](../assets/drive/hamburg.json) enthält **522 Kreuzungen**. Die Meldungen können sich um mehrere Sekunden verzögern oder ausfallen. Das nächste Grünfenster schätzt PrioCar selbst. Bei der Fahrt nutzt die App für die aktuelle Zufahrt die [laufenden Schaltmeldungen und eine zusätzliche Abfrage alle 500 ms](forecast.md#wann-sieht-priocar-einen-wechsel). Der Hamburger Dienst erhält dabei die Kennung der jeweiligen Signalgruppe.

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

[Audi](https://www.audi-mediacenter.com/en/press-releases/audi-networks-with-traffic-lights-in-duesseldorf-12516/download) führte die Ampelinformation in Ingolstadt und Düsseldorf ein. Die Angaben zum nächsten Grün und zur passenden Geschwindigkeit sind Teil eines vernetzten Dienstes. Der Zugang zu einer normalen Straßenkarte oder einem Verkehrslagebericht reicht für diese Vorhersagen nicht aus.

Düsseldorf dokumentiert [Audis Ampelinfo Online](https://www.duesseldorf.de/medienportal/pressedienst-einzelansicht/pld/jetzt-kommt-die-ampelinfo-online). Für ausgewählte Ampeln in [Hannover](https://www.trafficpilot.eu/post/trafficpilot-in-hannover-eingefuhrt) und [Lübeck](https://www.luebeck.de/de/stadtentwicklung/viaaflow) gibt es Prognosen von [trafficpilot](https://www.trafficpilot.eu/faq). PrioCar hat über diese Dienste keinen Zugang zu den Signalen. [Berlin](https://www.berlin.de/weniger-dicke-luft/projekte-und-massnahmen/veloflow/) nutzt Anzeigen für den Radverkehr. [PrioBike Dresden](https://github.com/priobike/priobike-traffic-lights-dresden) beschreibt simulierte Schaltungen und Testampeln.

## Weitere Quellen geprüft am 22. Dezember 2026

Für eine Anzeige braucht PrioCar den aktuellen Zustand der Signalgruppe und ihre Zuordnung zur eigenen Fahrspur. Bei diesen Angeboten fehlt mindestens eine Voraussetzung für den direkten Abruf ohne Freischaltung.

| Quelle | Ergebnis der Prüfung |
|---|---|
| Deutschland | [Ingolstadt](https://www.ingolstadt.de/output/download.php?fid=3052.2626.1.PDF) beschreibt Schaltzustände, Haltelinien und Fahrspuren. Die Stadt richtet dafür FTP-Zugänge mit fester IP-Adresse ein. [Jena](https://smartcity.jena.de/5g/teilprojekt-informative-lichtsignalanlage) leitet die Echtzeitdaten des 5G-Projekts an Berechtigte weiter. |
| Belgien | [Mobilidata](https://documentation.mobilidata.be/docs/doc/Messages/SPATEM) kombiniert Schaltzustände und Prognosen (SPATEM) mit der Kreuzungsgeometrie (MAPEM). Der Zugang ist kostenlos, erfordert aber eine [Vereinbarung und Freigabe je Anwendungsfall](https://documentation.mobilidata.be/docs/doc/Onboarding). Für die Live-Verbindung ist ein [TLS-Clientzertifikat](https://documentation.mobilidata.be/docs/doc/Onboarding) erforderlich. Der Datenserver des [Antwerpener Pilotprojekts](https://opentrafficlights.org/) war bei der Prüfung nicht erreichbar. |
| Niederlande | Über [UDAP](https://monotch.com/implementation/udap/) sind intelligente Ampeln landesweit angebunden. Für den direkten Anschluss eines Dienstes verlangt das [DMI-Handbuch, Abschnitt 3.6](https://dmi-ecosysteem.nl/wp-content/uploads/2023/12/De-iVRI-en-stedelijk-verkeer-in-het-DMI-ecosysteem.pdf#page=9) einen Test und eine Zertifizierung. |
| USA | [Florida DOT](https://www.fdot.gov/traffic/teo-divisions.shtm/cmt/cmtp-depot) stellt Signalphasen und Kreuzungsgeometrie über DEPOT bereit. Die [Zugangsbedingungen](https://fdotwww.blob.core.windows.net/sitefinity/docs/default-source/traffic/fdot-v2x-dep-conops_07-03-2024.pdf) sehen eine Freigabe und einen API-Schlüssel vor. Aus [Tampa](https://catalog.data.gov/dataset/tampa-cv-pilot-signal-phasing-and-timing-spat-sample) gibt es öffentliche Beispieldaten. |
| OpenTrafficMap | Der [öffentliche Katalog](https://data.opentrafficmap.org/catalog.json) enthielt SPATEM und MAPEM als Tagesarchive bis zum 21. Dezember 2026. Der [dokumentierte Live-Zugang](https://wiki.opentrafficmap.org/en:software:mqtt) ist auf den eigenen Empfänger beschränkt. |
| Weitere Städte und Länder | [Tampere](https://wiki.itsfactory.fi/index.php/Tampere_traffic_lights_API) erlaubt nur Serverzugriffe und nennt Verkehrsmengen, Warteschlangen und Wartezeiten. Die [Schweizer Plattform](https://data.opentransportdata.swiss/dataset/trafficlights-road-dynamic) liefert unter anderem den Grünzeitanteil. [Seoul](https://t-data.seoul.go.kr/dataprovide/trafficdataviewopenapi.do?data_id=10381) bietet aktuelle Signalzustände und Restzeiten an. Die letzten beiden Schnittstellen erfordern einen API-Schlüssel. |

## Weitere Datenquellen anbinden

Für die geprüften Angebote der Mobilithek braucht der automatische Abruf ein aktives Abonnement und ein gültiges **Maschinenzertifikat** der Organisation. Die Mobilithek prüft beides beim Zugriff. Das Zertifikat beantragt die Verwaltung der Organisation über das Portal. Siehe [Technische Schnittstellenbeschreibung, Kapitel 8](https://mobilithek.info/cms/assets/4e077c39-e6d1-4206-a3ec-f95911487fec?download=#page=87). Die Option für einen [manuellen Download ohne Anmeldung](https://mobilithek.info/blog/release-august-2026) betrifft einzelne freigegebene Abrufe.

* [Düsseldorf](https://mobilithek.info/offers/969262322266595328) beschreibt [OCIT-C-Prozessdaten](https://mobilithek.info/mdp-api/files/aux/969262322266595328/TrafficLightData_00-01-00.pdf) im typischen Abstand von zwei Sekunden. Jedes Paket enthält die Änderungen seit dem letzten Versand. Für die XML-Schemata verlangt die [OCIT Developer Group](https://www.ocit.org/) eine eigene Nutzungsvereinbarung. Die Dokumentation verweist dafür auf einen kostenfreien Bezug nach Unterzeichnung.
* [Leipzig](https://mobilithek.info/offers/867382417992605696), [Hessen Mobil](https://mobilithek.info/offers/110000000002867001), [Düsseldorf](https://mobilithek.info/offers/110000000002040001) und [Kassel](https://mobilithek.info/offers/110000000002321000) bieten minütliche Schaltzeitprognosen an.
* [München](https://mobilithek.info/offers/110000000002832000) liefert abgeschlossene Umläufe im Abstand von rund 90 Sekunden. Aktuelle Signalzustände fehlen.

Nach einer Freigabe müssen die Signalgruppen den Haltelinien und Fahrtrichtungen zugeordnet werden, etwa mit den [Leipziger Haltelinien](https://mobilithek.info/offers/867380643583909888). Vor der Anzeige sind Zeitstempel, Verzögerungen und Ausfälle zu prüfen. Prognosen und gemessene Schaltungen müssen unterscheidbar bleiben.
