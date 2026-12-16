package com.hiworldlain.help_to_watch

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Bundle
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
import java.io.File
import java.util.Locale

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private val methodChannelName = "com.hiworldlain.help_to_watch/native"
    private val eventChannelName = "com.hiworldlain.help_to_watch/events"

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var myLiveSink: ((Map<String, Any?>) -> Unit)? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var pendingSpeak: Triple<String, String, String>? = null
    private var mediaPlayer: MediaPlayer? = null
    private var pendingInstallApkPath: String? = null

    override fun onResume() {
        super.onResume()
        NativeEventStore.isActivityResumed = true
        val pendingApk = pendingInstallApkPath
        if (!pendingApk.isNullOrEmpty() && canInstallPackages()) {
            pendingInstallApkPath = null
            val apkFile = File(pendingApk)
            if (apkFile.exists() && apkFile.isFile) {
                launchApkInstaller(apkFile)
            }
        }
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
                        "fullScreenIntentGranted" to isFullScreenIntentGranted(),
                        "batteryOptimizationIgnored" to isBatteryOptimizationIgnored(),
                        "canInstallPackages" to canInstallPackages()
                    )
                )
            }

            "getTtsDiagnostics" -> {
                result.success(collectTtsDiagnostics())
            }

            "openTtsSettings" -> {
                val opened = tryStartActivity(Intent("com.android.settings.TTS_SETTINGS")) ||
                    tryStartActivity(Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA)) ||
                    tryStartActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                result.success(opened)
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
                tryStartActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                result.success(true)
            }

            "requestPostNotifications" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
                }
                result.success(true)
            }

            "openExactAlarmSettings" -> {
                // One checklist row covers both: open whichever is still missing.
                if (isExactAlarmGranted() && !isFullScreenIntentGranted() &&
                    Build.VERSION.SDK_INT >= 34
                ) {
                    try {
                        val i = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                            data = Uri.parse("package:$packageName")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(i)
                    } catch (_: Throwable) {
                        val i = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                            putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(i)
                    }
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val i = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                        data = Uri.parse("package:$packageName")
                    }
                    tryStartActivity(i)
                }
                result.success(true)
            }

            "requestIgnoreBatteryOptimizations" -> {
                val i = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                    data = Uri.parse("package:$packageName")
                }
                if (!tryStartActivity(i)) {
                    tryStartActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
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
                    put("spokenText", call.argument<String>("spokenText") ?: "")
                    put("spokenLang", call.argument<String>("spokenLang") ?: "en")
                    put("sourceLabel", call.argument<String>("sourceLabel") ?: "")
                    put("sender", call.argument<String>("sender") ?: "")
                    put("triggerAtMs", (call.argument<Number>("triggerAtMs") ?: 0L).toLong())
                    put("isCallStyle", call.argument<Boolean>("isCallStyle") ?: true)
                    put("playRingtone", call.argument<Boolean>("playRingtone") ?: true)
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

            "triggerCallNow" -> {
                val payload = JSONObject().apply {
                    put("taskId", call.argument<String>("taskId") ?: "demo")
                    put("title", call.argument<String>("title") ?: "Help to Watch Reminder")
                    put("remark", call.argument<String>("remark") ?: "")
                    put("originalMessage", call.argument<String>("originalMessage") ?: "")
                    put("eventTimeText", call.argument<String>("eventTimeText") ?: "")
                    put("spokenText", call.argument<String>("spokenText") ?: "")
                    put("spokenLang", call.argument<String>("spokenLang") ?: "en")
                    put("neuralAudioPath", call.argument<String>("neuralAudioPath") ?: "")
                    put("sourceLabel", call.argument<String>("sourceLabel") ?: "Message")
                    put("sender", call.argument<String>("sender") ?: "")
                    put("playRingtone", call.argument<Boolean>("playRingtone") ?: true)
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
                try {
                    mediaPlayer?.stop()
                    mediaPlayer?.release()
                    mediaPlayer = null
                } catch (_: Throwable) {}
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
                val audioPath = call.argument<String>("audioFilePath") ?: ""
                speakNow(text, lang, audioPath)
                result.success(true)
            }

            "openUrl" -> {
                val url = call.argument<String>("url")?.trim() ?: ""
                if (url.startsWith("http://") || url.startsWith("https://")) {
                    val ok = tryStartActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                    result.success(ok)
                } else {
                    result.success(false)
                }
            }

            "installUpdate" -> {
                val rawPath = call.argument<String>("filePath")?.trim() ?: ""
                val apkFile = if (rawPath.isNotEmpty()) File(rawPath) else null
                if (apkFile == null || !apkFile.exists() || !apkFile.isFile ||
                    !apkFile.name.lowercase(Locale.ROOT).endsWith(".apk")
                ) {
                    result.success(
                        mapOf(
                            "status" to "error",
                            "message" to "Downloaded APK file not found or invalid"
                        )
                    )
                    return
                }
                if (!canInstallPackages()) {
                    pendingInstallApkPath = apkFile.absolutePath
                    openUnknownAppSourcesSettings()
                    result.success(
                        mapOf(
                            "status" to "permission_required",
                            "message" to "Please allow installing apps from this source"
                        )
                    )
                    return
                }
                val ok = launchApkInstaller(apkFile)
                if (ok) {
                    result.success(mapOf("status" to "launched"))
                } else {
                    result.success(
                        mapOf(
                            "status" to "error",
                            "message" to "Failed to launch Android PackageInstaller"
                        )
                    )
                }
            }

            "openInstallPermissionSettings" -> {
                result.success(openUnknownAppSourcesSettings())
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

    private fun tryStartActivity(intent: Intent): Boolean {
        return try {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun speakNow(text: String, desiredLang: String, audioPath: String) {
        if (audioPath.isNotEmpty() && File(audioPath).exists()) {
            try {
                mediaPlayer?.release()
                mediaPlayer = MediaPlayer().apply {
                    setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    setDataSource(audioPath)
                    prepare()
                    start()
                }
                return
            } catch (_: Throwable) {}
        }

        if (text.isBlank()) return
        if (!ttsReady) {
            pendingSpeak = Triple(text, desiredLang, audioPath)
            if (tts == null) {
                tts = TextToSpeech(applicationContext, this)
            }
            return
        }
        val engine = tts ?: return

        engine.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
        )
        val lang = if (Regex("[\\u4e00-\\u9fff]").containsMatchIn(text)) "zh" else desiredLang
        val candidates = if (lang == "zh") {
            listOf(Locale.SIMPLIFIED_CHINESE, Locale.CHINA, Locale.CHINESE, Locale.getDefault(), Locale.US)
        } else {
            listOf(Locale.US, Locale.ENGLISH, Locale.getDefault(), Locale.SIMPLIFIED_CHINESE)
        }
        for (loc in candidates) {
            val status = try {
                engine.setLanguage(loc)
            } catch (_: Throwable) {
                TextToSpeech.LANG_NOT_SUPPORTED
            }
            if (status != TextToSpeech.LANG_MISSING_DATA && status != TextToSpeech.LANG_NOT_SUPPORTED) {
                break
            }
        }
        val params = Bundle().apply {
            putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_ALARM)
            putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1.0f)
        }
        engine.speak(text, TextToSpeech.QUEUE_FLUSH, params, "htw_speak")
    }

    private fun collectTtsDiagnostics(): Map<String, Any?> {
        val engine = tts
        if (engine == null || !ttsReady) {
            return mapOf(
                "available" to false,
                "engineName" to "Initializing / Unavailable",
                "hasChineseVoice" to false,
                "hasEnglishVoice" to false,
                "installedVoiceCount" to 0,
                "details" to "Android TTS engine not ready"
            )
        }
        val defaultEngine = engine.defaultEngine ?: "Android TTS"
        val zhAvail = try {
            val s = engine.isLanguageAvailable(Locale.SIMPLIFIED_CHINESE)
            s >= TextToSpeech.LANG_AVAILABLE
        } catch (_: Throwable) {
            false
        }
        val enAvail = try {
            val s = engine.isLanguageAvailable(Locale.US)
            s >= TextToSpeech.LANG_AVAILABLE
        } catch (_: Throwable) {
            false
        }
        val voiceCount = try {
            engine.voices?.size ?: (engine.availableLanguages?.size ?: 0)
        } catch (_: Throwable) {
            0
        }
        return mapOf(
            "available" to (zhAvail || enAvail || voiceCount > 0),
            "engineName" to defaultEngine,
            "hasChineseVoice" to zhAvail,
            "hasEnglishVoice" to enAvail,
            "installedVoiceCount" to voiceCount,
            "details" to "$defaultEngine (voices: $voiceCount)"
        )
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

    /**
     * Android 14+ lets the user (or the phone maker) turn off full-screen alerts.
     * Without it the call-style alarm only shows as a heads-up notification.
     */
    private fun isFullScreenIntentGranted(): Boolean {
        return if (Build.VERSION.SDK_INT >= 34) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.canUseFullScreenIntent()
        } else {
            true
        }
    }

    private fun isBatteryOptimizationIgnored(): Boolean {
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    private fun canInstallPackages(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    private fun openUnknownAppSourcesSettings(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val specific = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            )
            if (tryStartActivity(specific)) return true
            return tryStartActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES))
        }
        return true
    }

    private fun launchApkInstaller(apkFile: File): Boolean {
        return try {
            val apkUri = UpdateFileProvider.uriForFile(applicationContext, apkFile)
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(apkUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(installIntent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    override fun onInit(status: Int) {
        ttsReady = (status == TextToSpeech.SUCCESS)
        val queued = pendingSpeak
        pendingSpeak = null
        if (ttsReady && queued != null) {
            speakNow(queued.first, queued.second, queued.third)
        }
    }

    override fun onDestroy() {
        NativeEventStore.clearLiveSinkIfMatches(myLiveSink)
        myLiveSink = null
        try {
            mediaPlayer?.release()
            mediaPlayer = null
        } catch (_: Throwable) {}
        tts?.shutdown()
        super.onDestroy()
    }
}
