package de.nabil.priocar

import android.content.res.AssetManager
import android.graphics.SurfaceTexture
import android.opengl.EGL14.*
import android.opengl.EGLConfig
import android.opengl.GLES20.*
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.cos
import kotlin.math.sin

/** Transparent, depth-tested vehicle surface. Never touches the map SDK's GL context. */
internal class AvatarRenderer(private val assets: AssetManager, private val texture: SurfaceTexture) {
    private val display = eglGetDisplay(EGL_DEFAULT_DISPLAY)
    private var context = EGL_NO_CONTEXT
    private var window = EGL_NO_SURFACE
    private var program = 0
    private var model: String? = null
    private val buffers = IntArray(2)
    private var vertices = 0
    private var resolution = 0
    private var orbit = 0
    private var shadow = 0
    private var night = 0
    private var perspective = 0
    private var lights = 0
    private var bodyColor = 0
    private var known = 0
    private var extent = 0
    private var lens = 0
    private var lenses = emptyList<FloatArray>()
    private var frontAxle = 0
    private var rearAxle = 0
    private lateinit var front: AvatarMesh.Axle
    private lateinit var rear: AvatarMesh.Axle

    private fun config(): EGLConfig? {
        val options = intArrayOf(
            EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT, EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
            EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8,
            // Multisample EGL windows lose alpha in some Android compositors.
            EGL_DEPTH_SIZE, 16, EGL_NONE
        )
        val list = arrayOfNulls<EGLConfig>(1)
        if (!eglChooseConfig(display,options,0,list,0,1,IntArray(1),0)) return null
        return list.first()
    }

    private fun setup(size: Int) {
        check(display != EGL_NO_DISPLAY && eglInitialize(display,IntArray(2),0,IntArray(2),0))
        val format = checkNotNull(config())
        context = eglCreateContext(display,format,EGL_NO_CONTEXT,
            intArrayOf(EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE),0)
        check(context != EGL_NO_CONTEXT)
        texture.setDefaultBufferSize(size,size)
        resolution = size
        window = eglCreateWindowSurface(display,format,texture,intArrayOf(EGL_NONE),0)
        check(window != EGL_NO_SURFACE && eglMakeCurrent(display,window,window,context))
        program = glCreateProgram()
        attach(GL_VERTEX_SHADER,"vert")
        attach(GL_FRAGMENT_SHADER,"frag")
        for ((index, attr) in listOf("position","normal","paint","finish").withIndex()) {
            glBindAttribLocation(program,index,attr)
        }
        glLinkProgram(program)
        val linked = IntArray(1)
        glGetProgramiv(program,GL_LINK_STATUS,linked,0)
        check(linked[0] != 0) { glGetProgramInfoLog(program) }
        glUseProgram(program)
        orbit = glGetUniformLocation(program,"orbit")
        perspective = glGetUniformLocation(program,"perspective")
        frontAxle = glGetUniformLocation(program,"frontAxle")
        rearAxle = glGetUniformLocation(program,"rearAxle")
        shadow = glGetUniformLocation(program,"shadow")
        night = glGetUniformLocation(program,"night")
        lights = glGetUniformLocation(program,"vehicleLights")
        bodyColor = glGetUniformLocation(program,"bodyColor")
        known = glGetUniformLocation(program,"lampsKnown")
        extent = glGetUniformLocation(program,"extent")
        lens = glGetUniformLocation(program,"lens")
        glGenBuffers(2,buffers,0)
        val floor = ByteBuffer.allocateDirect(48).order(ByteOrder.nativeOrder()).asFloatBuffer()
        floor.put(floatArrayOf(-1.5f,0f,-1.5f, 1.5f,0f,-1.5f, -1.5f,0f,1.5f, 1.5f,0f,1.5f)).rewind()
        glBindBuffer(GL_ARRAY_BUFFER,buffers[0])
        glBufferData(GL_ARRAY_BUFFER,48,floor,GL_STATIC_DRAW)
        glEnable(GL_DEPTH_TEST)
        glEnableVertexAttribArray(0)
        check(glGetError() == GL_NO_ERROR)
    }

    private fun attach(type: Int, suffix: String) {
        val shader = glCreateShader(type)
        val source = assets.open("garage/body.$suffix").bufferedReader().use { it.readText() }
        glShaderSource(shader,source)
        glCompileShader(shader)
        val status = IntArray(1)
        glGetShaderiv(shader,GL_COMPILE_STATUS,status,0)
        check(status[0] != 0) { glGetShaderInfoLog(shader) }
        glAttachShader(program,shader)
        glDeleteShader(shader)
    }

    private fun upload(id: String) {
        val mesh = AvatarMesh.load(assets,id)
        glBindBuffer(GL_ARRAY_BUFFER,buffers[1])
        glBufferData(GL_ARRAY_BUFFER,mesh.bytes.limit(),mesh.bytes,GL_STATIC_DRAW)
        vertices = mesh.bytes.limit()/AvatarMesh.STRIDE
        lenses = lampCentres(mesh.bytes)
        // The two SUVs have separate low-mounted tail lamp assemblies.
        val lampLayout = when (id) {
            "lc70" -> 1f
            "g63" -> 2f
            else -> 0f
        }
        glUniform1f(glGetUniformLocation(program, "lampLayout"), lampLayout)
        front = mesh.front
        rear = mesh.rear
        glUniform4f(glGetUniformLocation(program,"bounds"),mesh.widthRadius,mesh.midHeight,mesh.lengthRadius,VehicleCamera.NORMALIZED_RADIUS)
        check(glGetError() == GL_NO_ERROR)
        model = id
    }

    // Mean position of each outer lens in model metres. The two sides
    // are symmetric. Exclude the central brake strip and low fog lights.
    private fun lampCentres(bytes: ByteBuffer): List<FloatArray> {
        val pairs = List(2) { FloatArray(4) }
        for (p in 0 until bytes.limit() step AvatarMesh.STRIDE) {
            val emission = bytes.get(p + 29).toInt() and 255
            if (emission <= 51) continue
            val x = kotlin.math.abs(bytes.getFloat(p))
            val y = bytes.getFloat(p + 4)
            val z = bytes.getFloat(p + 8)
            if (x <= .30f || y <= .46f) continue
            val centre = when {
                z < -1f && emission > 153 && (bytes.get(p + 26).toInt() and 255) > 229 -> pairs[0]
                z > 1f && (bytes.get(p + 25).toInt() and 255) < 51 -> pairs[1]
                else -> continue
            }
            centre[0] += x
            centre[1] += y
            centre[2] += z
            centre[3] += 1f
        }
        return pairs.filter { it[3] > 0f }.onEach { c ->
            for (i in 0..2) c[i] /= c[3]
        }
    }

    private fun bloom() {
        glDisable(GL_DEPTH_TEST)
        glEnable(GL_BLEND)
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
        glUniform1f(shadow, 2f)
        glBindBuffer(GL_ARRAY_BUFFER, buffers[0])
        for (i in 1..3) glDisableVertexAttribArray(i)
        glVertexAttribPointer(0, 3, GL_FLOAT, false, 0, 0)
        for (centre in lenses) {
            for (side in 0..1) {
                val x = if (side == 0) -centre[0] else centre[0]
                glUniform3f(lens, x, centre[1], centre[2])
                glDrawArrays(GL_TRIANGLE_STRIP, 0, 4)
            }
        }
        glDisable(GL_BLEND)
        glEnable(GL_DEPTH_TEST)
    }

    // Evaluate the angle once per axle, not once per wheel vertex.
    private fun roll(location: Int, axle: AvatarMesh.Axle, distance: Float) {
        val angle = axle.angle(distance)
        glUniform4f(location, axle.radius, axle.z, cos(angle).toFloat(), sin(angle).toFloat())
    }

    fun draw(pose: AvatarPose) {
        if (context == EGL_NO_CONTEXT) setup(pose.pixels)
        if (pose.id != model) upload(pose.id)
        if (resolution != pose.pixels) {
            resolution = pose.pixels
            texture.setDefaultBufferSize(resolution,resolution)
        }
        // Buffer resize takes effect on the next dequeue. Query the actual size
        // so the car never jumps into a corner during the transition.
        val w = IntArray(1)
        val h = IntArray(1)
        check(eglQuerySurface(display,window,EGL_WIDTH,w,0))
        check(eglQuerySurface(display,window,EGL_HEIGHT,h,0))
        glViewport(0,0,w[0],h[0])
        val yaw = Math.toRadians(pose.yaw.toDouble())
        val tilt = Math.toRadians(pose.tilt.toDouble())
        glUniform4f(orbit,cos(yaw).toFloat(),sin(yaw).toFloat(),cos(tilt).toFloat(),sin(tilt).toFloat())
        glUniform1f(night,if (pose.night) 1f else 0f)
        glUniform1f(perspective,pose.perspective)
        // Match the normalized sRGB vertex attribute. Zero restores the mesh
        // paint, including when a previously customized model is replaced.
        val rgb = pose.vehiclePaint
        glUniform3f(bodyColor, ((rgb ushr 16) and 255) / 255f,
            ((rgb ushr 8) and 255) / 255f, (rgb and 255) / 255f)
        val power = pose.powers
        glUniform1f(known, 1f) // AvatarView already resolved the night fallback before fading.
        glUniform1f(extent, pose.extent)
        glUniform4f(lights, power.left, power.right, power.brake, power.dipped)
        roll(frontAxle, front, pose.distance)
        roll(rearAxle, rear, pose.distance)
        glClearColor(0f,0f,0f,0f)
        glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
        glUniform1f(shadow,1f)
        glBindBuffer(GL_ARRAY_BUFFER,buffers[0])
        for (i in 1..3) glDisableVertexAttribArray(i)
        glVertexAttribPointer(0,3,GL_FLOAT,false,0,0)
        glDrawArrays(GL_TRIANGLE_STRIP,0,4)
        glUniform1f(shadow,0f)
        glBindBuffer(GL_ARRAY_BUFFER,buffers[1])
        for (i in 1..3) glEnableVertexAttribArray(i)
        glVertexAttribPointer(0,3,GL_FLOAT,false,AvatarMesh.STRIDE,0)
        glVertexAttribPointer(1,3,GL_FLOAT,false,AvatarMesh.STRIDE,12)
        glVertexAttribPointer(2,4,GL_UNSIGNED_BYTE,true,AvatarMesh.STRIDE,24)
        glVertexAttribPointer(3,4,GL_UNSIGNED_BYTE,true,AvatarMesh.STRIDE,28)
        glDrawArrays(GL_TRIANGLES,0,vertices)
        if (pose.night && power != LampPowers.OFF) bloom()
        check(glGetError() == GL_NO_ERROR && eglSwapBuffers(display,window))
    }

    fun close() {
        if (display == EGL_NO_DISPLAY) return
        eglMakeCurrent(display,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT)
        if (window != EGL_NO_SURFACE) eglDestroySurface(display,window)
        if (context != EGL_NO_CONTEXT) eglDestroyContext(display,context)
        eglReleaseThread()
        eglTerminate(display)
    }
}
