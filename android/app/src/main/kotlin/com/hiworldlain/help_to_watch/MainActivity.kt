package com.hiworldlain.help_to_watch

import android.Manifest
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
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

    /**
     * Use the app-wide engine (see BackgroundEngine), which may already be
     * running because a notification arrived while the app was closed.
     */
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        BackgroundEngine.getOrStart(context)

    /** Keep the engine (and message capture) running after this screen closes. */
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        CallAlarmReceiver.ensureChannels(applicationContext)
        if (tts == null) tts = TextToSpeech(applicationContext, this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BackgroundEngine.METHOD_CHANNEL)
            .setMethodCallHandler { call, result -> handleMethodCall(call, result) }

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
                result.success(AndroidStatus.statusMap(this))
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
                val payload = HeadlessMethodHandler.alarmPayload(call)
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
                // Same path as a real alarm (full-screen notification), so a
                // test call still shows when the screen is locked or the app
                // has gone to the background.
                HeadlessMethodHandler.ringCallNow(applicationContext, call)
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
                HeadlessMethodHandler.requestRebind(applicationContext)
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

    private fun isNotificationListenerEnabled() = AndroidStatus.isNotificationListenerEnabled(this)
    private fun isExactAlarmGranted() = AndroidStatus.isExactAlarmGranted(this)
    private fun isFullScreenIntentGranted() = AndroidStatus.isFullScreenIntentGranted(this)
    private fun canInstallPackages() = AndroidStatus.canInstallPackages(this)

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

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // The engine outlives this screen: hand native calls to the
        // screen-less handler so background capture keeps working.
        BackgroundEngine.useHeadlessHandler(flutterEngine, applicationContext)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        try {
            mediaPlayer?.release()
            mediaPlayer = null
        } catch (_: Throwable) {}
        tts?.shutdown()
        super.onDestroy()
    }
}
