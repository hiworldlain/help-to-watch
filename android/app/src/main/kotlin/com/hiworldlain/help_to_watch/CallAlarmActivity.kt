package com.hiworldlain.help_to_watch

import android.app.Activity
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.speech.tts.TextToSpeech
import android.util.TypedValue
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject
import java.util.Locale

/**
 * 100% solid opaque full-screen lock-screen Incoming Call style Reminder Alarm screen.
 * Displays the exact extracted source, sender, event time, task title, remark, and original message,
 * while playing system ringtone audio, vibrating, and reading the extracted content aloud via TTS.
 */
class CallAlarmActivity : Activity(), TextToSpeech.OnInitListener {

    private var ringtone: Ringtone? = null
    private var vibrator: Vibrator? = null
    private var tts: TextToSpeech? = null

    private var taskId: String = ""
    private var titleText: String = "Help to Watch Reminder"
    private var remarkText: String = ""
    private var originalMessageText: String = ""
    private var eventTimeText: String = ""
    private var sourceLabel: String = "Message"
    private var senderText: String = ""
    private var speakAloud: Boolean = true
    private var vibrateEnabled: Boolean = true
    private var languageCode: String = "en"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Wake and display completely opaque above lock screen
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
            km.requestDismissKeyguard(this, null)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        @Suppress("DEPRECATION")
        run {
            window.statusBarColor = Color.parseColor("#070B16")
            window.navigationBarColor = Color.parseColor("#070B16")
        }

        parsePayload(intent)
        buildUi()
        startRinging()
        if (speakAloud) {
            tts = TextToSpeech(this, this)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        parsePayload(intent)
        buildUi()
    }

    private fun parsePayload(intent: Intent) {
        val raw = intent.getStringExtra("payload") ?: "{}"
        val obj = try {
            JSONObject(raw)
        } catch (_: Throwable) {
            JSONObject()
        }
        taskId = obj.optString("taskId", "")
        titleText = obj.optString("title", "Help to Watch Reminder")
        remarkText = obj.optString("remark", "")
        originalMessageText = obj.optString("originalMessage", "")
        eventTimeText = obj.optString("eventTimeText", "")
        sourceLabel = obj.optString("sourceLabel", "Message")
        senderText = obj.optString("sender", "")
        speakAloud = obj.optBoolean("speakAloud", true)
        vibrateEnabled = obj.optBoolean("vibrate", true)
        languageCode = obj.optString("languageCode", "en")
    }

    private fun dp(v: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        v.toFloat(),
        resources.displayMetrics
    ).toInt()

    private fun buildUi() {
        val zh = languageCode == "zh"

        val root = LinearLayout(this).apply {
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(22), dp(48), dp(22), dp(34))
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(
                    Color.parseColor("#070B16"),
                    Color.parseColor("#111A33"),
                    Color.parseColor("#070B16")
                )
            )
        }

        val headerView = TextView(this).apply {
            text = if (zh) "帮我看 · 重要日程来电提醒" else "HELP TO WATCH · REMINDER CALL"
            setTextColor(Color.parseColor("#34D399"))
            textSize = 13f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }
        root.addView(headerView)

        val badgeView = TextView(this).apply {
            text = if (senderText.isNotEmpty()) "$sourceLabel  ·  $senderText" else sourceLabel
            setTextColor(Color.parseColor("#E0E7FF"))
            textSize = 15f
            gravity = Gravity.CENTER
            setPadding(dp(16), dp(8), dp(16), dp(8))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#1E293B"))
                cornerRadius = dp(999).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(16)
            }
        }
        root.addView(badgeView)

        if (eventTimeText.isNotEmpty()) {
            val timeChip = TextView(this).apply {
                text = (if (zh) "事件时间: " else "Event Time: ") + eventTimeText
                setTextColor(Color.parseColor("#FBBF24"))
                textSize = 13f
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                setPadding(dp(14), dp(6), dp(14), dp(6))
                background = GradientDrawable().apply {
                    setColor(Color.parseColor("#1E293B"))
                    cornerRadius = dp(999).toFloat()
                }
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    topMargin = dp(10)
                }
            }
            root.addView(timeChip)
        }

        val contentScroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            ).apply {
                topMargin = dp(20)
                bottomMargin = dp(18)
            }
        }
        val contentBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }

        val titleView = TextView(this).apply {
            text = titleText
            setTextColor(Color.WHITE)
            textSize = 24f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }
        contentBox.addView(titleView)

        if (remarkText.isNotEmpty()) {
            val remarkCard = TextView(this).apply {
                text = (if (zh) "我的备注：\n" else "Remark:\n") + remarkText
                setTextColor(Color.parseColor("#F8FAFC"))
                textSize = 15f
                setPadding(dp(16), dp(14), dp(16), dp(14))
                background = GradientDrawable().apply {
                    setColor(Color.parseColor("#131D35"))
                    cornerRadius = dp(14).toFloat()
                    setStroke(dp(1), Color.parseColor("#334155"))
                }
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    topMargin = dp(18)
                }
            }
            contentBox.addView(remarkCard)
        }

        if (originalMessageText.isNotEmpty() && originalMessageText.trim() != remarkText.trim()) {
            val originalCard = TextView(this).apply {
                text = (if (zh) "提取的原始消息：\n" else "Original Extracted Message:\n") + originalMessageText
                setTextColor(Color.parseColor("#CBD5E1"))
                textSize = 14f
                setPadding(dp(16), dp(14), dp(16), dp(14))
                background = GradientDrawable().apply {
                    setColor(Color.parseColor("#0F172A"))
                    cornerRadius = dp(14).toFloat()
                    setStroke(dp(1), Color.parseColor("#1E293B"))
                }
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    topMargin = dp(12)
                }
            }
            contentBox.addView(originalCard)
        }

        contentScroll.addView(contentBox)
        root.addView(contentScroll)

        // Secondary action row: Snooze 5m + Open Remark
        val secondaryRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                bottomMargin = dp(16)
            }
        }

        val snoozeBtn = makePillButton(
            text = if (zh) "推迟 5 分钟" else "Snooze 5 min",
            bgColor = Color.parseColor("#D97706")
        ) {
            dispatchAction("snooze", minutes = 5)
            finish()
        }
        val remarkBtn = makePillButton(
            text = if (zh) "打开并写备注" else "Open & Remark",
            bgColor = Color.parseColor("#2563EB")
        ) {
            dispatchAction("open_remark")
            val mainIntent = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("open_task_id", taskId)
            }
            startActivity(mainIntent)
            finish()
        }
        secondaryRow.addView(snoozeBtn)
        secondaryRow.addView(remarkBtn)
        root.addView(secondaryRow)

        // Primary call row: Dismiss (Red) & Accept/Done (Green)
        val primaryRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        val dismissBtn = makePillButton(
            text = if (zh) "挂断关闭" else "Dismiss",
            bgColor = Color.parseColor("#EF4444")
        ) {
            dispatchAction("dismiss")
            finish()
        }
        val acceptBtn = makePillButton(
            text = if (zh) "接听并完成" else "Accept & Done",
            bgColor = Color.parseColor("#10B981")
        ) {
            dispatchAction("done")
            finish()
        }
        primaryRow.addView(dismissBtn)
        primaryRow.addView(acceptBtn)
        root.addView(primaryRow)

        setContentView(root)
    }

    private fun makePillButton(text: String, bgColor: Int, onClick: () -> Unit): Button {
        return Button(this).apply {
            this.text = text
            isAllCaps = false
            setTextColor(Color.WHITE)
            textSize = 15f
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(16), dp(14), dp(16), dp(14))
            background = GradientDrawable().apply {
                setColor(bgColor)
                cornerRadius = dp(999).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = dp(6)
                marginEnd = dp(6)
            }
            setOnClickListener { onClick() }
        }
    }

    private fun dispatchAction(action: String, minutes: Int? = null) {
        stopRinging()
        if (taskId.isNotEmpty()) {
            val map = mutableMapOf<String, Any?>(
                "type" to "alarm_action",
                "action" to action,
                "taskId" to taskId
            )
            if (minutes != null) map["minutes"] = minutes
            NativeEventStore.dispatchOrBuffer(applicationContext, map)
        }
    }

    private fun startRinging() {
        try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ringtone = RingtoneManager.getRingtone(applicationContext, uri)?.apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    isLooping = true
                }
                audioAttributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                play()
            }
        } catch (_: Throwable) {}

        if (vibrateEnabled) {
            try {
                vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
                    vm.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
                }
                val pattern = longArrayOf(0, 700, 400, 700, 900)
                vibrator?.vibrate(VibrationEffect.createWaveform(pattern, 0))
            } catch (_: Throwable) {}
        }
    }

    private fun stopRinging() {
        try {
            ringtone?.stop()
        } catch (_: Throwable) {}
        try {
            vibrator?.cancel()
        } catch (_: Throwable) {}
        try {
            tts?.stop()
            tts?.shutdown()
        } catch (_: Throwable) {}
        try {
            if (taskId.isNotEmpty()) {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(taskId.hashCode())
            }
        } catch (_: Throwable) {}
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS && speakAloud) {
            val locale = if (languageCode == "zh") Locale.SIMPLIFIED_CHINESE else Locale.US
            tts?.language = locale
            val details = if (remarkText.isNotEmpty()) remarkText else originalMessageText
            val spoken = if (languageCode == "zh") {
                "重要日程来电提醒，$titleText。$details"
            } else {
                "Important reminder call: $titleText. $details"
            }
            tts?.speak(spoken, TextToSpeech.QUEUE_FLUSH, null, "htw_call_tts")
        }
    }

    override fun onDestroy() {
        stopRinging()
        super.onDestroy()
    }
}
