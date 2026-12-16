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
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.TypedValue
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject
import java.io.File
import java.util.Locale

/**
 * 100% solid opaque full-screen lock-screen Incoming Call style Reminder Alarm screen.
 * Coordinates Ringtone -> Pause -> Voice Readout (on USAGE_ALARM at full volume) -> Resume Ringtone,
 * supporting both optional Neural TTS WAV audio and auto-locale Android TextToSpeech.
 */
class CallAlarmActivity : Activity(), TextToSpeech.OnInitListener {

    private val handler = Handler(Looper.getMainLooper())

    companion object {
        /** Stop ringing and auto-snooze after this long with no answer. */
        private const val RING_TIMEOUT_MS = 60_000L
        private const val AUTO_SNOOZE_MINUTES = 5
        /** After this many unanswered auto-snoozes, give up and leave a missed notice. */
        private const val MAX_AUTO_SNOOZES = 3
    }

    private val timeoutHandler = Handler(Looper.getMainLooper())
    private val ringTimeout = Runnable { onRingTimeout() }
    private var rawPayload: JSONObject = JSONObject()
    private var autoSnoozeCount: Int = 0

    private var ringtone: Ringtone? = null
    private var vibrator: Vibrator? = null
    private var tts: TextToSpeech? = null
    private var mediaPlayer: MediaPlayer? = null
    private var ttsReady: Boolean = false
    private var isStopped: Boolean = false
    private var isSpeakingNow: Boolean = false
    private var pendingManualSpeak: Boolean = false
    private var voiceStatusView: TextView? = null

    private var taskId: String = ""
    private var titleText: String = "Help to Watch Reminder"
    private var remarkText: String = ""
    private var originalMessageText: String = ""
    private var eventTimeText: String = ""
    private var spokenText: String = ""
    private var spokenLang: String = "en"
    private var neuralAudioPath: String = ""
    private var sourceLabel: String = "Message"
    private var senderText: String = ""
    private var playRingtone: Boolean = true
    private var speakAloud: Boolean = true
    private var vibrateEnabled: Boolean = true
    private var languageCode: String = "en"

    private val triggerSpeechRunnable = Runnable {
        if (!isStopped && speakAloud) {
            speakExtractedContentNow()
        }
    }

    private val resumeRingRunnable = Runnable {
        if (!isStopped && !isSpeakingNow && playRingtone) {
            startRingtoneAudioOnly()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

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
        if (playRingtone) {
            startRingtoneAudioOnly()
        }
        startVibration()

        if (speakAloud) {
            val delayMs = if (playRingtone) 1800L else 350L
            if (neuralAudioPath.isNotEmpty() && File(neuralAudioPath).exists()) {
                handler.postDelayed(triggerSpeechRunnable, delayMs)
            } else {
                tts = TextToSpeech(this, this)
            }
        }
        restartRingTimeout()
    }

    private fun restartRingTimeout() {
        timeoutHandler.removeCallbacks(ringTimeout)
        timeoutHandler.postDelayed(ringTimeout, RING_TIMEOUT_MS)
    }

    private fun onRingTimeout() {
        if (isFinishing) return
        if (autoSnoozeCount < MAX_AUTO_SNOOZES) {
            dispatchAction("snooze", minutes = AUTO_SNOOZE_MINUTES, autoSnooze = true)
        } else {
            stopAllAudio()
            CallAlarmReceiver.showStandardNotification(
                applicationContext,
                if (languageCode == "zh") "未接提醒 · $titleText" else "Missed reminder · $titleText",
                if (remarkText.isNotEmpty()) remarkText else titleText,
                taskId
            )
        }
        finish()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        parsePayload(intent)
        buildUi()
        restartRingTimeout()
    }

    private fun parsePayload(intent: Intent) {
        val raw = intent.getStringExtra("payload") ?: "{}"
        val obj = try {
            JSONObject(raw)
        } catch (_: Throwable) {
            JSONObject()
        }
        rawPayload = obj
        autoSnoozeCount = obj.optInt("autoSnoozeCount", 0)
        taskId = obj.optString("taskId", "")
        titleText = obj.optString("title", "Help to Watch Reminder")
        remarkText = obj.optString("remark", "")
        originalMessageText = obj.optString("originalMessage", "")
        eventTimeText = obj.optString("eventTimeText", "")
        spokenText = obj.optString("spokenText", "")
        spokenLang = obj.optString("spokenLang", "")
        neuralAudioPath = obj.optString("neuralAudioPath", "")
        sourceLabel = obj.optString("sourceLabel", "Message")
        senderText = obj.optString("sender", "")
        playRingtone = obj.optBoolean("playRingtone", true)
        speakAloud = obj.optBoolean("speakAloud", true)
        vibrateEnabled = obj.optBoolean("vibrate", true)
        languageCode = obj.optString("languageCode", "en")
    }

    private fun buildEffectiveSpokenText(): Pair<String, String> {
        val text = if (spokenText.isNotBlank()) {
            spokenText.trim()
        } else {
            val parts = mutableListOf<String>()
            val hasCjk = Regex("[\\u4e00-\\u9fff]").containsMatchIn("$titleText $remarkText $originalMessageText")
            val zh = if (spokenLang.isNotEmpty()) spokenLang == "zh" else (hasCjk || languageCode == "zh")
            if (zh) {
                parts.add("重要日程来电提醒，$titleText")
                if (eventTimeText.isNotEmpty()) parts.add("时间：$eventTimeText")
                if (remarkText.isNotEmpty()) parts.add("备注：$remarkText")
                if (originalMessageText.isNotEmpty() && !remarkText.contains(originalMessageText)) {
                    parts.add("原消息内容：$originalMessageText")
                }
                parts.joinToString("。")
            } else {
                parts.add("Important reminder call: $titleText")
                if (eventTimeText.isNotEmpty()) parts.add("Time: $eventTimeText")
                if (remarkText.isNotEmpty()) parts.add("Remark: $remarkText")
                if (originalMessageText.isNotEmpty() && !remarkText.contains(originalMessageText)) {
                    parts.add("Original message: $originalMessageText")
                }
                parts.joinToString(". ")
            }
        }
        val detectedLang = if (spokenLang.isNotBlank()) {
            spokenLang
        } else if (Regex("[\\u4e00-\\u9fff]").containsMatchIn(text)) {
            "zh"
        } else {
            "en"
        }
        return Pair(text, detectedLang)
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
            setPadding(dp(22), dp(44), dp(22), dp(30))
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
                topMargin = dp(14)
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
                topMargin = dp(18)
                bottomMargin = dp(14)
            }
        }
        val contentBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }

        val titleView = TextView(this).apply {
            text = titleText
            setTextColor(Color.WHITE)
            textSize = 23f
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
                    topMargin = dp(16)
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
                    topMargin = dp(10)
                }
            }
            contentBox.addView(originalCard)
        }

        val speakNowBtn = Button(this).apply {
            text = if (zh) "语音播报提取内容" else "Read Message Aloud"
            isAllCaps = false
            setTextColor(Color.parseColor("#E0E7FF"))
            textSize = 14f
            setPadding(dp(18), dp(10), dp(18), dp(10))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#1E293B"))
                cornerRadius = dp(999).toFloat()
                setStroke(dp(1), Color.parseColor("#4F46E5"))
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(14)
            }
            setOnClickListener {
                speakExtractedContentNow()
            }
        }
        contentBox.addView(speakNowBtn)

        val statusView = TextView(this).apply {
            text = if (speakAloud) {
                if (zh) "准备播报提取的备注与原消息..." else "Preparing voice readout..."
            } else {
                ""
            }
            setTextColor(Color.parseColor("#94A3B8"))
            textSize = 12f
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(8)
            }
        }
        voiceStatusView = statusView
        contentBox.addView(statusView)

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
                bottomMargin = dp(14)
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

    private fun updateVoiceStatus(msg: String, isWarning: Boolean = false) {
        runOnUiThread {
            voiceStatusView?.text = msg
            voiceStatusView?.setTextColor(
                if (isWarning) Color.parseColor("#FBBF24") else Color.parseColor("#94A3B8")
            )
        }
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

    private fun dispatchAction(action: String, minutes: Int? = null, autoSnooze: Boolean = false) {
        timeoutHandler.removeCallbacks(ringTimeout)
        stopAllAudio()
        if (taskId.isNotEmpty()) {
            val map = mutableMapOf<String, Any?>(
                "type" to "alarm_action",
                "action" to action,
                "taskId" to taskId
            )
            if (minutes != null) map["minutes"] = minutes
            if (action == "snooze" && minutes != null && !taskId.startsWith("demo-call-")) {
                // Re-arm the system alarm right here, so the snooze still rings
                // even if the Flutter side isn't running to reschedule it.
                val untilMs = System.currentTimeMillis() + minutes * 60_000L
                map["snoozeUntilMs"] = untilMs
                try {
                    val next = JSONObject(rawPayload.toString())
                    next.put("triggerAtMs", untilMs)
                    next.put("isCallStyle", true)
                    next.put("autoSnoozeCount", if (autoSnooze) autoSnoozeCount + 1 else 0)
                    NativeEventStore.scheduleAlarmOnSystem(applicationContext, next)
                } catch (_: Throwable) {}
            }
            NativeEventStore.dispatchOrBuffer(applicationContext, map)
        }
    }

    private fun startRingtoneAudioOnly() {
        if (isStopped || !playRingtone) return
        try {
            ringtone?.stop()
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
    }

    private fun pauseRingtoneAudioOnly() {
        try {
            ringtone?.stop()
        } catch (_: Throwable) {}
    }

    private fun startVibration() {
        if (!vibrateEnabled) return
        try {
            vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
                vm.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            val pattern = longArrayOf(0, 650, 450, 650, 1000)
            vibrator?.vibrate(VibrationEffect.createWaveform(pattern, 0))
        } catch (_: Throwable) {}
    }

    /**
     * Pauses ringtone cleanly, plays Neural TTS WAV (if available) or Android TextToSpeech on USAGE_ALARM,
     * and resumes ringing after speech finishes (only when playRingtone is enabled).
     */
    private fun speakExtractedContentNow() {
        if (isStopped) return
        val zh = languageCode == "zh"
        handler.removeCallbacks(triggerSpeechRunnable)
        handler.removeCallbacks(resumeRingRunnable)
        pauseRingtoneAudioOnly()
        isSpeakingNow = true

        // 1. Prefer pre-synthesized Neural TTS WAV file if present
        if (neuralAudioPath.isNotEmpty() && File(neuralAudioPath).exists()) {
            try {
                updateVoiceStatus(if (zh) "正在播放神经语音播报..." else "Playing neural voice readout...")
                mediaPlayer?.release()
                mediaPlayer = MediaPlayer().apply {
                    setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    setDataSource(neuralAudioPath)
                    setOnCompletionListener {
                        isSpeakingNow = false
                        updateVoiceStatus(if (zh) "语音播报完成（可点击重播）" else "Voice readout complete (tap to replay)")
                        if (!isStopped && playRingtone) {
                            handler.postDelayed(resumeRingRunnable, 1200L)
                        }
                    }
                    setOnErrorListener { _, _, _ ->
                        isSpeakingNow = false
                        speakViaAndroidTts()
                        true
                    }
                    prepare()
                    start()
                }
                return
            } catch (_: Throwable) {
                isSpeakingNow = false
            }
        }

        // 2. Fallback to Android TextToSpeech on USAGE_ALARM
        speakViaAndroidTts()
    }

    private fun speakViaAndroidTts() {
        if (isStopped) return
        val zh = languageCode == "zh"
        if (!ttsReady) {
            pendingManualSpeak = true
            updateVoiceStatus(if (zh) "正在初始化本机语音引擎..." else "Initializing device TTS engine...")
            if (tts == null) {
                tts = TextToSpeech(this, this)
            }
            return
        }
        val engine = tts ?: return
        val (textToRead, lang) = buildEffectiveSpokenText()
        if (textToRead.isBlank()) {
            isSpeakingNow = false
            if (playRingtone) handler.postDelayed(resumeRingRunnable, 800L)
            return
        }

        engine.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
        )
        val matched = selectBestTtsLanguage(engine, lang)
        if (!matched && lang == "zh") {
            isSpeakingNow = false
            updateVoiceStatus(
                if (zh) {
                    "本机缺少中文语音包！请在设置中点击「系统语音包设置」下载，或开启神经语音 API"
                } else {
                    "Chinese voice pack missing on device. Install in Settings -> System Voice Pack or enable Neural TTS."
                },
                isWarning = true
            )
            if (playRingtone) handler.postDelayed(resumeRingRunnable, 900L)
            return
        }

        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {
                updateVoiceStatus(if (zh) "正在语音播报提取的备注与消息..." else "Reading extracted remark & message aloud...")
            }

            override fun onDone(utteranceId: String?) {
                isSpeakingNow = false
                updateVoiceStatus(if (zh) "语音播报完成（可点击重播）" else "Voice readout complete (tap to replay)")
                if (!isStopped && playRingtone) {
                    handler.postDelayed(resumeRingRunnable, 1200L)
                }
            }

            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                isSpeakingNow = false
                updateVoiceStatus(
                    if (zh) "语音播报出错，请检查系统语音包设置或切换神经语音 API" else "TTS error. Check system voice pack or Neural TTS.",
                    isWarning = true
                )
                if (!isStopped && playRingtone) {
                    handler.postDelayed(resumeRingRunnable, 1000L)
                }
            }

            override fun onError(utteranceId: String?, errorCode: Int) {
                isSpeakingNow = false
                updateVoiceStatus(
                    if (zh) "语音播报出错 ($errorCode)，请检查系统语音包或开启神经语音 API" else "TTS error ($errorCode). Check voice pack or Neural TTS.",
                    isWarning = true
                )
                if (!isStopped && playRingtone) {
                    handler.postDelayed(resumeRingRunnable, 1000L)
                }
            }
        })

        val params = Bundle().apply {
            putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_ALARM)
            putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1.0f)
        }
        isSpeakingNow = true
        val res = engine.speak(textToRead, TextToSpeech.QUEUE_FLUSH, params, "htw_call_tts")
        if (res != TextToSpeech.SUCCESS) {
            isSpeakingNow = false
            updateVoiceStatus(
                if (zh) "本机语音引擎未就绪，请检查系统语音包或开启神经语音" else "Device TTS engine unavailable. Check voice settings.",
                isWarning = true
            )
            if (playRingtone) handler.postDelayed(resumeRingRunnable, 1000L)
        }
    }

    /**
     * Selects the closest available locale for [desiredLang].
     * Returns true if a voice matching [desiredLang] (zh or en) was found and activated.
     */
    private fun selectBestTtsLanguage(engine: TextToSpeech, desiredLang: String): Boolean {
        val primaryCandidates = if (desiredLang == "zh") {
            listOf(Locale.SIMPLIFIED_CHINESE, Locale.CHINA, Locale.CHINESE, Locale.TAIWAN)
        } else {
            listOf(Locale.US, Locale.ENGLISH, Locale.UK)
        }
        for (loc in primaryCandidates) {
            val status = try {
                engine.setLanguage(loc)
            } catch (_: Throwable) {
                TextToSpeech.LANG_NOT_SUPPORTED
            }
            if (status != TextToSpeech.LANG_MISSING_DATA && status != TextToSpeech.LANG_NOT_SUPPORTED) {
                return true
            }
        }
        try {
            val available = engine.availableLanguages
            val match = available?.firstOrNull { it.language.equals(desiredLang, ignoreCase = true) }
            if (match != null) {
                val status = engine.setLanguage(match)
                if (status != TextToSpeech.LANG_MISSING_DATA && status != TextToSpeech.LANG_NOT_SUPPORTED) {
                    return true
                }
            }
        } catch (_: Throwable) {}

        // Fallback to device default only if it doesn't fail
        try {
            val status = engine.setLanguage(Locale.getDefault())
            if (status != TextToSpeech.LANG_MISSING_DATA && status != TextToSpeech.LANG_NOT_SUPPORTED) {
                return Locale.getDefault().language.equals(desiredLang, ignoreCase = true)
            }
        } catch (_: Throwable) {}
        return false
    }

    private fun stopAllAudio() {
        isStopped = true
        isSpeakingNow = false
        pendingManualSpeak = false
        handler.removeCallbacks(triggerSpeechRunnable)
        handler.removeCallbacks(resumeRingRunnable)
        try {
            ringtone?.stop()
        } catch (_: Throwable) {}
        try {
            vibrator?.cancel()
        } catch (_: Throwable) {}
        try {
            mediaPlayer?.stop()
            mediaPlayer?.release()
            mediaPlayer = null
        } catch (_: Throwable) {}
        try {
            tts?.stop()
            tts?.shutdown()
            tts = null
        } catch (_: Throwable) {}
        try {
            if (taskId.isNotEmpty()) {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(taskId.hashCode())
            }
        } catch (_: Throwable) {}
    }

    override fun onInit(status: Int) {
        ttsReady = (status == TextToSpeech.SUCCESS)
        if (ttsReady && !isStopped) {
            if (pendingManualSpeak) {
                pendingManualSpeak = false
                speakViaAndroidTts()
            } else if (speakAloud) {
                val delayMs = if (playRingtone) 1600L else 250L
                handler.postDelayed(triggerSpeechRunnable, delayMs)
            }
        } else if (!isStopped) {
            val zh = languageCode == "zh"
            isSpeakingNow = false
            pendingManualSpeak = false
            updateVoiceStatus(
                if (zh) "系统语音引擎初始化失败，请在设置中检查语音包或配置神经语音 API" else "Device TTS failed to initialize. Check system voice settings or Neural TTS.",
                isWarning = true
            )
            if (playRingtone) handler.postDelayed(resumeRingRunnable, 400L)
        }
    }

    override fun onDestroy() {
        timeoutHandler.removeCallbacks(ringTimeout)
        stopAllAudio()
        super.onDestroy()
    }
}
