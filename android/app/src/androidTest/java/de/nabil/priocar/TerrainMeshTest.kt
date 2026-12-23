package de.nabil.priocar

import android.graphics.PointF
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.*

@RunWith(AndroidJUnit4::class)
class TerrainMeshTest {
    private val pose = TerrainMesh.Pose(47.45, 10.98, 640.0, 360.0, 4.0,
        56.0, 0.0, precise = true, revision = 1L)

    private fun near(expected: PointF, actual: PointF) {
        assertEquals(expected.x, actual.x, .005f)
        assertEquals(expected.y, actual.y, .005f)
    }

    private fun slope(grade: Double, bearing: Double = 0.0) =
        TerrainMesh(pose.copy(bearing = bearing), 1280, 720) { lat, _ ->
            1000 + (lat - pose.lat) * 111319.49079 * grade
        }

    @Test fun noMotionWithoutPitchOrAValidHeightDifference() {
        val meshes = listOf(
            TerrainMesh(pose.copy(tilt = 0.0), 1280, 720) { _, _ -> error("Flat view needs no samples") },
            TerrainMesh(pose, 1280, 720) { _, _ -> null },
            TerrainMesh(pose, 1280, 720) { _, _ -> 2748.2 },
            TerrainMesh(pose, 1280, 720) { lat, _ -> if (lat == pose.lat) 1350.0 else Double.NaN }
        )
        for (mesh in meshes) {
            assertTrue(mesh.vertices.all(Float::isFinite))
            for (p in listOf(PointF(50f, 530f), PointF(715.5f, 112.3f), PointF(1280f, 720f))) {
                near(p, mesh.project(p))
                near(p, mesh.original(p))
            }
        }
    }

    @Test fun aNorthwardSlopeRisesOnTheCorrectSideOfTheCamera() {
        val up = slope(.18)
        val top = PointF(640f, 205f)
        val bottom = PointF(640f, 492f)
        assertTrue(up.project(top).y < top.y - 20)
        assertTrue(up.project(bottom).y > bottom.y + 20)
        assertTrue(slope(.18, 180.0).project(top).y > top.y + 20)
        val east = slope(.18, 90.0)
        assertTrue(east.project(PointF(300f, 360f)).y < 330f)
        assertTrue(east.project(PointF(980f, 360f)).y > 390f)
        for (p in listOf(PointF(640f, 360f), PointF(0f, 220f), PointF(211f, 720f), PointF(18f, -4f))) {
            near(p, up.project(p))
            near(p, up.original(p))
        }
    }

    @Test fun projectedPanDistanceTracksTheDisplayedRoadOnASlope() {
        val surface = slope(.18)
        val focus = PointF(625f, 290f)
        val start = surface.project(focus)
        val target = surface.panTarget(focus, 31f, -72f)
        near(PointF(start.x + 31f, start.y - 72f), surface.project(target))
        assertTrue(abs(target.y - (focus.y - 72f)) > 2f)
        near(PointF(625f, 290f), focus)
    }

    @Test fun inverseHitsTheDrawnTriangleOnSteepSlopes() {
        // Iteratively subtracting the displacement missed this sample by 8 px
        // at a 30% grade and by more than 70 px on a rock face.
        for ((grade, y) in listOf(.30 to 133f, 1.0 to 200f, 5.0 to 349f, -1.0 to 573f)) {
            val mesh = slope(grade)
            val street = PointF(640f, y)
            val display = mesh.project(street)
            assertTrue(abs(street.y - display.y) > 25)
            near(street, mesh.original(display))
        }
    }

    @Test fun interpolatedMapAndHitCoordinatesUseBothTrianglesAtEachQuality() {
        for (precise in listOf(true, false)) {
            val mesh = TerrainMesh(pose.copy(precise = precise, cx = 713.0, cy = 450.0, bearing = 218.0),
                1280, 720) { lat, lon ->
                850 + 95 * sin((lat - pose.lat) * 100) + 35 * cos((lon - pose.lon) * 115)
            }
            val v = mesh.vertices
            val indices = mesh.triangles
            for (i in indices.indices step 51) {
                val a = indices[i] * 4
                val b = indices[i + 1] * 4
                val c = indices[i + 2] * 4
                fun mix(k: Int) = v[a+k] * .33f + v[b+k] * .42f + v[c+k] * .25f
                val display = PointF((mix(0) + 1f) * 640, (1f - mix(1)) * 360)
                val street = PointF(mix(2) * 1280, (1f - mix(3)) * 720)
                near(display, mesh.project(street))
                near(street, mesh.original(display))
            }
        }
    }

    @Test fun elevationQueriesWrapAtTheDateLine() {
        var wrapped = false
        TerrainMesh(pose.copy(lon = 179.999), 1280, 720) { _, longitude ->
            assertTrue(longitude in -180.0..180.0)
            if (longitude < -179) wrapped = true
            400.0
        }
        assertTrue(wrapped)
    }
}
