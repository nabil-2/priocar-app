package de.nabil.priocar

import kotlin.math.abs
import org.junit.Assert.*
import org.junit.Test

class BuildingLightTest {
    private val now = 1798271100000L
    private val clear = RoadWeather(
        now, 180.0, 45.0, false, RoadWeather.DRY, 0.0, 0.0,
        null, null, null, now + 80000L, now + 60000L, now + 70000L, false, false
    )

    private fun sample(w: RoadWeather, at: Long = now, night: Boolean = false) =
        checkNotNull(BuildingLight.sample(w, at, night))

    @Test fun trueNorthAndClockwiseAzimuthAgreeWithSkyAndMap() {
        for (i in 0..3) {
            val w = clear.copy(azimuthDeg = i * 90.0, elevationDeg = 0.0)
            val light = sample(w)
            val sky = SkyModel.light(w)
            assertEquals(sky.direction, light.azimuth, 0.0)
            assertEquals(90.0 - sky.height, light.polar, 1e-8)
            assertEquals(sky.day, light.day, 0.0)
            assertEquals(sky.twilight, light.twilight, 0.0)
            val u = light.asUniforms()
            assertEquals(12, u.size)
            assertEquals(1f, u[0]*u[0] + u[1]*u[1] + u[2]*u[2], .00001f)
            assertEquals(floatArrayOf(0f, 1f, 0f, -1f)[i], u[0], .001f)
            assertEquals(floatArrayOf(1f, 0f, -1f, 0f)[i], u[1], .001f)
            assertTrue(u[2] in .008f.. .009f)
            assertTrue(u[8] > 3 * u[10])
        }
    }

    @Test fun shadeAndHighlightsChangeWithoutChangingTheSolarDirection() {
        val light = sample(clear)
        val overcast = sample(clear.copy(cloudFraction = 1.0))
        val a = light.asUniforms()
        val b = overcast.asUniforms()
        assertArrayEquals(a.copyOf(3), b.copyOf(3), 0f)
        assertEquals(.52f, light.intensity, .00001f)
        assertEquals(.15f * light.intensity, overcast.intensity, .00001f)
        assertTrue(b[3] < .1f && b[7] == 1f && b[11] == 0f)
        for (i in 4..6) {
            assertTrue(b[i] > a[i] && b[i+4] < a[i+4])
        }
        val dusk = clear.copy(azimuthDeg = 265.0, elevationDeg = 4.0)
        val warm = sample(dusk)
        val morning = sample(dusk.copy(azimuthDeg = 95.0, rising = true))
        assertTrue((warm.color shr 16 and 255) > (warm.color and 255))
        assertTrue((warm.color shr 8 and 255) < (morning.color shr 8 and 255))
        assertTrue(warm.asUniforms()[0] < -.9 && morning.asUniforms()[0] > .9)
    }

    @Test fun themeKeepsItsOwnPaletteAndNoSunIsInventedAtNight() {
        val dark = clear.copy(elevationDeg = -23.0)
        for (w in listOf(clear, dark)) {
            val a = sample(w)
            val b = sample(w, night = true)
            assertNotEquals(a.color, b.color)
            assertArrayEquals(a.asUniforms(), b.asUniforms(), 0f)
            assertEquals(a.color, sample(w.copy(reducedMotion = true)).color)
        }
        val u = sample(dark).asUniforms()
        assertTrue(u[2] < 0 && u[3] == 0f)
        assertTrue((8..10).all { u[it] == 0f })
        assertEquals(0f, sample(dark).intensity, 0f)
        assertTrue(u[4] > .5f && u[6] > u[4])
    }

    @Test fun amountTracksWeatherBlendWithoutPaintingSnowOrWetTunnels() {
        for (kind in RoadWeather.UNKNOWN..RoadWeather.HEAVY_HAIL) {
            for (rate in listOf(null, 0.0, 1.2, 25.0, 1200.0)) {
                val w = clear.copy(kind = kind, mmPerHour = rate, cloudFraction = .45)
                val blend = WeatherBlend()
                blend.update(w, now, 1000L, 0.0, true)
                val sample = sample(w)
                val u = sample.asUniforms()
                val amount = if (kind > 0) blend.current[kind] else 0.0
                assertEquals(amount, sample.rain + sample.snow, .000001)
                assertEquals(amount.toFloat(), u[11], .000001f)
                assertEquals(when (kind) {
                    RoadWeather.SNOW -> amount
                    RoadWeather.SLEET -> amount/3
                    else -> 0.0
                }, sample.snow, .000001)
                assertEquals(0f, sample(w.copy(covered = true)).asUniforms()[11], 0f)
                val base = sample(w.copy(kind = RoadWeather.DRY)).asUniforms()
                assertTrue((4..6).all { abs(u[it] - base[it]) < .04f })
            }
        }
    }

    @Test fun eachSourceExpiresEvenWithoutFurtherFrames() {
        val w = clear.copy(kind = RoadWeather.RAIN, mmPerHour = 10.0, cloudFraction = 1.0)
        val rate = w.rateUntil
        val cloud = w.stationUntil
        val kind = w.kindUntil
        assertEquals(rate, BuildingLight.nextExpiry(w, now))
        assertTrue(sample(w, rate-1).rain > .22)
        assertEquals(.22, sample(w, rate).rain, 0.0)
        assertEquals(cloud, BuildingLight.nextExpiry(w, rate))
        assertEquals(1.0, sample(w, cloud-1).cloud, 0.0)
        assertEquals(0.0, sample(w, cloud).cloud, 0.0)
        assertEquals(kind, BuildingLight.nextExpiry(w, cloud))
        assertEquals(0.0, sample(w, kind).rain, 0.0)
        assertEquals(now+90001L, BuildingLight.nextExpiry(w, kind))
        assertNotNull(BuildingLight.sample(w, now+90000L, false))
        assertNull(BuildingLight.sample(w, now+90001L, false))
        assertNull(BuildingLight.sample(w, now-3001L, false))
        assertNull(BuildingLight.sample(null, now, true))
    }

    @Test fun aPublishedArrayIsNeverMutatedByAnotherSurface() {
        val phone = sample(clear)
        val snapshot = phone.asUniforms()
        val car = sample(clear.copy(elevationDeg = -90.0), night = true)
        val changed = car.asUniforms()
        changed.fill(-1f)
        assertArrayEquals(snapshot, phone.asUniforms(), 0f)
        assertTrue(car.asUniforms()[4] > 0f)
        for (angle in listOf(-90.0, -.575, 0.0, 5.0, 85.0, 90.0)) {
            val light = sample(clear.copy(elevationDeg = angle))
            assertTrue(light.asUniforms().all { it.isFinite() && it in -1f..1f })
            assertTrue(light.polar in 0.0..90.0)
        }
    }
}
