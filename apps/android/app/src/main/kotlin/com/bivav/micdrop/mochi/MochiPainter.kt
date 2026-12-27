package com.bivav.micdrop.mochi

import android.graphics.SurfaceTexture
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES30
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.util.Log
import java.util.concurrent.atomic.AtomicBoolean

/** One moment of Mochi. */
class Look(
    /** Seconds, for breathing and blinking. */
    var time: Float = 0f,
    var lean: Float = 0f,
    /** 0 asleep, 1 it listens. */
    var awake: Float = 1f,
    /** Where it looks, -1..1. */
    var eyesX: Float = 0f,
    var eyesY: Float = 0f,
    /** Of the waveform. */
    var phase: Float = 0f,
    /** Seconds since it was done; before that 0. */
    var gone: Float = 0f,
    var opacity: Float = 1f,
    /** Flatter when it lands. */
    var squash: Float = 1f,
)

/** Draws on its own thread, so that neither the keys nor the page ever wait for it. */
internal class MochiPainter(private val surface: SurfaceTexture) {
    private val thread = HandlerThread("mochi").apply { start() }
    private val work = Handler(thread.looper)
    private val isBusy = AtomicBoolean()
    private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var context: EGLContext = EGL14.EGL_NO_CONTEXT
    private var window: EGLSurface = EGL14.EGL_NO_SURFACE
    private var program = 0
    private val places = HashMap<String, Int>()

    /** Fewer on a phone that is too slow for more. */
    private var samples = 2
    private var slowOnes = 0

    init {
        work.post { if (!start()) Log.w("MicDrop", "This phone can't draw Mochi") }
    }

    /** [x] and [y]: the middle of its head, from the top left. [unit]: half of its width. All in pixels. Left out, and false, while the last one isn't ready. */
    fun paint(look: Look, x: Float, y: Float, unit: Float, width: Int, height: Int, levels: FloatArray, isDone: () -> Unit): Boolean {
        if (!isBusy.compareAndSet(false, true)) return false
        work.post {
            try {
                if (program != 0) {
                    draw(look, x, height - y, unit, width, height, levels)
                    isDone()
                }
            } finally {
                isBusy.set(false)
            }
        }
        return true
    }

    fun close() {
        work.post {
            if (display != EGL14.EGL_NO_DISPLAY) {
                EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
                if (window != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, window)
                if (context != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, context)
            }
            surface.release()
            thread.quit()
        }
    }

    private fun start(): Boolean {
        display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        if (!EGL14.eglInitialize(display, IntArray(1), 0, IntArray(1), 0)) return false
        val configs = arrayOfNulls<EGLConfig>(1)
        val wanted = intArrayOf(
            EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, ES3, EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT, EGL14.EGL_NONE,
        )
        val found = IntArray(1)
        if (!EGL14.eglChooseConfig(display, wanted, 0, configs, 0, 1, found, 0) || found[0] == 0) return false
        context = EGL14.eglCreateContext(display, configs[0], EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE), 0)
        if (context == EGL14.EGL_NO_CONTEXT) return false
        window = EGL14.eglCreateWindowSurface(display, configs[0], surface, intArrayOf(EGL14.EGL_NONE), 0)
        if (window == EGL14.EGL_NO_SURFACE || !EGL14.eglMakeCurrent(display, window, window, context)) return false
        program = program()
        return program != 0
    }

    private fun program(): Int {
        val code = MOCHI_SHADER.replace("LEVELS", "$LEVELS").replace("MEMORY", "${WaveMotion.MEMORY}")
        val made = GLES30.glCreateProgram()
        for ((kind, source) in listOf(GLES30.GL_VERTEX_SHADER to CORNERS, GLES30.GL_FRAGMENT_SHADER to code)) {
            val shader = GLES30.glCreateShader(kind)
            GLES30.glShaderSource(shader, source)
            GLES30.glCompileShader(shader)
            val isFine = IntArray(1)
            GLES30.glGetShaderiv(shader, GLES30.GL_COMPILE_STATUS, isFine, 0)
            if (isFine[0] == 0) {
                Log.e("MicDrop", "Mochi's drawing code: ${GLES30.glGetShaderInfoLog(shader)}")
                return 0
            }
            GLES30.glAttachShader(made, shader)
        }
        GLES30.glLinkProgram(made)
        val isFine = IntArray(1)
        GLES30.glGetProgramiv(made, GLES30.GL_LINK_STATUS, isFine, 0)
        return if (isFine[0] == 0) 0 else made
    }

    private fun place(name: String) = places.getOrPut(name) { GLES30.glGetUniformLocation(program, name) }

    private fun set(name: String, value: Float) = GLES30.glUniform1f(place(name), value)

    private fun draw(look: Look, x: Float, y: Float, unit: Float, width: Int, height: Int, levels: FloatArray) {
        val began = SystemClock.elapsedRealtimeNanos()
        GLES30.glViewport(0, 0, width, height)
        GLES30.glUseProgram(program)
        GLES30.glUniform2f(place("uMiddle"), x, y)
        GLES30.glUniform2f(place("uEyes"), look.eyesX, look.eyesY)
        set("uUnit", unit)
        set("uTime", look.time)
        set("uLean", look.lean)
        set("uAwake", look.awake)
        set("uPhase", look.phase)
        set("uGone", look.gone)
        set("uOpacity", look.opacity)
        set("uSquash", look.squash)
        set("uSamples", samples.toFloat())
        GLES30.glUniform1fv(place("uLevels[0]"), LEVELS, levels, 0)
        GLES30.glDrawArrays(GLES30.GL_TRIANGLE_STRIP, 0, 4)
        GLES30.glFinish()
        if (SystemClock.elapsedRealtimeNanos() - began > TOO_SLOW) slowOnes++ else slowOnes = 0
        if (slowOnes > 5) samples = 1
        EGL14.eglSwapBuffers(display, window)
    }

    companion object {
        /** How loud it was: this many values, from now to [WaveMotion.MEMORY] ago. */
        const val LEVELS = 32
        private const val ES3 = 0x40 // EGL_OPENGL_ES3_BIT_KHR
        private const val TOO_SLOW = 14_000_000L
        private const val CORNERS =
            "#version 300 es\nvoid main() { gl_Position = vec4(vec2(gl_VertexID & 1, gl_VertexID >> 1) * 2.0 - 1.0, 0.0, 1.0); }"
    }
}
