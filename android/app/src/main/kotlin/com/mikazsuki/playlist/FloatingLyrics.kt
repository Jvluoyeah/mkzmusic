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
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Shader
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.widget.Toast
import io.flutter.plugin.common.MethodCall
import android.provider.Settings
import android.text.TextUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.TextView
import android.widget.LinearLayout
import android.graphics.Typeface
import android.view.View
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Optional playback overlay. Requests permission only from the settings switch. */
class FloatingLyrics(private val activity: Activity) {
    private val overlayContext = if (Build.VERSION.SDK_INT >= 30) {
        activity.createWindowContext(WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY, null)
    } else activity.applicationContext
    private val wm = overlayContext.getSystemService(android.content.Context.WINDOW_SERVICE) as WindowManager
    private val main = Handler(Looper.getMainLooper())
    private var latest: MethodCall? = null
    private var attempts = 0
    private var retryPending = false
    private val retry = Runnable {
        retryPending = false
        latest?.let { render(it) }
    }
    private val prefs = activity.getSharedPreferences("lyrics_positions", 0)
    private val density get() = activity.resources.displayMetrics.density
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
    private val prefix get() = if (vertical) "vertical" else if (single) "line" else "dual"
    private val params = WindowManager.LayoutParams().apply {
        @Suppress("DEPRECATION")
        type = if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else WindowManager.LayoutParams.TYPE_PHONE
        format = PixelFormat.TRANSLUCENT
        gravity = Gravity.TOP or Gravity.START
        height = WindowManager.LayoutParams.WRAP_CONTENT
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

        private fun ensureShaders() {
            val w = width.coerceAtLeast(1)
            val h = height.coerceAtLeast(1)
            if (cachedW == w && cachedH == h && cachedVert == gradientVertical &&
                cachedPStart == playedStart && cachedPEnd == playedEnd &&
                cachedUStart == unplayedStart && cachedUEnd == unplayedEnd &&
                cachedOutline == outlineColor &&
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
            cachedOutline = outlineColor
            val x1 = if (gradientVertical) 0f else w.toFloat()
            val y1 = if (gradientVertical) h.toFloat() else 0f
            unplayedShader = LinearGradient(
                0f, 0f, x1, y1, unplayedStart, unplayedEnd, Shader.TileMode.CLAMP
            )
            playedShader = LinearGradient(
                0f, 0f, x1, y1, playedStart, playedEnd, Shader.TileMode.CLAMP
            )
            outlineShader = LinearGradient(
                0f, 0f, 0f, 1f, outlineColor, outlineColor, Shader.TileMode.CLAMP
            )
        }

        fun setSweep(value: Float) {
            val clamped = value.coerceIn(0f, 1f)
            if (kotlin.math.abs(sweepProgress - clamped) >= 0.003f) {
                sweepProgress = clamped
                if (useCustomPalette && enableKaraokeSweep) invalidate()
            }
        }

        override fun onDraw(canvas: Canvas) {
            if (!useCustomPalette) {
                paint.shader = null
                paint.style = Paint.Style.FILL
                super.onDraw(canvas)
                return
            }
            ensureShaders()
            val hasOutline = (outlineColor ushr 24) > 0 && outlineWidthPx > 0.5f
            if (hasOutline) {
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = outlineWidthPx
                paint.strokeJoin = Paint.Join.ROUND
                paint.strokeCap = Paint.Cap.ROUND
                paint.shader = outlineShader
                paint.setShadowLayer(4f, 0f, 2f, Color.BLACK)
                super.onDraw(canvas)
                paint.style = Paint.Style.FILL
                paint.clearShadowLayer()
            } else {
                paint.style = Paint.Style.FILL
                paint.setShadowLayer(4f, 0f, 2f, Color.BLACK)
            }
            paint.shader = unplayedShader
            super.onDraw(canvas)
            if (enableKaraokeSweep && sweepProgress > 0.003f && width > 0 && height > 0) {
                paint.clearShadowLayer()
                paint.shader = playedShader
                val textLayout = layout
                if (verticalColumn) {
                    canvas.save()
                    canvas.clipRect(0f, 0f, width.toFloat(), height * sweepProgress)
                    super.onDraw(canvas)
                    canvas.restore()
                } else if (textLayout != null && textLayout.lineCount > 0) {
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
                        val padY = outlineWidthPx * 0.6f + 2f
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
            paint.setShadowLayer(4f, 0f, 2f, Color.BLACK)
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
                    prefs.edit().putInt(prefix+"X", params.x).putInt(prefix+"Y", params.y).apply()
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
                        prefs.edit().remove(prefix+"X").remove(prefix+"Y").apply()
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
        val layoutKey = "$mode|$locked|$crossSize|$percent|$first|$second|$fontName|$boldVal|" +
            "$fontSizeVal|$radiusVal|$paperVal|$opacityVal|$alignVal|$notifyVal|$playingVal|" +
            "$outline|$playedStart|$playedEnd|$unplayedStart|$unplayedEnd|$gradVert"
        if (!restore && !vertical && layoutKey == lastLayoutKey && label.parent != null) {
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
        original.apply {
            useCustomPalette = true
            this.playedStart = playedStart
            this.playedEnd = playedEnd
            this.unplayedStart = unplayedStart
            this.unplayedEnd = unplayedEnd
            this.outlineColor = outline
            this.outlineWidthPx = (if (single) 1.8f else 2.4f) * density
            this.gradientVertical = gradVert
            this.verticalColumn = vertical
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
            this.outlineWidthPx = 1.8f * density
            this.gradientVertical = gradVert
            this.verticalColumn = vertical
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
        original.typeface = face
        translation.typeface = face
        original.textSize = (fontSizeVal * (if (single) 1.0 else 0.85)).toFloat()
        translation.setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX, original.textSize * 0.72f)
        val showSeparateTranslation = !single && second.isNotBlank()
        translation.visibility = if (showSeparateTranslation) View.VISIBLE else View.GONE
        if (!vertical) {
            original.maxLines = if (single) 1 else 2
            val mainLine = if (single && second.isNotBlank()) "$first  ·  $second" else first
            if (original.text.toString() != mainLine) original.text = mainLine
            if (showSeparateTranslation) {
                translation.maxLines = 2
                if (translation.text.toString() != second) translation.text = second
            }
        }
        original.requestLayout()
        original.invalidate()
        translation.requestLayout()
        translation.invalidate()
        if (restore) restorePosition()
        place()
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

    private fun restorePosition() {
        params.x = prefs.getInt(prefix+"X", 0)
        params.y = prefs.getInt(prefix+"Y", if(single) 0 else (100*density).toInt())
    }

    private fun column(view: TextView, value: String) {
        val capacity = ((params.height - label.paddingTop * 2) / view.lineHeight - 1).coerceAtLeast(1)
        val cells = value.lines()
        val start = ((progress * cells.size).toInt() - capacity / 2)
            .coerceIn(0, (cells.size - capacity).coerceAtLeast(0))
        view.maxLines = capacity
        val visible = cells.drop(start).take(capacity).joinToString("\n")
        if (view.text.toString() != visible) view.text = visible
    }

    private fun place() {
        val metrics = activity.resources.displayMetrics
        val width = metrics.widthPixels
        params.height = if (vertical) {
            (metrics.heightPixels * (if (percent == 0) 65 else percent) / 100)
                .coerceAtLeast((100 * density).toInt()).coerceAtMost(metrics.heightPixels)
        } else WindowManager.LayoutParams.WRAP_CONTENT
        if (vertical) {
            column(original, first)
            if (second.isNotBlank()) column(translation, second)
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
            .coerceAtLeast((120*density).toInt()).coerceAtMost(width)
        params.flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            (if (locked) WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE else 0)
        params.alpha = if (locked) 0.75f else 1f
        label.measure(android.view.View.MeasureSpec.makeMeasureSpec(params.width,
            android.view.View.MeasureSpec.EXACTLY), 0)
        if (!vertical && requested > 0) {
            params.height = requested.coerceAtLeast(label.measuredHeight).coerceAtMost(metrics.heightPixels)
        }
        if (single && !prefs.contains(prefix+"X") && !dragging) params.x = (width-params.width)/2
        params.x = params.x.coerceIn(0, width - params.width)
        params.y = params.y.coerceIn(0, (metrics.heightPixels - (if (params.height > 0) params.height else label.measuredHeight)).coerceAtLeast(0))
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
        if (label.isAttachedToWindow) { restorePosition(); place() }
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
