package de.nabil.priocar

import android.graphics.PointF
import android.graphics.SurfaceTexture
import android.opengl.EGL14.*
import android.opengl.GLES11Ext.GL_TEXTURE_EXTERNAL_OES
import android.opengl.GLES20.*
import android.os.Handler
import android.os.HandlerThread
import android.view.TextureView
import android.view.ViewGroup
import org.maplibre.android.maps.MapLibreMap
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.FutureTask

/** MapLibre Native draws a flat ground plane. In terrain mode only, interpose
 * a GPU texture between that surface and the display. Reuse the same tiles,
 * renderer and gestures without copying screen pixels back to the CPU. */
internal class TerrainSurface(private val view: TextureView) : TextureView.SurfaceTextureListener {
    private val map = requireNotNull(view.surfaceTextureListener)
    private var pipe: ElevationPipe? = null
    private val heightsChanged = Runnable { update(lastMap, high) }
    private var active = false
    private var wanted = false
    private var width = 0
    private var height = 0

    val ready get() = pipe?.mesh?.pose?.let { it.revision > 0 && it.tilt > 0 } == true

    fun enable(value: Boolean) {
        if (value == wanted) return
        wanted = value
        // Recreate only the display surface, so there is never more than one
        // producer connected to the output BufferQueue.
        val parent = view.parent as? ViewGroup
        if (parent == null || !view.isAvailable) {
            view.surfaceTextureListener = if (value) this else map
            return
        }
        val index = parent.indexOfChild(view)
        parent.removeView(view)
        view.surfaceTextureListener = if (value) this else map
        parent.addView(view, index)
    }

    override fun onSurfaceTextureAvailable(surface: SurfaceTexture, w: Int, h: Int) {
        width = w
        height = h
        val p = ElevationPipe()
        // Fall back to the shaded style if the GPU cannot sample external textures.
        pipe = if (p.open(surface, w, h)) p else null
        active = true
        if (pipe != null) TerrainGrid.addListener(heightsChanged)
        map.onSurfaceTextureAvailable(pipe?.input ?: surface, w, h)
        update(lastMap, high)
    }

    override fun onSurfaceTextureSizeChanged(surface: SurfaceTexture, w: Int, h: Int) {
        width = w
        height = h
        pipe?.input?.setDefaultBufferSize(w, h)
        map.onSurfaceTextureSizeChanged(pipe?.input ?: surface, w, h)
        update(lastMap, high)
    }

    override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {
        map.onSurfaceTextureUpdated(pipe?.input ?: surface)
    }

    override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean {
        active = false
        TerrainGrid.removeListener(heightsChanged)
        val release = map.onSurfaceTextureDestroyed(pipe?.input ?: surface)
        val p = pipe ?: return release
        pipe = null
        p.close(surface, release)
        return false
    }

    private var high = true
    private var lastMap: MapLibreMap? = null
    fun update(road: MapLibreMap?, precise: Boolean) {
        if (!wanted || road == null) return
        high = precise
        lastMap = road
        val p = pipe ?: return
        if (!active || width <= 0 || height <= 0) return
        val position = road.cameraPosition
        val target = position.target ?: return
        val center = road.projection.toScreenLocation(target)
        val mpp = road.projection.getMetersPerPixelAtLatitude(target.latitude)
        val pose = TerrainMesh.Pose(target.latitude, target.longitude,
            center.x.toDouble(), center.y.toDouble(), mpp, position.tilt, position.bearing,
            precise, TerrainGrid.revision)
        p.request(pose, width, height)
    }

    fun project(p: PointF) = pipe?.mesh?.project(p) ?: p
    fun original(p: PointF) = pipe?.mesh?.original(p) ?: p
}

/** Each surface owns its EGL context. Old GL work can finish after a rotation
 * without holding up UI teardown or drawing onto the replacement surface. */
private class ElevationPipe {
    private val thread = HandlerThread("PrioCar relief").apply { start() }
    private val gl = Handler(thread.looper)
    private var display = EGL_NO_DISPLAY
    private var context = EGL_NO_CONTEXT
    private var window = EGL_NO_SURFACE
    private lateinit var texture: SurfaceTexture
    val input get() = texture
    private var program = 0
    private var transform = 0
    private val matrix = FloatArray(16)
    private var current = false
    @Volatile private var closed = false
    @Volatile var mesh: TerrainMesh? = null
        private set
    private data class Frame(val pose: TerrainMesh.Pose, val w: Int, val h: Int)
    @Volatile private var latest: Frame? = null
    private var shown: Frame? = null
    private val vertices = buffer(41 * 55 * 4 * 4).asFloatBuffer()
    private val indices = buffer(40 * 54 * 6 * 2).asShortBuffer()

    fun open(output: SurfaceTexture, w: Int, h: Int): Boolean {
        val task = FutureTask {
            try {
                display = eglGetDisplay(EGL_DEFAULT_DISPLAY)
                check(eglInitialize(display, null, 0, null, 0))
                val configs = arrayOfNulls<android.opengl.EGLConfig>(1)
                val count = IntArray(1)
                check(eglChooseConfig(display, intArrayOf(EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
                    EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT, EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8,
                    EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_NONE), 0, configs, 0, 1, count, 0))
                check(count[0] > 0)
                context = eglCreateContext(display, configs[0], EGL_NO_CONTEXT,
                    intArrayOf(EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE), 0)
                window = eglCreateWindowSurface(display, configs[0], output, intArrayOf(EGL_NONE), 0)
                check(eglMakeCurrent(display, window, window, context))
                program = glCreateProgram()
                shader(GL_VERTEX_SHADER, """
                    attribute vec4 position;
                    uniform mat4 matrix;
                    varying vec2 uv;
                    void main(){
                        gl_Position=vec4(position.xy,0.0,1.0);
                        uv=(matrix*vec4(position.zw,0.0,1.0)).xy;
                    }
                """)
                shader(GL_FRAGMENT_SHADER, """
                    #extension GL_OES_EGL_image_external : require
                    precision mediump float;
                    uniform samplerExternalOES streets;
                    varying vec2 uv;
                    void main(){ gl_FragColor=texture2D(streets,uv); }
                """)
                glBindAttribLocation(program, 0, "position")
                glLinkProgram(program)
                glGetProgramiv(program, GL_LINK_STATUS, count, 0)
                check(count[0] != 0)
                glUseProgram(program)
                transform = glGetUniformLocation(program, "matrix")
                glEnableVertexAttribArray(0)
                glGenTextures(1, count, 0)
                glBindTexture(GL_TEXTURE_EXTERNAL_OES, count[0])
                glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
                glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
                texture = SurfaceTexture(count[0])
                texture.setDefaultBufferSize(w, h)
                texture.setOnFrameAvailableListener({
                    if (!closed) {
                        texture.updateTexImage()
                        texture.getTransformMatrix(matrix)
                        current = true
                        draw()
                    }
                }, gl)
                true
            } catch (_: RuntimeException) {
                dispose()
                false
            }
        }
        gl.post(task)
        return task.get()
    }

    private fun shader(type: Int, source: String) {
        val id = glCreateShader(type)
        glShaderSource(id, source)
        glCompileShader(id)
        glAttachShader(program, id)
        glDeleteShader(id)
    }

    private val repaint = Runnable { draw() }

    fun request(pose: TerrainMesh.Pose, w: Int, h: Int) {
        val next = Frame(pose, w, h)
        if (latest == next || closed) return
        latest = next
        // A newly available height tile may not generate a map frame.
        gl.removeCallbacks(repaint)
        gl.postDelayed(repaint, 32)
    }

    private fun draw() {
        val frame = latest ?: return
        if (!current || closed) return
        if (shown != frame) {
            val m = TerrainMesh(frame.pose, frame.w, frame.h)
            vertices.clear()
            vertices.put(m.vertices).rewind()
            indices.clear()
            indices.put(m.triangles).rewind()
            glViewport(0, 0, frame.w, frame.h)
            mesh = m
            shown = frame
        }
        glUniformMatrix4fv(transform, 1, false, matrix, 0)
        glVertexAttribPointer(0, 4, GL_FLOAT, false, 16, vertices)
        glDrawElements(GL_TRIANGLES, mesh!!.triangles.size, GL_UNSIGNED_SHORT, indices)
        eglSwapBuffers(display, window)
    }

    fun close(output: SurfaceTexture, releaseInput: Boolean) {
        closed = true
        gl.removeCallbacks(repaint)
        gl.post {
            texture.setOnFrameAvailableListener(null)
            if (releaseInput) texture.release()
            dispose()
            output.release()
        }
    }

    private fun dispose() {
        if (display != EGL_NO_DISPLAY) {
            eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT)
            if (window != EGL_NO_SURFACE) eglDestroySurface(display, window)
            if (context != EGL_NO_CONTEXT) eglDestroyContext(display, context)
            eglTerminate(display)
        }
        eglReleaseThread()
        thread.quitSafely()
    }

    private fun buffer(size: Int) = ByteBuffer.allocateDirect(size).order(ByteOrder.nativeOrder())
}
