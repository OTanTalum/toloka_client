package io.github.otantalum.toloka_client

import android.app.Activity
import android.graphics.Color
import android.view.Gravity
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.ViewGroup
import android.widget.FrameLayout
import com.alexmercerind.mediakitandroidhelper.MediaKitAndroidHelper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Поверхня для відео під прозорим інтерфейсом Flutter. Декодер пише кадри
 * просто в неї, а на екран їх виводить контролер дисплея без участі GPU.
 */
class TvVideoSurface(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, SurfaceHolder.Callback {
    private val channel = MethodChannel(messenger, "toloka_client/video").also { it.setMethodCallHandler(this) }
    private var frame: FrameLayout? = null
    private var view: SurfaceView? = null

    /** Посилання для mpv. Звільняє його Dart, коли mpv уже не малює. */
    private var reference = 0L
    private var videoWidth = 16
    private var videoHeight = 9

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "create" -> create()
            "aspect" -> {
                videoWidth = call.argument<Int>("width")!!
                videoHeight = call.argument<Int>("height")!!
                fit()
            }
            "awake" -> view?.keepScreenOn = call.arguments as Boolean
            "release" -> MediaKitAndroidHelper.deleteGlobalObjectRef((call.arguments as Number).toLong())
            "remove" -> remove()
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun create() {
        remove()
        val view = SurfaceView(activity).also { it.holder.addCallback(this) }
        val frame = FrameLayout(activity).also {
            it.setBackgroundColor(Color.BLACK)
            it.addView(view, matchParent())
            it.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> it.post { fit() } }
        }
        this.view = view
        this.frame = frame
        activity.findViewById<ViewGroup>(android.R.id.content).addView(frame, 0, matchParent())
    }

    private fun remove() {
        val frame = frame ?: return
        this.frame = null
        view = null
        videoWidth = 16
        videoHeight = 9
        (frame.parent as? ViewGroup)?.removeView(frame)
    }

    /** Декодер розтягує кадр на всю поверхню, тож пропорції тримає її розмір. */
    private fun fit() {
        val frame = frame ?: return
        val view = view ?: return
        if (frame.width == 0 || frame.height == 0 || videoWidth <= 0 || videoHeight <= 0) return
        val scale = minOf(frame.width.toDouble() / videoWidth, frame.height.toDouble() / videoHeight)
        val width = Math.round(videoWidth * scale).toInt()
        val height = Math.round(videoHeight * scale).toInt()
        val params = view.layoutParams
        if (params.width == width && params.height == height) return
        view.layoutParams = FrameLayout.LayoutParams(width, height, Gravity.CENTER)
    }

    private fun matchParent() =
        FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)

    override fun surfaceCreated(holder: SurfaceHolder) {
        reference = MediaKitAndroidHelper.newGlobalObjectRef(holder.surface)
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) = send(width, height)

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        reference = 0
        send(0, 0)
    }

    private fun send(width: Int, height: Int) =
        channel.invokeMethod("surface", mapOf("id" to reference, "width" to width, "height" to height))
}
