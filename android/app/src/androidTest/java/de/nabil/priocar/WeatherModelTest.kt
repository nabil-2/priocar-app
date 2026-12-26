package de.nabil.priocar

import kotlin.math.abs
import org.junit.Test

class WeatherModelTest {
    private val now = 1798271100000L
    private val t = now.toDouble()
    private val data = doubleArrayOf(t,130.0,-1.0,1.0,4.0,3.5,.8,4.0,110.0,.5,
        t+600000,t+300000,t+3600000,1.0,1.0)

    private val wet = checkNotNull(RoadWeather.read(data.copyOf().apply {
        this[13] = 0.0
        this[14] = 0.0
    }))

    @Test fun deltaStreamsExpireIndependentlyAndReviewClearsWeather() {
        val phone = RoadFrames()
        val car = RoadFrames()
        val frame = phone.decode(mapOf("weather" to data))
        val covered = checkNotNull(frame.weather)
        check(covered.utcMillis == now && covered.covered && covered.reducedMotion)
        check(covered.kind == RoadWeather.GRAUPEL && covered.kindAt(now) == -1)
        check(covered.rateAt(now) == null && covered.stationAt(now))
        check(phone.decode(mapOf("speedMps" to 10.0)).weather == covered)
        check(car.decode(emptyMap<String,Any>()).weather == null)
        val projected = checkNotNull(car.decode(mapOf("weather" to data.copyOf().apply {
            this[13] = 0.0
            this[14] = 0.0
        }),true).weather)
        check(projected == wet)
        check(phone.decode(mapOf("weather" to doubleArrayOf())).weather == null)
        check(car.decode(emptyMap<String,Any>(),true).weather == wet)
        val review = frame.copy(route = listOf(RoadPoint(53.55,9.98),RoadPoint(53.55,9.99)))
        check(checkNotNull(ReviewDrive().simulate(review,emptyMap<String,Any>())).first.weather == null)
        check(wet.kindAt(now) == 4 && wet.rateAt(now) == 3.5 && wet.cloudFraction == .8)
        check(wet.copy(kind=0).kindAt(now) == 0)
        check(wet.copy(kindUntil=now).kindAt(now) == -1)
        check(wet.copy(rateUntil=now).rateAt(now) == null)
        check(!wet.copy(stationUntil=now).stationAt(now))
        check(!wet.current(now+90001) && !wet.current(now-3001))
        check(wet.kindAt(now+90001) == -1)
        check(RoadWeather.read(data.copyOf(14)) == null)
        check(RoadWeather.read(data.copyOf().apply { this[1]=Double.NaN }) == null)
        check(RoadWeather.read(data.copyOf().apply { this[4]=1.7 }) == null)
        check(RoadWeather.read(data.copyOf().apply { this[13]=2.0 }) == null)
        check(RoadWeather.read(data.copyOf().apply { this[10]=t+900001 })?.kindAt(now) == -1)
        check(RoadWeather.read(data.copyOf().apply { this[5]= -1.0 })?.mmPerHour == null)
    }

    @Test fun daylightUsesTheRealBearingAndLinearColours() {
        val dawn = SkyModel.light(wet.copy(azimuthDeg=90.0, elevationDeg=0.0))
        val dusk = SkyModel.light(wet.copy(azimuthDeg=270.0, rising=false, elevationDeg=0.0))
        check(dawn.gold != dusk.gold && dawn.sky != dusk.sky)
        check(dawn.height in .47.. .49 && dawn.twilight > .99)
        val noon = SkyModel.light(wet.copy(elevationDeg=50.0))
        val night = SkyModel.light(wet.copy(elevationDeg= -20.0))
        check(noon.day == 1.0 && night.day == 0.0 && noon.twilight == 0.0)
        check(SkyModel.project(dawn,90.0,0.0) == null)
        check(SkyModel.project(dawn,270.0,55.0) == null)
        val centre = checkNotNull(SkyModel.project(dawn,90.0,55.0))
        check(abs(centre.x) < 1e-8 && centre.y < centre.horizon && centre.horizon < -.5)
        check(checkNotNull(SkyModel.project(dawn,80.0,55.0)).x > 0.0)
        check(checkNotNull(SkyModel.project(dawn,100.0,55.0)).x < 0.0)
        check(checkNotNull(SkyModel.project(dusk,270.0,55.0)).x == centre.x)
        val grey = SkyColor(0.0,0.0,0.0).mix(SkyColor(1.0,1.0,1.0),.5)
        check(grey.argb(1.0) == 0xffbcbcbc.toInt())
    }

    @Test fun transitionsRespectFreshnessAndCoverWhileTurning() {
        val blend = WeatherBlend()
        val rain = wet.copy(kind=1, windFromDeg=90.0)
        val snow = rain.copy(kind=3)
        blend.update(rain,now,0,0.0,false)
        check(blend.wet && blend.windRight == -4.0 && blend.cloud == .8 && blend.haze > .9)
        val amount = blend.current[1]
        blend.update(snow,now,400,0.0,false)
        blend.update(snow,now,1200,180.0,false)
        check(blend.windRight == 4.0 && blend.moving && abs(blend.current[1]-amount*.5) < 1e-6)
        check(abs(blend.current[3]-amount*.5) < 1e-6)
        blend.update(snow,now,2000,180.0,false)
        check(!blend.moving && blend.current[3] == amount && blend.current[1] == 0.0)
        blend.update(wet.copy(covered=true),now,2001,180.0,false)
        check(!blend.wet)
        blend.update(snow,now,2002,0.0,true)
        check(!blend.moving && blend.wet)
        blend.update(snow.copy(kindUntil=now),now,2010,0.0,false)
        blend.update(snow.copy(kindUntil=now),now,3610,0.0,false)
        check(!blend.wet)
        blend.update(snow.copy(mmPerHour=0.0),now,4000,0.0,true)
        check(!blend.wet)
    }

    @Test fun sixParticleTypesHaveDistinctMotionOrShapeAndRemainStillOnRequest() {
        val blend = WeatherBlend()
        val drops = WeatherParticles()
        val rates = mutableMapOf<Int, Double>()
        for (kind in 1..6) {
            blend.update(wet.copy(kind=kind),now,5000,0.0,true)
            val shapes = mutableSetOf<Int>()
            var first: Pair<Double,Double>? = null
            drops.visit(blend,0.0,0.0,60.0,1.75) { p, shape, opacity ->
                if (first == null) {
                    first = p.x to p.y
                    rates[kind] = p.dy
                }
                check(opacity in 0.0..1.0)
                shapes.add(shape)
            }
            check(shapes == if (kind == 2) setOf(1,3) else setOf(kind))
            var seen = false
            drops.visit(blend,0.0,0.0,60.0,1.75) { p, _, _ ->
                if (!seen) check(first == (p.x to p.y))
                seen = true
            }
            repeat(90) {
                drops.visit(blend,.05,12.0,60.0,1.75) { p, _, _ ->
                    check(p.x in -.061..1.061 && p.y in -.061..1.061)
                }
            }
        }
        check(rates.getValue(3) < rates.getValue(4) && rates.getValue(4) < rates.getValue(1))
        check(rates.getValue(5) > rates.getValue(1) && rates.getValue(6) > rates.getValue(5))
    }
}
