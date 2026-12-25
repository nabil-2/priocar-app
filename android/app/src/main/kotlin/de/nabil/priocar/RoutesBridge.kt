package de.nabil.priocar

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.InputType
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Response
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.Executors

/** Key management requires the phone. A previously authorized trip may start
 * on Android Auto with no phone activity. A v1 key only allowed manual use. */
internal class RoutesBridge(
    private val app: Context, messenger: BinaryMessenger, private val phone: () -> Activity?
) {
    private val channel = MethodChannel(messenger, "priocar/routes")
    private val main = Handler(Looper.getMainLooper())
    private val storage = Executors.newSingleThreadExecutor()
    private val legacy = ProtectedKey("de.nabil.priocar.routes.v1", "routes-key.v1")
    private val key = ProtectedKey("de.nabil.priocar.routes.v2", "routes-key.v2")
    private val jobs = mutableSetOf<Lookup>()
    private var dialog: AlertDialog? = null
    private var editing = false
    private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *>
            val automatic = args?.get("automatic") == true
            when {
                call.method == "cancel" -> {
                    if (automatic) cancelLookups { it != RoutesEndpoint.COMPARE } else cancel()
                    result.success(null)
                }
                call.method == "saved" -> local(result) {
                    if (automatic) key.exists(app) else legacy.exists(app)
                }
                editing || dialog != null -> result.success("busy")
                call.method == "delete" -> local(result, edit = true) {
                    // A stale manual-comparison screen must never delete a new key.
                    if (automatic) {
                        try { key.clear(app) } finally { legacy.clear(app) }
                    } else legacy.clear(app)
                    "deleted"
                }
                call.method == "setup" -> {
                    val activity = phone()
                    if (activity == null || activity.isFinishing || activity.isDestroyed) result.success("unavailable")
                    else try {
                        setup(activity, result)
                    } catch (_: Exception) {
                        dialog = null
                        result.success("unavailable")
                    }
                }
                call.method == "compare" -> {
                    if (phone()?.hasWindowFocus() != true) result.success("cancelled")
                    else lookup(RoutesEndpoint.COMPARE, args, result)
                }
                call.method == "computeRoutes" -> lookup(RoutesEndpoint.ROUTE, args, result)
                call.method == "computeRouteMatrix" -> lookup(RoutesEndpoint.MATRIX, args, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun local(result: MethodChannel.Result, edit: Boolean = false, block: () -> Any) {
        if (edit) {
            editing = true
            cancelLookups { true }
        }
        storage.execute {
            val value = try { block() } catch (_: Exception) { "unavailable" }
            main.post {
                if (edit) editing = false
                if (!closed) result.success(value)
            }
        }
    }

    private fun lookup(endpoint: RoutesEndpoint, args: Map<*, *>?, result: MethodChannel.Result) {
        if (args == null) return result.success("invalid")
        if (jobs.size >= 4 || (endpoint == RoutesEndpoint.COMPARE && jobs.any { it.endpoint == endpoint })) {
            return result.success("busy")
        }
        val lookup = Lookup(endpoint, result)
        jobs.add(lookup)
        main.postDelayed(lookup.timeout, 12000)
        storage.execute { lookup.start(args) }
    }

    /** Only the main thread owns jobs and completes results. The storage queue
     * admits requests in order but never waits on the network, even on delete. */
    private inner class Lookup(val endpoint: RoutesEndpoint, val result: MethodChannel.Result) {
        private val manual = endpoint == RoutesEndpoint.COMPARE
        private val started = SystemClock.elapsedRealtime()
        @Volatile private var active = true
        @Volatile private var call: Call? = null
        val timeout = Runnable { cancel("offline") }

        private fun current() = active &&
            SystemClock.elapsedRealtime() - started < (if (manual) 1500 else 12000)

        fun start(args: Map<*, *>) {
            try {
                if (!current()) return reply("cancelled")
                val json = RoutesRequest.payload(endpoint, args) ?: return reply("invalid")
                val credential = (if (manual) legacy else key).read(app) ?: return reply("missing")
                val request = RoutesRequest.request(
                    endpoint, args, json, credential, app.packageName, fingerprint(), ::current
                )
                val exchange = RoutesRequest.client.newCall(request)
                call = exchange
                if (!current()) return reply("cancelled")
                exchange.enqueue(object : Callback {
                    override fun onFailure(call: Call, e: IOException) {
                        reply(if (manual && !current()) "cancelled" else "offline")
                    }

                    override fun onResponse(call: Call, response: Response) {
                        val value = try {
                            response.use { RoutesRequest.read(endpoint, it, credential) }
                        } catch (_: IOException) {
                            "offline"
                        } catch (_: Exception) {
                            "unavailable"
                        }
                        reply(value)
                    }
                })
            } catch (_: Exception) {
                reply("unavailable")
            }
        }

        private fun reply(value: Any) {
            main.post { finish(value) }
        }

        fun cancel(reason: String) {
            active = false
            call?.cancel()
            finish(reason)
        }

        private fun finish(value: Any) {
            if (!jobs.remove(this)) return
            active = false
            main.removeCallbacks(timeout)
            if (!closed) result.success(value)
        }
    }

    private fun cancelLookups(matches: (RoutesEndpoint) -> Boolean) {
        jobs.filter { matches(it.endpoint) }.forEach { it.cancel("cancelled") }
    }

    @Suppress("DEPRECATION")
    private fun fingerprint(): String {
        val pm = app.packageManager
        val signature = if (Build.VERSION.SDK_INT >= 28) {
            pm.getPackageInfo(app.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                .signingInfo?.apkContentsSigners?.singleOrNull()
        } else {
            pm.getPackageInfo(app.packageName, PackageManager.GET_SIGNATURES).signatures?.singleOrNull()
        }
        val bytes = MessageDigest.getInstance("SHA-1").digest(requireNotNull(signature).toByteArray())
        return bytes.joinToString("") { "%02X".format(it.toInt() and 255) }
    }

    private fun setup(activity: Activity, result: MethodChannel.Result) {
        val cert = fingerprint().chunked(2).joinToString(":")
        val keyBox = EditText(activity).apply {
            setSingleLine(true)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            imeOptions = EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING or EditorInfo.IME_ACTION_DONE
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
            isSaveEnabled = false
            setHint(R.string.routes_key_hint)
        }
        val confirmed = CheckBox(activity).apply {
            setText(R.string.routes_confirm)
        }
        val fields = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            val pad = (20 * resources.displayMetrics.density).toInt()
            setPadding(pad, pad / 2, pad, 0)
            addView(TextView(activity).apply {
                text = activity.getString(R.string.routes_instructions, app.packageName, cert)
                setTextIsSelectable(true)
            })
            addView(keyBox)
            addView(confirmed)
        }
        val prompt = AlertDialog.Builder(activity)
            .setTitle(R.string.routes_title)
            .setView(ScrollView(activity).apply { addView(fields) })
            .setNegativeButton(R.string.routes_cancel) { d, _ -> d.cancel() }
            .setPositiveButton(R.string.routes_save, null)
            .setOnCancelListener { if (!closed) result.success("cancelled") }
            .setOnDismissListener { keyBox.text.clear(); dialog = null }
            .create()
        prompt.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        dialog = prompt
        prompt.show()
        val save = prompt.getButton(AlertDialog.BUTTON_POSITIVE)
        save.isEnabled = false
        confirmed.setOnCheckedChangeListener { _, checked -> save.isEnabled = checked }
        save.setOnClickListener {
            val value = keyBox.text.toString().trim()
            if (!ProtectedKey.syntax.matches(value)) {
                keyBox.error = activity.getString(R.string.routes_key_invalid)
            } else {
                save.isEnabled = false
                // Clear the dialog reference before dismiss to avoid a second
                // cancellation reply if the phone detaches during the write.
                dialog = null
                prompt.dismiss()
                local(result, edit = true) {
                    key.save(app, value)
                    // The newly saved credential is authoritative. A failed
                    // cleanup of a retired alias must not hide activation.
                    runCatching { legacy.clear(app) }
                    "saved"
                }
            }
        }
    }

    /** Phone activity changes leave authorized headless trips running. */
    fun cancel() {
        cancelLookups { it == RoutesEndpoint.COMPARE }
        dialog?.cancel()
    }

    fun close() {
        closed = true
        cancel()
        cancelLookups { true }
        channel.setMethodCallHandler(null)
        // Let edits explicitly requested by the user finish.
        storage.shutdown()
    }
}
