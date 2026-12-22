package de.nabil.priocar

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.core.content.ContextCompat
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/** Runs only for an active map or trip. The USB grant is held by Android.
 * No recording, no raw frames over Flutter channels and no network forwarding. */
internal class CanAccess(
    private val app: Context,
    private val linked: (Boolean?) -> Unit,
    private val changed: (String?, PqSignals.Sample?) -> Unit
) {
    private val main = Handler(Looper.getMainLooper())
    private val usb = runCatching { app.getSystemService(UsbManager::class.java) }.getOrNull()
    private val host = app.packageManager.hasSystemFeature("android.hardware.usb.host")
    private val action = app.packageName + ".USB_CAN_PERMISSION"
    private val workers = Executors.newFixedThreadPool(3) { Thread(it, "PrioCarCan") }
    private val readers = mutableMapOf<String, AtomicBoolean>()
    private val latest = linkedMapOf<String, PqSignals.Sample>()
    // A verified, still-open port survives gaps in individual messages.
    private val verified = mutableSetOf<String>()
    private fun lost(name: String, disconnected: Boolean = true) {
        if (verified.remove(name) && verified.isEmpty()) linked(if (disconnected) false else null)
    }
    private var running = false
    private var prompting = false
    private var registered = false
    private var asked: Int? = null
    private var adapter: UsbDevice? = null
    private var source: String? = null
    private val expiry = Runnable { select() }
    // Some radios deliver USB attach intents only to a registered launcher.
    // Avoid claiming the launcher or asking the user to select a default app.
    private val rescan = object : Runnable {
        override fun run() {
            if (!running || !host) return
            discoverUsb()
            main.postDelayed(this, 5000L)
        }
    }
    private val events = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (running) discover()
        }
    }

    fun enable(on: Boolean, mayAsk: Boolean) {
        prompting = mayAsk
        if (running && on) {
            discover()
            return
        }
        if (running == on) return
        running = on
        if (!on) {
            if (registered) runCatching { app.unregisterReceiver(events) }
            registered = false
            main.removeCallbacks(rescan)
            main.removeCallbacks(expiry)
            readers.values.forEach { it.set(false) }
            readers.clear()
            latest.clear()
            adapter = null
            select()
            if (verified.isNotEmpty()) {
                verified.clear()
                // An app pause or permission loss is not a parking event.
                linked(null)
            }
            return
        }
        val filter = IntentFilter(action).apply {
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        registered = runCatching {
            ContextCompat.registerReceiver(app, events, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
        }.isSuccess
        discover()
        if (host) main.postDelayed(rescan, 5000L)
    }

    fun close() {
        enable(false, false)
        workers.shutdown()
    }

    private fun discover() {
        // Retry missing interfaces on resume or a USB hot-plug, never by polling.
        for (name in arrayOf("can0", "can1")) {
            listen(name) { receiver, active ->
                SocketCan.read(name, PqSignals.filters(), receiver, active)
            }
        }
        discoverUsb()
    }

    private fun discoverUsb() {
        val manager = usb ?: return
        // Never trust a broadcast's extras. Select only a unique supported device
        // returned by UsbManager, and recheck the system grant on every use.
        val devices = runCatching { manager.deviceList.values.toList() }.getOrNull() ?: return
        val current = devices.singleOrNull(UsbCan::accepts)
        if (current?.deviceId != adapter?.deviceId) {
            val disconnected = devices.none { it.deviceId == adapter?.deviceId }
            readers.remove("USB")?.set(false)
            latest.remove("USB")
            adapter = current
            if (current == null) asked = null
            select()
            lost("USB", disconnected)
        }
        current ?: return
        if (runCatching { manager.hasPermission(current) }.getOrDefault(false)) {
            listen("USB") { receiver, active ->
                UsbCan.read(manager, current, PqSignals.filters(), receiver, active)
            }
        } else if (registered && prompting && asked != current.deviceId) {
            asked = current.deviceId
            runCatching {
                val reply = PendingIntent.getBroadcast(app, 527, Intent(action).setPackage(app.packageName),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                manager.requestPermission(current, reply)
            }
        }
    }

    private fun listen(name: String, read: ((Int, ByteArray) -> Unit, () -> Boolean) -> Boolean) {
        if (name in readers) return
        val live = AtomicBoolean(true)
        readers[name] = live
        workers.execute {
            val decoder = PqSignals()
            var emitted: PqSignals.Sample? = null
            val receive = { id: Int, bytes: ByteArray ->
                val now = SystemClock.elapsedRealtime()
                decoder.accept(id, bytes, now)
                val value = decoder.sample(now)
                val previous = emitted
                // Coalesce speed at 5 Hz, or 10 Hz with a valid yaw rate.
                // Propagate edges, faults and disconnects immediately.
                if (value != previous && (value == null || previous == null ||
                        value.time - previous.time >= 200 || previous.lamps != value.lamps ||
                        previous.reverse != value.reverse || previous.doors != value.doors ||
                        previous.indicators != value.indicators || (previous.yaw == null) != (value.yaw == null) ||
                        (value.yaw != null && value.yawTime - previous.yawTime >= 100))) {
                    emitted = value
                    main.post {
                        if (live.get()) {
                            if (value == null) latest.remove(name) else {
                                latest[name] = value
                                if (value.current(SystemClock.elapsedRealtime()) && verified.add(name) &&
                                    verified.size == 1) linked(true)
                            }
                            select()
                        }
                    }
                }
            }
            try {
                read(receive, live::get)
            } catch (_: RuntimeException) {
                // A missing interface or revoked USB access leaves the location stream intact.
            } catch (_: LinkageError) {
                // Some device images provide no compatible NDK library.
            } finally {
                main.post {
                    if (readers[name] === live) {
                        readers.remove(name)
                        latest.remove(name)
                        select()
                        lost(name)
                    }
                }
            }
        }
    }

    private fun select() {
        main.removeCallbacks(expiry)
        val now = SystemClock.elapsedRealtime()
        latest.entries.removeAll { !it.value.current(now) }
        val old = source
        source = old?.takeIf { it in latest } ?: latest.keys.firstOrNull()
        val sample = latest[source]
        if (sample != null) {
            var until = sample.time + PqSignals.EXPIRY
            if (sample.bodyCurrent(now)) until = minOf(until, sample.bodyTime + PqSignals.EXPIRY)
            if (sample.yawCurrent(now)) until = minOf(until, sample.yawTime + PqSignals.EXPIRY)
            main.postDelayed(expiry, (until - now).coerceAtLeast(1L))
        }
        if (sample != null || old != null) changed(source, sample)
    }
}
