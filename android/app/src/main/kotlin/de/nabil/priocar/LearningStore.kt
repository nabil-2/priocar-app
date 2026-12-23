package de.nabil.priocar

import android.content.Context
import android.database.DatabaseUtils
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Queue writes and engine teardown in order, even during a rapid car reconnect. */
internal class LearningBridge(app: Context, messenger: BinaryMessenger) {
    private companion object {
        val worker = Executors.newSingleThreadExecutor()
    }

    private val store = lazy { LearningStore(app) }
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "priocar/learning")
    private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "open", "page", "append", "merge", "enabled", "clear" -> worker.execute {
                    try {
                        val value = store.value.request(call.method, call.arguments)
                        main.post { if (!closed) result.success(value) }
                    } catch (_: Exception) {
                        // Neither SQLite exception text nor arguments belong in the channel error.
                        main.post { if (!closed) result.error("learning", "Lerndaten nicht verfügbar.", null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        worker.execute { if (store.isInitialized()) store.value.close() }
    }
}

/** The single settings row is also the durable v1 import marker. Deleting
 * observations never removes it, even when the last junction is forgotten. */
internal class LearningStore(context: Context, name: String = "junction-learning.db") :
    SQLiteOpenHelper(context.applicationContext, File(context.noBackupFilesDir, name).absolutePath, null, 1) {

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE settings (id INTEGER PRIMARY KEY CHECK(id=1), enabled INTEGER NOT NULL)")
        db.execSQL("""
            CREATE TABLE samples (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                junction TEXT NOT NULL, signal_group TEXT NOT NULL,
                ingress TEXT NOT NULL, egress TEXT NOT NULL,
                slot INTEGER NOT NULL, kind INTEGER NOT NULL, lead INTEGER NOT NULL,
                day INTEGER NOT NULL, value REAL NOT NULL, trial REAL, cycle INTEGER,
                UNIQUE(junction, signal_group, ingress, egress, slot, kind, lead, day)
            )
        """.trimIndent())
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        error("Unbekannte Datenbankversion.")
    }

    private inline fun <T> transaction(action: (SQLiteDatabase) -> T): T {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val result = action(db)
            db.setTransactionSuccessful()
            return result
        } finally {
            db.endTransaction()
        }
    }

    fun request(method: String, args: Any?): Any? {
        when (method) {
            "open" -> return transaction { db ->
                db.rawQuery("SELECT enabled FROM settings WHERE id=1", null).use {
                    if (it.moveToFirst()) return@transaction it.getInt(0) != 0
                }
                require(args is Map<*, *>)
                val enabled = args["enabled"]
                require(enabled is Boolean)
                insert(db, args["rows"], importing = true)
                db.execSQL("INSERT INTO settings VALUES(1,?)", arrayOf(if (enabled) 1 else 0))
                enabled
            }
            "page" -> return page(requireNotNull(integer(args)))
            "append" -> transaction { db -> insert(db, args, importing = false) }
            "merge" -> return transaction { db ->
                // INSERT OR IGNORE can advance AUTOINCREMENT even for duplicates.
                // Count within one transaction so concurrent samples cannot skew the result.
                val before = DatabaseUtils.queryNumEntries(db, "samples")
                insert(db, args, importing = false)
                val count = Math.toIntExact(DatabaseUtils.queryNumEntries(db, "samples") - before)
                if (count > 0) {
                    // Paging uses id, but an older backup must replay before
                    // more recent observations. Reassign ids in day order
                    // without changing which value won a duplicate bucket.
                    db.execSQL("CREATE TEMP TABLE ordered_samples AS SELECT * FROM samples")
                    db.execSQL("DELETE FROM samples")
                    db.execSQL("""
                        INSERT INTO samples
                        (junction, signal_group, ingress, egress, slot, kind, lead, day, value, trial, cycle)
                        SELECT junction, signal_group, ingress, egress, slot, kind, lead, day, value, trial, cycle
                        FROM ordered_samples ORDER BY day, id
                    """.trimIndent())
                    db.execSQL("DROP TABLE ordered_samples")
                }
                count
            }
            "enabled" -> {
                require(args is Boolean)
                writableDatabase.compileStatement("UPDATE settings SET enabled=? WHERE id=1").use {
                    it.bindLong(1, if (args) 1L else 0L)
                    check(it.executeUpdateDelete() == 1)
                }
            }
            "clear" -> {
                if (args == null) writableDatabase.delete("samples", null, null)
                else {
                    require(args is String)
                    writableDatabase.delete("samples", "junction=?", arrayOf(args))
                }
            }
            else -> throw IllegalArgumentException()
        }
        return null
    }

    private fun integer(n: Any?): Long? = when (n) {
        is Int -> n.toLong()
        is Long -> n
        else -> null
    }

    private fun valid(row: List<*>): Boolean {
        if (row.size != 11) return false
        for (i in 0..3) {
            val id = row[i]
            if (id !is String || id.length > 48 || '\u0000' in id) return false
        }
        fun bounded(i: Int, range: LongRange) = integer(row[i])?.let { it in range } == true
        fun seconds(i: Int) = (row[i] as? Number)?.toDouble()?.let { it in -300.0..300.0 } == true
        // A red-stop distance has its own daily bucket in the existing
        // table. Its optional second value is the observed start-up delay.
        if (integer(row[5]) == 3L) {
            val distance = (row[8] as? Number)?.toDouble() ?: return false
            val restart = (row[9] as? Number)?.toDouble()
            return bounded(4, 0L..23L) && integer(row[6]) == 0L &&
                integer(row[7]) != null && distance in 0.5..250.0 &&
                (row[9] == null || restart != null && restart in 0.0..60.0) && row[10] == null
        }
        return bounded(4, 0L..23L) && bounded(5, 0L..2L) && bounded(6, -1L..2L) &&
            integer(row[7]) != null && seconds(8) && (row[9] == null || seconds(9)) &&
            (row[10] == null || bounded(10, 1L..300L))
    }

    private fun insert(db: SQLiteDatabase, rows: Any?, importing: Boolean) {
        require(rows is List<*>)
        if (rows.isEmpty()) return
        // Reuse a single statement for the entire transaction. The unique index
        // preserves the first accepted observation and also serves junction deletion.
        db.compileStatement("""
            INSERT OR IGNORE INTO samples
            (junction, signal_group, ingress, egress, slot, kind, lead, day, value, trial, cycle)
            VALUES(?,?,?,?,?,?,?,?,?,?,?)
        """.trimIndent()).use { statement ->
            for (row in rows) {
                if (row !is List<*> || !valid(row)) {
                    if (importing) continue
                    throw IllegalArgumentException()
                }
                for (i in 0..3) statement.bindString(i + 1, row[i] as String)
                for (i in 4..7) statement.bindLong(i + 1, (row[i] as Number).toLong())
                statement.bindDouble(9, (row[8] as Number).toDouble())
                val trial = row[9] as Number?
                val cycle = integer(row[10])
                if (trial == null) statement.bindNull(10) else statement.bindDouble(10, trial.toDouble())
                if (cycle == null) statement.bindNull(11) else statement.bindLong(11, cycle)
                statement.executeInsert()
            }
        }
    }

    private fun page(after: Long): List<List<Any?>> {
        require(after >= 0)
        val result = ArrayList<List<Any?>>()
        readableDatabase.rawQuery("""
            SELECT id, junction, signal_group, ingress, egress, slot, kind, lead, day, value, trial, cycle
            FROM samples WHERE id > ? ORDER BY id LIMIT 512
        """.trimIndent(), arrayOf(after.toString())).use { c ->
            while (c.moveToNext()) {
                result.add(listOf(
                    c.getLong(0), c.getString(1), c.getString(2), c.getString(3), c.getString(4),
                    c.getInt(5), c.getInt(6), c.getInt(7), c.getLong(8), c.getDouble(9),
                    if (c.isNull(10)) null else c.getDouble(10),
                    if (c.isNull(11)) null else c.getInt(11)
                ))
            }
        }
        return result
    }
}
