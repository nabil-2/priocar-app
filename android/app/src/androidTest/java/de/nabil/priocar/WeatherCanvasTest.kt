package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.Color
import org.junit.Test

/** Android instrumentation. Exercise real bitmap rasterisation without the network. */
class WeatherCanvasTest {
    private val now = 1798271100000L
    private val sample = RoadWeather(now,90.0,1.0,true,1,7.0,.4,3.0,235.0,7.0,
        now+600000,now+600000,now+3000000,false,false)
    private val canvas = WeatherCanvas()
    private val blend = WeatherBlend()

    private fun pixels(w: RoadWeather, dt: Double, bearing: Double = 90.0,
                       tilt: Double = 60.0): IntArray {
        blend.update(w,now,1000,bearing,true)
        val state = WeatherCanvas.Sky(SkyModel.light(w),bearing,tilt,.75,.6,false,blend.cloud,blend.haze)
        val image: Bitmap = canvas.render(1200,800,480,state,blend,dt,10.0)
        check(image.width == 480 && image.height == 320)
        return IntArray(image.width*image.height).also {
            image.getPixels(it,0,image.width,0,0,image.width,image.height)
        }
    }

    @Test fun cloudsAndSunNeverObscureTheMapOrMoveWithAFlatCompass() {
        val calm = sample.copy(kind=0)
        val east = pixels(calm,0.0)
        val west = pixels(calm,0.0,270.0)
        check(!east.contentEquals(west))
        check(east.all { Color.alpha(it) < 160 })
        check(pixels(calm,0.0,90.0,0.0).contentEquals(pixels(calm,0.0,270.0,0.0)))
        check(pixels(calm.copy(cloudFraction=0.0),0.0).any { Color.alpha(it) > 10 })
    }

    @Test fun fixedMotionShelterAndExpiredRadarKeepTheirPixelContract() {
        val dry = pixels(sample.copy(kind=0),0.0)
        val types = mutableSetOf<Int>()
        for (kind in 1..6) {
            val weather = sample.copy(kind=kind)
            val a = pixels(weather,0.0)
            check(types.add(a.contentHashCode()))
            check(!dry.contentEquals(a))
            check(a.contentEquals(pixels(weather,0.0)))
            check(!a.contentEquals(pixels(weather,.06)))
            check(dry.contentEquals(pixels(weather.copy(covered=true),.06)))
            check(dry.contentEquals(pixels(weather.copy(kindUntil=now),.06)))
        }
    }
}
