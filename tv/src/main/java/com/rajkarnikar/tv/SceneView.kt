package com.rajkarnikar.tv

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.AttributeSet
import android.view.View
import org.json.JSONArray
import java.util.concurrent.Executors

data class Scene(val id: String, val title: String, val author: String, val license: String, val source: String)

/**
 * Full-screen photo of Nepal that slowly drifts and cross-fades to the next one.
 * Animation is driven by its own clock, so it stays gentle even with the TV's
 * system animations switched off.
 */
class SceneView @JvmOverloads constructor(context: Context, attrs: AttributeSet? = null) : View(context, attrs) {
    var intervalMs: Long = 60_000L
    var onSceneChanged: ((Scene) -> Unit)? = null

    private val nas = NasPhotoProvider(context)
    private var scenes: List<Scene> = loadScenes(context)
    private var currentIndex = -1

    private var current: Bitmap? = null
    private var next: Bitmap? = null
    private var shownAt = 0L
    private var fadeStart = 0L
    private var running = false

    private val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
    private val matrix = Matrix()
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()

    val currentScene: Scene? get() = scenes.getOrNull(currentIndex)

    fun start() {
        if (running || scenes.isEmpty()) return
        running = true
        refreshNas()
    }

    /**
     * Stops drawing. The photo on screen is kept (about 8 MB) so coming back Home shows it at once
     * instead of a blank background; a half-finished cross-fade is dropped.
     */
    fun stop() {
        running = false
        main.removeCallbacksAndMessages(null)
        if (next != null) {
            current = next
            shownAt = SystemClock.uptimeMillis()
            next = null
        }
        fadeStart = 0
    }

    fun show(id: String) {
        val index = scenes.indexOfFirst { it.id == id }
        if (index < 0 || index == currentIndex) return
        decode(index) { bmp ->
            next = bmp
            currentIndex = index
            fadeStart = SystemClock.uptimeMillis()
            currentScene?.let { onSceneChanged?.invoke(it) }
            invalidate()
        }
    }

    private fun scheduleNext() {
        main.removeCallbacks(advanceRunnable)
        main.postDelayed(advanceRunnable, intervalMs)
    }

    private val advanceRunnable = Runnable { advance() }

    private fun randomIndex(): Int =
        java.util.concurrent.ThreadLocalRandom.current().nextInt(scenes.size)

    private fun advance() {
        if (!running || scenes.size < 2) return
        var nextPos: Int
        do {
            nextPos = randomIndex()
        } while (nextPos == currentIndex)
        decode(nextPos) { bmp ->
            next = bmp
            currentIndex = nextPos
            fadeStart = SystemClock.uptimeMillis()
            currentScene?.let { onSceneChanged?.invoke(it) }
            invalidate()
        }
        scheduleNext()
    }

    private fun decode(index: Int, done: (Bitmap) -> Unit) {
        val id = scenes[index].id
        io.execute {
            val bmp = if (id.startsWith("nas:")) {
                try {
                    nas.download(id.removePrefix("nas:"))?.let { file ->
                        BitmapFactory.decodeFile(file.absolutePath)
                    }
                } catch (_: Exception) {
                    null
                }
            } else {
                context.assets.open("scenes/$id.jpg").use { BitmapFactory.decodeStream(it) }
            }
            main.post { if (running && bmp != null) done(bmp) }
        }
    }

    /** Centre-crop with a slow push-in over the scene's lifetime. */
    private fun drawPhoto(canvas: Canvas, bmp: Bitmap, ageMs: Long, alpha: Int) {
        val life = (intervalMs + FADE_MS).toFloat()
        val p = (ageMs / life).coerceIn(0f, 1f)
        val base = maxOf(width / bmp.width.toFloat(), height / bmp.height.toFloat())
        val s = base * (1f + 0.05f * p)
        matrix.reset()
        matrix.setScale(s, s)
        matrix.postTranslate((width - bmp.width * s) / 2f - width * 0.01f * p, (height - bmp.height * s) / 2f)
        paint.alpha = alpha
        canvas.drawBitmap(bmp, matrix, paint)
    }

    fun refreshNas() {
        if (!running) return
        io.execute {
            val paths = try { nas.pictures() } catch (_: Exception) { emptyList() }
            val remote = paths.map { path ->
                val name = path.substringAfterLast('/').substringBeforeLast('.').replace('_', ' ').replace('-', ' ')
                Scene("nas:$path", name.ifBlank { "NAS photo" }, "", "", "NAS")
            }
            main.post {
                if (!running) return@post
                val previousId = currentScene?.id
                val local = loadScenes(context)
                scenes = local + remote
                currentIndex = if (previousId != null) {
                    scenes.indexOfFirst { it.id == previousId }.takeIf { it >= 0 } ?: randomIndex()
                } else {
                    randomIndex()
                }
                decode(currentIndex) { bmp ->
                    current = bmp
                    shownAt = SystemClock.uptimeMillis()
                    currentScene?.let { onSceneChanged?.invoke(it) }
                    scheduleNext()
                    invalidate()
                }
            }
        }
    }

    fun nextScene() {
        advance()
    }

    companion object {
        private const val FADE_MS = 4000L
        private const val DRIFT_FRAME_MS = 66L

        fun loadScenes(context: Context): List<Scene> {
            val text = context.assets.open("scenes/scenes.json").bufferedReader().use { it.readText() }.trimStart('﻿')
            val arr = JSONArray(text)
            return (0 until arr.length()).map {
                val o = arr.getJSONObject(it)
                Scene(o.getString("id"), o.getString("title"), o.optString("author"), o.optString("license"), o.optString("source"))
            }
        }
    }
}
