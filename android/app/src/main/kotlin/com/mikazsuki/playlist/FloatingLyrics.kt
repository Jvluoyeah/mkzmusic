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
        var useCustomPalette = false
        var playedStart = Color.WHITE
        var playedEnd = Color.WHITE
        var unplayedStart = Color.WHITE
        var unplayedEnd = Color.WHITE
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
        private var playedShader: LinearGradient? = null
        private var unplayedShader: LinearGradient? = null

        private fun ensureShaders() {
            val w = width.coerceAtLeast(1)
            val h = height.coerceAtLeast(1)
            if (cachedW == w && cachedH == h && cachedVert == gradientVertical &&
                cachedPStart == playedStart && cachedPEnd == playedEnd &&
                cachedUStart == unplayedStart && cachedUEnd == unplayedEnd &&
                playedShader != null && unplayedShader != null) {
                return
            }
            cachedW = w
            cachedH = h
            cachedVert = gradientVertical
            cachedPStart = playedStart
            cachedPEnd = playedEnd
            cachedUStart = unplayedStart
            cachedUEnd = unplayedEnd
            val x1 = if (gradientVertical) 0f else w.toFloat()
            val y1 = if (gradientVertical) h.toFloat() else 0f
            unplayedShader = LinearGradient(
                0f, 0f, x1, y1, unplayedStart, unplayedEnd, Shader.TileMode.CLAMP
            )
            playedShader = LinearGradient(
                0f, 0f, x1, y1, playedStart, playedEnd, Shader.TileMode.CLAMP
            )
        }

        fun setSweep(value: Float) {
            val clamped = value.coerceIn(0f, 1f)
            if (kotlin.math.abs(sweepProgress - clamped) >= 0.005f) {
                sweepProgress = clamped
                if (useCustomPalette && enableKaraokeSweep) invalidate()
            }
        }

        override fun onDraw(canvas: Canvas) {
            if (!useCustomPalette) {
                paint.shader = null
                super.onDraw(canvas)
                return
            }
            ensureShaders()
            paint.shader = unplayedShader
            super.onDraw(canvas)
            if (enableKaraokeSweep && sweepProgress > 0.005f && width > 0 && height > 0) {
                canvas.save()
                val textLayout = layout
                if (verticalColumn) {
                    canvas.clipRect(0f, 0f, width.toFloat(), height * sweepProgress)
                } else if (textLayout != null && textLayout.lineCount > 0) {
                    val totalLen = text?.length ?: 0
                    val endLine = if (primaryCharCount in 1 until totalLen) {
                        textLayout.getLineForOffset(primaryCharCount - 1)
                    } else {
                        textLayout.lineCount - 1
                    }
                    if (endLine == 0) {
                        val lineLeft = paddingLeft + textLayout.getLineLeft(0)
                        val lineRight = lineLeft + textLayout.getLineWidth(0) * sweepProgress
                        val lineBottom = (paddingTop + textLayout.getLineBottom(0) + 4).toFloat()
                        canvas.clipRect(lineLeft, 0f, lineRight, lineBottom)
                    } else {
                        val lineBottom = (paddingTop + textLayout.getLineBottom(endLine) + 4).toFloat()
                        canvas.clipRect(0f, 0f, width * sweepProgress, lineBottom)
                    }
                } else {
                    canvas.clipRect(0f, 0f, width * sweepProgress, height.toFloat())
                }
                paint.clearShadowLayer()
                paint.shader = playedShader
                super.onDraw(canvas)
                paint.setShadowLayer(4f, 0f, 2f, Color.BLACK)
                canvas.restore()
            }
            paint.shader = null
        }
    }

    private fun lyricText() = GradientLyricView(overlayContext).apply {
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        setShadowLayer(4f, 0f, 2f, Color.BLACK)
        ellipsize = TextUtils.TruncateAt.END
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
                        val names = listOf("sans-serif", "serif", "monospace", "sans-serif-light",
                            "sans-serif-medium", "sans-serif-condensed", "sans-serif-black",
                            "cursive", "casual", "serif-monospace", "sans-serif-thin",
                            "sans-serif-condensed-light", "sans-serif-smallcaps")
                        result.success(names.distinctBy { Typeface.create(it, Typeface.NORMAL) })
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
        val customColors = call.argument<Boolean>("customLyricColors") == true
        val playedStart = argb("playedStart", Color.WHITE)
        val playedEnd = argb("playedEnd", playedStart)
        val unplayedStart = argb("unplayedStart", Color.WHITE)
        val unplayedEnd = argb("unplayedEnd", unplayedStart)
        val gradVert = call.argument<Boolean>("gradientVertical") != false
        val ink = argb("ink", 0)
        val useCustom = customColors || ink == 0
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
            "$useCustom|$ink|$playedStart|$playedEnd|$unplayedStart|$unplayedEnd|$gradVert"
        if (!restore && !vertical && layoutKey == lastLayoutKey && label.parent != null) {
            original.setSweep(progress.toFloat())
            return
        }
        lastLayoutKey = layoutKey

        val face = Typeface.create(fontName, if (boldVal == 1) Typeface.BOLD else Typeface.NORMAL)
        val pad = ((if (single) 3 else 8) * density).toInt()
        label.setPadding((8 * density).toInt(), pad, (8 * density).toInt(), pad)
        (label.background as GradientDrawable).apply {
            cornerRadius = density * radiusVal
            setColor((paperVal and 0xffffff) or
                ((opacityVal.coerceIn(0, 100) * 255 / 100) shl 24))
        }
        val solidInk = ink.takeUnless { it == 0 } ?: Color.WHITE
        original.setTextColor(solidInk)
        translation.setTextColor(solidInk)
        original.apply {
            useCustomPalette = useCustom
            this.playedStart = playedStart
            this.playedEnd = playedEnd
            this.unplayedStart = unplayedStart
            this.unplayedEnd = unplayedEnd
            this.gradientVertical = gradVert
            this.verticalColumn = vertical
            this.enableKaraokeSweep = useCustom
            this.primaryCharCount = first.length
            this.sweepProgress = progress.toFloat().coerceIn(0f, 1f)
            invalidate()
        }
        translation.apply {
            useCustomPalette = useCustom
            this.playedStart = unplayedStart
            this.playedEnd = unplayedEnd
            this.unplayedStart = unplayedStart
            this.unplayedEnd = unplayedEnd
            this.gradientVertical = gradVert
            this.verticalColumn = vertical
            this.enableKaraokeSweep = false
            this.sweepProgress = 0f
            invalidate()
        }
        val axis = when (alignVal) {
            0 -> if (vertical) Gravity.TOP else Gravity.LEFT
            2 -> if (vertical) Gravity.BOTTOM else Gravity.RIGHT
            else -> Gravity.CENTER
        }
        label.gravity = axis or (if (vertical) Gravity.CENTER_HORIZONTAL else Gravity.CENTER_VERTICAL)
        original.gravity = if (vertical) Gravity.CENTER else label.gravity
        updateNotification(notifyVal == 1 && playingVal)
        original.typeface = face
        translation.typeface = face
        original.textSize = (fontSizeVal * (if (single) 1.0 else 0.8)).toFloat()
        translation.setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX, original.textSize * 0.72f)
        translation.visibility = if (vertical && second.isNotBlank()) View.VISIBLE else View.GONE
        if (!vertical) {
            original.maxLines = if (single) 1 else 4
            val line = if (second.isBlank()) first else first + (if (single) "  ·  " else "\n") + second
            if (original.text.toString() != line) original.text = line
        }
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
        if (translation.paddingRight != gap) translation.setPadding(0, 0, gap, 0)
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
