package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.Shader
import kotlin.math.*

/** Transparent texture, composited by the map below roads, symbols and text.
 * The quiet sky is cached independently of the moving precipitation. */
internal class WeatherCanvas {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeCap = Paint.Cap.ROUND }
    private val particles = WeatherParticles()
    private var sky: Bitmap? = null
    private var picture: Bitmap? = null
    private var previous: Sky? = null

    data class Sky(val light: SkyModel.Light, val bearing: Double, val tilt: Double,
                   val cx: Double, val cy: Double, val night: Boolean,
                   val cloud: Double, val haze: Double, val viewport: Double = 1.0)

    fun render(width: Int, height: Int, budget: Int, state: Sky, blend: WeatherBlend,
               seconds: Double, speed: Double): Bitmap {
        val scale = min(1.0, budget.toDouble()/max(width,height))
        val w = max(1,(width*scale).roundToInt())
        val h = max(1,(height*scale).roundToInt())
        if (sky?.width != w || sky?.height != h) {
            sky = Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
            picture = Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
            previous = null
        }
        val background = checkNotNull(sky)
        if (state != previous) {
            background.eraseColor(Color.TRANSPARENT)
            drawSky(Canvas(background), state, w.toFloat(), h.toFloat())
            previous = state
        }
        if (!blend.wet) return background
        val image = checkNotNull(picture)
        image.eraseColor(Color.TRANSPARENT)
        val canvas = Canvas(image)
        canvas.drawBitmap(background,0f,0f,null)
        val unit = min(w,h).toFloat()
        val night = state.night
        particles.visit(blend,seconds,speed,state.tilt,w.toDouble()/h) { drop, type, alpha ->
            val x = (drop.x*w).toFloat()
            val y = (drop.y*h).toFloat()
            val size = max(.56f, (unit*.0043*drop.depth).toFloat())
            when (type) {
                RoadWeather.RAIN -> {
                    val length = unit*.026
                    val dx = (drop.dx*length).toFloat()
                    val dy = (drop.dy*length).toFloat()
                    paint.strokeWidth = size
                    paint.color = if (night) 0xff9ad5ff.toInt() else 0xff357ba6.toInt()
                    paint.alpha = (alpha*113).roundToInt()
                    canvas.drawLine(x-dx,y-dy,x,y,paint)
                    paint.color = Color.WHITE
                    paint.alpha = (alpha*138).roundToInt()
                    canvas.drawLine(x-dx*.29f,y-dy*.29f,x,y,paint)
                }
                RoadWeather.SNOW -> {
                    val r = size*(1.55+.45*drop.flutter).toFloat()
                    paint.color = 0xff739bb8.toInt()
                    paint.alpha = (alpha*79).roundToInt()
                    canvas.drawOval(x-r*1.35f,y-size,x+r*1.35f,y+size*1.7f,paint)
                    paint.color = 0xfff9fdff.toInt()
                    paint.alpha = (alpha*215).roundToInt()
                    canvas.drawOval(x-r,y-size,x+r,y+size,paint)
                }
                else -> {
                    val graupel = type == RoadWeather.GRAUPEL
                    val r = size * when (type) {
                        RoadWeather.GRAUPEL -> .94f
                        RoadWeather.HAIL -> 1.22f
                        else -> 1.84f
                    }
                    paint.color = if (graupel) 0xff8da4b6.toInt() else 0xff426b92.toInt()
                    paint.alpha = (alpha*139).roundToInt()
                    canvas.drawCircle(x,y,r*1.3f,paint)
                    paint.color = if (graupel) 0xffd5e5eb.toInt() else Color.WHITE
                    paint.alpha = (alpha*241).roundToInt()
                    canvas.drawCircle(x,y-r*.3f,r,paint)
                }
            }
        }
        return image
    }

    private fun drawSky(canvas: Canvas, state: Sky, w: Float, h: Float) {
        val light = state.light
        val pitch = SkyModel.smooth((state.tilt-8.0)/49)
        val mist = if (state.night) SkyColor(.35,.47,.57) else SkyColor(.84,.9,.95)
        val overcast = light.sky.mix(mist,.56*state.cloud)
        // Do not simulate night mode on top of an explicitly bright design.
        val opacity = (.052 + .064*pitch) * (if (state.night) .62 else .68+.32*light.day)
        val air = overcast.mix(mist,.73*state.haze)
        paint.color = Color.WHITE
        paint.shader = LinearGradient(0f,0f,0f,h,
            intArrayOf(air.argb(opacity+.17*state.haze*pitch),overcast.argb(.052+.04*state.haze),
                light.sky.argb(.016)), floatArrayOf(0f,.45f,1f), Shader.TileMode.CLAMP)
        canvas.drawPaint(paint)

        val ray = SkyModel.project(light,state.bearing,state.tilt)
        if (ray != null && pitch > 0 && light.twilight > 0) {
            val x = ((state.cx+ray.x*state.viewport)*h).toFloat()
            val y = ((state.cy+ray.y*state.viewport)*h).toFloat()
            val horizon = ((state.cy+ray.horizon*state.viewport)*h).toFloat()
            val direct = pitch*light.twilight*(1-.83*state.cloud)*(1-.7*state.haze)
            val band = light.gold
            // A diffuse band can extend into view from above the frame.
            // Never clamp the disc or the horizon to the edge of the screen.
            paint.shader = RadialGradient(x, horizon, h*.96f,
                intArrayOf(band.argb(.40*direct),band.argb(.18*direct),band.argb(0.0)),
                floatArrayOf(0f,.47f,1f), Shader.TileMode.CLAMP)
            canvas.drawPaint(paint)
            if (light.height >= 0 && y >= horizon-h*.45f) {
                paint.shader = RadialGradient(x,y,h*.22f,band.argb(.35*direct),band.argb(0.0),
                    Shader.TileMode.CLAMP)
                canvas.drawPaint(paint)
                paint.shader = null
                paint.color = SkyColor(1.0,.92,.59).argb(.74*direct)
                canvas.drawCircle(x,y,h*.007f,paint)
            }
        }
        paint.shader = null
        if (state.cloud <= .01 || pitch <= 0.0) return
        // Layered soft banks. Their tone follows the prevailing ambient light.
        val cloud = mist.mix(overcast,.22)
        val strength = pitch*state.cloud*(if (state.night) .12 else .21)
        paint.color = Color.WHITE
        for (i in 0..6) {
            val cx = (w*((i*.618034 + .075)%1)).toFloat()
            val cy = (h*(.025 + .125*((i*.414214)%1))).toFloat()
            canvas.save()
            canvas.scale(1f,.25f,cx,cy)
            paint.shader = RadialGradient(cx,cy,h*(.22f+.08f*(i%3)),cloud.argb(strength),
                cloud.argb(0.0),Shader.TileMode.CLAMP)
            canvas.drawPaint(paint)
            canvas.restore()
        }
        paint.shader = null
    }
}
