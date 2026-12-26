# Luftbilder in der Satellitenansicht

Öffne **Kartenebenen → Satellit** und zoome bis zur Straße. Die Weltübersicht von [EOX](map-layers.md#verbindung-und-datenquellen) zeigt große Flächen gut. Wenn du sie vergrößerst, bleiben einzelne Gebäude oder Fahrstreifen oft unscharf. Für Deutschland fragt PrioCar deshalb in der Nähe amtliche, maßstabsgetreue Luftbilder ab. Je nach Landesdienst haben die Originalbilder typischerweise eine Bodenauflösung von 10 oder 20 Zentimetern. Das Aufnahmejahr kann schon zwischen benachbarten Straßen wechseln. Die Bilder zeigen keinen Live-Verkehr.

Auf der Karte bleiben Straßennamen, Route und Manöver sichtbar. Wenn du die Dachflächen direkt von oben betrachten möchtest, schalte **3D-Gebäude** aus. Bei fehlender Verbindung, einer Lücke im Landesbestand oder einer Störung kann die gröbere Übersicht sichtbar bleiben. Unter **Nur offline suchen und routen** verwendet PrioCar die Straßenkarte. Luftbilder sind kein Teil der Offlinepakete.

## Auflösung und Kartenbereiche

Ab App-Zoom 14 kann die Detailansicht die Länderbilder einblenden. Bei den typischen App-Zoomstufen 16 bis 18 lädt die Karte je Ausschnitt 512 × 512 Bildpunkte und zeichnet sie über 256 logische Pixel. Bei 53° nördlicher Breite entspricht das rechnerisch rund 72, 36 beziehungsweise 18 Zentimetern am Boden pro Bildpunkt. Die tatsächlich erkennbaren Details hängen außerdem von der Befliegung, dem Dienst, der Neigung und dem Display ab. Über Stufe 18 vergrößert die Karte die letzte Detailstufe.

Die Zuordnung zum Landesdienst geschieht auf dem Gerät. An einer Grenze kann eine Kachel mehrere Dienste benötigen. PrioCar schneidet die Bilder an vereinfachten Landesgrenzen zu. Bei abweichenden Grenzen, in Küstennähe und bei verschiedenen Aufnahmezeitpunkten sind sichtbare Übergänge möglich. Berlin und Brandenburg nutzen einen gemeinsamen Dienst. Bremen und Bremerhaven haben getrennte Bildebenen.

Online erhalten die betreffenden Dienste die IP-Adresse und standardisierte Kachelausschnitte. Daraus lässt sich auf die betrachtete Gegend schließen. Die Luftbildanfrage enthält keine zusätzliche GPS-Position, Route oder Zieladresse. Die App nutzt den Karten-Cache. Bei einem Dienstausfall kann die Detailansicht Lücken haben.

## Quellen und Nutzung

Tippe in der Satellitenansicht auf die Quellenzeile. Die Karte nennt die Dienstanbieter im Umkreis des angezeigten Ausschnitts. Die Liste mit den Bildnachweisen verlinkt auf die jeweiligen Dienstbeschreibungen. Diese enthalten die Angaben zu Auflösung, Aktualität und Nutzungsbedingungen.

Die Tabelle gibt den Stand des Datenbezugs 2026 wieder. PrioCar rechnet die Darstellung um, schneidet die Bilder zu, kombiniert Grenzbereiche und passt Helligkeit und Farben an. Hamburg nutzt die unbelaubte Aufnahme 2026. Bremen und Bremerhaven verwenden den Jahrgang 2025. Bei anderen Diensten hängt der Bildstand von der zuletzt bereitgestellten Befliegung ab.

| Landesdienst | Ebene | Quellenvermerk | Lizenz |
| --- | --- | --- | --- |
| [Baden-Württemberg](https://owsproxy.lgl-bw.de/owsproxy/ows/WMS_LGL-BW_ATKIS_DOP_20_C?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `IMAGES_DOP_20_RGB` | LGL-BW (2026) · www.lgl-bw.de | [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0) |
| [Bayern](https://geoservices.bayern.de/od/wms/dop/v1/dop20?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `by_dop20c` | Geobasisdaten: Bayerische Vermessungsverwaltung – www.geodaten.bayern.de (Daten verändert) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.de) |
| [Berlin und Brandenburg](https://isk.geobasis-bb.de/mapproxy/dop20c/service/wms?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `bebb_dop20c` | © GeoBasis-DE/LGB · © Geoportal Berlin | [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0) |
| [Bremen und Bremerhaven · DOP 2025](https://geodienste.bremen.de/wms_dop_lb?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `dop10_2025_HB / dop10_2025_BHV` | © GeoBasis-DE / Landesamt GeoInformation Bremen (2026) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.de) |
| [Hamburg · DOP 2026](https://geodienste.hamburg.de/wms_dop_zeitreihe_unbelaubt?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `dop_zeitreihe_unbelaubt` | Freie und Hansestadt Hamburg, Landesbetrieb Geoinformation und Vermessung (LGV) | [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0) |
| [Hessen](https://www.gds-srv.hessen.de/cgi-bin/lika-services/ogc-free-images.ows?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `he_dop20_rgb` | Hessische Verwaltung für Bodenmanagement und Geoinformation (HVBG) | freie Nutzung nach § 24 HVGG |
| [Mecklenburg-Vorpommern](https://www.geodaten-mv.de/dienste/adv_dop?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `mv_dop` | © GeoBasis-DE/M-V 2026 | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.de) |
| [Niedersachsen](https://opendata.lgln.niedersachsen.de/doorman/noauth/dop_wms?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `ni_dop20` | LGLN (2026) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.de) |
| [Nordrhein-Westfalen](https://www.wms.nrw.de/geobasis/wms_nw_dop?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `nw_dop_rgb` | Geobasis NRW | [dl-de/zero-2-0](https://www.govdata.de/dl-de/zero-2-0) |
| [Rheinland-Pfalz](https://geo4.service24.rlp.de/wms/rp_dop20.fcgi?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `rp_dop20` | ©GeoBasis-DE / LVermGeoRP (2026), dl-de/by-2-0, http://www.lvermgeo.rlp.de [Daten bearbeitet] | [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0) |
| [Saarland](https://geoportal.saarland.de/freewms/truedop?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `sl_dop20_rgb` | © GeoBasis DE/LVGL-SL (2026) | [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0) |
| [Sachsen](https://geodienste.sachsen.de/wms_geosn_dop-rgb/guest?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `sn_dop_020` | Quelle: GeoSN | [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0) |
| [Sachsen-Anhalt](https://www.geodatenportal.sachsen-anhalt.de/wss/service/ST_LVermGeo_DOP_WMS_OpenData/guest?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `lsa_lvermgeo_dop20_2` | © GeoBasis-DE / LVermGeo ST | [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0) |
| [Schleswig-Holstein](https://service.gdi-sh.de/WMS_SH_DOP20col_OpenGBD?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `sh_dop20_rgb` | © GeoBasis-DE/LVermGeo SH/CC BY 4.0 | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.de) |
| [Thüringen](https://www.geoproxy.geoportal-th.de/geoproxy/services/DOP?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities) | `th_dop` | © GDI-Th | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.de) |

Die Ländergrenzen basieren auf VG250-EW vom 31.12.2025, © BKG (2026), [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0), [Datenquellen](https://sgx.geodatenzentrum.de/web_public/gdz/datenquellen/datenquellen_vg_nuts.pdf). Der [Aufbereitungsschritt](../tools/aerial/build_aerial.py) rechnet die Landflächen in Web Mercator um, vereinfacht gemeinsame Grenzen und unterteilt sie in lokale Suchbereiche. Diese Grenzen dienen ausschließlich zur Auswahl und zum Zuschnitt der Bilder.

Weitere Hinweise zu den Quellen findest du bei der [Bayerischen Vermessungsverwaltung](https://www.geodaten.bayern.de/odd/m/3/html/faq.html), beim [Landesamt GeoInformation Bremen](https://www.geo.bremen.de/open-data-landingpage-15613), beim [LGV Hamburg](https://suche.transparenz.hamburg.de/dataset/luftbilder-hamburg-dop-zeitreihe-unbelaubt7), beim [LVGL Saarland](https://www.shop.lvgl.saarland.de/index.php?id=18&option=com_content&view=article), bei [GeoSN](https://www.landesvermessung.sachsen.de/allgemeine-nutzungsbedingungen-8954.html), beim [LVermGeo Sachsen-Anhalt](https://www.lvermgeo.sachsen-anhalt.de/de/gdp-open-data.html) und in der [Beschreibung des offenen Dienstes Schleswig-Holstein](https://www.distributions.informationgrid.eu/trefferanzeige?docuuid=2e38287e-5ccc-4562-a279-ae45060a5585).

Für das weltweite Mosaik gelten weiterhin die [Nutzungsbedingungen von EOX](https://cloudless.eox.at/license-non-commercial) für die nicht kommerzielle Nutzung unter CC BY-NC-SA 4.0. EOxCloudless https://cloudless.eox.at by EOX IT Services GmbH (Contains modified Copernicus Sentinel data 2025).
