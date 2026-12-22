package de.nabil.priocar

import android.content.Context
import btools.router.PrioCarRouting
import java.io.File

object OfflineRouter {
    // BRouter caches a parsed profile across requests. Keep external RD5s
    // separate from the trusted, APK-provided model and expression data.
    @Synchronized
    fun route(
        context: Context,
        directory: File,
        startLat: Double,
        startLon: Double,
        endLat: Double,
        endLon: Double,
    ): Map<String, Any?> {
        val profiles = File(context.noBackupFilesDir, "brouter/profiles")
        check(profiles.isDirectory || profiles.mkdirs())
        for (name in listOf("lookups.dat", "car-vario.brf")) {
            val file = File(profiles, name)
            val bytes = context.assets.open("brouter/$name").use { it.readBytes() }
            if (!file.isFile || file.length() != bytes.size.toLong() || !file.readBytes().contentEquals(bytes)) {
                val temp = File.createTempFile("profile-", ".tmp", profiles)
                try {
                    temp.writeBytes(bytes)
                    check(temp.renameTo(file)) { "Offline-Profil kann nicht installiert werden." }
                } finally {
                    temp.delete()
                }
            }
        }
        return PrioCarRouting.route(
            directory, File(profiles, "car-vario.brf"), startLat, startLon, endLat, endLon,
        )
    }
}
