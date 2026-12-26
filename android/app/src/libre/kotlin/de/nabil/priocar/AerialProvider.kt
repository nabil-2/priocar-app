package de.nabil.priocar

/** Public state WMS endpoints only. No provider names or destinations come
 * from the map request. Attribution, terms and data dates: docs/aerial.md. */
internal class AerialProvider(val url: String, val layer: String, val credit: String) {
    fun image(tile: AerialTile): String {
        val time = if (layer == "dop_zeitreihe_unbelaubt") "&TIME=2026" else ""
        return "$url?VERSION=1.3.0&SERVICE=WMS&REQUEST=GetMap&LAYERS=$layer$time&STYLES=" +
            "&FORMAT=image/png&TRANSPARENT=TRUE&WIDTH=512&HEIGHT=512&CRS=EPSG:3857&BBOX=${tile.bounds}"
    }

    companion object {
        val sources = mapOf(
            "BB" to AerialProvider("https://isk.geobasis-bb.de/mapproxy/dop20c/service/wms",
                "bebb_dop20c", "© LGB + Geoportal Berlin"),
            "NI" to AerialProvider("https://opendata.lgln.niedersachsen.de/doorman/noauth/dop_wms",
                "ni_dop20", "LGLN"),
            "BY" to AerialProvider("https://geoservices.bayern.de/od/wms/dop/v1/dop20",
                "by_dop20c", "Bayerische Vermessungsverwaltung"),
            "NRW" to AerialProvider("https://www.wms.nrw.de/geobasis/wms_nw_dop",
                "nw_dop_rgb", "Geobasis NRW"),
            "MV" to AerialProvider("https://www.geodaten-mv.de/dienste/adv_dop",
                "mv_dop", "© GeoBasis-DE/M-V"),
            "HE" to AerialProvider("https://www.gds-srv.hessen.de/cgi-bin/lika-services/ogc-free-images.ows",
                "he_dop20_rgb", "HVBG"),
            "SL" to AerialProvider("https://geoportal.saarland.de/freewms/truedop",
                "sl_dop20_rgb", "© GeoBasis DE/LVGL-SL"),
            "SN" to AerialProvider("https://geodienste.sachsen.de/wms_geosn_dop-rgb/guest",
                "sn_dop_020", "GeoSN"),
            "ST" to AerialProvider("https://www.geodatenportal.sachsen-anhalt.de/wss/service/ST_LVermGeo_DOP_WMS_OpenData/guest",
                "lsa_lvermgeo_dop20_2", "© GeoBasis-DE/LVermGeo ST"),
            "TH" to AerialProvider("https://www.geoproxy.geoportal-th.de/geoproxy/services/DOP",
                "th_dop", "© GDI-Th"),
            "BW" to AerialProvider("https://owsproxy.lgl-bw.de/owsproxy/ows/WMS_LGL-BW_ATKIS_DOP_20_C",
                "IMAGES_DOP_20_RGB", "LGL-BW"),
            "RP" to AerialProvider("https://geo4.service24.rlp.de/wms/rp_dop20.fcgi",
                "rp_dop20", "© GeoBasis-DE / LVermGeoRP"),
            "SH" to AerialProvider("https://service.gdi-sh.de/WMS_SH_DOP20col_OpenGBD",
                "sh_dop20_rgb", "© GeoBasis-DE/LVermGeo SH/CC BY 4.0"),
            "HH" to AerialProvider("https://geodienste.hamburg.de/wms_dop_zeitreihe_unbelaubt",
                "dop_zeitreihe_unbelaubt", "LGV HH"),
            "HB" to AerialProvider("https://geodienste.bremen.de/wms_dop_lb",
                "dop10_2025_HB", "© GeoBasis-DE / Landesamt GeoInformation Bremen"),
            "BHV" to AerialProvider("https://geodienste.bremen.de/wms_dop_lb",
                "dop10_2025_BHV", "© GeoBasis-DE / Landesamt GeoInformation Bremen"),
        )
    }
}
