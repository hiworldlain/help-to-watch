package com.hiworldlain.help_to_watch

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Keeps one Flutter engine for the whole app process, shared by MainActivity
 * and the notification listener.
 *
 * Message analysis and reminder scheduling run in Dart. Before, that only
 * happened while the app's screen existed: a notification that arrived after
 * the app was closed sat in a buffer until the app was opened again, so its
 * reminder never rang. Now the listener starts this engine without a screen
 * (as Flutter's "pre-warmed engine" pattern does), so messages are analysed
 * and alarms scheduled right away. MainActivity attaches to the same engine
 * when it opens and leaves it running when it closes.
 */
object BackgroundEngine {
    const val ENGINE_ID = "help_to_watch_main"
    const val METHOD_CHANNEL = "com.hiworldlain.help_to_watch/native"
    const val EVENT_CHANNEL = "com.hiworldlain.help_to_watch/events"

    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    private val liveSinkFn: (Map<String, Any?>) -> Unit = { event ->
        mainHandler.post { eventSink?.success(event) }
    }

    fun isRunning(): Boolean = FlutterEngineCache.getInstance().get(ENGINE_ID) != null

    /** Returns the shared engine, starting it if needed. Call on the main thread. */
    fun getOrStart(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ENGINE_ID)?.let { return it }

        val app = context.applicationContext
        val engine = FlutterEngine(app)

        EventChannel(engine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    NativeEventStore.liveSink = liveSinkFn
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    NativeEventStore.clearLiveSinkIfMatches(liveSinkFn)
                }
            })

        useHeadlessHandler(engine, app)
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault()
        )
        FlutterEngineCache.getInstance().put(ENGINE_ID, engine)
        return engine
    }

    /** Starts the engine if it isn't running. Never throws. */
    fun ensureRunning(context: Context) {
        if (isRunning()) return
        val start = Runnable {
            try {
                getOrStart(context)
            } catch (_: Throwable) {
                // Events stay buffered and are handled when the app opens.
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) start.run() else mainHandler.post(start)
    }

    /** Handles native calls while no MainActivity is attached. */
    fun useHeadlessHandler(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler(HeadlessMethodHandler(context.applicationContext))
    }
}
