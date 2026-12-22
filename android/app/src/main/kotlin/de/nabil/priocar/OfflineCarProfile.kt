package de.nabil.priocar

/**
 * Variants of the pinned BRouter car-vario profile. All expressions come from
 * the APK. No string from the platform channel becomes an expression or path.
 */
internal class OfflineCarProfile(args: Map<*, *>) {
    private val shortest = when (args["routeMode"]) {
        null, "fastest" -> false
        "shortest" -> true
        else -> throw IllegalArgumentException("Unbekannte Routenart.")
    }

    private val tolls = args.flag("avoidTolls")
    private val highways = args.flag("avoidHighways")
    private val ferries = args.flag("avoidFerries")

    // BRouter caches a parsed profile by file and timestamp. Use distinct
    // files so even two requests within the same clock tick stay independent.
    private val variant = (if (shortest) 1 else 0) or (if (tolls) 2 else 0) or
        (if (highways) 4 else 0) or (if (ferries) 8 else 0)
    val name = if (variant == 0) "car-vario.brf" else "car-vario-$variant.brf"

    fun apply(original: ByteArray): ByteArray {
        if (variant == 0) return original
        var profile = original.toString(Charsets.UTF_8)

        fun change(before: String, after: String) {
            // Stop on incompatible upstream changes instead of silently
            // dropping a requested exclusion or an access restriction.
            check(before in profile && profile.indexOf(before) == profile.lastIndexOf(before)) {
                "Offline-Profil unterstützt die Routenoptionen nicht."
            }
            profile = profile.replace(before, after)
        }

        if (shortest) {
            // Select metre-based costs in PrioCarRouting, including for
            // permitted ferries. Keep the same car model for turn times.
            change("assign pass1coefficient    = 1.3",
                "assign pass1coefficient = 1\nassign prioDistance = true")
            change("else if ( equal initialclassifier classifier_ferry ) then 10000",
                "else if ( equal initialclassifier classifier_ferry ) then 0")
        }
        if (tolls) {
            change("assign avoid_toll          = false", "assign avoid_toll = true")
            change("switch and avoid_toll barrier=toll_booth 1000000",
                "switch and avoid_toll or barrier=toll_booth highway=toll_bridge|toll_gantry 1000000")
        }
        if (highways) {
            change("assign avoid_motorways     = false", "assign avoid_motorways = true")
        }
        // The upstream motorway switch is only a penalty. A factor of 10000
        // excludes the tagged way entirely, like denied access in car-vario.
        val motorway = "else if is_avoided_motorway then 10"
        change(motorway, buildString {
            append("else if is_avoided_motorway then 10000")
            if (ferries) append("\n  else if route=ferry then 10000")
        })
        return profile.toByteArray(Charsets.UTF_8)
    }

    private fun Map<*, *>.flag(key: String): Boolean =
        if (key !in this) false else this[key] as? Boolean
            ?: throw IllegalArgumentException("Ungültige Routenoption.")
}
