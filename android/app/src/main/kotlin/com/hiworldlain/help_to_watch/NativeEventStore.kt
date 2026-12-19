package com.hiworldlain.help_to_watch

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Thread-safe persistent queue for Android background notifications, alarm actions,
 * watched package filters, and scheduled alarms (for reboot survival).
 */
object NativeEventStore {
    private const val PREFS_NAME = "help_to_watch_native_store"
    private const val KEY_EVENTS = "pending_events"
    private const val KEY_WATCHED_PACKAGES = "watched_packages"
    private const val KEY_ALARMS = "scheduled_alarms"
    private const val KEY_FIRED = "fired_alarms"
    private const val FIRED_RETENTION_MS = 7L * 24 * 60 * 60 * 1000
    private const val MAX_BUFFERED_EVENTS = 150

    @Volatile
    var liveSink: ((Map<String, Any?>) -> Unit)? = null

    @Volatile
    var isActivityResumed: Boolean = false

    @Synchronized
    fun clearLiveSinkIfMatches(target: ((Map<String, Any?>) -> Unit)?) {
        if (target != null && liveSink === target) {
            liveSink = null
        }
    }

    val defaultWatchedPackages: Set<String> = setOf(
        "com.tencent.mm",
        "com.tencent.wework",
        "com.tencent.mobileqq",
        "com.tencent.tim",
        "com.tencent.qqlite",
        "com.whatsapp",
        "com.whatsapp.w4b",
        "com.instagram.android",
        "com.facebook.katana",
        "com.facebook.orca",
        "com.facebook.mlite",
        "com.facebook.lite",
        "com.google.android.gm",
        "com.microsoft.office.outlook",
        "com.tencent.androidqqmail",
        "com.netease.mail",
        "com.netease.mobimail",
        "com.android.email",
        "com.huawei.email",
        "com.samsung.android.email.provider"
    )

    @Synchronized
    fun setWatchedPackages(context: Context, packages: Set<String>) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putStringSet(KEY_WATCHED_PACKAGES, packages).apply()
    }

    @Synchronized
    fun getWatchedPackages(context: Context): Set<String> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getStringSet(KEY_WATCHED_PACKAGES, defaultWatchedPackages)
            ?: defaultWatchedPackages
    }

    @Synchronized
    fun dispatchOrBuffer(context: Context, event: Map<String, Any?>) {
        val sink = liveSink
        if (sink != null && isActivityResumed) {
            try {
                sink.invoke(event)
                return
            } catch (_: Throwable) {
                // Fall through to persistent buffer if engine is detaching
            }
        }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_EVENTS, "[]") ?: "[]"
        val arr = try {
            JSONArray(raw)
        } catch (_: Throwable) {
            JSONArray()
        }
        val obj = JSONObject()
        for ((k, v) in event) {
            obj.put(k, v)
        }
        arr.put(obj)
        val trimmed = JSONArray()
        val start = if (arr.length() > MAX_BUFFERED_EVENTS) arr.length() - MAX_BUFFERED_EVENTS else 0
        for (i in start until arr.length()) {
            trimmed.put(arr.get(i))
        }
        prefs.edit().putString(KEY_EVENTS, trimmed.toString()).apply()
    }

    @Synchronized
    fun drainBufferedEvents(context: Context): List<Map<String, Any?>> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_EVENTS, "[]") ?: "[]"
        prefs.edit().putString(KEY_EVENTS, "[]").apply()
        val arr = try {
            JSONArray(raw)
        } catch (_: Throwable) {
            return emptyList()
        }
        val result = mutableListOf<Map<String, Any?>>()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val map = mutableMapOf<String, Any?>()
            val keys = obj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                map[k] = obj.opt(k)
            }
            result.add(map)
        }
        return result
    }

    private fun readJson(prefs: android.content.SharedPreferences, key: String): JSONObject =
        try {
            JSONObject(prefs.getString(key, "{}") ?: "{}")
        } catch (_: Throwable) {
            JSONObject()
        }

    /** Stores a pending alarm and forgets any earlier "fired" record for the same task. */
    @Synchronized
    fun saveAlarmRecord(context: Context, payload: JSONObject) {
        val taskId = payload.optString("taskId")
        if (taskId.isEmpty()) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val alarms = readJson(prefs, KEY_ALARMS)
        val fired = readJson(prefs, KEY_FIRED)
        alarms.put(taskId, payload)
        fired.remove(taskId)
        prefs.edit()
            .putString(KEY_ALARMS, alarms.toString())
            .putString(KEY_FIRED, fired.toString())
            .apply()
    }

    /**
     * Forgets a task's pending alarm. A "fired" record is kept on purpose: it is only
     * replaced when a new alarm is set ([saveAlarmRecord]), so cancelling after an edit
     * can never make an alarm that already rang look new again.
     */
    @Synchronized
    fun removeAlarmRecord(context: Context, taskId: String) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val alarms = readJson(prefs, KEY_ALARMS)
        alarms.remove(taskId)
        prefs.edit().putString(KEY_ALARMS, alarms.toString()).apply()
    }

    /**
     * Moves a task's alarm from pending to fired in one write, so Dart never sees it
     * as neither. Dart reads this through [getAlarmState] and does not ring it again.
     * Fired records older than 7 days are pruned.
     */
    @Synchronized
    fun markAlarmFired(context: Context, taskId: String, triggerAtMs: Long) {
        if (taskId.isEmpty()) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val alarms = readJson(prefs, KEY_ALARMS)
        val fired = readJson(prefs, KEY_FIRED)
        val now = System.currentTimeMillis()

        alarms.remove(taskId)
        fired.put(taskId, JSONObject().apply {
            put("triggerAtMs", triggerAtMs)
            put("firedAtMs", now)
        })

        val stale = mutableListOf<String>()
        val keys = fired.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            val firedAt = fired.optJSONObject(k)?.optLong("firedAtMs", 0L) ?: 0L
            if (now - firedAt > FIRED_RETENTION_MS) stale.add(k)
        }
        stale.forEach { fired.remove(it) }

        prefs.edit()
            .putString(KEY_ALARMS, alarms.toString())
            .putString(KEY_FIRED, fired.toString())
            .apply()
    }

    /** True when Android lets this app set exact alarms (always true before Android 12). */
    fun canScheduleExact(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        return alarmManager.canScheduleExactAlarms()
    }

    /**
     * What native knows about a task's alarm, for Dart's scheduler:
     * state = "pending" | "fired" | "none", the trigger time of that record,
     * and whether exact alarms are allowed.
     */
    @Synchronized
    fun getAlarmState(context: Context, taskId: String): Map<String, Any?> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val pending = readJson(prefs, KEY_ALARMS).optJSONObject(taskId)
        val fired = readJson(prefs, KEY_FIRED).optJSONObject(taskId)
        val (state, triggerAtMs) = when {
            pending != null -> "pending" to pending.optLong("triggerAtMs", 0L)
            fired != null -> "fired" to fired.optLong("triggerAtMs", 0L)
            else -> "none" to null
        }
        return mapOf(
            "state" to state,
            "triggerAtMs" to triggerAtMs,
            "exactAllowed" to canScheduleExact(context)
        )
    }

    @Synchronized
    fun getAllAlarmRecords(context: Context): List<JSONObject> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val root = try {
            JSONObject(prefs.getString(KEY_ALARMS, "{}") ?: "{}")
        } catch (_: Throwable) {
            return emptyList()
        }
        val list = mutableListOf<JSONObject>()
        val keys = root.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            root.optJSONObject(k)?.let { list.add(it) }
        }
        return list
    }

    fun scheduleAlarmOnSystem(context: Context, payload: JSONObject) {
        val taskId = payload.optString("taskId")
        val triggerAtMs = payload.optLong("triggerAtMs", 0L)
        if (taskId.isEmpty() || triggerAtMs <= System.currentTimeMillis()) return

        saveAlarmRecord(context, payload)

        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, CallAlarmReceiver::class.java).apply {
            action = "com.hiworldlain.help_to_watch.TRIGGER_ALARM"
            putExtra("payload", payload.toString())
        }
        val reqCode = taskId.hashCode()
        val pi = PendingIntent.getBroadcast(
            context,
            reqCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val showIntent = Intent(context, MainActivity::class.java)
        val showPi = PendingIntent.getActivity(
            context,
            reqCode + 1,
            showIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !alarmManager.canScheduleExactAlarms()) {
                alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else {
                val clockInfo = AlarmManager.AlarmClockInfo(triggerAtMs, showPi)
                alarmManager.setAlarmClock(clockInfo, pi)
            }
        } catch (_: SecurityException) {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
        }
    }

    fun cancelAlarmOnSystem(context: Context, taskId: String) {
        removeAlarmRecord(context, taskId)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, CallAlarmReceiver::class.java).apply {
            action = "com.hiworldlain.help_to_watch.TRIGGER_ALARM"
        }
        val pi = PendingIntent.getBroadcast(
            context,
            taskId.hashCode(),
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (pi != null) {
            alarmManager.cancel(pi)
            pi.cancel()
        }
    }
}
