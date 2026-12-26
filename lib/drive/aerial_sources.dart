/// The date is the year of retrieval, not necessarily the flight year.
/// Keep these links in sync with AerialProvider and docs/aerial.md.
List<(String, String, String)> aerialSources(int year) => [
  (
    'Luftbilder der Länder · Bearbeitung',
    'Ausschnitt, Farbgebung und Grenzzuschnitt angepasst. Das Bezugsjahr kann vom Aufnahmejahr abweichen. Die Landesdienste erhalten die Kartenkacheln.',
    'https://github.com/nabil-2/priocar-app/blob/dev/docs/aerial.md',
  ),
  (
    'Luftbilder · Baden-Württemberg',
    'LGL-BW ($year) · www.lgl-bw.de · dl-de/by-2-0 · bearbeitet',
    'https://owsproxy.lgl-bw.de/owsproxy/ows/WMS_LGL-BW_ATKIS_DOP_20_C?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Bayern',
    'Geobasisdaten: Bayerische Vermessungsverwaltung – www.geodaten.bayern.de (Daten verändert) · CC BY 4.0 · bearbeitet',
    'https://geoservices.bayern.de/od/wms/dop/v1/dop20?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Berlin und Brandenburg',
    '© GeoBasis-DE/LGB · © Geoportal Berlin · dl-de/by-2-0 · bearbeitet',
    'https://isk.geobasis-bb.de/mapproxy/dop20c/service/wms?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Bremen und Bremerhaven · DOP 2025',
    '© GeoBasis-DE / Landesamt GeoInformation Bremen ($year) · CC BY 4.0 · bearbeitet',
    'https://geodienste.bremen.de/wms_dop_lb?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Hamburg · DOP 2026',
    'Freie und Hansestadt Hamburg, Landesbetrieb Geoinformation und Vermessung (LGV) · dl-de/by-2-0 · bearbeitet',
    'https://geodienste.hamburg.de/wms_dop_zeitreihe_unbelaubt?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Hessen',
    'Hessische Verwaltung für Bodenmanagement und Geoinformation (HVBG) · freie Nutzung nach § 24 HVGG · bearbeitet',
    'https://www.gds-srv.hessen.de/cgi-bin/lika-services/ogc-free-images.ows?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Mecklenburg-Vorpommern',
    '© GeoBasis-DE/M-V $year · CC BY 4.0 · bearbeitet',
    'https://www.geodaten-mv.de/dienste/adv_dop?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Niedersachsen',
    'LGLN ($year) · CC BY 4.0 · bearbeitet',
    'https://opendata.lgln.niedersachsen.de/doorman/noauth/dop_wms?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Nordrhein-Westfalen',
    'Geobasis NRW · dl-de/zero-2-0 · bearbeitet',
    'https://www.wms.nrw.de/geobasis/wms_nw_dop?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Rheinland-Pfalz',
    '©GeoBasis-DE / LVermGeoRP ($year), dl-de/by-2-0, http://www.lvermgeo.rlp.de [Daten bearbeitet] · bearbeitet',
    'https://geo4.service24.rlp.de/wms/rp_dop20.fcgi?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Saarland',
    '© GeoBasis DE/LVGL-SL ($year) · dl-de/by-2-0 · bearbeitet',
    'https://geoportal.saarland.de/freewms/truedop?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Sachsen',
    'Quelle: GeoSN · dl-de/by-2-0 · bearbeitet',
    'https://geodienste.sachsen.de/wms_geosn_dop-rgb/guest?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Sachsen-Anhalt',
    '© GeoBasis-DE / LVermGeo ST · dl-de/by-2-0 · bearbeitet',
    'https://www.geodatenportal.sachsen-anhalt.de/wss/service/ST_LVermGeo_DOP_WMS_OpenData/guest?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Schleswig-Holstein',
    '© GeoBasis-DE/LVermGeo SH/CC BY 4.0 · bearbeitet',
    'https://service.gdi-sh.de/WMS_SH_DOP20col_OpenGBD?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Luftbilder · Thüringen',
    '© GDI-Th · CC BY 4.0 · bearbeitet',
    'https://www.geoproxy.geoportal-th.de/geoproxy/services/DOP?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities',
  ),
  (
    'Ländergrenzen · VG250-EW',
    '© BKG (2026) · dl-de/by-2-0 · vereinfacht und umgerechnet, Stand 31.12.2025',
    'https://sgx.geodatenzentrum.de/web_public/gdz/datenquellen/datenquellen_vg_nuts.pdf',
  ),
  (
    'Datenlizenz Deutschland',
    'Zero 2.0 · Geobasis NRW',
    'https://www.govdata.de/dl-de/zero-2-0',
  ),
];
