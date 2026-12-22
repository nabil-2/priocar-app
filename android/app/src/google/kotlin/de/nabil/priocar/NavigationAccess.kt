package de.nabil.priocar

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.libraries.navigation.NavigationApi
import com.google.android.libraries.navigation.Navigator
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest
import java.util.concurrent.Executors

/** The only path from a credential to the SDK. No Google calls in standard mode. */
class NavigationAccess(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "priocar/google")
    private val preferences = activity.getSharedPreferences("navigation", Context.MODE_PRIVATE)
    private val main = Handler(Looper.getMainLooper())
    private var closed = false
    private var pending = false
    var enabled = false
        private set
    private var saved = false
    private var afterPermission: (() -> Unit)? = null

    companion object {
        // The SDK accepts the key before process-wide initialization only.
        // Never switch an already initialized process to a different project.
        private const val LOCATION_REQUEST = 522
        private var boundId: ByteArray? = null
        private val storage = Executors.newSingleThreadExecutor()

        // A delayed callback can arrive after a timeout or Activity change.
        // Never clean up the SDK singleton belonging to a newer session.
        private var navigatorRequest = 0L
        fun nextNavigatorRequest() = ++navigatorRequest
        fun releaseIfLatest(id: Long, navigator: Navigator) {
            if (id == navigatorRequest) runCatching { navigator.cleanup() }
        }

        fun failure(code: Int): String = when (code) {
            NavigationApi.ErrorCode.NOT_AUTHORIZED -> "auth"
            NavigationApi.ErrorCode.TERMS_NOT_ACCEPTED -> "terms"
            NavigationApi.ErrorCode.NETWORK_ERROR -> "network"
            NavigationApi.ErrorCode.LOCATION_PERMISSION_MISSING -> "permission"
            else -> "unavailable"
        }
    }

    private fun state(error: String? = null) =
        mapOf("saved" to saved, "enabled" to enabled, "error" to error)

    init {
        channel.setMethodCallHandler { call, result ->
            val action = call.method
            if (action == "secure") {
                val flag = WindowManager.LayoutParams.FLAG_SECURE
                if (call.arguments == true) activity.window.addFlags(flag)
                else activity.window.clearFlags(flag)
                result.success(null)
                return@setMethodCallHandler
            }
            if (action !in listOf("activate", "status", "disable", "delete")) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (pending) {
                result.success(state("busy"))
                return@setMethodCallHandler
            }
            val replacement = if (action == "activate") call.argument<String>("key") else null
            pending = true
            storage.execute {
                var problem: String? = null
                var key: String? = null
                var restore = false
                try {
                    restore = action == "status" && preferences.getBoolean("on", false)
                    // A key change can never silently inherit a previous activation.
                    if (action != "status") {
                        check(preferences.edit().putBoolean("on", false).commit())
                    }
                    if (action == "delete") NavigationKey.clear(activity)
                    if (replacement != null) NavigationKey.save(activity, replacement)
                    key = NavigationKey.read(activity)
                } catch (_: IllegalArgumentException) {
                    problem = "invalid"
                } catch (_: Exception) {
                    problem = "storage"
                }
                main.post {
                    if (closed) return@post
                    saved = key != null || problem == "storage" || (problem != null && saved)
                    enabled = false
                    fun finish(error: String? = null) {
                        if (closed || !pending) return
                        pending = false
                        result.success(state(error))
                    }
                    if (problem != null || key == null ||
                        (action != "activate" && !(action == "status" && restore))) {
                        finish(problem)
                        return@post
                    }

                    fun activate() {
                        try {
                            val missing = bind(key)
                            if (missing != null) {
                                finish(missing)
                            } else if (action == "status") {
                                enabled = true
                                finish()
                            } else {
                                // SDK terms and authorization only. No destination
                                // request is made just for testing a credential.
                                verify { error ->
                                    if (closed) return@verify
                                    enabled = error == null
                                    preferences.edit().putBoolean("on", enabled).apply()
                                    finish(error)
                                }
                            }
                        } catch (_: RuntimeException) {
                            finish("unavailable")
                        } catch (_: LinkageError) {
                            finish("unavailable")
                        }
                    }
                    if (action == "activate" &&
                        activity.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)
                            != PackageManager.PERMISSION_GRANTED) {
                        afterPermission = ::activate
                        try {
                            activity.requestPermissions(arrayOf(
                                Manifest.permission.ACCESS_COARSE_LOCATION,
                                Manifest.permission.ACCESS_FINE_LOCATION
                            ), LOCATION_REQUEST)
                        } catch (_: RuntimeException) {
                            afterPermission = null
                            finish("permission")
                        }
                    } else activate()
                }
            }
        }
    }

    fun permissionsResult(code: Int) {
        if (code != LOCATION_REQUEST || closed) return
        val resume = afterPermission
        afterPermission = null
        resume?.invoke()
    }

    private fun bind(key: String): String? {
        val id = MessageDigest.getInstance("SHA-256").digest(key.toByteArray())
        val previous = boundId
        if (previous != null && !previous.contentEquals(id)) return "restart"
        if (GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(activity)
            != ConnectionResult.SUCCESS) return "services"
        if (activity.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)
            != PackageManager.PERMISSION_GRANTED) return "permission"
        if (previous == null) {
            NavigationApi.setApiKey(key)
            boundId = id
        }
        return null
    }

    private fun verify(done: (String?) -> Unit) {
        var complete = false
        val timeout = Runnable {
            if (!complete) {
                complete = true
                done("timeout")
            }
        }
        fun finish(error: String?) {
            if (complete) return
            complete = true
            main.removeCallbacks(timeout)
            done(error)
        }
        val requestId = nextNavigatorRequest()
        NavigationApi.getNavigator(activity, object : NavigationApi.NavigatorListener {
            override fun onNavigatorReady(navigator: Navigator) {
                releaseIfLatest(requestId, navigator)
                finish(null)
            }
            override fun onError(errorCode: Int) = finish(failure(errorCode))
        })
        if (!complete) main.postDelayed(timeout, 120_000L)
    }

    fun close() {
        closed = true
        afterPermission = null
        main.removeCallbacksAndMessages(null)
        channel.setMethodCallHandler(null)
    }
}
