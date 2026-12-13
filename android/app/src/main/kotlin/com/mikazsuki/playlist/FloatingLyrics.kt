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
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Optional playback overlay. Requests permission only from the settings switch. */
class FloatingLyrics(private val activity: Activity) {
    private val wm = activity.windowManager
    private val prefs = activity.getSharedPreferences("lyrics_positions", 0)
    private val density get() = activity.resources.displayMetrics.density
    private var pending: MethodChannel.Result? = null
    private var channel: MethodChannel? = null
    private var single = false
    private var percent = 0
    private var locked = false
    private val prefix get() = if (single) "line" else "dual"
    private val params = WindowManager.LayoutParams().apply {
        @Suppress("DEPRECATION")
        type = if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else WindowManager.LayoutParams.TYPE_PHONE
        format = PixelFormat.TRANSLUCENT
        gravity = Gravity.TOP or Gravity.START
        height = WindowManager.LayoutParams.WRAP_CONTENT
    }
    private val label = TextView(activity).apply {
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        setShadowLayer(4f, 0f, 2f, Color.BLACK)
        ellipsize = TextUtils.TruncateAt.END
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
                            val next = call.argument<String>("mode") == "taskbar"
                            val restore = next != single || !label.isAttachedToWindow
                            single = next
                            locked = call.argument<Boolean>("locked") == true
                            percent = call.argument<Int>("widthPercent") ?: 0
                            val first = call.argument<String>("text").orEmpty()
                            val second = call.argument<String>("translation").orEmpty()
                            label.textSize = ((call.argument<Double>("fontSize") ?: 22.0) * 0.8).toFloat()
                            label.maxLines = if (single) 1 else 4
                            label.text = if (second.isBlank()) first else first + (if(single) "  ·  " else "\n") + second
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

    private fun place() {
        val metrics = activity.resources.displayMetrics
        val width = metrics.widthPixels
        params.width = (width * (if (percent == 0) 90 else percent) / 100)
            .coerceAtLeast((120*density).toInt()).coerceAtMost(width)
        params.flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            (if (locked) WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE else 0)
        params.alpha = if (locked) 0.75f else 1f
        label.measure(android.view.View.MeasureSpec.makeMeasureSpec(params.width,
            android.view.View.MeasureSpec.EXACTLY), 0)
        params.x = params.x.coerceIn(0, width - params.width)
        params.y = params.y.coerceIn(0, (metrics.heightPixels - label.measuredHeight).coerceAtLeast(0))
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
