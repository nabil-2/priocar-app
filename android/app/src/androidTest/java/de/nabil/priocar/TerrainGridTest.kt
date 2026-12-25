package de.nabil.priocar

import android.graphics.Bitmap
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executor

@RunWith(AndroidJUnit4::class)
class TerrainGridTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val direct = Executor { it.run() }
    private val world = TerrainStyle.BASE + "0/0/0.png"

    private fun color(metres: Double): Int = 0xff000000.toInt() or (0x800000 + (metres * 256).toInt())
    private fun png(metres: Double, side: Int = 256, draw: (Bitmap) -> Unit = {}): ByteArray {
        val image = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        return try {
            image.eraseColor(color(metres))
            draw(image)
            ByteArrayOutputStream().use {
                check(image.compress(Bitmap.CompressFormat.PNG, 100, it))
                it.toByteArray()
            }
        } finally { image.recycle() }
    }

    private fun testCache(run: (File) -> Unit) {
        val dir = File(context.cacheDir, "terrain-test-" + System.nanoTime())
        try { run(dir) } finally { dir.deleteRecursively() }
    }

    @Test fun hamburgSheetTroughIsRepairedForBothHillshadeAndMeshOnlyWithColumnEvidence() {
        for ((key, column, values) in listOf(
            Triple("15/17294/10590.png", 54, listOf(19.3, 13.5, 15.5, 21.2)),
            Triple("14/8647/5295.png", 27, listOf(15.9, 18.9))
        )) {
            val url = TerrainStyle.BASE + key
            fun sample(lines: Int) = png(23.2) { image ->
                for (y in 0 until lines) values.forEachIndexed { x, h ->
                    image.setPixel(column + x, y, color(h))
                }
                image.setPixel(column + 1, 150, color(5.5))
            }
            val isolated = sample(1)
            assertSame(isolated, TerrainRepair.correct(url, isolated))
            val original = sample(256)
            assertSame(original, TerrainRepair.correct(world, original))
            val fixed = TerrainRepair.correct(url, original)
            assertNotSame(original, fixed)
            val image = android.graphics.BitmapFactory.decodeByteArray(fixed, 0, fixed.size)
            try {
                for (x in column - 1..column + values.size) assertEquals(color(23.2), image.getPixel(x, 100))
                assertEquals(color(5.5), image.getPixel(column + 1, 150))
            } finally { image.recycle() }
            assertSame(fixed, TerrainRepair.correct(url, fixed))
        }
    }

    @Test fun nativeCacheMissIsRepairedOnceAcrossDisplaysAndSkipsExistingTiles() {
        val jobs = mutableListOf<Runnable>()
        val grid = TerrainCache(direct)
        val reads = mutableListOf<String>()
        val recovery = TerrainRecovery(grid, Executor { jobs.add(it) }) { url ->
            reads.add(url)
            if (url == world) png(875.5) else throw java.io.IOException()
        }
        repeat(5) { recovery.parsed(0, 0, 0) }
        recovery.parsed(1, 0, 0)
        assertEquals(1, jobs.size)
        jobs.removeAt(0).run()
        assertEquals(875.5, grid.elevation(0.0, 0.0)!!, 0.001)
        recovery.parsed(0, 0, 0)
        assertTrue(jobs.isEmpty())
        assertEquals(listOf(world), reads)
        recovery.parsed(1, 0, 1)
        jobs.removeAt(0).run()
        recovery.parsed(1, 0, 1)
        assertTrue(jobs.isEmpty())
        recovery.parsed(0, 0, 1)
        grid.capture(TerrainStyle.BASE + "1/0/0.png", png(26.0))
        jobs.removeAt(0).run()
        assertEquals(2, reads.size)
    }

    @Test fun dayAndNightReliefRemainUnderWaterRoadsBuildingsAndLabels() {
        val base = context.assets.open("road-style.json").bufferedReader().use { it.readText() }
        val colors = mutableSetOf<String>()
        for (night in listOf(false, true)) {
            val root = JSONObject(TerrainStyle.apply(base, night))
            val dem = root.getJSONObject("sources").getJSONObject(TerrainStyle.SOURCE)
            assertEquals("raster-dem", dem.getString("type"))
            assertEquals("terrarium", dem.getString("encoding"))
            assertEquals(256, dem.getInt("tileSize"))
            assertEquals(15, dem.getInt("maxzoom"))
            assertTrue(dem.getString("attribution").contains("Mapzen"))
            val layers = root.getJSONArray("layers")
            val ids = (0 until layers.length()).map { layers.getJSONObject(it).getString("id") }
            val relief = ids.indexOf(TerrainStyle.LAYER)
            assertTrue(relief > ids.indexOf("landuse"))
            for (id in listOf("water", "buildings", "street", "route", "road-names")) {
                assertTrue(relief < ids.indexOf(id))
            }
            val layer = layers.getJSONObject(relief)
            assertEquals("hillshade", layer.getString("type"))
            assertEquals(TerrainStyle.SOURCE, layer.getString("source"))
            colors += layer.getJSONObject("paint").getString("hillshade-highlight-color")
        }
        assertEquals(2, colors.size)
        assertFalse(JSONObject(base).getJSONObject("sources").has(TerrainStyle.SOURCE))
    }

    @Test fun decodesTerrariumFractionalAndNegativeValuesAndInterpolatesPixelCentres() {
        val grid = TerrainCache(direct)
        assertNull(grid.elevation(0.0, 0.0))
        grid.capture(world, png(-8.75) {
            it.setPixel(127, 127, color(10.0))
            it.setPixel(128, 127, color(20.0))
            it.setPixel(127, 128, color(40.0))
            it.setPixel(128, 128, color(80.0))
        })
        assertEquals(37.5, checkNotNull(grid.elevation(0.0, 0.0)), .0001)
        assertEquals(-8.75, checkNotNull(grid.elevation(-33.0, 42.0)), .0001)
        grid.capture(TerrainStyle.BASE + "15/17383/11468.png", png(2947.55859375))
        assertEquals(2947.55859375, checkNotNull(grid.elevation(47.421, 10.985)), .0001)
        assertEquals(-8.75, checkNotNull(grid.elevation(53.55, 9.99)), .0001)
        assertNull(grid.elevation(Double.NaN, 0.0))
        assertNull(grid.elevation(89.0, 0.0))
        assertNull(grid.elevation(0.0, Double.POSITIVE_INFINITY))
    }

    @Test fun stitchesAdjacentTilesAndWrapsTheDateLine() {
        val grid = TerrainCache(direct)
        grid.capture(TerrainStyle.BASE + "1/0/0.png", png(10.0))
        grid.capture(TerrainStyle.BASE + "1/1/0.png", png(50.0))
        grid.capture(TerrainStyle.BASE + "1/0/1.png", png(90.0))
        grid.capture(TerrainStyle.BASE + "1/1/1.png", png(130.0))
        for (lon in listOf(-180.0, 0.0, 180.0)) {
            assertEquals(30.0, checkNotNull(grid.elevation(10.0, lon)), .0001)
            assertEquals(70.0, checkNotNull(grid.elevation(0.0, lon)), .0001)
        }
    }

    @Test fun everyPointInOneMeshUsesTheSameElevationSnapshot() {
        val grid = TerrainCache(direct)
        grid.capture(world, png(200.0))
        val frame = grid.sampler()
        grid.capture(world, png(1200.0))
        assertEquals(200.0, checkNotNull(frame(47.0, 10.0)), .001)
        assertEquals(1200.0, checkNotNull(grid.sampler()(47.0, 10.0)), .001)
    }

    @Test fun steepViewKeepsItsAnchorAndSeamsWhenFullResolutionTilesAreEvicted() = testCache { dir ->
        val jobs = ArrayDeque<Runnable>()
        val grid = TerrainCache(Executor { jobs.addLast(it) })
        grid.open(dir)
        val high = png(2800.125)
        val low = png(1700.125)
        // Fill more than the full-resolution budget at z7. The first
        // tile is reduced and the last one remains full resolution.
        for (x in 0..55) {
            grid.capture(TerrainStyle.BASE + "7/$x/64.png", if (x == 0) high else low)
            jobs.removeFirst().run()
        }
        assertEquals(56, dir.listFiles()?.size)
        val frame = grid.sampler()
        val side = 360.0 / 128
        assertEquals(2800.125, checkNotNull(frame(-1.0, -180.0 + side * .5)), .001)
        assertEquals(2250.125, checkNotNull(frame(-1.0, -180.0 + side)), .001)
        for (x in 2..54) {
            assertEquals(1700.125, checkNotNull(frame(-1.0, -180.0 + side * x)), .001)
        }
        assertTrue("No restore/eviction loop for a stationary view", jobs.isEmpty())
    }

    @Test fun malformedResponsesAndUnrelatedHostsCannotReplaceAValidTile() {
        val grid = TerrainCache(direct)
        grid.capture(world, png(14.421875))
        val before = grid.revision
        val valid = png(999.0)
        for (bad in listOf("1/2/0.png", "15/9/32768.png", "16/88/23.png", "0/0/0.jpg", "../0/0/0.png")) {
            grid.capture(TerrainStyle.BASE + bad, valid)
        }
        grid.capture(world.replace("s3.amazonaws.com", "example.org"), valid)
        grid.capture(world, png(28.0, side = 32))
        grid.capture(world, ByteArray(150))
        grid.capture(world, png(-32768.0))
        assertEquals(before, grid.revision)
        assertEquals(14.421875, checkNotNull(grid.elevation(53.55, 9.99)), .0001)
    }

    @Test fun restoredDiskIndexLoadsLazilyAndCoalescesRepeatedRenderQueries() = testCache { dir ->
        val first = TerrainCache(direct)
        first.open(dir)
        first.capture(TerrainStyle.BASE + "14/8646/5295.png", png(14.421875))
        val jobs = ArrayDeque<Runnable>()
        val restored = TerrainCache(Executor { jobs.addLast(it) })
        restored.open(dir)
        val before = restored.revision
        assertTrue(jobs.isEmpty())
        val frame = restored.sampler()
        repeat(30) { assertNull(frame(53.55, 9.99)) }
        repeat(30) { assertNull(restored.elevation(53.55, 9.99)) }
        assertEquals(1, jobs.size)
        jobs.removeFirst().run()
        assertTrue(restored.revision > before)
        assertEquals(14.421875, checkNotNull(restored.elevation(53.55, 9.99)), .0001)
        assertTrue(jobs.isEmpty())
    }

    @Test fun cacheIsBoundedAndCorruptDiskDataDoesNotReplaceCoarserTerrain() = testCache { dir ->
        val grid = TerrainCache(direct)
        grid.open(dir)
        val tile = png(4.0)
        repeat(67) { grid.capture(TerrainStyle.BASE + "7/$it/0.png", tile) }
        assertTrue(dir.listFiles()!!.size <= 64)
        val local = TerrainStyle.BASE + "14/8646/5295.png"
        grid.capture(local, tile)
        File(dir, "${TerrainCache.identifier(local)}.png").writeBytes(ByteArray(128))
        val restored = TerrainCache(direct)
        restored.open(dir)
        restored.capture(world, png(7.5))
        assertEquals(7.5, checkNotNull(restored.elevation(53.55, 9.99)), .0001)
        assertEquals(7.5, checkNotNull(restored.elevation(53.55, 9.99)), .0001)
    }
}
