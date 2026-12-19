package com.hiworldlain.help_to_watch

import android.Manifest
import android.app.AlarmManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.Locale

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private val methodChannelName = "com.hiworldlain.help_to_watch/native"
    private val eventChannelName = "com.hiworldlain.help_to_watch/events"

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var myLiveSink: ((Map<String, Any?>) -> Unit)? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false

    override fun onResume() {
        super.onResume()
        NativeEventStore.isActivityResumed = true
    }

    override fun onPause() {
        NativeEventStore.isActivityResumed = false
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        CallAlarmReceiver.ensureChannels(applicationContext)
        tts = TextToSpeech(applicationContext, this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result -> handleMethodCall(call, result) }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    val sinkFn: (Map<String, Any?>) -> Unit = { event ->
                        mainHandler.post {
                            eventSink?.success(event)
                        }
                    }
                    myLiveSink = sinkFn
                    NativeEventStore.liveSink = sinkFn
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    NativeEventStore.clearLiveSinkIfMatches(myLiveSink)
                    myLiveSink = null
                }
            })

        handleIncomingIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        if (intent == null) return
        if (intent.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
            if (!sharedText.isNullOrEmpty()) {
                NativeEventStore.dispatchOrBuffer(
                    applicationContext,
                    mapOf(
                        "type" to "shared_text",
                        "text" to sharedText
                    )
                )
            }
        }
        val openTaskId = intent.getStringExtra("open_task_id")
        if (!openTaskId.isNullOrEmpty()) {
            NativeEventStore.dispatchOrBuffer(
                applicationContext,
                mapOf(
                    "type" to "alarm_action",
                    "action" to "open_remark",
                    "taskId" to openTaskId
                )
            )
        }
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStatus" -> {
                result.success(
                    mapOf(
                        "notificationListenerEnabled" to isNotificationListenerEnabled(),
                        "postNotificationsGranted" to isPostNotificationsGranted(),
                        "exactAlarmGranted" to isExactAlarmGranted(),
                        "batteryOptimizationIgnored" to isBatteryOptimizationIgnored()
                    )
                )
            }

            "drainPendingEvents" -> {
                result.success(NativeEventStore.drainBufferedEvents(applicationContext))
            }

            "setWatchedPackages" -> {
                val list = call.argument<List<String>>("packages") ?: emptyList()
                NativeEventStore.setWatchedPackages(applicationContext, list.toSet())
                result.success(true)
            }

            "openNotificationListenerSettings" -> {
                val i = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(i)
                result.success(true)
            }

            "requestPostNotifications" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
                }
                result.success(true)
            }

            "openExactAlarmSettings" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val i = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                        data = Uri.parse("package:$packageName")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(i)
                }
                result.success(true)
            }

            "requestIgnoreBatteryOptimizations" -> {
                try {
                    val i = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                        data = Uri.parse("package:$packageName")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(i)
                } catch (_: Throwable) {
                    startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                }
                result.success(true)
            }

            "scheduleAlarm" -> {
                val payload = JSONObject().apply {
                    put("taskId", call.argument<String>("taskId") ?: "")
                    put("title", call.argument<String>("title") ?: "")
                    put("remark", call.argument<String>("remark") ?: "")
                    put("originalMessage", call.argument<String>("originalMessage") ?: "")
                    put("eventTimeText", call.argument<String>("eventTimeText") ?: "")
                    put("sourceLabel", call.argument<String>("sourceLabel") ?: "")
                    put("sender", call.argument<String>("sender") ?: "")
                    put("triggerAtMs", (call.argument<Number>("triggerAtMs") ?: 0L).toLong())
                    put("isCallStyle", call.argument<Boolean>("isCallStyle") ?: true)
                    put("speakAloud", call.argument<Boolean>("speakAloud") ?: true)
                    put("vibrate", call.argument<Boolean>("vibrate") ?: true)
                    put("languageCode", call.argument<String>("languageCode") ?: "en")
                }
                NativeEventStore.scheduleAlarmOnSystem(applicationContext, payload)
                result.success(true)
            }

            "cancelAlarm" -> {
                val taskId = call.argument<String>("taskId") ?: ""
                if (taskId.isNotEmpty()) {
                    NativeEventStore.cancelAlarmOnSystem(applicationContext, taskId)
                }
                result.success(true)
            }

            "getAlarmState" -> {
                val taskId = call.argument<String>("taskId") ?: ""
                result.success(NativeEventStore.getAlarmState(applicationContext, taskId))
            }

            "triggerCallNow" -> {
                val payload = JSONObject().apply {
                    put("taskId", call.argument<String>("taskId") ?: "demo")
                    put("title", call.argument<String>("title") ?: "Help to Watch Reminder")
                    put("remark", call.argument<String>("remark") ?: "")
                    put("originalMessage", call.argument<String>("originalMessage") ?: "")
                    put("eventTimeText", call.argument<String>("eventTimeText") ?: "")
                    put("sourceLabel", call.argument<String>("sourceLabel") ?: "Message")
                    put("sender", call.argument<String>("sender") ?: "")
                    put("speakAloud", call.argument<Boolean>("speakAloud") ?: true)
                    put("vibrate", call.argument<Boolean>("vibrate") ?: true)
                    put("languageCode", call.argument<String>("languageCode") ?: "en")
                }
                val callIntent = Intent(this, CallAlarmActivity::class.java).apply {
                    putExtra("payload", payload.toString())
                }
                startActivity(callIntent)
                result.success(true)
            }

            "stopCallAlert" -> {
                tts?.stop()
                result.success(true)
            }

            "showNotice" -> {
                val title = call.argument<String>("title") ?: "Help to Watch"
                val body = call.argument<String>("body") ?: ""
                val taskId = call.argument<String>("taskId") ?: "notice"
                CallAlarmReceiver.showStandardNotification(applicationContext, title, body, taskId)
                result.success(true)
            }

            "speakText" -> {
                val text = call.argument<String>("text") ?: ""
                val lang = call.argument<String>("languageCode") ?: "en"
                if (ttsReady && text.isNotEmpty()) {
                    tts?.language = if (lang == "zh") Locale.SIMPLIFIED_CHINESE else Locale.US
                    tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "htw_speak")
                }
                result.success(true)
            }

            "openUrl" -> {
                val url = call.argument<String>("url")?.trim() ?: ""
                if (url.startsWith("http://") || url.startsWith("https://")) {
                    try {
                        val browserIntent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(browserIntent)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                } else {
                    result.success(false)
                }
            }

            "clearNotificationDedupe" -> {
                MessageNotificationListener.clearDedupeCache()
                result.success(true)
            }

            "requestRebindNotificationListener" -> {
                try {
                    if (isNotificationListenerEnabled()) {
                        val cn = ComponentName(applicationContext, MessageNotificationListener::class.java)
                        android.service.notification.NotificationListenerService.requestRebind(cn)
                    }
                } catch (_: Throwable) {}
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    private fun isNotificationListenerEnabled(): Boolean {
        val cn = ComponentName(applicationContext, MessageNotificationListener::class.java)
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: ""
        return flat.contains(cn.flattenToString()) || flat.contains(cn.flattenToShortString())
    }

    private fun isPostNotificationsGranted(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    private fun isExactAlarmGranted(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.canScheduleExactAlarms()
        } else {
            true
        }
    }

    private fun isBatteryOptimizationIgnored(): Boolean {
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    override fun onInit(status: Int) {
        ttsReady = (status == TextToSpeech.SUCCESS)
    }

    override fun onDestroy() {
        NativeEventStore.clearLiveSinkIfMatches(myLiveSink)
        myLiveSink = null
        tts?.shutdown()
        super.onDestroy()
    }
}
