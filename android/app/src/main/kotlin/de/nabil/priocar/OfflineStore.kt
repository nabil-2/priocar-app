package de.nabil.priocar

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.SystemClock
import androidx.work.*
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.time.LocalDate
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlin.math.max

private fun token() = UUID.randomUUID().toString()

internal data class Download(
    val id: String,
    val name: String,
    val bounds: MapBounds,
    val installed: String = "",
    val updated: Long = 0,
    val size: Long = 0,
    val staging: String = token(),
    val state: String = "queued",
    val error: String = "",
    val done: Long = 0,
    val total: Long = 0,
    val automatic: Boolean = false,
    val corridorLimit: Long = 0L
) {
    val active get() = state == "queued" || state == "downloading"
    fun asMap(): Map<String, Any> = bounds.values() + mapOf(
        "id" to id, "name" to name, "updated" to updated, "size" to size, "error" to error,
        "state" to state, "total" to total, "done" to done, "installed" to installed,
        "staging" to staging, "automatic" to automatic, "source" to "OpenFreeMap",
        "corridorLimit" to corridorLimit
    )
    fun ready() = copy(state = "ready", staging = "", done = 0, total = 0, error = "", automatic = false)
    companion object {
        fun read(j: JSONObject) = Download(j.getString("id"), j.getString("name"),
            MapBounds(j.getDouble("south"), j.getDouble("west"), j.getDouble("north"), j.getDouble("east")),
            j.getString("installed"), j.getLong("updated"), j.getLong("size"), j.getString("staging"),
            j.getString("state"), j.optString("error"), j.getLong("done"), j.getLong("total"), j.optBoolean("automatic"),
            j.optLong("corridorLimit", 0L))
    }
}

/** Parse each entry independently. A damaged entry must never become a path,
 * prevent startup, or cause the sweeper to erase an otherwise intact map. */
internal fun readAreas(raw: String, onDamage: () -> Unit): List<Download> {
    val array = runCatching { JSONArray(raw) }.getOrNull()
    if (array == null) {
        onDamage()
        return emptyList()
    }
    fun valid(key: String) = runCatching { UUID.fromString(key).toString() == key }.getOrDefault(false)
    val ids = mutableSetOf<String>()
    val copies = mutableSetOf<String>()
    val result = mutableListOf<Download>()
    for (i in 0 until array.length()) {
        val d = runCatching { Download.read(array.getJSONObject(i)) }.getOrNull()
        if (d == null || !valid(d.id) || d.id in ids ||
            d.state !in setOf("ready", "queued", "downloading", "paused", "error") ||
            d.updated !in 0L..253402300799999L || minOf(d.size, d.done, d.total) < 0 ||
            (d.updated > 0) != d.installed.isNotEmpty() ||
            (d.state == "ready") != d.staging.isEmpty() ||
            (d.installed.isNotEmpty() && (!valid(d.installed) || d.installed in copies)) ||
            (d.staging.isNotEmpty() && (!valid(d.staging) || d.staging in copies)) ||
            d.installed == d.staging) {
            onDamage()
            continue
        }
        ids.add(d.id)
        copies.add(d.installed)
        copies.add(d.staging)
        result.add(if (d.active) d.copy(state = "queued") else d)
    }
    return result
}

/** Read the small release stamps only on changes to the installed set.
 * A resumed old download can finish later than a newer release. */
internal fun orderedAreas(copies: List<Pair<File, Long>>): List<File> = copies.map { (dir, updated) ->
    val stamp = runCatching { LocalDate.parse(File(dir, "build-date").readText().trim()) }.getOrNull()
    Triple(dir, stamp ?: LocalDate.MIN, updated)
}.sortedWith(compareByDescending<Triple<File, LocalDate, Long>> { it.second }
    .thenByDescending { it.third }).map { it.first }

private fun File.bytesOnDisk(): Long = if (isDirectory) listFiles()?.sumOf { it.bytesOnDisk() } ?: 0 else length()

/** Process-wide ownership keeps downloads independent of a particular Flutter engine.
 * Immutable records; no network calls or route calculations while holding the metadata lock. */
internal class OfflineStore private constructor(private val app: Context) {
    companion object {
        @Volatile private var instance: OfflineStore? = null
        fun get(context: Context): OfflineStore = instance ?: synchronized(this) {
            instance ?: OfflineStore(context.applicationContext).also { instance = it }
        }
        private const val REFRESH = "offline-map-refresh"
    }

    private val work by lazy { WorkManager.getInstance(app) }
    val connectivity = app.getSystemService(ConnectivityManager::class.java)
    private val prefs = app.getSharedPreferences("offlineMaps1", Context.MODE_PRIVATE)
    private val root = File(app.noBackupFilesDir, "offline").apply { mkdirs() }
    private val maps = File(root,"areas").apply { mkdirs() }
    private val roads = OfflineRoads(app, File(root, "segments"))
    private val records = linkedMapOf<String,Download>()
    private val transfers = Any()
    private val navigation = Any()
    @Volatile var changed: (() -> Unit)? = null
    private val wifiOnly get() = prefs.getBoolean("wifiOnly", true)
    private val autoUpdate get() = BuildConfig.OPENFREEMAP_BULK && prefs.getBoolean("autoUpdate", false)
    private val updateDays get() = prefs.getInt("updateDays", 30)
    private val preferOffline get() = prefs.getBoolean("preferOffline", false)

    @Volatile private var directories = emptyList<File>()
    private val preservedMaps: Set<String>
    private val preservedRoads: Set<String>

    init {
        val raw = (prefs.all["areas"] ?: "[]").toString()
        var damaged = false
        readAreas(raw) { damaged = true }.associateByTo(records) { it.id }
        val spareMaps = prefs.getStringSet("spareMaps", null).orEmpty()
        val spareRoads = prefs.getStringSet("spareRoads", null).orEmpty()
        if (damaged) {
            // Keep only pre-existing, unaccounted files out of normal cleanup.
            // New downloads and deletions still work after a partial recovery.
            preservedMaps = spareMaps + (maps.list().orEmpty().toSet() -
                records.values.flatMap { listOf(it.staging, it.installed) }.toSet())
            preservedRoads = spareRoads + (roads.dir.listFiles().orEmpty().map { it.nameWithoutExtension }.toSet() -
                records.values.flatMap { it.bounds.segments() }.toSet())
            prefs.edit().putString("damagedAreas", raw)
                .putStringSet("spareMaps", preservedMaps).putStringSet("spareRoads", preservedRoads).apply()
        } else {
            preservedMaps = spareMaps
            preservedRoads = spareRoads
        }
        publish()
    }

    private fun save() {
        val data = JSONArray()
        records.values.forEach { data.put(JSONObject(it.asMap())) }
        check(prefs.edit().putString("areas", data.toString()).commit())
    }

    @Synchronized private fun available() = records.values.filter { it.updated > 0 }
    private fun publish() {
        directories = orderedAreas(available().map { File(maps, it.installed) to it.updated })
        OfflineTiles.installed(directories)
        changed?.invoke()
    }

    private fun schedule(d: Download, keep: Boolean = false) {
        val network = if (wifiOnly || d.automatic || d.corridorLimit > 0) NetworkType.UNMETERED else NetworkType.CONNECTED
        val task = OneTimeWorkRequest.Builder(OfflineDownload::class.java)
            .setInputData(Data.Builder().putString("id",d.id).putString("staging",d.staging).build())
            .setConstraints(Constraints.Builder().setRequiredNetworkType(network).build())
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.SECONDS).build()
        work.enqueueUniqueWork("offline-" + d.id, if (keep) ExistingWorkPolicy.KEEP else ExistingWorkPolicy.REPLACE, task)
    }

    private fun scheduleRefresh() {
        if (autoUpdate && records.isNotEmpty()) {
            val task = PeriodicWorkRequest.Builder(OfflineRefresh::class.java, 1, TimeUnit.DAYS)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.UNMETERED)
                    .setRequiresBatteryNotLow(true).build()).build()
            work.enqueueUniquePeriodicWork(REFRESH, ExistingPeriodicWorkPolicy.KEEP, task)
        } else work.cancelUniqueWork(REFRESH)
    }

    @Synchronized fun restore() {
        records.values.filter { it.active }.forEach { schedule(it, keep = true) }
        if (records.isNotEmpty()) scheduleRefresh()
    }

    @Synchronized fun refresh() {
        if (!autoUpdate) return
        val now = System.currentTimeMillis()
        for (d in records.values.toList()) if (d.corridorLimit == 0L && d.state == "ready" && now - d.updated >= TimeUnit.DAYS.toMillis(updateDays.toLong())) {
            val next = d.copy(state = "queued", staging = token(), automatic = true)
            records[d.id] = next
            save()
            schedule(next)
        }
    }

    fun mode(): Map<String,Boolean> {
        val caps = connectivity.getNetworkCapabilities(connectivity.activeNetwork)
        val online = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
        return mapOf("online" to online, "wifi" to (online && caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) == true),
            "preferOffline" to preferOffline, "available" to available().isNotEmpty())
    }

    fun status(): Map<String,Any> {
        val network = mode()
        val list = synchronized(this) { records.values.toList() }
        val areas = list.map {
            val waiting = network["online"] != true || ((wifiOnly || it.automatic || it.corridorLimit > 0) && network["wifi"] != true)
            val data = if (it.active && waiting) it.asMap() + ("state" to "waiting") else it.asMap()
            if (it.updated == 0L) data else data + mapOf(
                "sourceDate" to runCatching { File(File(maps, it.installed), "build-date").readText() }.getOrDefault(""),
                "roadsDate" to roads.date(it.bounds)
            )
        }
        return network + mapOf("areas" to areas, "wifiOnly" to wifiOnly, "autoUpdate" to autoUpdate,
            "bulk" to BuildConfig.OPENFREEMAP_BULK, "updateDays" to updateDays, "used" to root.bytesOnDisk(), "free" to root.usableSpace)
    }

    private fun plan(bounds: MapBounds): Map<String,Any> {
        val tiles = OfflineTiles.estimate(bounds.south, bounds.west, bounds.north, bounds.east)
        val graph = roads.needed(bounds, false).sumOf { roads.size(it) }
        val free = root.usableSpace
        // Allow for the SQLite search index and exceptionally dense tiles.
        val valid = free > graph + tiles * 2 + 32_000_000L
        return mapOf("total" to tiles + graph, "tiles" to tiles, "roads" to graph,
            "source" to "OpenFreeMap", "tileCount" to bounds.tileCount(), "bulk" to BuildConfig.OPENFREEMAP_BULK,
            "free" to free, "valid" to valid, "error" to if (valid) "" else "Zu wenig freier Speicher.")
    }

    fun estimate(args: Map<*,*>): Map<String,Any> = try {
        plan(MapBounds.from(args))
    } catch (e: IllegalArgumentException) {
        mapOf("total" to 0, "tiles" to 0, "roads" to 0, "free" to root.usableSpace,
            "valid" to false, "error" to e.message.orEmpty(), "bulk" to BuildConfig.OPENFREEMAP_BULK)
    }

    private fun title(args: Map<*,*>): String {
        val name = (args["name"] as? String).orEmpty().trim()
        require(name.isNotEmpty() && name.codePointCount(0, name.length) <= 60) { "Bitte einen Kartennamen mit 1–60 Zeichen angeben." }
        return name
    }

    fun change(action: String, args: Map<*,*>): String? {
        if (action != "download") return edit(action, args)
        val bounds = MapBounds.from(args)
        val estimate = plan(bounds)
        require(estimate["valid"] == true) { estimate["error"].toString() }
        val limit = (args["corridorLimit"] as? Number)?.toLong() ?: 0L
        val total = estimate["total"] as Long
        if (limit != 0L) {
            require(limit in total..1500000000L && mode()["wifi"] == true) {
                "Streckenpaket benötigt ausreichend Budget und ein ungetaktetes Netz."
            }
        }
        val d = Download(token(), title(args), bounds, total = total, corridorLimit = limit)
        synchronized(this) {
            if (limit > 0) require(records.values.none { it.bounds == bounds }) { "Bereich bereits vorgemerkt." }
            records[d.id] = d
            save()
            schedule(d)
            if (autoUpdate) scheduleRefresh()
        }
        return d.id
    }

    @Synchronized private fun edit(action: String, args: Map<*,*>): String? {
        when (action) {
            "settings" -> {
                val old = wifiOnly
                val editor = prefs.edit()
                for (key in listOf("wifiOnly", "autoUpdate", "preferOffline")) {
                    (args[key] as? Boolean)?.let { editor.putBoolean(key, it) }
                }
                (args["updateDays"] as? Number)?.toInt()?.let {
                    require(it in listOf(1, 7, 30))
                    editor.putInt("updateDays", it)
                }
                check(editor.commit())
                records.values.toList().forEach { d ->
                    if (d.automatic && !autoUpdate && d.active) {
                        records[d.id] = d.ready()
                        work.cancelUniqueWork("offline-" + d.id)
                    } else if (old != wifiOnly && d.active) schedule(d)
                }
                save()
                scheduleRefresh()
                changed?.invoke()
                return null
            }
        }
        val id = args["id"] as? String
        val d = records[id] ?: throw IllegalArgumentException("Karte nicht gefunden.")
        val next = when (action) {
            "rename" -> d.copy(name = title(args), corridorLimit = if (d.state == "ready") 0L else d.corridorLimit)
            "removeCorridor" -> {
                require(d.corridorLimit > 0 && d.state == "ready" && d.updated > 0 &&
                    System.currentTimeMillis() - d.updated >= TimeUnit.DAYS.toMillis(90)) {
                    "Streckenpaket hat sich geändert."
                }
                null
            }
            "delete" -> null
            "cancel" -> if (d.updated > 0) d.ready() else null
            "pause" -> if (d.active) d.copy(state = "paused", automatic = false) else return null
            "resume" -> if (d.state in listOf("paused","error")) d.copy(state = "queued", error = "", automatic = false) else return null
            "update" -> if (d.state == "ready") d.copy(state = "queued", staging = token()) else return null
            else -> throw IllegalArgumentException("Unbekannte Aktion.")
        }
        if (next != null) records[d.id] = next else records.remove(d.id)
        save()
        if (action == "rename") return null
        if (next?.active == true) schedule(next) else work.cancelUniqueWork("offline-" + d.id)
        if (next == null) {
            publish()
            if (records.isEmpty() && autoUpdate) scheduleRefresh()
        }
        return null
    }

    /** Serialize reclamation with download writes and readers. A new copy
     * only becomes visible once both the SQLite map and routing files exist. */
    fun sweep() = synchronized(transfers) {
        synchronized(navigation) {
            synchronized(this) {
                val retained = records.values.flatMap { listOf(it.staging,it.installed) }.toSet()
                maps.listFiles()?.filter { it.name !in retained && it.name !in preservedMaps }?.forEach { it.deleteRecursively() }
                val shared = records.values.flatMap { it.bounds.segments() }.toSet()
                val downloading = records.values.filter { it.state != "ready" }.flatMap { it.bounds.segments() }.toSet()
                roads.dir.listFiles()?.forEach {
                    val keep = if (it.extension in listOf("part","tag","pending")) downloading else shared
                    if (it.nameWithoutExtension !in keep && it.nameWithoutExtension !in preservedRoads) it.delete()
                }
            }
        }
    }

    fun download(id: String, key: String, attempt: Int, stopped: () -> Boolean): Boolean = synchronized(transfers) {
        fun current(): Download? = records[id]?.takeIf { it.active && it.staging == key && !stopped() }
        val record = synchronized(this) { current() } ?: return@synchronized false
        // A scheduled unmetered package may wait. Never throttle the
        // navigation reader, a user's standard map or active guidance.
        if (record.corridorLimit > 0 && ThermalProbe.level >= 2) return@synchronized true
        var persisted = 0L
        fun report(done: Long, total: Long) {
            if (record.corridorLimit > 0) {
                require(done <= record.corridorLimit) { "Budget für dieses Streckenpaket erreicht." }
            }
            synchronized(this) {
                val d = current() ?: throw InterruptedException()
                records[id] = d.copy(state = "downloading", done = done, total = max(total, done + 1))
                if (SystemClock.elapsedRealtime() - persisted > 4000) {
                    persisted = SystemClock.elapsedRealtime()
                    save()
                }
            }
        }
        try {
            val b = record.bounds
            val dest = File(maps, key)
            dest.mkdirs()
            val tileEstimate = OfflineTiles.estimate(b.south, b.west, b.north, b.east)
            val needed = roads.needed(b, record.updated > 0)
            var graph = needed.sumOf { roads.size(it) }
            val partial = needed.sumOf { File(roads.dir, "$it.part").length() }
            val remaining = max(0L, 2 * tileEstimate - dest.bytesOnDisk())
            require(root.usableSpace > remaining + graph - partial + 24_000_000L) {
                "Speicher reicht nicht aus. Bitte Platz schaffen und fortsetzen."
            }
            report(0, tileEstimate + graph)
            var done = 0L
            OfflineTiles.download(dest, b.south, b.west, b.north, b.east) { bytes, total ->
                done = bytes
                report(bytes, total + graph)
            }
            for (file in needed) {
                graph -= roads.size(file)
                var size = 0L
                roads.fetch(file) { bytes, total ->
                    size = bytes
                    report(done + bytes, done + total + graph)
                }
                done += size
            }
            val size = dest.bytesOnDisk()
            if (record.corridorLimit > 0) require(max(size, done) <= record.corridorLimit) {
                "Streckenpaket ist größer als das gewählte Budget."
            }
            require(size > 0 && b.segments().all { roads.existing(it).isFile }) { "Download unvollständig." }
            synchronized(this) {
                val d = current() ?: throw InterruptedException()
                records[id] = d.ready().copy(installed = key, size = size, updated = System.currentTimeMillis())
                save()
                publish()
            }
            sweep()
            false
        } catch (_: InterruptedException) {
            false
        } catch (e: Exception) {
            synchronized(this) {
                val d = current()
                val retry = d != null && e is IOException && attempt < 3
                if (d != null) {
                    val error = when {
                        retry -> ""
                        root.usableSpace < 24_000_000L -> "Speicher voll. Bitte Platz schaffen."
                        e is OfflineTiles.RateLimited -> "Kartendienst ausgelastet. Bitte später fortsetzen."
                        e is IllegalArgumentException -> e.message ?: "Bitte einen kleineren Ausschnitt wählen."
                        else -> "Download unterbrochen. Verbindung und Speicher prüfen, dann erneut versuchen."
                    }
                    records[id] = d.copy(state=if (retry) "queued" else "error", error=error)
                    save()
                }
                retry
            }
        }
    }

    fun search(args: Map<*,*>): List<Map<String, Any>> = synchronized(navigation) {
        OfflineTiles.search(directories,
            (args["query"] as? String).orEmpty().take(200),
            (args["lat"] as? Number)?.toDouble(), (args["lon"] as? Number)?.toDouble())
    }

    fun route(args: Map<*,*>): Map<String,Any?> = synchronized(navigation) {
        val bounds = available().map { it.bounds }
        val p = RoadPoint(args.number("startLat"), args.number("startLon"))
        val q = RoadPoint(args.number("endLat"), args.number("endLon"))
        val message = "Offline muss die gesamte Strecke in deinen Karten liegen. Bitte einen weiteren Bereich herunterladen."
        require(bounds.any { it.contains(p.lat,p.lon) } && bounds.any { it.contains(q.lat,q.lon) }) { message }
        val route = try {
            OfflineRouter.route(app,roads.dir,p.lat,p.lon,q.lat,q.lon,args)
        } catch (_: Exception) {
            if (args["avoidTolls"] == true || args["avoidHighways"] == true || args["avoidFerries"] == true) {
                throw IllegalArgumentException("Keine passende Offline-Autoroute gefunden. Routenoptionen und Kartenausschnitt prüfen.")
            }
            throw IllegalArgumentException("Keine Offline-Autoroute gefunden. Kartenausschnitt und Straßennähe prüfen.")
        }
        val first = (route["routes"] as List<*>).first() as Map<*,*>
        val points = (first["geometry"] as Map<*,*>)["coordinates"] as List<*>
        require(points.size >= 2)
        var previous: RoadPoint? = null
        for (pair in points) {
            val coords = pair as List<*>
            val point = RoadPoint((coords[1] as Number).toDouble(), (coords[0] as Number).toDouble())
            previous?.let { require(bounds.covers(it,point)) { message } }
            previous = point
        }
        route
    }
}

class OfflineDownload(app: Context, params: WorkerParameters) : Worker(app, params) {
    override fun doWork(): Result {
        val id = inputData.getString("id") ?: return Result.failure()
        val key = inputData.getString("staging") ?: return Result.failure()
        val retry = OfflineStore.get(applicationContext).download(id,key,runAttemptCount) { isStopped }
        return if (retry) Result.retry() else Result.success()
    }
}

class OfflineRefresh(app: Context, params: WorkerParameters) : Worker(app, params) {
    override fun doWork(): Result {
        OfflineStore.get(applicationContext).refresh()
        return Result.success()
    }
}
