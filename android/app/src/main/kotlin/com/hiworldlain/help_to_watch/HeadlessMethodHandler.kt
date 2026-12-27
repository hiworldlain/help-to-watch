package com.hiworldlain.help_to_watch

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * The native calls the Dart side needs while the app runs in the background
 * with no screen: reading buffered events, scheduling alarms and showing
 * notices. Calls that need a screen (opening settings, installing updates)
 * report notImplemented, which the Dart bridge already treats as "not now".
 */
class HeadlessMethodHandler(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        fun alarmPayload(call: MethodCall): JSONObject = JSONObject().apply {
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

        fun callPayload(call: MethodCall): JSONObject = JSONObject().apply {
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

        /**
         * Rings a call alarm now through CallAlarmReceiver, which posts a
         * full-screen notification. That works with the screen locked or the
         * app in the background, where starting the call screen directly is
         * blocked on Android 10+.
         */
        fun ringCallNow(context: Context, call: MethodCall) {
            val payload = callPayload(call).apply { put("isCallStyle", true) }
            val intent = Intent(context, CallAlarmReceiver::class.java).apply {
                action = "com.hiworldlain.help_to_watch.TRIGGER_ALARM"
                putExtra("payload", payload.toString())
            }
            context.sendBroadcast(intent)
        }

        fun requestRebind(context: Context) {
            try {
                if (AndroidStatus.isNotificationListenerEnabled(context)) {
                    val cn = ComponentName(context, MessageNotificationListener::class.java)
                    android.service.notification.NotificationListenerService.requestRebind(cn)
                }
            } catch (_: Throwable) {}
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStatus" -> result.success(AndroidStatus.statusMap(context))
            "getTtsDiagnostics" -> result.success(
                mapOf(
                    "available" to false,
                    "engineName" to "Initializing / Unavailable",
                    "hasChineseVoice" to false,
                    "hasEnglishVoice" to false,
                    "installedVoiceCount" to 0,
                    "details" to "Android TTS engine not ready"
                )
            )
            "drainPendingEvents" ->
                result.success(NativeEventStore.drainBufferedEvents(context))
            "setWatchedPackages" -> {
                val list = call.argument<List<String>>("packages") ?: emptyList()
                NativeEventStore.setWatchedPackages(context, list.toSet())
                result.success(true)
            }
            "scheduleAlarm" -> {
                NativeEventStore.scheduleAlarmOnSystem(context, alarmPayload(call))
                result.success(true)
            }
            "cancelAlarm" -> {
                val taskId = call.argument<String>("taskId") ?: ""
                if (taskId.isNotEmpty()) NativeEventStore.cancelAlarmOnSystem(context, taskId)
                result.success(true)
            }
            "triggerCallNow" -> {
                ringCallNow(context, call)
                result.success(true)
            }
            "showNotice" -> {
                CallAlarmReceiver.showStandardNotification(
                    context,
                    call.argument<String>("title") ?: "Help to Watch",
                    call.argument<String>("body") ?: "",
                    call.argument<String>("taskId") ?: "notice"
                )
                result.success(true)
            }
            "stopCallAlert", "speakText" -> result.success(true)
            "clearNotificationDedupe" -> {
                MessageNotificationListener.clearDedupeCache()
                result.success(true)
            }
            "requestRebindNotificationListener" -> {
                requestRebind(context)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }
}
