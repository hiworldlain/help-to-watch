package com.hiworldlain.help_to_watch

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings

/** Permission checks shared by MainActivity and the background engine. */
object AndroidStatus {
    fun isNotificationListenerEnabled(context: Context): Boolean {
        val cn = ComponentName(context, MessageNotificationListener::class.java)
        val flat = Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners") ?: ""
        return flat.contains(cn.flattenToString()) || flat.contains(cn.flattenToShortString())
    }

    fun isPostNotificationsGranted(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    fun isExactAlarmGranted(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.canScheduleExactAlarms()
        } else {
            true
        }
    }

    /**
     * Android 14+ lets the user (or the phone maker) turn off full-screen alerts.
     * Without it the call-style alarm only shows as a heads-up notification.
     */
    fun isFullScreenIntentGranted(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= 34) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.canUseFullScreenIntent()
        } else {
            true
        }
    }

    fun isBatteryOptimizationIgnored(context: Context): Boolean {
        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(context.packageName)
    }

    fun canInstallPackages(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    fun statusMap(context: Context): Map<String, Any?> = mapOf(
        "notificationListenerEnabled" to isNotificationListenerEnabled(context),
        "postNotificationsGranted" to isPostNotificationsGranted(context),
        "exactAlarmGranted" to isExactAlarmGranted(context),
        "fullScreenIntentGranted" to isFullScreenIntentGranted(context),
        "batteryOptimizationIgnored" to isBatteryOptimizationIgnored(context),
        "canInstallPackages" to canInstallPackages(context)
    )
}
