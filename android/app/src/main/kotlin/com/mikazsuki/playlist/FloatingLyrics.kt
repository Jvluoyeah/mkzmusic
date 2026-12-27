package com.mikazsuki.playlist

import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import android.content.Context
import android.content.Intent
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Point
import android.graphics.Shader
import android.graphics.drawable.GradientDrawable
import android.hardware.display.DisplayManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.widget.Toast
import io.flutter.plugin.common.MethodCall
import android.provider.Settings
import android.text.TextUtils
import android.view.Display
import android.view.Gravity
import android.view.MotionEvent
import android.view.Surface
import android.view.WindowManager
import android.widget.TextView
import android.widget.LinearLayout
import android.graphics.Typeface
import android.view.View
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Optional playback overlay. Requests permission only from the settings switch. */
class FloatingLyrics(private val activity: Activity) {
    private val displayManager =
        activity.applicationContext.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
    private val overlayContext: Context = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        val defaultDisplay = displayManager?.getDisplay(Display.DEFAULT_DISPLAY)
        if (defaultDisplay != null) {
            activity.applicationContext
                .createDisplayContext(defaultDisplay)
                .createWindowContext(WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY, null)
        } else {
            activity.createWindowContext(WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY, null)
        }
    } else {
        activity.applicationContext
    }
    private val wm = overlayContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val main = Handler(Looper.getMainLooper())
    private var latest: MethodCall? = null
    private var attempts = 0
    private var retryPending = false
    private val retry = Runnable {
        retryPending = false
        latest?.let { render(it) }
    }
    private val prefs = activity.getSharedPreferences("lyrics_positions", 0)
    private val density get() = overlayContext.resources.displayMetrics.density
    private var pending: MethodChannel.Result? = null
    private var channel: MethodChannel? = null
    private var vertical = false
    private var progress = 0.0
    private var first = ""
    private var second = ""
    private var single = false
    private var percent = 0
    private var crossSize = 0
    private var dragging = false
    private var locked = false
    private var lastLayoutKey = ""
    private var lastScreenW = 0
    private var lastScreenH = 0
    private var lastRotation = -1
    private val prefix get() = if (vertical) "vertical" else if (single) "line" else "dual"
    private fun posKey(axis: String, landscape: Boolean): String {
        val orient = if (landscape) "land_" else "port_"
        return "v2_${orient}${prefix}_$axis"
    }
    private val displayRecheck = Runnable { onDisplayMetricsMaybeChanged() }
    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) = Unit
        override fun onDisplayRemoved(displayId: Int) = Unit
        override fun onDisplayChanged(displayId: Int) {
            if (displayId != Display.DEFAULT_DISPLAY) return
            onDisplayMetricsMaybeChanged()
            // Some OEMs fire onDisplayChanged before DisplayInfo finishes rotating.
            main.removeCallbacks(displayRecheck)
            main.postDelayed(displayRecheck, 180L)
        }
    }
    private val params = WindowManager.LayoutParams().apply {
        @Suppress("DEPRECATION")
        type = if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else WindowManager.LayoutParams.TYPE_PHONE
        format = PixelFormat.TRANSLUCENT
        gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
        height = WindowManager.LayoutParams.WRAP_CONTENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
    }

    init {
        runCatching { displayManager?.registerDisplayListener(displayListener, main) }
    }

    /**
     * Queries the live physical display dimensions and rotation directly from
     * DisplayManager rather than `activity.resources.displayMetrics`, which
     * stays frozen in portrait while MainActivity is backgrounded behind a
     * landscape game or video app.
     */
    private fun currentScreenMetrics(): Triple<Int, Int, Int> {
        val display = displayManager?.getDisplay(Display.DEFAULT_DISPLAY)
        val rotation = display?.rotation ?: Surface.ROTATION_0
        if (display != null) {
            val real = Point()
            @Suppress("DEPRECATION")
            display.getRealSize(real)
            if (real.x > 0 && real.y > 0) {
                return Triple(real.x, real.y, rotation)
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = wm.maximumWindowMetrics.bounds
            if (bounds.width() > 0 && bounds.height() > 0) {
                return Triple(bounds.width(), bounds.height(), rotation)
            }
        }
        val metrics = overlayContext.resources.displayMetrics
        return Triple(metrics.widthPixels, metrics.heightPixels, rotation)
    }

    private fun onDisplayMetricsMaybeChanged() {
        if (label.parent == null || dragging) return
        val (w, h, rot) = currentScreenMetrics()
        if (w <= 0 || h <= 0) return
        if (w == lastScreenW && h == lastScreenH && rot == lastRotation) return
        val prevLandscape = lastScreenW > 0 && lastScreenH > 0 && lastScreenW > lastScreenH
        val nowLandscape = w > h
        lastLayoutKey = ""
        if (lastScreenW <= 0 || lastScreenH <= 0 || prevLandscape != nowLandscape) {
            restorePosition(w, h)
        }
        place(w, h, rot)
    }

    private enum class VerticalRunKind { UPRIGHT, ROTATED_PUNCT, SIDEWAYS, SPACE }

    private data class VerticalRun(
        val text: String,
        val kind: VerticalRunKind,
        var advance: Float = 0f,
    )

    private fun isVerticalSpace(cp: Int): Boolean =
        cp == 0x20 || cp == 0x09 || cp == 0x3000

    private fun isVerticalRotatedPunct(cp: Int): Boolean =
        cp == 0x30FC || cp == 0x2013 || cp == 0x2014 || cp == 0x2015 ||
            cp == 0x2026 || cp == 0x22EF || cp == 0x301C || cp == 0xFF5E ||
            cp == 0xFF0D || (cp in 0x3008..0x3011) || (cp in 0x3014..0x301B) ||
            cp == 0xFF08 || cp == 0xFF09 || cp == 0xFF1C || cp == 0xFF1E ||
            cp == 0xFF3B || cp == 0xFF3D || cp == 0xFF5B || cp == 0xFF5D

    private fun isVerticalSideways(cp: Int): Boolean =
        (cp in 0x21..0x7E) ||
            (cp in 0x00A1..0x024F && cp != 0x00B7) ||
            (cp in 0x0370..0x04FF) ||
            (cp in 0x2018..0x201F)

    private fun buildVerticalRuns(columnText: String): List<VerticalRun> {
        val graphemes = columnText.split('\n').filter { it.isNotEmpty() }
        if (graphemes.isEmpty()) return emptyList()
        val kinds = graphemes.map { g ->
            val cp = g.codePointAt(0)
            when {
                isVerticalSpace(cp) -> VerticalRunKind.SPACE
                isVerticalRotatedPunct(cp) -> VerticalRunKind.ROTATED_PUNCT
                isVerticalSideways(cp) -> VerticalRunKind.SIDEWAYS
                else -> VerticalRunKind.UPRIGHT
            }
        }
        val runs = ArrayList<VerticalRun>(graphemes.size)
        var i = 0
        while (i < graphemes.size) {
            when (val kind = kinds[i]) {
                VerticalRunKind.SPACE -> {
                    while (i < graphemes.size && kinds[i] == VerticalRunKind.SPACE) i++
                    if (runs.isNotEmpty() && i < graphemes.size) {
                        runs.add(VerticalRun(" ", VerticalRunKind.SPACE))
                    }
                }
                VerticalRunKind.SIDEWAYS -> {
                    val sb = StringBuilder(graphemes[i++])
                    while (i < graphemes.size) {
                        if (kinds[i] == VerticalRunKind.SIDEWAYS) {
                            sb.append(graphemes[i++])
                        } else if (kinds[i] == VerticalRunKind.SPACE) {
                            var look = i
                            while (look < graphemes.size && kinds[look] == VerticalRunKind.SPACE) {
                                look++
                            }
                            if (look < graphemes.size && kinds[look] == VerticalRunKind.SIDEWAYS) {
                                sb.append(' ')
                                i = look
                            } else {
                                break
                            }
                        } else {
                            break
                        }
                    }
                    runs.add(VerticalRun(sb.toString(), VerticalRunKind.SIDEWAYS))
                }
                else -> {
                    runs.add(VerticalRun(graphemes[i], kind))
                    i++
                }
            }
        }
        return runs
    }

    private fun calibrateOutline(argb: Int, baseWidth: Float): Triple<Int, Float, Float> {
        val a = (argb ushr 24) and 0xFF
        if (a == 0 || baseWidth <= 0.5f) return Triple(0, 0f, 0.58f)
        val r = (argb ushr 16) and 0xFF
        val g = (argb ushr 8) and 0xFF
        val b = argb and 0xFF
        val lum = (0.2126f * r + 0.7152f * g + 0.0722f * b) / 255f
        if (lum <= 0.42f) return Triple(argb, baseWidth, 0.58f)
        val t = ((lum - 0.42f) / 0.58f).coerceIn(0f, 1f)
        val maxA = (255f - 71f * t + 0.5f).toInt().coerceIn(160, 255)
        val effA = minOf(a, maxA)
        val effColor = (effA shl 24) or (argb and 0x00FFFFFF)
        val effWidth = baseWidth * (1f - 0.22f * t)
        val shadowAlpha = (0.58f - 0.26f * t).coerceIn(0.25f, 0.58f)
        return Triple(effColor, effWidth, shadowAlpha)
    }

    private inner class GradientLyricView(context: Context) : TextView(context) {
        var useCustomPalette = true
        var playedStart = Color.WHITE
        var playedEnd = Color.WHITE
        var unplayedStart = Color.WHITE
        var unplayedEnd = Color.WHITE
        var outlineColor = 0xC80C0E14.toInt()
        var outlineWidthPx = 0f
        var gradientVertical = true
        var sweepProgress = 0f
        var verticalColumn = false
        var verticalRawText = ""
        var verticalAlignMode = 1
        var enableKaraokeSweep = false
        var primaryCharCount = 0

        private var cachedW = -1
        private var cachedH = -1
        private var cachedVert = true
        private var cachedPStart = 0
        private var cachedPEnd = 0
        private var cachedUStart = 0
        private var cachedUEnd = 0
        private var cachedOutline = 0
        private var playedShader: LinearGradient? = null
        private var unplayedShader: LinearGradient? = null
        private var outlineShader: LinearGradient? = null
        private val shaderMatrix = Matrix()

        private fun ensureShaders(calibratedOutlineColor: Int) {
            val w = width.coerceAtLeast(1)
            val h = height.coerceAtLeast(1)
            if (cachedW == w && cachedH == h && cachedVert == gradientVertical &&
                cachedPStart == playedStart && cachedPEnd == playedEnd &&
                cachedUStart == unplayedStart && cachedUEnd == unplayedEnd &&
                cachedOutline == calibratedOutlineColor &&
                playedShader != null && unplayedShader != null && outlineShader != null) {
                return
            }
            cachedW = w
            cachedH = h
            cachedVert = gradientVertical
            cachedPStart = playedStart
            cachedPEnd = playedEnd
            cachedUStart = unplayedStart
            cachedUEnd = unplayedEnd
            cachedOutline = calibratedOutlineColor
            val x1 = if (gradientVertical) 0f else w.toFloat()
            val y1 = if (gradientVertical) h.toFloat() else 0f
            unplayedShader = LinearGradient(
                0f, 0f, x1, y1, unplayedStart, unplayedEnd, Shader.TileMode.CLAMP
            )
            playedShader = LinearGradient(
                0f, 0f, x1, y1, playedStart, playedEnd, Shader.TileMode.CLAMP
            )
            outlineShader = LinearGradient(
                0f, 0f, 0f, 1f, calibratedOutlineColor, calibratedOutlineColor, Shader.TileMode.CLAMP
            )
        }

        fun setSweep(value: Float) {
            val clamped = value.coerceIn(0f, 1f)
            if (kotlin.math.abs(sweepProgress - clamped) >= 0.003f) {
                sweepProgress = clamped
                if (useCustomPalette && enableKaraokeSweep) invalidate()
            }
        }

        private fun drawVerticalMixed(
            canvas: Canvas,
            calOutlineColor: Int,
            calOutlineWidth: Float,
            shadowAlpha: Float,
        ) {
            val runs = buildVerticalRuns(verticalRawText)
            if (runs.isEmpty()) return
            val w = width.toFloat()
            val h = height.toFloat()
            val topPad = paddingTop.toFloat() + 4f
            val botPad = paddingBottom.toFloat() + 4f
            val availH = (h - topPad - botPad).coerceAtLeast(16f)
            val cx = paddingLeft + (w - paddingLeft - paddingRight) * 0.5f

            val baseSize = textSize
            fun measure(sz: Float): Float {
                paint.textSize = sz
                var total = 0f
                for (run in runs) {
                    run.advance = when (run.kind) {
                        VerticalRunKind.SPACE -> sz * 0.48f
                        VerticalRunKind.UPRIGHT -> sz * 1.08f
                        VerticalRunKind.ROTATED_PUNCT -> sz * 1.04f
                        VerticalRunKind.SIDEWAYS ->
                            (paint.measureText(run.text) + sz * 0.14f).coerceAtLeast(sz * 0.48f)
                    }
                    total += run.advance
                }
                return total
            }

            var drawSize = baseSize
            var extent = measure(drawSize)
            if (extent > availH) {
                val scale = if (extent <= availH * 1.22f) {
                    (availH / extent).coerceAtLeast(0.84f)
                } else {
                    0.92f
                }
                drawSize = (baseSize * scale).coerceAtLeast(10f * density)
                extent = measure(drawSize)
            }

            val scroll = if (extent > availH) {
                (sweepProgress * extent - availH * 0.5f).coerceIn(0f, extent - availH)
            } else {
                0f
            }
            val freeSpace = (availH - extent).coerceAtLeast(0f)
            val alignOffset = when (verticalAlignMode) {
                0 -> 0f
                2 -> freeSpace
                else -> freeSpace * 0.5f
            }
            val startY = topPad + alignOffset - scroll
            val sweepY = startY + sweepProgress * extent
            val fm = paint.fontMetrics
            val baselineCenterOffset = -(fm.ascent + fm.descent) * 0.5f
            val shadowColor = ((shadowAlpha * 255f).toInt().coerceIn(0, 255) shl 24)
            val hasOutline = (calOutlineColor ushr 24) > 0 && calOutlineWidth > 0.5f
            val savedAlign = paint.textAlign
            paint.textAlign = Paint.Align.CENTER

            fun drawRunText(run: VerticalRun, midY: Float, shader: LinearGradient?, rotated: Boolean) {
                if (rotated) {
                    canvas.save()
                    canvas.translate(cx, midY)
                    canvas.rotate(90f)
                    if (shader != null) {
                        shaderMatrix.reset()
                        shaderMatrix.setTranslate(-cx, -midY)
                        shaderMatrix.postRotate(-90f)
                        shader.setLocalMatrix(shaderMatrix)
                    }
                    paint.shader = shader
                    canvas.drawText(run.text, 0f, baselineCenterOffset, paint)
                    shader?.setLocalMatrix(null)
                    canvas.restore()
                } else {
                    paint.shader = shader
                    canvas.drawText(run.text, cx, midY + baselineCenterOffset, paint)
                }
            }

            canvas.save()
            canvas.clipRect(0f, paddingTop.toFloat(), w, h - paddingBottom.toFloat())
            var y = startY
            for (run in runs) {
                val y0 = y
                val y1 = y + run.advance
                y = y1
                if (run.kind == VerticalRunKind.SPACE) continue
                if (y1 < -drawSize || y0 > h + drawSize) continue
                val midY = (y0 + y1) * 0.5f
                val rotated = run.kind == VerticalRunKind.ROTATED_PUNCT ||
                    run.kind == VerticalRunKind.SIDEWAYS

                if (hasOutline) {
                    paint.style = Paint.Style.STROKE
                    paint.strokeWidth = calOutlineWidth
                    paint.strokeJoin = Paint.Join.ROUND
                    paint.strokeCap = Paint.Cap.ROUND
                    paint.setShadowLayer(3f, 0f, 1.5f, shadowColor)
                    drawRunText(run, midY, outlineShader, rotated)
                    paint.style = Paint.Style.FILL
                    paint.clearShadowLayer()
                } else {
                    paint.style = Paint.Style.FILL
                    paint.setShadowLayer(3f, 0f, 1.5f, shadowColor)
                }

                val sweeping = enableKaraokeSweep && sweepProgress > 0.003f
                if (!sweeping || sweepY <= y0) {
                    drawRunText(run, midY, unplayedShader, rotated)
                } else if (sweepY >= y1) {
                    drawRunText(run, midY, playedShader, rotated)
                } else {
                    canvas.save()
                    canvas.clipRect(0f, 0f, w, sweepY)
                    drawRunText(run, midY, playedShader, rotated)
                    canvas.restore()
                    canvas.save()
                    canvas.clipRect(0f, sweepY, w, h)
                    drawRunText(run, midY, unplayedShader, rotated)
                    canvas.restore()
                }
            }
            canvas.restore()
            paint.textAlign = savedAlign
            paint.textSize = baseSize
            paint.shader = null
            paint.style = Paint.Style.FILL
            paint.clearShadowLayer()
        }

        override fun onDraw(canvas: Canvas) {
            if (!useCustomPalette) {
                paint.shader = null
                paint.style = Paint.Style.FILL
                super.onDraw(canvas)
                return
            }
            val (calOutlineColor, calOutlineWidth, shadowAlpha) =
                calibrateOutline(outlineColor, outlineWidthPx)
            ensureShaders(calOutlineColor)
            if (verticalColumn) {
                drawVerticalMixed(canvas, calOutlineColor, calOutlineWidth, shadowAlpha)
                return
            }
            val shadowColor = ((shadowAlpha * 255f).toInt().coerceIn(0, 255) shl 24)
            val hasOutline = (calOutlineColor ushr 24) > 0 && calOutlineWidth > 0.5f
            if (hasOutline) {
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = calOutlineWidth
                paint.strokeJoin = Paint.Join.ROUND
                paint.strokeCap = Paint.Cap.ROUND
                paint.shader = outlineShader
                paint.setShadowLayer(3.5f, 0f, 1.8f, shadowColor)
                super.onDraw(canvas)
                paint.style = Paint.Style.FILL
                paint.clearShadowLayer()
            } else {
                paint.style = Paint.Style.FILL
                paint.setShadowLayer(3.5f, 0f, 1.8f, shadowColor)
            }
            paint.shader = unplayedShader
            super.onDraw(canvas)
            if (enableKaraokeSweep && sweepProgress > 0.003f && width > 0 && height > 0) {
                paint.clearShadowLayer()
                paint.shader = playedShader
                val textLayout = layout
                if (textLayout != null && textLayout.lineCount > 0) {
                    val totalLen = text?.length ?: 0
                    val endLine = if (primaryCharCount in 1 until totalLen) {
                        textLayout.getLineForOffset(primaryCharCount - 1)
                    } else {
                        textLayout.lineCount - 1
                    }
                    var totalWidth = 0f
                    for (i in 0..endLine) {
                        totalWidth += textLayout.getLineWidth(i).coerceAtLeast(0f)
                    }
                    if (totalWidth > 0f) {
                        val targetWidth = totalWidth * sweepProgress
                        val padY = calOutlineWidth * 0.6f + 2f
                        var consumed = 0f
                        for (i in 0..endLine) {
                            val lineW = textLayout.getLineWidth(i).coerceAtLeast(0f)
                            if (lineW <= 0f) continue
                            if (targetWidth <= consumed) break
                            val top = if (i == 0) {
                                0f
                            } else {
                                (paddingTop + textLayout.getLineTop(i)).toFloat()
                            }
                            val bottom = if (i == endLine) {
                                (paddingTop + textLayout.getLineBottom(i) + padY)
                                    .toFloat()
                                    .coerceAtMost(height.toFloat())
                            } else {
                                (paddingTop + textLayout.getLineBottom(i)).toFloat()
                            }
                            val lineLeft = paddingLeft + textLayout.getLineLeft(i)
                            val clipRight = if (targetWidth >= consumed + lineW - 0.5f) {
                                width.toFloat()
                            } else {
                                (lineLeft + (targetWidth - consumed))
                                    .coerceIn(0f, width.toFloat())
                            }
                            canvas.save()
                            canvas.clipRect(0f, top, clipRight, bottom)
                            super.onDraw(canvas)
                            canvas.restore()
                            consumed += lineW
                        }
                    }
                } else {
                    canvas.save()
                    canvas.clipRect(0f, 0f, width * sweepProgress, height.toFloat())
                    super.onDraw(canvas)
                    canvas.restore()
                }
            }
            paint.shader = null
            paint.style = Paint.Style.FILL
            paint.setShadowLayer(3.5f, 0f, 1.8f, shadowColor)
        }
    }

    private fun lyricText() = GradientLyricView(overlayContext).apply {
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        setShadowLayer(4f, 0f, 2f, Color.BLACK)
        ellipsize = TextUtils.TruncateAt.END
        val edgePad = (4 * density).toInt()
        setPadding(edgePad, edgePad, edgePad, edgePad)
    }
    private val original = lyricText()
    private val translation = lyricText()
    private val label = LinearLayout(overlayContext).apply {
        gravity = Gravity.CENTER
        layoutDirection = View.LAYOUT_DIRECTION_LTR
        addView(translation)
        addView(original)
        val pad = (8 * density).toInt()
        setPadding(pad, pad, pad, pad)
        background = GradientDrawable().apply {
            cornerRadius = 14 * density
            setColor(0xA6202028.toInt())
        }
        var dx = 0f
        var dy = 0f
        setOnTouchListener { _, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    dragging = true
                    dx = event.rawX - params.x
                    dy = event.rawY - params.y
                }
                MotionEvent.ACTION_MOVE -> {
                    params.x = (event.rawX - dx).toInt()
                    params.y = (event.rawY - dy).toInt()
                    place()
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    dragging = false
                    if (!vertical && kotlin.math.abs(params.x) <= (12 * density).toInt()) {
                        params.x = 0
                        place()
                    }
                    val (w, h, _) = currentScreenMetrics()
                    val landscape = w > h
                    prefs.edit()
                        .putInt(posKey("X", landscape), params.x)
                        .putInt(posKey("Y", landscape), params.y)
                        .apply()
                }
            }
            true
        }
    }

    fun connect(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "mikazsuki/desktop_lyrics").also { bridge ->
            bridge.setMethodCallHandler { call, result ->
                when (call.method) {
                    "listFonts" -> {
                        val names = listOf(
                            "sans-serif",
                            "serif",
                            "monospace",
                            "sans-serif-thin",
                            "sans-serif-light",
                            "sans-serif-medium",
                            "sans-serif-black",
                            "sans-serif-condensed",
                            "cursive",
                            "casual"
                        )
                        result.success(names)
                        return@setMethodCallHandler
                    }
                    "permission" -> {
                        if (Settings.canDrawOverlays(activity)) result.success(true)
                        else if (pending != null) result.success(false)
                        else {
                            pending = result
                            try {
                                activity.startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                    Uri.parse("package:"+activity.packageName)))
                            } catch (_: Exception) {
                                pending = null
                                result.success(false)
                            }
                        }
                        return@setMethodCallHandler
                    }
                    "update" -> {
                        latest = call
                        if (!retryPending && attempts < 4) render(call)
                    }
                    "resetPosition" -> {
                        prefs.edit()
                            .remove(prefix + "X")
                            .remove(prefix + "Y")
                            .remove(posKey("X", landscape = false))
                            .remove(posKey("Y", landscape = false))
                            .remove(posKey("X", landscape = true))
                            .remove(posKey("Y", landscape = true))
                            .apply()
                        relayout()
                    }
                    "hide" -> hide()
                    "show", "getPosition", "setPosition" -> Unit
                    else -> { result.notImplemented(); return@setMethodCallHandler }
                }
                result.success(null)
            }
        }
    }

    private fun scaleArgbAlpha(argb: Int, factor: Float): Int {
        val alpha = ((argb ushr 24) * factor).toInt().coerceIn(0, 255)
        return (alpha shl 24) or (argb and 0x00FFFFFF)
    }

    private fun resolveTypeface(rawFont: String, bold: Boolean): Pair<Typeface, Float> {
        val name = rawFont.trim().ifEmpty { "sans-serif" }
        val normalized = if (name == "Microsoft YaHei UI" || name == "Sans") "sans-serif" else name
        val isCursive = normalized == "cursive"
        val baseStyle = when {
            isCursive && bold -> Typeface.BOLD_ITALIC
            isCursive -> Typeface.ITALIC
            bold -> Typeface.BOLD
            else -> Typeface.NORMAL
        }
        val skew = if (isCursive) -0.20f else 0f
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val weight = when (normalized) {
                "sans-serif-thin" -> if (bold) 500 else 200
                "sans-serif-light", "sans-serif-condensed-light" -> if (bold) 600 else 300
                "sans-serif-medium" -> if (bold) 700 else 500
                "sans-serif-black" -> 900
                else -> if (bold) 700 else 400
            }
            val family = when (normalized) {
                "serif" -> Typeface.SERIF
                "monospace", "serif-monospace" -> Typeface.MONOSPACE
                "sans-serif-thin", "sans-serif-light", "sans-serif-medium", "sans-serif-black" ->
                    Typeface.SANS_SERIF
                else -> Typeface.create(normalized, Typeface.NORMAL)
            }
            return Typeface.create(family, weight, isCursive) to skew
        }
        return Typeface.create(normalized, baseStyle) to skew
    }

    private fun ensureChildOrder(wantVerticalColumn: Boolean) {
        val wantOrientation = if (wantVerticalColumn || single) {
            LinearLayout.HORIZONTAL
        } else {
            LinearLayout.VERTICAL
        }
        if (label.orientation != wantOrientation) {
            label.orientation = wantOrientation
        }
        val firstChild = if (wantVerticalColumn) translation else original
        val secondChild = if (wantVerticalColumn) original else translation
        if (label.childCount != 2 || label.getChildAt(0) !== firstChild) {
            label.removeAllViews()
            label.addView(firstChild)
            label.addView(secondChild)
        }
    }

    private fun render(call: MethodCall) {
        if (!Settings.canDrawOverlays(activity)) {
            detach()
            retryLater()
            return
        }
        val mode = call.argument<String>("mode")
        val restore = (mode == "taskbar") != single ||
            (mode == "vertical") != vertical || label.parent == null
        if (restore) {
            val strip = mode == "taskbar"
            original.setSingleLine(strip)
            original.ellipsize = if (strip) TextUtils.TruncateAt.MARQUEE else TextUtils.TruncateAt.END
            original.marqueeRepeatLimit = -1
            original.isSelected = strip
        }
        single = mode == "taskbar"
        vertical = mode == "vertical"
        locked = call.argument<Boolean>("locked") == true
        crossSize = (call.argument<Int>("crossSize") ?: 0).coerceIn(0, 360)
        percent = call.argument<Int>("widthPercent") ?: 0
        first = call.argument<String>("text").orEmpty()
        second = call.argument<String>("translation").orEmpty()
        progress = call.argument<Double>("progress") ?: 0.0
        fun number(key: String, fallback: Int = 0) = call.argument<Number>(key)?.toInt() ?: fallback
        fun argb(key: String, fallback: Int) = call.argument<Number>(key)?.toLong()?.toInt() ?: fallback
        val playedStart = argb("playedStart", argb("accentColor", Color.WHITE))
        val playedEnd = argb("playedEnd", playedStart)
        val unplayedStart = argb("unplayedStart", 0xF5FAFCFF.toInt())
        val unplayedEnd = argb("unplayedEnd", unplayedStart)
        val outline = argb("outline", 0xC80C0E14.toInt())
        val gradVert = call.argument<Boolean>("gradientVertical") == true
        val fontSizeVal = call.argument<Double>("fontSize") ?: 22.0
        val fontName = call.argument<String>("font").orEmpty()
        val boldVal = number("bold")
        val radiusVal = number("radius", 14)
        val paperVal = number("paper", 0x161822)
        val opacityVal = number("opacity", 65)
        val alignVal = number("align", 1)
        val notifyVal = number("notify")
        val playingVal = call.argument<Boolean>("playing") == true
        val (screenW, screenH, rotation) = currentScreenMetrics()
        val screenChanged =
            screenW != lastScreenW || screenH != lastScreenH || rotation != lastRotation
        val orientChanged = lastScreenW > 0 && lastScreenH > 0 &&
            ((screenW > screenH) != (lastScreenW > lastScreenH))
        val layoutKey = "$mode|$locked|$crossSize|$percent|$first|$second|$fontName|$boldVal|" +
            "$fontSizeVal|$radiusVal|$paperVal|$opacityVal|$alignVal|$notifyVal|$playingVal|" +
            "$outline|$playedStart|$playedEnd|$unplayedStart|$unplayedEnd|$gradVert|" +
            "${screenW}x${screenH}@$rotation"
        if (!restore && !vertical && !screenChanged && layoutKey == lastLayoutKey && label.parent != null) {
            original.setSweep(progress.toFloat())
            return
        }
        lastLayoutKey = layoutKey

        ensureChildOrder(vertical)
        val (face, skewX) = resolveTypeface(fontName, boldVal == 1)
        val pad = ((if (single) 3 else 8) * density).toInt()
        label.setPadding((8 * density).toInt(), pad, (8 * density).toInt(), pad)
        (label.background as GradientDrawable).apply {
            cornerRadius = density * radiusVal
            setColor((paperVal and 0xffffff) or
                ((opacityVal.coerceIn(0, 100) * 255 / 100) shl 24))
        }
        original.setTextColor(unplayedStart)
        translation.setTextColor(scaleArgbAlpha(unplayedStart, 0.90f))
        original.typeface = face
        translation.typeface = face
        original.textSize = (fontSizeVal * (if (single) 1.0 else 0.85)).toFloat()
        translation.setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX, original.textSize * 0.72f)
        original.apply {
            useCustomPalette = true
            this.playedStart = playedStart
            this.playedEnd = playedEnd
            this.unplayedStart = unplayedStart
            this.unplayedEnd = unplayedEnd
            this.outlineColor = outline
            this.outlineWidthPx = (original.textSize * 0.085f)
                .coerceIn(1.1f * density, 2.2f * density)
            this.gradientVertical = gradVert
            this.verticalColumn = vertical
            this.verticalRawText = first
            this.verticalAlignMode = alignVal
            this.enableKaraokeSweep = true
            this.primaryCharCount = first.length
            this.sweepProgress = progress.toFloat().coerceIn(0f, 1f)
            paint.textSkewX = skewX
        }
        translation.apply {
            useCustomPalette = true
            this.playedStart = scaleArgbAlpha(unplayedStart, 0.90f)
            this.playedEnd = scaleArgbAlpha(unplayedEnd, 0.90f)
            this.unplayedStart = scaleArgbAlpha(unplayedStart, 0.90f)
            this.unplayedEnd = scaleArgbAlpha(unplayedEnd, 0.90f)
            this.outlineColor = outline
            this.outlineWidthPx = (translation.textSize * 0.075f)
                .coerceIn(0.95f * density, 1.65f * density)
            this.gradientVertical = gradVert
            this.verticalColumn = vertical
            this.verticalRawText = second
            this.verticalAlignMode = alignVal
            this.enableKaraokeSweep = false
            this.sweepProgress = 0f
            paint.textSkewX = skewX
        }
        val axis = when (alignVal) {
            0 -> if (vertical) Gravity.TOP else Gravity.LEFT
            2 -> if (vertical) Gravity.BOTTOM else Gravity.RIGHT
            else -> Gravity.CENTER
        }
        label.gravity = axis or (if (vertical) Gravity.CENTER_HORIZONTAL else Gravity.CENTER_VERTICAL)
        original.gravity = if (vertical) Gravity.CENTER else (axis or Gravity.CENTER_VERTICAL)
        translation.gravity = if (vertical) Gravity.CENTER else (axis or Gravity.CENTER_VERTICAL)
        updateNotification(notifyVal == 1 && playingVal)
        val showSeparateTranslation = !single && second.isNotBlank()
        translation.visibility = if (showSeparateTranslation) View.VISIBLE else View.GONE
        if (!vertical) {
            original.layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            )
            translation.layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            )
            original.maxLines = if (single) 1 else 2
            val mainLine = if (single && second.isNotBlank()) "$first  ·  $second" else first
            if (original.text.toString() != mainLine) original.text = mainLine
            if (showSeparateTranslation) {
                translation.maxLines = 2
                if (translation.text.toString() != second) translation.text = second
            }
        } else {
            if (original.text.isNotEmpty()) original.text = ""
            if (translation.text.isNotEmpty()) translation.text = ""
        }
        original.requestLayout()
        original.invalidate()
        translation.requestLayout()
        translation.invalidate()
        if (restore || orientChanged) restorePosition(screenW, screenH)
        place(screenW, screenH, rotation)
    }

    private fun retryLater() {
        if (latest == null || retryPending || attempts >= 4) return
        attempts++
        if (attempts == 4) {
            Toast.makeText(activity, "暂时无法显示桌面歌词，请检查悬浮窗权限后返回播放器重试", Toast.LENGTH_LONG).show()
            return
        }
        retryPending = true
        main.postDelayed(retry, 200L shl (attempts - 1))
    }

    private fun restorePosition(
        screenW: Int = currentScreenMetrics().first,
        screenH: Int = currentScreenMetrics().second,
    ) {
        val landscape = screenW > screenH
        val xKey = posKey("X", landscape)
        val yKey = posKey("Y", landscape)
        if (vertical) {
            params.x = when {
                prefs.contains(xKey) -> prefs.getInt(xKey, 0)
                !landscape && prefs.contains(prefix + "X") -> prefs.getInt(prefix + "X", 0)
                else -> 0
            }
        } else {
            // Horizontal modes use Gravity.CENTER_HORIZONTAL so x == 0 is exact screen center.
            params.x = if (prefs.contains(xKey)) prefs.getInt(xKey, 0) else 0
        }
        val defaultY = when {
            single -> 0
            landscape -> (20 * density).toInt()
            else -> (100 * density).toInt()
        }
        params.y = when {
            prefs.contains(yKey) -> prefs.getInt(yKey, defaultY)
            !landscape && prefs.contains(prefix + "Y") -> prefs.getInt(prefix + "Y", defaultY)
            else -> defaultY
        }
    }

    private fun place(screenW: Int = -1, screenH: Int = -1, screenRotation: Int = -1) {
        val metrics = if (screenW > 0 && screenH > 0) {
            Triple(screenW, screenH, if (screenRotation >= 0) screenRotation else lastRotation)
        } else {
            currentScreenMetrics()
        }
        val width = metrics.first.coerceAtLeast(1)
        val height = metrics.second.coerceAtLeast(1)
        lastScreenW = width
        lastScreenH = height
        lastRotation = metrics.third
        params.gravity = if (vertical) {
            Gravity.TOP or Gravity.START
        } else {
            Gravity.TOP or Gravity.CENTER_HORIZONTAL
        }
        params.height = if (vertical) {
            (height * (if (percent == 0) 65 else percent) / 100)
                .coerceAtLeast((100 * density).toInt()).coerceAtMost(height)
        } else WindowManager.LayoutParams.WRAP_CONTENT
        if (vertical) {
            val colH = (params.height - label.paddingTop - label.paddingBottom).coerceAtLeast(1)
            val mainColW = (original.textSize * 1.45f).toInt().coerceAtLeast(1)
            val transColW = (translation.textSize * 1.45f).toInt().coerceAtLeast(1)
            original.layoutParams = LinearLayout.LayoutParams(mainColW, colH)
            if (second.isNotBlank()) {
                translation.layoutParams = LinearLayout.LayoutParams(transColW, colH)
            }
        }
        val requested = (density * crossSize).toInt()
        val gap = if (vertical && second.isNotBlank())
            ((requested - original.textSize * 2.6f).coerceAtLeast(0f) * 0.32f).toInt() else 0
        val edgePad = (4 * density).toInt()
        val italicPad = if (original.paint.textSkewX != 0f) {
            (kotlin.math.abs(original.paint.textSkewX) * original.textSize * 0.65f)
                .toInt()
                .coerceAtLeast(edgePad)
        } else {
            0
        }
        val horizPad = edgePad + italicPad
        if (original.paddingLeft != horizPad || original.paddingRight != horizPad) {
            original.setPadding(horizPad, edgePad, horizPad, edgePad)
        }
        if (vertical) {
            if (translation.paddingLeft != horizPad ||
                translation.paddingRight != gap + horizPad) {
                translation.setPadding(horizPad, edgePad, gap + horizPad, edgePad)
            }
        } else {
            val topGap = (2 * density).toInt()
            if (translation.paddingTop != topGap ||
                translation.paddingLeft != horizPad ||
                translation.paddingRight != horizPad) {
                translation.setPadding(horizPad, topGap, horizPad, edgePad)
            }
        }
        params.width = if (vertical) {
            (label.paddingLeft * 2 + original.textSize * (if (second.isBlank()) 1.5f else 2.6f))
                .toInt().coerceAtLeast(requested).coerceAtMost(width)
        } else (width * (if (percent == 0) 90 else percent) / 100)
            .coerceAtLeast((120 * density).toInt()).coerceAtMost(width)
        params.flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            (if (locked) WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE else 0)
        params.alpha = if (locked) 0.75f else 1f
        label.measure(
            View.MeasureSpec.makeMeasureSpec(params.width, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
        )
        if (!vertical && requested > 0) {
            params.height = requested.coerceAtLeast(label.measuredHeight).coerceAtMost(height)
        }
        if (vertical) {
            params.x = params.x.coerceIn(0, (width - params.width).coerceAtLeast(0))
        } else {
            val maxHalfX = ((width - params.width) / 2).coerceAtLeast(0)
            params.x = params.x.coerceIn(-maxHalfX, maxHalfX)
        }
        val viewHeight = if (params.height > 0) params.height else label.measuredHeight
        params.y = params.y.coerceIn(0, (height - viewHeight).coerceAtLeast(0))
        try {
            // addView assigns a parent before the first frame. A second lyric
            // update in that interval must not try to add the same view again.
            if (label.parent == null) wm.addView(label, params)
            else wm.updateViewLayout(label, params)
            attempts = 0
        } catch (error: RuntimeException) {
            Log.w("FloatingLyrics", "Unable to attach or update overlay", error)
            detach()
            retryLater()
        }
    }

    fun relayout() {
        if (label.isAttachedToWindow) {
            lastLayoutKey = ""
            val (w, h, rot) = currentScreenMetrics()
            restorePosition(w, h)
            place(w, h, rot)
        }
    }

    fun onResume() {
        // AppOps can lag behind the return from the system settings page.
        if (pending != null) checkPermission(0)
        cancelRetry()
        latest?.let { render(it) }
    }

    private fun checkPermission(attempt: Int) {
        val result = pending ?: return
        val granted = Settings.canDrawOverlays(activity)
        if (!granted && attempt < 5) {
            main.postDelayed({ if (pending === result) checkPermission(attempt + 1) }, 200L)
            return
        }
        pending = null
        result.success(granted)
    }

    private var lastNotice: Pair<String,String>? = null
    private val noticeId = 78231
    private fun updateNotification(enabled: Boolean) {
        val current = first.replace("\n","") to second.replace("\n","")
        if (!enabled || current.first.isBlank()) {
            if (lastNotice != null) NotificationManagerCompat.from(activity).cancel(noticeId)
            lastNotice = null
            return
        }
        if (lastNotice == current) return
        val manager = NotificationManagerCompat.from(activity)
        if (!manager.areNotificationsEnabled()) return
        val id = "live_lyrics"
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(id, "实时歌词", NotificationManager.IMPORTANCE_LOW))
        }
        val open = PendingIntent.getActivity(activity, 0,
            Intent(activity, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val notice = NotificationCompat.Builder(activity,id)
            .setSmallIcon(R.drawable.ic_stat_music).setContentIntent(open)
            .setContentTitle(current.first).setContentText(current.second)
            .setStyle(NotificationCompat.BigTextStyle().bigText(current.second))
            .setOnlyAlertOnce(true).setSilent(true).setShowWhen(false)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE).setOngoing(true).build()
        try {
            manager.notify(noticeId,notice)
            lastNotice = current
        } catch (_: SecurityException) {
            // The user can revoke notification access while playing.
        }
    }

    private fun cancelRetry() {
        main.removeCallbacks(retry)
        retryPending = false
        attempts = 0
    }

    private fun detach() {
        updateNotification(false)
        if (label.parent != null) runCatching { wm.removeViewImmediate(label) }
    }

    private fun hide() {
        latest = null
        cancelRetry()
        detach()
    }
    fun dispose(clearChannel: Boolean = true) {
        runCatching { displayManager?.unregisterDisplayListener(displayListener) }
        main.removeCallbacks(displayRecheck)
        hide()
        main.removeCallbacksAndMessages(null)
        pending?.success(false)
        pending = null
        if (clearChannel) {
            channel?.setMethodCallHandler(null)
        }
        channel = null
    }
}
