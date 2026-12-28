package com.wrteam.proctor_lens

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ComponentCallbacks
import android.content.Context
import android.content.res.Configuration
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import java.util.function.Consumer

/**
 * Knows how the app's window and the phone's screens are used, and tells when
 * that changes.
 *
 * An app is only told about split screen in methods of its own Activity,
 * which a plugin cannot override. So the state is read again on every change
 * of the configuration, and once a second as a safety net. That costs next to
 * nothing and works with any Activity.
 */
internal class DeviceWatcher(private val context: Context) {
    private val handler = Handler(Looper.getMainLooper())
    private val displays = context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager

    private var report: ((signal: String, isActive: Boolean) -> Unit)? = null
    private val lastReported = mutableMapOf<String, Boolean>()
    private var isBeingRecorded = false
    private var areOverlaysHidden = false

    // Android 14 and 15 classes, held as Any so older versions never load them
    private var screenshotCallback: Any? = null
    private var recordingCallback: Any? = null

    var activity: Activity? = null
        set(value) {
            if (field === value) return
            unregisterCapture()
            field = value
            if (report != null) registerCapture()
            if (areOverlaysHidden) applyOverlaysHidden()
        }

    private val poll = object : Runnable {
        override fun run() {
            check()
            handler.postDelayed(this, POLL_MILLISECONDS)
        }
    }

    private val configurationCallbacks = object : ComponentCallbacks {
        override fun onConfigurationChanged(newConfig: Configuration) = check()

        @Deprecated("Deprecated in Java")
        override fun onLowMemory() = Unit
    }

    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) = check()

        override fun onDisplayRemoved(displayId: Int) = check()

        override fun onDisplayChanged(displayId: Int) = Unit
    }

    fun start(report: (signal: String, isActive: Boolean) -> Unit) {
        stop()
        this.report = report
        context.registerComponentCallbacks(configurationCallbacks)
        displays.registerDisplayListener(displayListener, handler)
        registerCapture()
        handler.post(poll)
    }

    fun stop() {
        if (report == null) return
        report = null
        lastReported.clear()
        handler.removeCallbacks(poll)
        context.unregisterComponentCallbacks(configurationCallbacks)
        displays.unregisterDisplayListener(displayListener)
        unregisterCapture()
    }

    fun environment(): Map<String, Boolean> = mapOf(
        "isEmulator" to isEmulator(),
        "isDeveloperModeOn" to isGlobalSettingOn(Settings.Global.DEVELOPMENT_SETTINGS_ENABLED),
        "isUsbDebuggingOn" to isGlobalSettingOn(Settings.Global.ADB_ENABLED),
        "isSplitScreen" to isSplitScreen(),
        "isPictureInPicture" to isPictureInPicture(),
        "isScreenCaptured" to isScreenRecorded(),
        "hasExternalDisplay" to hasExternalDisplay(),
    )

    private fun check() {
        // Between two activities nothing can be said
        if (activity == null) return
        tell("splitScreen", isSplitScreen())
        tell("pictureInPicture", isPictureInPicture())
        tell("externalDisplay", hasExternalDisplay())
        tell("screenCapture", isBeingRecorded)
    }

    private fun tell(signal: String, isActive: Boolean) {
        val report = report ?: return
        val last = lastReported.put(signal, isActive)
        if (last != isActive && (last != null || isActive)) report(signal, isActive)
    }

    private fun isSplitScreen(): Boolean {
        val activity = activity ?: return false
        // Picture-in-picture is a kind of multi-window mode as well
        return activity.isInMultiWindowMode && !isPictureInPicture()
    }

    private fun isPictureInPicture(): Boolean = activity?.isInPictureInPictureMode ?: false

    private fun hasExternalDisplay(): Boolean =
        displays.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION).isNotEmpty()

    private fun isGlobalSettingOn(name: String): Boolean =
        Settings.Global.getInt(context.contentResolver, name, 0) != 0

    @SuppressLint("NewApi")
    private fun registerCapture() {
        val activity = activity ?: return
        // A phone maker's Android can refuse these; the rest goes on
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            runCatching {
                val callback = Activity.ScreenCaptureCallback { report?.invoke("screenshot", true) }
                activity.registerScreenCaptureCallback(activity.mainExecutor, callback)
                screenshotCallback = callback
            }.onFailure { Log.w(TAG, "Screenshots cannot be watched", it) }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            runCatching {
                val callback = Consumer<Int> { state -> setRecording(state) }
                val state = activity.windowManager
                    .addScreenRecordingCallback(activity.mainExecutor, callback)
                recordingCallback = callback
                setRecording(state)
            }.onFailure { Log.w(TAG, "Screen recording cannot be watched", it) }
        }
    }

    /** Android only tells this to who listens, so listen for a moment. */
    @SuppressLint("NewApi")
    private fun isScreenRecorded(): Boolean {
        if (recordingCallback != null) return isBeingRecorded
        val activity = activity ?: return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.VANILLA_ICE_CREAM) return false
        return runCatching {
            val callback = Consumer<Int> { }
            val state = activity.windowManager
                .addScreenRecordingCallback(activity.mainExecutor, callback)
            activity.windowManager.removeScreenRecordingCallback(callback)
            state == WindowManager.SCREEN_RECORDING_STATE_VISIBLE
        }.getOrDefault(false)
    }

    /** Whether this Android can keep other apps' floating windows away. */
    fun setOverlaysHidden(areHidden: Boolean): Boolean {
        areOverlaysHidden = areHidden
        return applyOverlaysHidden()
    }

    private fun applyOverlaysHidden(): Boolean {
        val window = activity?.window ?: return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
        return runCatching { window.setHideOverlayWindows(areOverlaysHidden) }
            .onFailure { Log.w(TAG, "Floating windows cannot be hidden", it) }
            .isSuccess
    }

    @SuppressLint("NewApi")
    private fun setRecording(state: Int) {
        isBeingRecorded = state == WindowManager.SCREEN_RECORDING_STATE_VISIBLE
        check()
    }

    @SuppressLint("NewApi")
    @Suppress("UNCHECKED_CAST")
    private fun unregisterCapture() {
        val activity = activity
        screenshotCallback?.let {
            runCatching {
                activity?.unregisterScreenCaptureCallback(it as Activity.ScreenCaptureCallback)
            }
        }
        recordingCallback?.let {
            runCatching {
                activity?.windowManager?.removeScreenRecordingCallback(it as Consumer<Int>)
            }
        }
        screenshotCallback = null
        recordingCallback = null
        isBeingRecorded = false
    }

    private fun isEmulator(): Boolean {
        val hardware = Build.HARDWARE.lowercase()
        val product = Build.PRODUCT.lowercase()
        return hardware in setOf("goldfish", "ranchu", "vbox86", "ttvm_x86", "nox") ||
            Build.FINGERPRINT.startsWith("generic") ||
            Build.FINGERPRINT.contains("emulator") ||
            product.startsWith("sdk_") ||
            product.contains("emulator") ||
            Build.MANUFACTURER.contains("Genymotion") ||
            Build.MODEL.contains("Android SDK built for")
    }

    private companion object {
        const val TAG = "ProctorLens"
        const val POLL_MILLISECONDS = 1000L
    }
}
