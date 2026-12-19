package com.hiworldlain.help_to_watch

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Re-schedules pending alarms after a device reboot or an app update.
 *
 * After a reboot, an alarm whose time passed while the phone was off is shown as a
 * "Missed reminder" notification and recorded as fired, so the app does not ring it
 * late when it is next opened.
 *
 * After an app update, a past-due record is left as it is: the alarm may only be
 * running late, and the app's scheduler takes over if it never fires.
 */
class BootCompletedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        val isBoot = action == Intent.ACTION_BOOT_COMPLETED
        if (!isBoot && action != Intent.ACTION_MY_PACKAGE_REPLACED) return

        val now = System.currentTimeMillis()
        val alarms = NativeEventStore.getAllAlarmRecords(context)
        for (payload in alarms) {
            val triggerAtMs = payload.optLong("triggerAtMs", 0L)
            if (triggerAtMs > now) {
                NativeEventStore.scheduleAlarmOnSystem(context, payload)
            } else if (isBoot) {
                reportMissed(context, payload, triggerAtMs)
            }
        }
    }

    private fun reportMissed(context: Context, payload: JSONObject, triggerAtMs: Long) {
        val taskId = payload.optString("taskId")
        if (taskId.isEmpty()) return
        val zh = payload.optString("languageCode", "en") == "zh"
        val title = payload.optString("title", "")
        val remark = payload.optString("remark", "")
        val sourceLabel = payload.optString("sourceLabel", "")
        val time = SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.getDefault()).format(Date(triggerAtMs))

        val heading = if (zh) "错过的提醒 · $title" else "Missed reminder · $title"
        val detail = buildString {
            append(if (zh) "提醒时间 $time（手机关机期间）" else "Was due at $time while the phone was off")
            if (sourceLabel.isNotEmpty()) append(" · ").append(sourceLabel)
            if (remark.isNotEmpty()) append("\n").append(remark)
        }

        CallAlarmReceiver.showStandardNotification(context, heading, detail, taskId)
        NativeEventStore.markAlarmFired(context, taskId, triggerAtMs)
    }
}
