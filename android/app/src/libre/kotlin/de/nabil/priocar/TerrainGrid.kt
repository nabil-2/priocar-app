package de.nabil.priocar

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.io.File
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.PI
import kotlin.math.asinh
import kotlin.math.floor
import kotlin.math.tan

/** Sample the same global DEM already fetched for MapLibre. No second HTTP
 * request, file I/O or bitmap decoding is ever performed by the renderer. */
internal object TerrainGrid {
    private val worker = Executors.newSingleThreadExecutor { task ->
        Thread(task, "PrioCar elevation cache").apply { isDaemon = true }
    }
    private val main = Handler(Looper.getMainLooper())
    private val listeners = CopyOnWriteArraySet<Runnable>()
    private val pending = AtomicBoolean()
    private val cache = TerrainCache(worker) {
        // A disk hit after the last camera/tile callback must still lift the
        // stationary map. Merge bursts without postponing the first repaint.
        if (listeners.isNotEmpty() && pending.compareAndSet(false, true)) {
            main.postDelayed({
                pending.set(false)
                for (listener in listeners) listener.run()
            }, 45L)
        }
    }
    private val prepared = AtomicBoolean()

    fun prepare(context: Context) {
        if (!prepared.compareAndSet(false, true)) return
        val app = context.applicationContext
        worker.execute { cache.open(File(app.cacheDir, "terrain-v2")) }
    }

    // A native cache hit bypasses OkHttp. MapLibre may still have the
    // hillshade after Android evicted the elevation PNG, or after an upgrade.
    private val recovery by lazy {
        TerrainRecovery(cache, Executors.newFixedThreadPool(2) { task ->
            Thread(task, "PrioCar elevation recovery").apply { isDaemon = true }
        }) { url -> if (listeners.isEmpty()) null else OfflineTiles.recoverHeight(url) }
    }

    fun contains(url: String): Boolean = TerrainCache.identifier(url)?.let(cache::contains) == true

    fun parsed(x: Int, y: Int, zoom: Int) {
        // Give normal HTTP revalidation a chance to deliver the bytes first.
        if (!contains(TerrainStyle.BASE + "$zoom/$x/$y.png")) main.postDelayed({
            if (listeners.isNotEmpty()) recovery.parsed(x, y, zoom)
        }, 850L)
    }

    /** Called on the existing OkHttp worker, before MapLibre receives its PNG. */
    fun capture(url: String, bytes: ByteArray) = cache.capture(url, bytes)
    fun elevation(lat: Double, lon: Double): Double? = cache.elevation(lat, lon)
    fun sampler(): (Double, Double) -> Double? = cache.sampler()
    val revision: Long get() = cache.revision

    /** Register on surface creation and remove on destruction. Runs on main. */
    fun addListener(listener: Runnable) { listeners.add(listener) }
    fun removeListener(listener: Runnable) { listeners.remove(listener) }
}

/** Only repair missing tiles MapLibre actually parsed. A phone and a car
 * screen often parse the same tile together. Bound both the backlog and the
 * retry rate when a provider or the network is unavailable. */
internal class TerrainRecovery(
    private val cache: TerrainCache,
    private val executor: Executor,
    private val read: (String) -> ByteArray?
) {
    private val busy = mutableSetOf<Int>()
    private val cooldown = linkedMapOf<Int, Long>()

    fun parsed(x: Int, y: Int, zoom: Int) {
        val url = TerrainStyle.BASE + "$zoom/$x/$y.png"
        val id = TerrainCache.identifier(url) ?: return
        if (cache.contains(id)) return
        synchronized(this) {
            if (busy.size >= 96 || (cooldown[id] ?: 0L) > SystemClock.elapsedRealtime() || !busy.add(id)) return
        }
        executor.execute {
            try {
                if (!cache.contains(id)) read(url)?.let { cache.capture(url, it) }
            } catch (_: IOException) {
                // Keep native relief while offline.
            } finally {
                synchronized(this) {
                    busy.remove(id)
                    if (!cache.contains(id)) {
                        cooldown[id] = SystemClock.elapsedRealtime() + 30_000L
                        if (cooldown.size > 128) cooldown.remove(cooldown.keys.first())
                    }
                }
            }
        }
    }
}

/** Readers hold one immutable index for all four pixel lookups, even across a
 * tile seam. New tiles publish a fresh index without locking the render loop. */
internal class TerrainCache(private val worker: Executor, private val changed: () -> Unit = {}) {
    private class Tile(val pixels: IntArray, @Volatile var touched: Long, val side: Int = SIDE) {
        /** Keep the shape of the mountain when a wide, tilted view needs
         * more than 40 tiles. A reduced tile costs 16 KiB and never starts
         * another disk read, so two maps cannot evict each other in a loop. */
        fun reduced(): Tile {
            val down = SIDE / 4
            val heights = IntArray(down * down) { i ->
                // Centre of the 4 × 4 footprint, with the same half-pixel
                // convention as the full-resolution bilinear sampler.
                val a = ((i / down) * 4 + 1) * SIDE + (i % down) * 4 + 1
                val nw = pixels[a]
                val ne = pixels[a + 1]
                val sw = pixels[a + SIDE]
                val se = pixels[a + SIDE + 1]
                if (nw == NO_DATA || ne == NO_DATA || sw == NO_DATA || se == NO_DATA) NO_DATA
                else (nw + ne + sw + se) / 4
            }
            return Tile(heights, touched, down)
        }
    }
    private class Index(
        val tiles: Map<Int, Tile> = emptyMap(),
        val disk: Set<Int> = emptySet(),
        val revision: Long = 0
    ) {
        val zooms: Int = (tiles.keys + disk).fold(0) { mask, id -> mask or (1 shl zoom(id)) }
    }

    @Volatile private var index = Index()
    val revision: Long get() = index.revision
    fun contains(id: Int): Boolean {
        val state = index
        return id in state.tiles || id in state.disk
    }

    private val loading = ConcurrentHashMap.newKeySet<Int>()
    private val restoredAt = ConcurrentHashMap<Int, Long>()
    private val writing = AtomicInteger()

    // Access the directory and file list only on the serial disk worker.
    private var directory: File? = null
    private val files = linkedMapOf<Int, File>()

    fun open(dir: File) {
        if (!dir.isDirectory && !dir.mkdirs()) return
        directory = dir
        val items = dir.listFiles()?.sortedBy(File::lastModified) ?: return
        for (file in items) {
            val id = file.nameWithoutExtension.toIntOrNull()
            if (id == null || id <= 0 || !file.isFile || file.name != "$id.png" ||
                Integer.numberOfLeadingZeros(id) % 2 == 0 || file.length() !in 1L..MAX_PNG.toLong()) {
                file.delete()
            } else files[id] = file
        }
        trim()
    }

    @Synchronized private fun publishDisk() {
        val old = index
        if (old.disk == files.keys) return
        // Writing an already published memory tile does not change the mesh.
        val restored = files.keys.any { it !in old.tiles && it !in old.disk }
        index = Index(old.tiles, files.keys.toSet(), if (restored) old.revision + 1 else old.revision)
        if (restored) changed()
    }

    private fun trim() {
        var size = files.values.sumOf { it.length() }
        val entries = files.iterator()
        while ((files.size > DISK_TILES || size > DISK_BYTES) && entries.hasNext()) {
            val (id, file) = entries.next()
            restoredAt.remove(id)
            size -= file.length()
            file.delete()
            entries.remove()
        }
        publishDisk()
    }

    @Synchronized private fun publish(id: Int, pixels: IntArray, replace: Boolean) {
        val old = index
        if (!replace && id in old.tiles) return
        val tiles = old.tiles.toMutableMap()
        tiles[id] = Tile(pixels, old.revision + 1)
        if (tiles.values.count { it.side == SIDE } > MEMORY_TILES) {
            val oldest = tiles.minBy { if (it.value.side == SIDE) it.value.touched else Long.MAX_VALUE }
            tiles[oldest.key] = oldest.value.reduced()
        }
        if (tiles.size > MEMORY_TILES + REDUCED_TILES) {
            tiles.remove(tiles.minBy { if (it.value.side == SIDE) Long.MAX_VALUE else it.value.touched }.key)
        }
        index = Index(tiles, old.disk, old.revision + 1)
        changed()
    }

    fun capture(url: String, bytes: ByteArray) {
        val id = identifier(url) ?: return
        val pixels = decode(bytes) ?: return
        publish(id, pixels, replace = true)
        // Keep writes bounded even if the device's storage is much slower
        // than the network. The current drive still has the in-memory tile.
        if (writing.incrementAndGet() > 8) {
            writing.decrementAndGet()
            return
        }
        worker.execute {
            try {
                val dir = directory ?: return@execute
                val output = File(dir, "$id.png")
                val temp = File(dir, "$id.tmp")
                try {
                    temp.writeBytes(bytes)
                    if (temp.renameTo(output)) {
                        files.remove(id)
                        files[id] = output
                        trim()
                    }
                } finally {
                    temp.delete()
                }
            } catch (_: IOException) {
                // App caches may be evicted while the map is open.
            } finally {
                writing.decrementAndGet()
            }
        }
    }

    private fun load(id: Int) {
        // Two displays can cover more tiles than fit in RAM. Don't let a
        // repaint immediately read back a tile it just displaced, creating
        // an endless load → redraw → eviction loop while parked.
        val restored = restoredAt[id]
        if (restored != null && SystemClock.uptimeMillis() - restored < 5_000L) return
        if (!loading.add(id)) return
        worker.execute {
            try {
                val file = files[id] ?: return@execute
                val data = try {
                    if (file.length() in 1L..MAX_PNG.toLong()) decode(file.readBytes()) else null
                } catch (_: IOException) { null }
                files.remove(id)
                if (data == null) {
                    restoredAt.remove(id)
                    file.delete()
                    publishDisk()
                } else {
                    file.setLastModified(System.currentTimeMillis())
                    files[id] = file
                    restoredAt[id] = SystemClock.uptimeMillis()
                    publish(id, data, replace = false)
                }
            } finally {
                loading.remove(id)
            }
        }
    }

    fun elevation(lat: Double, lon: Double): Double? = elevation(index, null, lat, lon)

    /** One immutable tile set for a whole frame or contour pass. A seam
     * must not cut through the map if a better tile arrives mid-frame.
     * Keep this sampler local to one pass on one thread. */
    fun sampler(): (Double, Double) -> Double? {
        val state = index
        val queued = hashSetOf<Int>()
        return { lat, lon -> elevation(state, queued, lat, lon) }
    }

    private fun elevation(state: Index, queued: MutableSet<Int>?, lat: Double, lon: Double): Double? {
        var levels = state.zooms
        if (levels == 0 || lat !in -MAX_LAT..MAX_LAT || lon !in -180.0..180.0) return null
        val u = (lon + 180.0) / 360.0
        val v = ((1 - asinh(tan(Math.toRadians(lat))) / PI) * .5).coerceIn(0.0, 1.0)
        var restoring = false
        while (levels != 0) {
            val z = 31 - Integer.numberOfLeadingZeros(levels)
            val n = 1 shl z
            levels = levels xor n
            val x = (u * n).toInt().coerceAtMost(n - 1)
            val y = (v * n).toInt().coerceAtMost(n - 1)
            val id = key(z, x, y)
            val tile = state.tiles[id]
            if (tile == null) {
                // Queue only the finest available tile. Coarser in-memory
                // samples still provide immediate relief during the read.
                if (!restoring && id in state.disk) {
                    if (queued == null || queued.add(id)) load(id)
                    restoring = true
                }
                continue
            }
            if (tile.touched < state.revision) tile.touched = state.revision
            val side = tile.side
            val px = (u * n - x) * side - .5
            val py = (v * n - y) * side - .5
            val ix = floor(px).toInt()
            val iy = floor(py).toInt()
            val fx = px - ix
            val fy = py - iy
            fun sample(i: Int, j: Int): Int {
                if (i in 0 until side && j in 0 until side) return tile.pixels[j * side + i]
                // Longitude wraps, latitude does not. Until a neighbouring
                // tile arrives, clamp just the missing half-pixel at the edge.
                val col = (x + if (i < 0) -1 else i / side) and (n - 1)
                val row = y + if (j < 0) -1 else j / side
                if (row in 0 until n) {
                    val other = key(z, col, row)
                    val adjacent = state.tiles[other]
                    if (adjacent != null) {
                        val size = adjacent.side
                        val ax = ((i and (side - 1)) * 2 + 1) * size / (side * 2)
                        val ay = ((j and (side - 1)) * 2 + 1) * size / (side * 2)
                        return adjacent.pixels[ay * size + ax]
                    }
                    if (other in state.disk && (queued == null || queued.add(other))) load(other)
                }
                return tile.pixels[j.coerceIn(0, side - 1) * side + i.coerceIn(0, side - 1)]
            }
            val a = sample(ix, iy)
            val b = sample(ix + 1, iy)
            val c = sample(ix, iy + 1)
            val d = sample(ix + 1, iy + 1)
            if (a == NO_DATA || b == NO_DATA || c == NO_DATA || d == NO_DATA) continue
            val north = a + fx * (b - a)
            val south = c + fx * (d - c)
            return (north + fy * (south - north)) / 256.0
        }
        return null
    }

    companion object {
        private const val SIDE = 256
        private const val MAX_LAT = 85.05112878
        private const val MAX_PNG = 384 * 1024
        private const val DISK_BYTES = 8 * 1024 * 1024L
        private const val DISK_TILES = 64
        private const val MEMORY_TILES = 40 // 10 MiB of signed 1/256 m samples
        private const val REDUCED_TILES = 128 // 2 MiB to hold steep views across two displays
        private const val NO_DATA = Int.MIN_VALUE
        private val path = Regex("""(\d{1,2})/(\d{1,5})/(\d{1,5})\.png""")

        // One sentinel bit followed by z bits each of x and y. Up to z15
        // the key fits in a positive signed Int, including the z0 world tile.
        private fun key(z: Int, x: Int, y: Int) = (1 shl (2 * z)) or (x shl z) or y
        private fun zoom(id: Int) = (31 - Integer.numberOfLeadingZeros(id)) / 2

        internal fun identifier(url: String): Int? {
            if (!url.startsWith(TerrainStyle.BASE)) return null
            val match = path.matchEntire(url.substring(TerrainStyle.BASE.length).substringBefore('?')) ?: return null
            val z = match.groupValues[1].toInt()
            if (z > TerrainStyle.MAX_ZOOM) return null
            val x = match.groupValues[2].toInt()
            val y = match.groupValues[3].toInt()
            if (x >= (1 shl z) || y >= (1 shl z)) return null
            return key(z, x, y)
        }

        private fun decode(bytes: ByteArray): IntArray? {
            if (bytes.size !in 32..MAX_PNG) return null
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
            if (opts.outWidth != SIDE || opts.outHeight != SIDE || opts.outMimeType != "image/png") return null
            opts.inJustDecodeBounds = false
            opts.inScaled = false
            opts.inPreferredConfig = Bitmap.Config.ARGB_8888
            val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: return null
            val pixels = IntArray(SIDE * SIDE)
            try {
                bitmap.getPixels(pixels, 0, SIDE, 0, 0, SIDE, SIDE)
            } finally {
                bitmap.recycle()
            }
            // Terrarium (RGB): red * 256 + green + blue / 256 - 32768 m.
            var valid = false
            for (i in pixels.indices) {
                val pixel = pixels[i]
                val height = (pixel and 0xffffff) - 0x800000
                if (pixel ushr 24 != 255 || height !in -3072000..2560000) {
                    pixels[i] = NO_DATA
                } else {
                    pixels[i] = height
                    valid = true
                }
            }
            return if (valid) pixels else null
        }
    }
}
