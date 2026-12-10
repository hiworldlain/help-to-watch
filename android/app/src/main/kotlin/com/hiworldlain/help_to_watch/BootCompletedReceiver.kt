package com.hiworldlain.help_to_watch

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Re-schedules pending exact alarms automatically after device reboot or app update.
 */
class BootCompletedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            val now = System.currentTimeMillis()
            val alarms = NativeEventStore.getAllAlarmRecords(context)
            for (payload in alarms) {
                val triggerAtMs = payload.optLong("triggerAtMs", 0L)
                if (triggerAtMs > now) {
                    NativeEventStore.scheduleAlarmOnSystem(context, payload)
                } else {
                    val id = payload.optString("taskId")
                    if (id.isNotEmpty()) {
                        NativeEventStore.removeAlarmRecord(context, id)
                    }
                }
            }
        }
    }
}
