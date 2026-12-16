package com.hiworldlain.help_to_watch

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import org.json.JSONObject

/**
 * Receives exact alarms from AlarmManager and triggers either:
 * - A full-screen Incoming-Call-Style Alarm (CallAlarmActivity via fullScreenIntent), or
 * - A high-priority standard notification.
 */
class CallAlarmReceiver : BroadcastReceiver() {

    companion object {
        const val CALL_CHANNEL_ID = "htw_call_alarm_channel"
        const val CALL_SILENT_CHANNEL_ID = "htw_call_alarm_silent_channel"
        const val NOTICE_CHANNEL_ID = "htw_notice_channel"

        fun ensureChannels(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            val callChannel = NotificationChannel(
                CALL_CHANNEL_ID,
                "Help to Watch Call Alarms",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Full-screen ringing call-style reminders for critical messages"
                enableVibration(true)
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                setBypassDnd(true)
                val ringtoneUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                setSound(ringtoneUri, attrs)
            }
            nm.createNotificationChannel(callChannel)

            val silentCallChannel = NotificationChannel(
                CALL_SILENT_CHANNEL_ID,
                "Help to Watch Silent/Vibrate Alarms",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Full-screen vibrate-only or silent call reminders without ringtone"
                enableVibration(false)
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                setBypassDnd(true)
                setSound(null, null)
            }
            nm.createNotificationChannel(silentCallChannel)

            val noticeChannel = NotificationChannel(
                NOTICE_CHANNEL_ID,
                "Help to Watch Notices",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Standard reminders extracted from monitored messages"
                enableVibration(true)
            }
            nm.createNotificationChannel(noticeChannel)
        }

        fun showStandardNotification(
            context: Context,
            title: String,
            body: String,
            taskId: String
        ) {
            ensureChannels(context)
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("open_task_id", taskId)
            }
            val openPi = PendingIntent.getActivity(
                context,
                taskId.hashCode(),
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                android.app.Notification.Builder(context, NOTICE_CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                android.app.Notification.Builder(context)
            }
            val notif = builder
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(android.app.Notification.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setContentIntent(openPi)
                .build()
            nm.notify(taskId.hashCode(), notif)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val raw = intent.getStringExtra("payload") ?: return
        val payload = try {
            JSONObject(raw)
        } catch (_: Throwable) {
            return
        }

        val taskId = payload.optString("taskId", "alarm")
        val title = payload.optString("title", "Help to Watch Reminder")
        val remark = payload.optString("remark", "")
        val sourceLabel = payload.optString("sourceLabel", "Message")
        val isCallStyle = payload.optBoolean("isCallStyle", true)
        val playRingtone = payload.optBoolean("playRingtone", true)

        NativeEventStore.removeAlarmRecord(context, taskId)
        ensureChannels(context)
        // Tell the Flutter side this reminder already rang, so its in-app
        // fallback scheduler doesn't ring it a second time.
        NativeEventStore.dispatchOrBuffer(
            context,
            mapOf("type" to "alarm_fired", "taskId" to taskId)
        )

        if (!isCallStyle) {
            showStandardNotification(
                context,
                "$sourceLabel · $title",
                if (remark.isNotEmpty()) remark else title,
                taskId
            )
            return
        }

        val callIntent = Intent(context, CallAlarmActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("payload", raw)
        }

        val fullScreenPi = PendingIntent.getActivity(
            context,
            taskId.hashCode(),
            callIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = if (playRingtone) CALL_CHANNEL_ID else CALL_SILENT_CHANNEL_ID
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            android.app.Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            android.app.Notification.Builder(context)
        }
        val notif = builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("$sourceLabel · $title")
            .setContentText(if (remark.isNotEmpty()) remark else title)
            .setCategory(android.app.Notification.CATEGORY_CALL)
            .setOngoing(true)
            .setAutoCancel(true)
            .setFullScreenIntent(fullScreenPi, true)
            .setContentIntent(fullScreenPi)
            .build()

        nm.notify(taskId.hashCode(), notif)

        try {
            context.startActivity(callIntent)
        } catch (_: Throwable) {
            // Android 10+ background restrictions rely on fullScreenIntent above
        }
    }
}
