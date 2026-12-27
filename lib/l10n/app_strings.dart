/// Complete bilingual localization strings (English & Simplified Chinese).
class S {
  final bool zh;
  const S(this.zh);

  String get appName => zh ? '帮我看 Help to Watch' : 'Help to Watch';
  String get appTagline => zh
      ? '智能消息雷达 · 时间提取 · 来电级提醒与备忘'
      : 'Smart Message Radar · Time Extractor · Call-Style Reminders & Remarks';

  // Navigation
  String get navReminders => zh ? '提醒日程' : 'Reminders';
  String get navRadar => zh ? '消息雷达' : 'Radar';
  String get navRemarks => zh ? '备忘录' : 'Remarks';
  String get navSources => zh ? '监控源' : 'Sources';
  String get navSettings => zh ? '设置' : 'Settings';

  // Common actions
  String get add => zh ? '新建' : 'Add';
  String get save => zh ? '保存' : 'Save';
  String get cancel => zh ? '取消' : 'Cancel';
  String get delete => zh ? '删除' : 'Delete';
  String get edit => zh ? '编辑' : 'Edit';
  String get close => zh ? '关闭' : 'Close';
  String get test => zh ? '测试' : 'Test';
  String get refresh => zh ? '刷新' : 'Refresh';
  String get syncNow => zh ? '立即同步' : 'Sync Now';
  String get all => zh ? '全部' : 'All';
  String get usefulOnly => zh ? '仅重要' : 'Useful Only';
  String get search => zh ? '搜索消息、任务或备注...' : 'Search tasks, messages, or remarks...';
  String get enabled => zh ? '已开启' : 'Enabled';
  String get disabled => zh ? '未开启' : 'Disabled';
  String get active => zh ? '运行中' : 'Active';
  String get ready => zh ? '就绪' : 'Ready';
  String get pending => zh ? '待处理' : 'Pending';
  String get done => zh ? '已完成' : 'Done';
  String get snoozed => zh ? '已推迟' : 'Snoozed';
  String get dismissed => zh ? '已忽略' : 'Dismissed';
  String get confirm => zh ? '确认' : 'Confirm';
  String get copy => zh ? '复制' : 'Copy';
  String get copied => zh ? '已复制' : 'Copied';

  // Alert modes
  String get alertCall => zh ? '来电响铃提醒' : 'Call-Style Alarm';
  String get alertNotice => zh ? '通知提醒' : 'Notice Alert';
  String get alertSilent => zh ? '仅备忘记录' : 'Remark Only';

  // Reminders screen
  String get newReminder => zh ? '新建提醒与备注' : 'New Reminder & Remark';
  String get upcomingTitle => zh ? '待办与即将响铃' : 'Upcoming & Due Alarms';
  String get completedTitle => zh ? '已完成 / 历史记录' : 'Completed & History';
  String get noRemindersTitle => zh ? '暂无待处理的提醒' : 'No active reminders yet';
  String get noRemindersSubtitle => zh
      ? '在“监控源”开启微信/QQ/WhatsApp/IG/FB/邮箱监控，或点击下方“测试分析消息”体验自动识别。'
      : 'Enable watchers in Sources or tap "Analyze / Simulate" to auto-extract tasks and call alarms from messages.';
  String get testCallNow => zh ? '测试提醒' : 'Test reminder';
  String get testReminderHint => zh
      ? '5 秒后响一个示例来电（含语音播报），不会改动你的真实提醒。可以先锁屏试试。'
      : 'Rings a sample call in 5 seconds (with voice readout). Your real reminders are not touched. Lock the screen to try it.';
  String get testReminderScheduled =>
      zh ? '示例来电将在 5 秒后响起' : 'Sample call rings in 5 seconds';
  String get advancedVoiceSettings => zh ? '高级语音设置' : 'Advanced voice settings';
  String get simulateMessage => zh ? '粘贴 / 测试分析' : 'Analyze / Paste';
  String get markDone => zh ? '完成' : 'Done';
  String get snooze5 => zh ? '推迟5分钟' : 'Snooze 5m';
  String get snooze15 => zh ? '推迟15分钟' : 'Snooze 15m';
  String get editRemark => zh ? '编辑备注' : 'Edit Remark';
  String get triggerCall => zh ? '模拟来电' : 'Ring Now';
  String get eventTime => zh ? '事件时间' : 'Event Time';
  String get alarmTime => zh ? '提醒时间' : 'Alarm Time';
  String get noTimeSet => zh ? '未设置具体时间' : 'No time set';
  String get overdue => zh ? '已到时间' : 'Due Now';
  String get moreActions => zh ? '更多操作' : 'More actions';

  /// Human-friendly relative time, e.g. "in 25 min", "2 h ago", "25分钟后".
  /// [diff] is target time minus now.
  String relativeTime(Duration diff) {
    final past = diff.isNegative;
    final totalMin = diff.inSeconds.abs() ~/ 60;
    if (totalMin < 1) return zh ? '现在' : 'now';

    String span;
    if (totalMin < 60) {
      span = zh ? '$totalMin分钟' : '$totalMin min';
    } else if (totalMin < 60 * 24) {
      final h = totalMin ~/ 60;
      final m = totalMin % 60;
      if (h < 3 && m > 0) {
        span = zh ? '$h小时$m分钟' : '$h h $m min';
      } else {
        span = zh ? '$h小时' : '$h h';
      }
    } else {
      final d = totalMin ~/ (60 * 24);
      span = zh ? '$d天' : (d == 1 ? '1 day' : '$d days');
    }

    if (zh) return past ? '$span前' : '$span后';
    return past ? '$span ago' : 'in $span';
  }
  String get statsActive => zh ? '待提醒' : 'Active';
  String get statsCalls => zh ? '来电级' : 'Call Alarms';
  String get statsCaptured => zh ? '已扫描消息' : 'Scanned';
  String get statsUseful => zh ? '有用消息' : 'Useful';

  // Task / Remark editor
  String get taskTitleLabel => zh ? '提醒事项标题' : 'Task / Reminder Title';
  String get remarkLabel => zh ? '我的备注 (Remark)' : 'My Remark / Follow-up Note';
  String get remarkHint => zh
      ? '写下关键细节、会议链接、要准备的资料...'
      : 'Add details, links, prep notes, or anything to remember...';
  String get alertModeLabel => zh ? '提醒方式' : 'Alert Mode';
  String get categoryLabel => zh ? '分类标签' : 'Category';
  String get sourceLabel => zh ? '来源平台' : 'Source Platform';
  String get senderLabel => zh ? '发送人 / 群组' : 'Sender / Group';
  String get pickDateTime => zh ? '选择日期与时间' : 'Pick Date & Time';
  String get quickIn1Min => zh ? '1分钟后' : '+1 min';
  String get quickIn15Min => zh ? '15分钟后' : '+15 min';
  String get quickIn1Hour => zh ? '1小时后' : '+1 hour';
  String get quickTomorrow9 => zh ? '明早9点' : 'Tomorrow 9:00';
  String get originalMsgLabel => zh ? '原始消息内容' : 'Original Message';

  // Call-Style Alarm Overlay
  String get incomingCallHeader => zh ? '帮我看 · 重要日程来电提醒' : 'HELP TO WATCH · IMPORTANT REMINDER CALL';
  String get ringing => zh ? '正在响铃提醒...' : 'Ringing reminder alarm...';
  String get acceptDone => zh ? '接听并标记完成' : 'Accept & Mark Done';
  String get answerAndRemark => zh ? '接听并修改备注' : 'Open & Edit Remark';
  String get snoozeCall => zh ? '稍后提醒' : 'Snooze';
  String get dismissCall => zh ? '挂断' : 'Dismiss';
  String get speakAgain => zh ? '重播语音' : 'Read Aloud';

  // Radar screen
  String get radarTitle => zh ? '跨平台消息雷达' : 'Cross-Platform Message Radar';
  String get radarEmpty => zh
      ? '还没有捕获到消息。您可以点击“粘贴 / 测试分析”立刻测试中英文消息时间提取，或在“监控源”中启用实时监听。'
      : 'No messages captured yet. Tap "Analyze / Paste" to test English & Chinese extraction instantly, or enable live watchers in Sources.';
  String get makeRemark => zh ? '设提醒/写备注' : 'Create Reminder & Remark';
  String get reanalyzeAi => zh ? 'AI 重新分析' : 'AI Re-analyze';
  String get scoreLabel => zh ? '重要度' : 'Score';
  String get clearNoise => zh ? '清理低价值消息' : 'Clear Low-Priority';

  // Message tester sheet
  String get testerTitle => zh ? '粘贴或模拟消息分析' : 'Analyze or Simulate Message';
  String get testerSubtitle => zh
      ? '粘贴来自微信、QQ、WhatsApp、Instagram、Facebook 或邮件的任意内容，系统会立即提取时间、重要度与建议备注。'
      : 'Paste any message from WeChat, QQ, WhatsApp, Instagram, Facebook, or Email to extract time, urgency, and remarks instantly.';
  String get messageBodyLabel => zh ? '消息正文' : 'Message Content';
  String get analyzeNow => zh ? '立即分析并创建提醒' : 'Analyze & Create Reminder';
  String get sampleMessages => zh ? '一键填入示例消息：' : 'Quick sample messages:';

  // Remarks screen
  String get remarksTitle => zh ? '我的备忘与备注' : 'My Remarks & Follow-up Notes';
  String get remarksSubtitle => zh
      ? '集中管理每条消息附带的备注与待办记录'
      : 'All remarks and memos extracted from messages or added manually';
  String get noRemarks => zh ? '还没有备注记录' : 'No remarks saved yet';
  String get quickAddRemark => zh ? '快速记一条备注' : 'Quick Add Remark';

  // Sources & Sync screen
  String get sourcesTitle => zh ? '消息监控源与跨端同步' : 'Message Sources & Device Sync';
  String get androidEngineTitle => zh ? 'Android 原生通知监控引擎' : 'Android Native Notification Engine';
  String get androidEngineDesc => zh
      ? '通过 Android 系统官方 NotificationListenerService 安全读取微信、QQ、WhatsApp、Instagram、Facebook、Gmail 等通知，零封号风险。'
      : 'Uses official Android NotificationListenerService to safely capture WeChat, QQ, WhatsApp, Instagram, Facebook, and Gmail notifications with zero ban risk.';
  String get permNotificationListener => zh ? '通知读取权限（核心）' : 'Notification Access (Required)';
  String get permPostNotifications => zh ? '系统通知权限' : 'Notifications Permission';
  String get permExactAlarm => zh ? '精准闹钟与全屏来电权限' : 'Exact Alarm & Full-Screen Call';
  String get permBattery => zh ? '后台防杀 / 电池优化白名单' : 'Ignore Battery Optimizations';
  String get grantPermission => zh ? '去开启' : 'Grant';
  String get granted => zh ? '已授权' : 'Granted';

  String get windowsEngineTitle => zh ? 'Windows x64 原生桌面监控引擎' : 'Windows x64 Native Desktop Engine';
  String get windowsEngineDesc => zh
      ? '采用 Windows 通知中心数据库（wpndatabase.db）+ 微信/QQ 窗口状态检测 + 全局快捷键（Ctrl+Alt+H）+ 手机局域网联动，安全无封号风险。'
      : 'Combines Windows Notification Center (wpndatabase.db) + safe WeChat/QQ desktop window monitor + Global Hotkey (Ctrl+Alt+H) + Android LAN Sync with zero ban risk.';
  String get watchWinToast => zh ? '监听 Windows 系统通知中心 (WhatsApp / QQ / 浏览器网页通知 / Outlook)' : 'Watch Windows Notification Center (WhatsApp / QQ / Browser / Outlook)';
  String get watchDesktopChat => zh ? '监听桌面版微信 / QQ 未读窗口提示（只读安全模式）' : 'Watch WeChat / QQ Desktop Unread Window Titles (Safe Read-Only)';
  String get watchClipboard => zh ? '智能剪贴板监听（复制含时间的聊天内容自动分析）' : 'Smart Clipboard Watcher (Auto-analyze copied messages with times)';
  String get startWithWindows => zh ? '开机自动启动并常驻托盘' : 'Start with Windows (System Tray)';
  String get minimizeToTray => zh ? '关闭窗口时最小化到系统托盘继续监控' : 'Minimize to System Tray when closing window';
  String get hotkeyHint => zh
      ? '全局快捷捕获：在微信/QQ/网页选中文字后按 Ctrl+C 再按 Ctrl+Alt+H，即可立即弹出分析并建立提醒与备注！'
      : 'Global Quick-Capture: Copy any chat text from WeChat/QQ/WhatsApp/IG/FB and press Ctrl+Alt+H to analyze & create a reminder instantly!';

  String get monitoredAppsTitle => zh ? '监控的平台开关' : 'Monitored Platforms';
  String get emailImapTitle => zh ? '邮箱直连 (Gmail / Outlook / QQ / 163 / IMAP)' : 'Direct Email IMAP (Gmail / Outlook / QQ / 163)';
  String get emailImapDesc => zh
      ? '通过加密 TLS IMAP 只读获取完整邮件正文（不改变未读状态），支持 Gmail 应用专用密码。'
      : 'Reads full email bodies securely via read-only TLS IMAP (BODY.PEEK, keeps emails unread). Supports Gmail App Passwords.';
  String get addEmailAccount => zh ? '添加邮箱账号' : 'Add Email Account';
  String get noEmailAccounts => zh ? '尚未配置直连邮箱' : 'No email accounts connected yet';
  String get checkEmailsNow => zh ? '立即查收邮件' : 'Check Emails Now';

  String get lanSyncTitle => zh ? 'Android ↔ Windows 局域网实时联动' : 'Android ↔ Windows Local Wi-Fi Sync';
  String get lanSyncDesc => zh
      ? '让手机把捕获到的微信、QQ、WhatsApp、Instagram、Facebook 通知通过家庭/办公室 Wi-Fi 实时推送到 Windows 电脑，零云端费用、隐私不出局域网。'
      : 'Forward mobile WeChat, QQ, WhatsApp, Instagram, and Facebook notifications from Android to your Windows PC over local Wi-Fi — free & 100% private.';
  String get lanServerToggle => zh ? '开启本机接收服务（推荐在 Windows 电脑开启）' : 'Enable LAN Sync Receiver Server (Recommended on Windows PC)';
  String get lanPushToggle => zh ? '开启推送到电脑（推荐在 Android 手机开启）' : 'Forward Captured Messages to PC (Recommended on Android)';
  String get lanServerAddress => zh ? '本机局域网地址' : 'This Device LAN IP';
  String get lanPort => zh ? '端口' : 'Port';
  String get lanToken => zh ? '配对 PIN 码' : 'Pairing PIN';
  String get lanTargetHost => zh ? '电脑 IP 地址 (例如 192.168.1.100)' : 'PC IP Address (e.g. 192.168.1.100)';
  String get testLanConnection => zh ? '测试连接' : 'Test Connection';

  // Settings screen
  String get settingsTitle => zh ? '偏好设置与智能分析' : 'Settings & Intelligence';
  String get appearanceSection => zh ? '语言与外观' : 'Language & Appearance';
  String get languageLabel => zh ? '界面与解析语言' : 'App Language';
  String get themeLabel => zh ? '主题模式' : 'Theme Mode';
  String get themeDark => zh ? '深色' : 'Dark';
  String get themeLight => zh ? '浅色' : 'Light';
  String get themeSystem => zh ? '跟随系统' : 'System';

  String get aiSection => zh ? '混合智能分析引擎（离线 + 可选 AI 大模型）' : 'Hybrid Analyzer (Offline Engine + Optional AI API)';
  String get aiDesc => zh
      ? '内置离线中英文时间/任务解析引擎始终可用；配置 AI API 后可对复杂长消息和模糊时间进行深度语义总结。'
      : 'Built-in offline EN/Chinese time & task parser always works. Optionally connect an AI API for deep semantic summary & fuzzy dates.';
  String get aiProviderLabel => zh ? 'AI 服务商' : 'AI Provider';
  String get aiApiKeyLabel => zh ? 'API Key（仅保存在本地设备）' : 'API Key (Stored Locally Only)';
  String get aiBaseUrlLabel => zh ? 'API 接口地址 (Base URL)' : 'API Base URL';
  String get aiModelLabel => zh ? '模型名称 (Model)' : 'Model Name';
  String get testAiConnection => zh ? '测试 AI 连通性' : 'Test AI Connection';

  String get rulesSection => zh ? '重要性评分、VIP 与关键词规则' : 'Scoring, VIP Contacts & Keyword Rules';
  String get vipContactsLabel => zh ? 'VIP 重要联系人（逗号分隔，自动升级为来电提醒）' : 'VIP Contacts (comma-separated, auto-elevated to Call Alarm)';
  String get boostKeywordsLabel => zh ? '重点关注关键词（逗号分隔，提升重要度）' : 'Priority Keywords (comma-separated, boosts importance)';
  String get muteKeywordsLabel => zh ? '屏蔽/降权关键词（逗号分隔，忽略广告噪音）' : 'Muted Noise Keywords (comma-separated, ignores spam)';
  String get callThresholdLabel => zh ? '触发“来电响铃提醒”最低分数' : 'Call-Style Alarm Threshold Score';
  String get noticeThresholdLabel => zh ? '触发“普通通知提醒”最低分数' : 'Notice Alert Threshold Score';
  String get leadMinutesLabel => zh ? '默认提前提醒分钟数' : 'Default Advance Lead Time (min)';

  // Call-Style Alarm & Voice
  String get alarmSection => zh ? '来电提醒与语音播报' : 'Call-Style Alarm & Voice Readout';
  String get messageRetentionLabel => zh ? '保留捕获的消息' : 'Keep captured messages';
  String get messageRetentionHelp => zh
      ? '更早的消息会自动删除。已生成提醒的消息会一直保留。'
      : 'Older messages are deleted automatically. Messages linked to a reminder are always kept.';
  String messageRetentionOption(int days) {
    if (days <= 0) return zh ? '永久保留' : 'Forever';
    if (days == 365) return zh ? '1 年' : '1 year';
    return zh ? '$days 天' : '$days days';
  }
  String get alarmSoundModeLabel => zh ? '提醒响铃与震动模式' : 'Ringtone & Vibration Mode';
  String get alarmModeRingVibrate => zh ? '响铃 + 震动（强提醒）' : 'Ring & Vibrate (Full Alert)';
  String get alarmModeVibrateOnly => zh ? '仅震动模式（静音不响铃）' : 'Vibrate Only (No Ringtone)';
  String get alarmModeOff => zh ? '静音（仅全屏弹窗）' : 'Silent (screen only)';
  String get alarmModeOffHint => zh
      ? '关闭模式下不会自动响铃、震动或自动播报语音，仅展示全屏提醒卡片（可手动点击播报）。'
      : 'Off mode suppresses ringtone, vibration, and auto speech; only the full-screen reminder card appears.';
  String get voiceReadoutLabel => zh ? '响铃时语音播报任务和备注 (TTS)' : 'Read task & remark aloud during alarm (TTS)';
  String get vibrationLabel => zh ? '响铃震动（Android）' : 'Vibrate while ringing (Android)';
  String get snoozeMinutesLabel => zh ? '默认推迟时间（分钟）' : 'Default Snooze Duration (min)';

  // Version & GitHub Update Sync
  String get updateSection => zh ? '版本更新（标准版 / 测试版）' : 'Updates (Stable / Beta Channel)';
  String get updateDesc => zh
      ? '标准版跟踪 GitHub main 正式版；测试版跟踪每次版本推送自动发布的预发布版 (Pre-release)，支持软件内一键下载并覆盖安装。'
      : 'Stable tracks GitHub main & official Releases; Beta tracks automated Pre-releases pushed on every version update, with 1-click in-app download & install.';
  String get updateChannelLabel => zh ? '更新通道' : 'Update Channel';
  String get updateChannelStable => zh ? '标准版 (main)' : 'Stable (main)';
  String get updateChannelBeta => zh ? '测试版 (最新)' : 'Beta (Latest)';
  String get trackedSourceLabel => zh ? '当前跟踪目标' : 'Tracking Source';
  String get currentVersionLabel => zh ? '当前版本' : 'Current Version';
  String get latestReleaseLabel => zh ? 'GitHub 最新正式版' : 'Latest GitHub Release';
  String get latestBetaLabel => zh ? 'GitHub 最新测试预发布版' : 'Latest GitHub Pre-release';
  String get latestMainLabel => zh ? '最新分支提交' : 'Latest Branch Commit';
  String get checkUpdateNow => zh ? '检查 GitHub 更新' : 'Check for Updates';
  String get checkingUpdates => zh ? '正在连接 GitHub 检查...' : 'Checking GitHub...';
  String get upToDate => zh ? '已是当前通道最新版本！' : 'You are up to date on this channel!';
  String get updateAvailableTitle => zh ? '发现新版本可更新' : 'Update Available';
  String get installInAppNow => zh ? '应用内立即更新' : 'Update In-App';
  String get retryInstallUpdate => zh ? '重试应用内更新' : 'Retry In-App Update';
  String get browserDownload => zh ? '浏览器下载' : 'Browser Download';
  String get downloadUpdate => zh ? '立即下载更新' : 'Download Update';
  String get downloadingUpdate => zh ? '正在下载更新安装包...' : 'Downloading update package...';
  String get verifyingUpdate => zh ? '正在校验安装包完整性 (SHA-256)...' : 'Verifying package integrity (SHA-256)...';
  String get launchingInstaller => zh ? '正在启动系统安装程序...' : 'Launching system installer...';
  String get installerLaunchedHint => zh
      ? '已启动系统安装程序！请按提示完成覆盖升级。'
      : 'System installer launched! Follow the prompt to finish upgrading.';
  String get installPermissionRequiredHint => zh
      ? '请在系统设置中开启“允许来自此来源的应用”，返回后将自动继续安装（也可再次点击应用内立即更新，无需重复下载）。'
      : 'Please enable "Allow from this source" in Android Settings — installation resumes automatically on return (no re-download needed).';
  String get grantInstallPermission => zh ? '开启安装权限' : 'Allow App Installs';
  String get openReleases => zh ? '打开 GitHub 发布页' : 'Open Releases';
  String get openMainBranch => zh ? '查看 main 分支' : 'View main';
  String get autoCheckUpdatesLabel => zh ? '启动时自动检查 GitHub 更新' : 'Auto-check GitHub for updates on startup';
  String get resetFilters => zh ? '重置筛选条件' : 'Reset Filters';
  String get hiddenByFilters => zh
      ? '当前筛选条件隐藏了已捕获的消息，点击下方按钮显示全部。'
      : 'Captured messages are currently hidden by active filters. Tap below to show all.';
  String get regeneratePin => zh ? '随机强 PIN' : 'Random PIN';

  // Voice & Neural TTS Diagnostics
  String get speechEngineModeLabel => zh ? '语音合成引擎' : 'Speech Synthesis Engine';
  String get speechSystemMode => zh ? '系统离线语音 (免费)' : 'System Offline TTS (Free)';
  String get speechNeuralMode => zh ? '神经网络语音 API (OpenAI/兼容)' : 'Neural TTS API (OpenAI/Compatible)';
  String get testVoiceNow => zh ? '测试语音播报' : 'Test Voice Readout';
  String get openSystemVoiceSettings => zh ? '安装/配置系统语音包' : 'System Voice Pack Settings';
  String get ttsBaseUrlLabel => zh ? '语音 API 地址 (如 https://api.openai.com/v1)' : 'TTS API Base URL (OpenAI-compatible)';
  String get ttsApiKeyLabel => zh ? '语音 API Key（留空自动复用 OpenAI Key）' : 'TTS API Key (optional if OpenAI key set)';
  String get ttsModelLabel => zh ? '语音模型 (如 tts-1 / gpt-4o-mini-tts)' : 'TTS Model (e.g. tts-1)';
  String get ttsVoiceLabel => zh ? '音色 (nova / alloy / shimmer)' : 'Voice (nova / alloy / shimmer)';
  String get voiceDiagTitle => zh ? '本机语音引擎检测' : 'Device Speech Engine Status';
  String get missingVoiceHint => zh
      ? '检测到本机可能缺少中文或英文离线语音包，可点击“安装/配置系统语音包”或切换到“神经网络语音 API”。'
      : 'Chinese or English offline voice pack may be missing on this device. Tap "System Voice Pack Settings" or switch to Neural TTS API.';
}
