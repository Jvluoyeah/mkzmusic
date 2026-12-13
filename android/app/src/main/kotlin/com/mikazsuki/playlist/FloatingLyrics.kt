package com.mikazsuki.playlist

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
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
    private val wm = activity.windowManager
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
    private var locked = false
    private val prefix get() = if (vertical) "vertical" else if (single) "line" else "dual"
    private val params = WindowManager.LayoutParams().apply {
        @Suppress("DEPRECATION")
        type = if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else WindowManager.LayoutParams.TYPE_PHONE
        format = PixelFormat.TRANSLUCENT
        gravity = Gravity.TOP or Gravity.START
        height = WindowManager.LayoutParams.WRAP_CONTENT
    }
    private fun lyricText() = TextView(activity).apply {
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        setShadowLayer(4f, 0f, 2f, Color.BLACK)
        ellipsize = TextUtils.TruncateAt.END
    }
    private val original = lyricText()
    private val translation = lyricText()
    private val label = LinearLayout(activity).apply {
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
                    dx = event.rawX - params.x
                    dy = event.rawY - params.y
                }
                MotionEvent.ACTION_MOVE -> {
                    params.x = (event.rawX - dx).toInt()
                    params.y = (event.rawY - dy).toInt()
                    place()
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL ->
                    prefs.edit().putInt(prefix+"X", params.x).putInt(prefix+"Y", params.y).apply()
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
                        if (!Settings.canDrawOverlays(activity)) {
                            hide()
                            bridge.invokeMethod("onAction", "close")
                        } else {
                            val mode = call.argument<String>("mode")
                            val restore = (mode == "taskbar") != single ||
                                (mode == "vertical") != vertical || !label.isAttachedToWindow
                            single = mode == "taskbar"
                            vertical = mode == "vertical"
                            locked = call.argument<Boolean>("locked") == true
                            crossSize = (call.argument<Int>("crossSize") ?: 0).coerceIn(0, 360)
                            percent = call.argument<Int>("widthPercent") ?: 0
                            first = call.argument<String>("text").orEmpty()
                            second = call.argument<String>("translation").orEmpty()
                            progress = call.argument<Double>("progress") ?: 0.0
                            val face = Typeface.create(call.argument<String>("font"), Typeface.NORMAL)
                            original.typeface = face
                            translation.typeface = face
                            original.textSize = ((call.argument<Double>("fontSize") ?: 22.0) * 0.8).toFloat()
                            translation.setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX, original.textSize * 0.72f)
                            translation.visibility = if (vertical && second.isNotBlank()) View.VISIBLE else View.GONE
                            if (!vertical) {
                                original.maxLines = if (single) 1 else 4
                                original.text = if (second.isBlank()) first else first + (if(single) "  ·  " else "\n") + second
                            }
                            if (restore) restorePosition()
                            place()
                        }
                    }
                    "hide" -> hide()
                    "show", "getPosition", "setPosition" -> Unit
                    else -> { result.notImplemented(); return@setMethodCallHandler }
                }
                result.success(null)
            }
        }
    }

    private fun restorePosition() {
        params.x = prefs.getInt(prefix+"X", 0)
        params.y = prefs.getInt(prefix+"Y", (100*density).toInt())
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
        params.x = params.x.coerceIn(0, width - params.width)
        params.y = params.y.coerceIn(0, (metrics.heightPixels - (if (params.height > 0) params.height else label.measuredHeight)).coerceAtLeast(0))
        try {
            if (label.isAttachedToWindow) wm.updateViewLayout(label, params)
            else wm.addView(label, params)
        } catch (_: RuntimeException) {
            hide()
            channel?.invokeMethod("onAction", "close")
        }
    }

    fun relayout() {
        if (label.isAttachedToWindow) { restorePosition(); place() }
    }

    fun onResume() {
        pending?.success(Settings.canDrawOverlays(activity))
        pending = null
        if (label.isAttachedToWindow && !Settings.canDrawOverlays(activity)) {
            hide()
            channel?.invokeMethod("onAction", "close")
        }
    }

    private fun hide() {
        if (label.isAttachedToWindow) runCatching { wm.removeViewImmediate(label) }
    }
    fun dispose() {
        hide()
        pending?.success(false)
        pending = null
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
