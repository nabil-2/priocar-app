package de.nabil.priocar

import android.content.Context
import btools.router.PrioCarRouting
import java.io.File

object OfflineRouter {
    // BRouter caches a parsed profile across requests. Keep external RD5s
    // separate from the trusted, APK-provided model and expression data.
    @JvmOverloads
    @Synchronized
    fun route(
        context: Context,
        directory: File,
        startLat: Double,
        startLon: Double,
        endLat: Double,
        endLon: Double,
        options: Map<*, *> = emptyMap<String, Any>(),
    ): Map<String, Any?> {
        val profile = OfflineCarProfile(options)
        val profiles = File(context.noBackupFilesDir, "brouter/profiles")
        check(profiles.isDirectory || profiles.mkdirs())
        for (name in listOf("lookups.dat", "car-vario.brf")) {
            val isProfile = name == "car-vario.brf"
            val file = File(profiles, if (isProfile) profile.name else name)
            val original = context.assets.open("brouter/$name").use { it.readBytes() }
            val bytes = if (isProfile) profile.apply(original) else original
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
            directory, File(profiles, profile.name), startLat, startLon, endLat, endLon,
        )
    }
}
