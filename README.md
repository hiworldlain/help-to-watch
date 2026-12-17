# Help to Watch · 帮我看

**Never miss the message that matters.** Help to Watch reads your chats and inbox, spots the ones with a deadline, and **rings you like a phone call** when it's time to act.

**不再错过任何一条重要消息。** 帮我看会自动读取聊天和邮件，找出带时间的任务，到点像**来电一样响铃**提醒你。

Works with **WeChat, QQ, WhatsApp, Instagram, Messenger and Email**, on **Windows x64 and Android**.

<p align="center">
  <img src="docs/screenshots/home_light_en.png" width="49%" alt="Reminders dashboard" />
  <img src="docs/screenshots/call_dark_zh.png" width="49%" alt="Call-style alarm" />
</p>

---

## Download · 下载

Get it free from [**GitHub Releases**](https://github.com/hiworldlain/help-to-watch/releases/latest):

| Platform | File |
| :--- | :--- |
| **Windows x64** | `…-windows-x64-setup.exe` (installer) or `…-portable.zip` |
| **Android 8.0+** | `…-android.apk` |

Updates are built in: the app tells you when a new version is out and downloads it in one tap.

---

## Why you'll love it · 亮点

### 1. Catches everything, risks nothing · 安全捕获，零封号风险
Reads system notifications, never your chat app's memory, so your accounts stay safe.
- **Android:** captures notifications from WeChat, QQ, WhatsApp, Gmail, Outlook and more, or share any text straight in.
- **Windows:** watches the notification center and chat windows; copy any message and press `Ctrl+Alt+H` to turn it into a reminder.
- **Phone → PC:** forward phone messages to your computer over home Wi-Fi.
- **Email:** Gmail, Outlook, QQ Mail, 163, iCloud or any IMAP, read-only, so nothing gets marked as read.

### 2. Understands time, in English and 中文 · 中英文时间识别
- Turns `tomorrow at 2:30pm`, `明天下午三点半` or `半小时后` into a real alarm, fully offline and private.
- Filters out verification codes and ads, and puts your VIP contacts first.
- Want more? Plug in OpenAI, Gemini, DeepSeek or Ollama for smarter summaries.

### 3. An alarm you can't ignore · 来电式提醒
- A full-screen incoming-call alarm with ringtone, vibration and a voice that reads your task aloud.
- Works on the lock screen and survives reboots on Android; pops above every window on Windows.
- Snooze, add a remark, or answer to mark it done.

### 4. One tap between English and 简体中文
Switch languages anytime, with light and dark themes.

---

## Get started · 快速上手

Five-minute setup for notifications, hotkeys, Gmail, phone pairing and AI: [`docs/SETUP_GUIDE.md`](docs/SETUP_GUIDE.md).

## Build from source · 源码构建

```bash
flutter pub get
flutter build apk --release      # Android
flutter build windows --release  # Windows (on Windows)
```

Requires Flutter 3.38+.
