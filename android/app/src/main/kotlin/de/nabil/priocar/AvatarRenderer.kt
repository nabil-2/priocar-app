package de.nabil.priocar

import android.content.res.AssetManager
import android.graphics.SurfaceTexture
import android.opengl.EGL14.*
import android.opengl.EGLConfig
import android.opengl.GLES20.*
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.GZIPInputStream
import kotlin.math.cos
import kotlin.math.sin

/** Reserve the largest render target for displays that can show its detail. */
internal object AvatarRaster {
    fun pixels(size: Float, night: Boolean, performanceMode: Boolean = true) = when {
        size <= 220f -> 256
        size <= 320f || (night && size <= 465f) -> 512
        // Keep beam coverage and on-screen scale identical. Only reduce
        // the off-screen colour and depth buffers in the larger tiers.
        !performanceMode -> if (size > 1130f) 1024 else 768
        size > 1130f -> 1536
        else -> 1024
    }

    fun limit(texture: Int, buffer: Int, width: Int, height: Int): Int {
        val side = minOf(texture, buffer, width, height)
        return when {
            side >= 1536 -> 1536
            side <= 0 -> 1024
            else -> minOf(1024, side)
        }
    }
}

/** Transparent, depth-tested vehicle surface. Never touches the map SDK's GL context. */
internal class AvatarRenderer(private val assets: AssetManager, private val texture: SurfaceTexture) {
    private val display = eglGetDisplay(EGL_DEFAULT_DISPLAY)
    private var context = EGL_NO_CONTEXT
    private var window = EGL_NO_SURFACE
    private var program = 0
    private var model: String? = null
    private val buffers = IntArray(3) // ground, body, wipers
    private var wipers: Wipers? = null
    private var wiperBytes = 0
    private var uploadedPhase = -1f
    private var vertices = 0
    private var opaque = 0
    private var resolution = 0
    private var maxPixels = 1024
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

    // Share one pair of small textures and a depth buffer across vehicles.
    // They belong to the avatar's private EGL context, never the map SDK.
    private val mapWidth = 256
    private val mapHeight = 512
    private val textures = IntArray(2)
    private val roofMask = IntArray(1)
    private val framebuffer = IntArray(1)
    private val depth = IntArray(1)
    private var canProject = false
    private var doorOpening = -1
    private var hatchOpening = -1
    private var shadowKey = -1

    private fun setupShadow() {
        glActiveTexture(GL_TEXTURE0)
        glUniform1i(glGetUniformLocation(program, "footprint"), 0)
        glGenTextures(2, textures, 0)
        for (texture in textures) {
            glBindTexture(GL_TEXTURE_2D, texture)
            glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, mapWidth, mapHeight, 0,
                GL_RGBA, GL_UNSIGNED_BYTE, null)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
        }
        glGenFramebuffers(1, framebuffer, 0)
        glGenRenderbuffers(1, depth, 0)
        glBindFramebuffer(GL_FRAMEBUFFER, framebuffer[0])
        glBindRenderbuffer(GL_RENDERBUFFER, depth[0])
        glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT16, mapWidth, mapHeight)
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, depth[0])
        glBindRenderbuffer(GL_RENDERBUFFER, 0)
        target(textures[0])
        canProject = glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
        glBindFramebuffer(GL_FRAMEBUFFER, 0)
        if (!canProject) {
            // Unsupported off-screen target: leave the road transparent.
            glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 1, 1, 0,
                GL_RGBA, GL_UNSIGNED_BYTE, ByteBuffer.allocateDirect(4))
        }
    }

    private fun target(texture: Int) {
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0)
    }

    private fun filter(texture: Int) {
        glBindTexture(GL_TEXTURE_2D, texture)
        glGenerateMipmap(GL_TEXTURE_2D)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR)
    }

    private fun bakeShadow() {
        glBindFramebuffer(GL_FRAMEBUFFER, framebuffer[0])
        target(textures[0])
        glViewport(0, 0, mapWidth, mapHeight)
        glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
        glBindBuffer(GL_ARRAY_BUFFER, buffers[1])
        glEnableVertexAttribArray(3)
        glVertexAttribPointer(0, 3, GL_FLOAT, false, AvatarMesh.STRIDE, 0)
        glVertexAttribPointer(3, 4, GL_UNSIGNED_BYTE, true, AvatarMesh.STRIDE, 28)
        // The underside nearest the ground wins the vertical projection.
        glUniform1f(shadow, 3f)
        glDrawArrays(GL_TRIANGLES, 0, vertices)
        // Preserve the contact data while projecting sunlight into alpha.
        glDisable(GL_DEPTH_TEST)
        glColorMask(false, false, false, true)
        glUniform1f(shadow, 4f)
        glDrawArrays(GL_TRIANGLES, 0, vertices)
        glColorMask(true, true, true, true)
        target(textures[1])
        filter(textures[0])
        glUniform1f(shadow, 5f)
        glDisableVertexAttribArray(3)
        glBindBuffer(GL_ARRAY_BUFFER, buffers[0])
        glVertexAttribPointer(0, 3, GL_FLOAT, false, 0, 0)
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4)
        glBindFramebuffer(GL_FRAMEBUFFER, 0)
        glEnable(GL_DEPTH_TEST)
        filter(textures[1])
    }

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
        // Query the actual rendering context before allocating a large
        // close-up buffer. The screen size alone cannot tell us GPU limits.
        resolution = minOf(size, maxPixels)
        texture.setDefaultBufferSize(resolution,resolution)
        window = eglCreateWindowSurface(display,format,texture,intArrayOf(EGL_NONE),0)
        check(window != EGL_NO_SURFACE && eglMakeCurrent(display,window,window,context))
        val limits = IntArray(4)
        glGetIntegerv(GL_MAX_TEXTURE_SIZE, limits, 0)
        glGetIntegerv(GL_MAX_RENDERBUFFER_SIZE, limits, 1)
        glGetIntegerv(GL_MAX_VIEWPORT_DIMS, limits, 2)
        maxPixels = AvatarRaster.limit(limits[0], limits[1], limits[2], limits[3])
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
        doorOpening = glGetUniformLocation(program,"doorOpening")
        hatchOpening = glGetUniformLocation(program,"hatchOpening")
        lights = glGetUniformLocation(program,"vehicleLights")
        bodyColor = glGetUniformLocation(program,"bodyColor")
        known = glGetUniformLocation(program,"lampsKnown")
        extent = glGetUniformLocation(program,"extent")
        lens = glGetUniformLocation(program,"lens")
        setupShadow()
        glGenBuffers(buffers.size,buffers,0)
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

    // The alpha-only texture is shared across all paints in this GL context.
    // Keep unit zero for the projected shadow and all the framebuffer passes.
    private fun configureRoof(id: String, mesh: AvatarMesh) {
        val scale = glGetUniformLocation(program, "roofScale")
        if (id != "lc70") {
            glUniform3f(scale, 0f, 0f, 0f)
            return
        }
        if (roofMask[0] == 0) {
            val mask = GZIPInputStream(assets.open("garage/lc70-roof.a8z")).use { it.readBytes() }
            require(mask.size == 1024 * 512)
            val pixels = ByteBuffer.allocateDirect(mask.size)
            pixels.put(mask).rewind()
            glGenTextures(1, roofMask, 0)
            glActiveTexture(GL_TEXTURE1)
            glBindTexture(GL_TEXTURE_2D, roofMask[0])
            glTexImage2D(GL_TEXTURE_2D, 0, GL_ALPHA, 1024, 512, 0, GL_ALPHA, GL_UNSIGNED_BYTE, pixels)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
            filter(roofMask[0])
            glUniform1i(glGetUniformLocation(program, "roofMask"), 1)
            glActiveTexture(GL_TEXTURE0)
        }
        glUniform3f(scale, mesh.widthRadius, mesh.midHeight, mesh.lengthRadius)
    }

    private fun upload(id: String) {
        val mesh = AvatarMesh.load(assets,id)
        configureRoof(id, mesh)
        glBindBuffer(GL_ARRAY_BUFFER,buffers[1])
        glBufferData(GL_ARRAY_BUFFER,mesh.bytes.limit(),mesh.bytes,GL_STATIC_DRAW)
        glUniform3fv(glGetUniformLocation(program, "sideHinges"), 1, mesh.sideHinges, 0)
        glUniform3fv(glGetUniformLocation(program, "tailHinge"), 1, mesh.tailHinge, 0)
        opaque = mesh.opaqueVertices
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
        shadowKey = -1
        wipers = Wipers.load(assets, id)
        uploadedPhase = -1f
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

    private fun bindMesh(buffer: Int) {
        glBindBuffer(GL_ARRAY_BUFFER, buffer)
        glVertexAttribPointer(0,3,GL_FLOAT,false,AvatarMesh.STRIDE,0)
        glVertexAttribPointer(1,3,GL_FLOAT,false,AvatarMesh.STRIDE,12)
        glVertexAttribPointer(2,4,GL_UNSIGNED_BYTE,true,AvatarMesh.STRIDE,24)
        glVertexAttribPointer(3,4,GL_UNSIGNED_BYTE,true,AvatarMesh.STRIDE,28)
    }

    fun draw(pose: AvatarPose) {
        if (context == EGL_NO_CONTEXT) setup(pose.pixels)
        if (pose.id != model) upload(pose.id)
        val pixels = minOf(pose.pixels, maxPixels)
        if (resolution != pixels) {
            resolution = pixels
            texture.setDefaultBufferSize(resolution,resolution)
        }
        // Buffer resize takes effect on the next dequeue. Query the actual size
        // so the car never jumps into a corner during the transition.
        val w = IntArray(1)
        val h = IntArray(1)
        check(eglQuerySurface(display,window,EGL_WIDTH,w,0))
        check(eglQuerySurface(display,window,EGL_HEIGHT,h,0))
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
        with(pose.doors) {
            glUniform4f(doorOpening, frontLeft, frontRight, rearLeft, rearRight)
            glUniform1f(hatchOpening, hatch)
        }
        roll(rearAxle, rear, pose.distance)
        glClearColor(0f,0f,0f,0f)
        val key = pose.doors.shadowKey
        if (canProject && shadowKey != key) {
            bakeShadow()
            shadowKey = key
        }
        glViewport(0,0,w[0],h[0])
        glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
        glUniform1f(shadow,1f)
        glBindBuffer(GL_ARRAY_BUFFER,buffers[0])
        for (i in 1..3) glDisableVertexAttribArray(i)
        glVertexAttribPointer(0,3,GL_FLOAT,false,0,0)
        glDrawArrays(GL_TRIANGLE_STRIP,0,4)
        glUniform1f(shadow,0f)
        for (i in 1..3) glEnableVertexAttribArray(i)
        bindMesh(buffers[1])
        glDrawArrays(GL_TRIANGLES, 0, opaque)
        wipers?.let { blades ->
            // The opaque blades share the body shader and depth buffer. One
            // VBO survives both the reversal and a change of vehicle.
            bindMesh(buffers[2])
            if (uploadedPhase != pose.wiperPhase) {
                val data = blades.pose(pose.wiperPhase)
                if (wiperBytes != data.remaining()) {
                    wiperBytes = data.remaining()
                    glBufferData(GL_ARRAY_BUFFER, wiperBytes, data, GL_DYNAMIC_DRAW)
                } else glBufferSubData(GL_ARRAY_BUFFER, 0, wiperBytes, data)
                uploadedPhase = pose.wiperPhase
            }
            glDrawArrays(GL_TRIANGLES, 0, wiperBytes / AvatarMesh.STRIDE)
            bindMesh(buffers[1])
        }
        if (vertices > opaque) {
            // The cabin is convex. Opaque pillars and seats already wrote
            // depth, so the far panes only show through empty space.
            glEnable(GL_BLEND)
            glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
            glEnable(GL_CULL_FACE)
            glCullFace(GL_FRONT)
            glDrawArrays(GL_TRIANGLES, opaque, vertices - opaque)
            glCullFace(GL_BACK)
            glDrawArrays(GL_TRIANGLES, opaque, vertices - opaque)
            glDisable(GL_CULL_FACE)
            glDisable(GL_BLEND)
        }
        if ((pose.night && power != LampPowers.OFF) || power.brake > 0f) bloom()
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
