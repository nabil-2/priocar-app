package de.nabil.priocar

import kotlin.math.*

/** Horizontal comparison in a local east/north frame. No altitude is mixed
 * across reference systems. Only scalar diagnostics leave this window. */
internal class PositionCheck(private val antennaBound: Double?) {
    data class Fix(val ms: Long, val latitude: Double, val longitude: Double,
                   val accuracy: Double, val speed: Double?)
    private var phone: Fix? = null
    private var vehicle: Fix? = null
    private var lastPhone = 0L
    private var lastVehicle = 0L
    private var pairs = 0
    private var rejected = 0
    private var duplicates = 0
    private var invalid = 0

    fun clear(isPhone: Boolean) {
        if (isPhone) phone = null else vehicle = null
    }

    fun add(isPhone: Boolean, fix: Fix, now: Long) {
        if (fix.ms <= 0L || fix.ms > now || now - fix.ms > 2000 ||
            fix.latitude !in -89.9..89.9 || fix.longitude !in -180.0..180.0 ||
            fix.accuracy !in 0.1..200.0) {
            clear(isPhone)
            invalid++
            return
        }
        if (isPhone) {
            if (fix.ms <= (phone?.ms ?: lastPhone)) return
            phone = fix
        } else {
            if (fix.ms <= (vehicle?.ms ?: lastVehicle)) return
            vehicle = fix
        }
        val a = phone ?: return
        val b = vehicle ?: return
        if (a.ms == lastPhone || b.ms == lastVehicle || now - min(a.ms, b.ms) > 2000 ||
            abs(a.ms - b.ms) > 500) return
        lastPhone = a.ms
        lastVehicle = b.ms
        pairs++
        when (checkPair(a, b).first) {
            "duplicate" -> duplicates++
            "outlier" -> rejected++
        }
    }

    private fun checkPair(a: Fix, b: Fix): Pair<String, Map<String, Double>> {
        val scale = PI * 6_371_000.0 / 180.0
        val north = (b.latitude - a.latitude) * scale
        val east = ((b.longitude - a.longitude + 540.0) % 360.0 - 180.0) *
            scale * cos((a.latitude + b.latitude) * PI / 360.0)
        val distance = hypot(east, north)
        val raw = mapOf("apart" to distance)
        if (distance < .5) return "duplicate" to raw
        val bound = antennaBound ?: return "offset" to raw
        val lag = abs(a.ms - b.ms) / 1000.0
        val speed = max(a.speed ?: 100.0, b.speed ?: 100.0)
        val uncertainty = bound + lag * speed
        val ra = a.accuracy
        val rb = b.accuracy + uncertainty
        if (distance > 3.0 * hypot(ra, rb)) return "outlier" to raw
        // Isotropic inputs. Equal-weight covariance intersection is scalar
        // in each axis. A common error must not halve the variance.
        val w1 = 0.5 / (ra * ra)
        val w2 = 0.5 / (rb * rb)
        val precision = w1 + w2
        val x = east * w2 / precision
        val y = north * w2 / precision
        return "consistent" to raw + mapOf(
            "accuracy" to sqrt(1.0 / precision),
            "shift" to hypot(x, y)
        )
    }

    fun snapshot(now: Long): Map<String, Any> {
        val map = mutableMapOf<String, Any>(
            "pairs" to pairs, "duplicates" to duplicates, "outliers" to rejected, "invalid" to invalid
        )
        fun fresh(key: String, fix: Fix?): Fix? {
            if (fix == null) return null
            val age = now - fix.ms
            map[key + "Age"] = age
            map[key + "Accuracy"] = fix.accuracy
            return fix.takeIf { age in 0L..2000L }
        }
        val a = fresh("phone", phone)
        val b = fresh("car", vehicle)
        map["status"] = when {
            a == null && b == null -> "none"
            a == null -> "car"
            b == null -> "phone"
            abs(a.ms - b.ms) > 500 -> "time"
            else -> {
                val pair = checkPair(a, b)
                map.putAll(pair.second)
                pair.first
            }
        }
        return map
    }
}
