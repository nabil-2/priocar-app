package de.nabil.priocar

import android.content.ContentValues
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

/** Small numeric summaries, independent of the signal learning database.
 * The queue also serializes a previous engine's final write with a reopen. */
internal class TripBridge(app: Context, messenger: BinaryMessenger) {
    private companion object {
        val worker = Executors.newSingleThreadExecutor()
    }

    private val store = lazy { TripStore(app) }
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "priocar/trips")
    private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            worker.execute {
                try {
                    val value = store.value.request(call.method, call.arguments)
                    main.post { if (!closed) result.success(value) }
                } catch (_: Exception) {
                    main.post { if (!closed) result.error("trips", "Fahrten nicht verfügbar.", null) }
                }
            }
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        worker.execute { if (store.isInitialized()) store.value.close() }
    }
}

internal class TripStore(context: Context, name: String = "trips.db") :
    SQLiteOpenHelper(context.applicationContext, File(context.noBackupFilesDir, name).absolutePath, null, 1) {

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("""
            CREATE TABLE settings (
                id INTEGER PRIMARY KEY CHECK(id=1),
                enabled INTEGER NOT NULL,
                pending TEXT
            )
        """.trimIndent())
        db.execSQL("""
            CREATE TABLE trips (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                report TEXT NOT NULL,
                sample TEXT
            )
        """.trimIndent())
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        error("Unbekannte Datenbankversion.")
    }

    private fun add(db: SQLiteDatabase, row: Map<*, *>): Long {
        val values = ContentValues().apply {
            put("report", row["report"] as String)
            put("sample", row["sample"] as String?)
        }
        return db.insertOrThrow("trips", null, values)
    }

    /** The settings row is the migration receipt. Never import twice, even if
     * the old preferences could not be removed or the journal was cleared. */
    private fun open(db: SQLiteDatabase, args: Map<*, *>): Map<String, Any> {
        if (DatabaseUtils.queryNumEntries(db, "settings") == 0L) {
            db.execSQL("INSERT INTO settings (id,enabled) VALUES (1,?)",
                arrayOf(if (args["enabled"] as Boolean) 1 else 0))
            for (row in args["rows"] as List<*>) add(db, row as Map<*, *>)
        }
        val enabled = DatabaseUtils.longForQuery(db, "SELECT enabled FROM settings WHERE id=1", null) != 0L
        if (enabled) {
            // Recover at most one interrupted trip after process death. It
            // has no sample and can never be used as a confirmed arrival.
            db.execSQL("INSERT INTO trips(report) SELECT pending FROM settings WHERE pending IS NOT NULL")
        }
        db.execSQL("UPDATE settings SET pending=NULL")
        return mapOf("enabled" to enabled, "count" to DatabaseUtils.queryNumEntries(db, "trips"))
    }

    private fun page(db: SQLiteDatabase, cursor: Long, samples: Boolean): List<List<Any>> {
        val sql = if (samples)
            "SELECT id,sample FROM trips WHERE id>? AND sample IS NOT NULL ORDER BY id LIMIT 512"
        else "SELECT id,report FROM trips WHERE id<? ORDER BY id DESC LIMIT 40"
        val rows = mutableListOf<List<Any>>()
        db.rawQuery(sql, arrayOf(cursor.toString())).use { c ->
            while (c.moveToNext()) rows.add(listOf(c.getLong(0), c.getString(1)))
        }
        return rows
    }

    fun request(method: String, args: Any?): Any {
        val db = writableDatabase
        if (method == "page" || method == "samples") {
            val cursor = (args as Number?)?.toLong() ?: Long.MAX_VALUE
            return page(db, cursor, method == "samples")
        }
        db.beginTransaction()
        try {
            val result: Any = when (method) {
                "open" -> open(db, args as Map<*, *>)
                "enabled" -> {
                    if (args as Boolean) db.execSQL("UPDATE settings SET enabled=1")
                    else db.execSQL("UPDATE settings SET enabled=0,pending=NULL")
                    true
                }
                "checkpoint" -> {
                    db.execSQL("UPDATE settings SET pending=? WHERE enabled=1", arrayOf(args as String))
                    true
                }
                "discard" -> {
                    // A newer journey might already own the checkpoint.
                    db.execSQL("UPDATE settings SET pending=NULL WHERE pending=?", arrayOf(args as String))
                    true
                }
                "append" -> {
                    check(DatabaseUtils.longForQuery(db, "SELECT enabled FROM settings WHERE id=1", null) == 1L)
                    db.execSQL("UPDATE settings SET pending=NULL")
                    add(db, args as Map<*, *>)
                }
                "rename" -> {
                    val row = args as Map<*, *>
                    val changes = ContentValues().apply { put("report", row["report"] as String) }
                    db.update("trips", changes, "id=?", arrayOf((row["id"] as Number).toLong().toString())) == 1
                }
                "remove" -> db.delete("trips", "id=?", arrayOf((args as Number).toLong().toString())) == 1
                "clear" -> {
                    db.execSQL("DELETE FROM trips")
                    db.execSQL("UPDATE settings SET pending=NULL")
                    true
                }
                else -> throw IllegalArgumentException()
            }
            db.setTransactionSuccessful()
            return result
        } finally {
            db.endTransaction()
        }
    }
}
