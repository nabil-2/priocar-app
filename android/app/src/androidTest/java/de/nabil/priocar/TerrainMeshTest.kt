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

    @Test fun steepTerrainUsesAvailableHeadroomAndStaysSmoothWhileTilting() {
        val ridge = PointF(640f, 260f)
        var previous = ridge.y
        for (frame in 0..120) {
            val surface = TerrainMesh(pose.copy(tilt = frame * .5), 1280, 720) { lat, _ ->
                1000 + (lat - pose.lat) * 111319.49079 * 1.2
            }
            val y = surface.project(ridge).y
            assertTrue("Unexpected jump at frame $frame", abs(y - previous) < 6)
            assertTrue("Peak must stay on the map", y > 0)
            previous = y
        }
        assertTrue("High peaks must use available headroom", ridge.y - previous > 140)
        assertTrue("Moderate slopes must also be legible", slope(.18).project(PointF(640f, 205f)).y < 142)
    }

    @Test fun aRidgeAtAnEdgeCannotSmearTheLastTextureRowAcrossTheForeground() {
        val mesh = slope(-4.0)
        // A peak very close to the camera and a valley at the opposite
        // edge previously stretched just 8 source pixels over hundreds.
        for (x in listOf(320f, 640f, 1150f)) {
            assertTrue(mesh.project(PointF(x, 712f)).y >= 704f)
            assertTrue(mesh.project(PointF(x, 8f)).y <= 16f)
        }
        val cliff = slope(4.0, 90.0)
        for (x in listOf(8f, 1272f)) {
            assertTrue(abs(cliff.project(PointF(x, 360f)).y - 360f) < 8f)
        }
    }

    @Test fun streetScaleAndScreenEdgesLimitTheStretchDuringARotation() {
        for (precise in listOf(true, false)) for (angle in 0 until 360 step 30) {
            val frame = pose.copy(precise = precise, metresPerPixel = .13, bearing = angle.toDouble())
            val mesh = TerrainMesh(frame, 1280, 720) { lat, lon ->
                if (lon < pose.lon - .0003 || lat > pose.lat + .0002) 12.0 else 23.0
            }
            for (x in listOf(20f, 1260f)) {
                val edge = PointF(x, 400f)
                val display = mesh.project(edge)
                assertTrue(abs(display.y - edge.y) < 6)
                near(edge, mesh.original(display))
            }
            near(PointF(640f, 360f), mesh.project(PointF(640f, 360f)))
        }
    }

    @Test fun ruggedReliefKeepsEveryTriangleUprightAndTheOffCentreDriverStationary() {
        for (precise in listOf(true, false)) {
            val eye = PointF(477.25f, 509.75f)
            val mesh = TerrainMesh(pose.copy(precise = precise, cx = eye.x.toDouble(),
                cy = eye.y.toDouble(), bearing = 97.0, tilt = 60.0), 1280, 720) { lat, lon ->
                // Include a missing strip and a steep ridge across the
                // driver's current location, as on a partially loaded pass.
                if (lon in 10.985..10.986) null else
                    1300 + 500 * sin((lat - pose.lat) * 600) + 620 * sin((lon - pose.lon) * 400)
            }
            near(eye, mesh.project(eye))
            near(eye, mesh.original(eye))
            val v = mesh.vertices
            val faces = mesh.triangles
            for (i in faces.indices step 3) {
                val a = faces[i] * 4
                val b = faces[i + 1] * 4
                val c = faces[i + 2] * 4
                val area = (v[b]-v[a]) * (v[c+1]-v[a+1]) - (v[c]-v[a]) * (v[b+1]-v[a+1])
                assertTrue("Folded triangle $i", area > 0)
            }
        }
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
