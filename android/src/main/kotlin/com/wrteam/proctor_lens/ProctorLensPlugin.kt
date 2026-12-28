package com.wrteam.proctor_lens

import android.app.Activity
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class ProctorLensPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    ActivityAware {

    private lateinit var methodChannel: MethodChannel
    private lateinit var eventChannel: EventChannel
    private lateinit var watcher: DeviceWatcher
    private lateinit var worker: ExecutorService
    private val mainThread = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        watcher = DeviceWatcher(binding.applicationContext)
        worker = Executors.newSingleThreadExecutor()
        methodChannel = MethodChannel(binding.binaryMessenger, "proctor_lens")
        methodChannel.setMethodCallHandler(this)
        eventChannel = EventChannel(binding.binaryMessenger, "proctor_lens/device_events")
        eventChannel.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        watcher.stop()
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getEnvironment" -> result.success(watcher.environment())
            "setOverlaysHidden" ->
                result.success(watcher.setOverlaysHidden(call.arguments as Boolean))
            "encodeJpeg" -> encodeJpeg(call, result)
            else -> result.notImplemented()
        }
    }

    private fun encodeJpeg(call: MethodCall, result: MethodChannel.Result) {
        worker.execute {
            // Whatever goes wrong is answered: a call that is never answered
            // would keep the app waiting
            val answer = runCatching {
                SnapshotEncoder.encode(
                    nv21 = call.argument<ByteArray>("bytes")!!,
                    width = call.argument<Int>("width")!!,
                    height = call.argument<Int>("height")!!,
                    rotation = call.argument<Int>("rotation")!!,
                    isMirrored = call.argument<Boolean>("isMirrored")!!,
                    maxSide = call.argument<Int>("maxSide")!!,
                    quality = call.argument<Int>("quality")!!,
                )
            }
            mainThread.post {
                answer.fold(
                    onSuccess = result::success,
                    onFailure = { result.error("encode_failed", it.message, null) },
                )
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        watcher.start { signal, isActive ->
            events.success(mapOf("signal" to signal, "active" to isActive))
        }
    }

    override fun onCancel(arguments: Any?) = watcher.stop()

    private fun attach(activity: Activity?) {
        watcher.activity = activity
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) = attach(binding.activity)

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        attach(binding.activity)

    override fun onDetachedFromActivityForConfigChanges() = attach(null)

    override fun onDetachedFromActivity() = attach(null)
}
