package de.nabil.priocar

import android.content.Context
import btools.mapaccess.PhysicalFile
import java.io.File
import java.util.Properties

/** All selected rectangles share complete BRouter files. Only one worker writes.
 * A downloader can be stopped between any two chunks, even during an update. */
internal class OfflineRoads(context: Context, val dir: File) {
    private val sizes = Properties().apply {
        context.assets.open("road-sizes.properties").use { load(it) }
    }
    fun existing(segment: String) = File(dir, "$segment.rd5")
    fun size(segment: String) = sizes.getProperty(segment)?.toLongOrNull() ?: 180_000_000L
    fun needed(bounds: MapBounds, refresh: Boolean) = bounds.segments().filter {
        !existing(it).isFile || System.currentTimeMillis() - existing(it).lastModified() > (if (refresh) 1 else 30) * 86_400_000L
    }

    private fun verify(file: File) {
        try {
            if (PhysicalFile.checkVersionIntegrity(file) != 11) {
                throw IllegalArgumentException("Unpassende Straßendaten. Bitte PrioCar aktualisieren.")
            }
            require(PhysicalFile.checkFileIntegrity(file) == null)
        } catch (e: Exception) {
            file.delete()
            if (e is IllegalArgumentException && e.message?.startsWith("Unpassende") == true) throw e
            throw IllegalArgumentException("Straßendaten beschädigt. Bitte Download wiederholen.")
        }
    }

    fun fetch(segment: String, progress: (Long, Long) -> Unit) {
        require(segment.matches(Regex("[EW][0-9]{1,3}_[NS][0-9]{1,2}")))
        OfflineTransfer.fetch("https://brouter.de/brouter/segments4/$segment.rd5", existing(segment),
            1_200_000_000L, "Für dieses Gebiet fehlen Straßendaten. Ausschnitt ändern.", ::verify, progress)
    }

    fun date(bounds: MapBounds): String = bounds.segments().map {
        runCatching { File(dir, "$it.date").readText() }.getOrDefault("")
    }.minOrNull().orEmpty()
}
