# Help to Watch (`帮我看`)

**Cross-Platform Message Radar, Bilingual Task & Time Analyzer, Call-Style Ringing Alarm, and Remark Assistant for Windows x64 & Android.**

Monitor **WeChat, QQ, WhatsApp, Instagram, Facebook/Messenger, and Email (Gmail, Outlook, QQ Mail, 163 Mail, IMAP)** safely with zero account-ban risk — automatically detect important messages, extract what time you need to act, ring a **Call-Style Alarm** with voice readout, and let you record and manage **Remarks**.

---

## Download Ready-to-Install Software

Grab the latest Stable or Beta Pre-release builds directly from [**GitHub Releases**](https://github.com/hiworldlain/help-to-watch/releases):

| Platform | Download File | Notes |
| :--- | :--- | :--- |
| **Windows x64 (Installer)** | `HelpToWatch-v1.3.0-windows-x64-setup.exe` | Standard Windows installer with Start Menu & Desktop shortcut |
| **Windows x64 (Portable)** | `HelpToWatch-v1.3.0-windows-x64-portable.zip` | Extract anywhere and run `help_to_watch.exe` |
| **Android (8.0+)** | `HelpToWatch-v1.3.0-android.apk` | Unified signed APK — supports seamless in-place upgrades |

> **Releases & in-app update:** A release is published only when a version tag is pushed (`v1.4.0` for Stable, `v1.4.0-beta.1` for a Beta pre-release). Each release carries the `.apk`, the Windows `-setup.exe` and `SHA256SUMS.txt`. In **Settings**, pick **Stable** or **Beta** and tap **Update In-App (`应用内立即更新`)**: the app downloads the file, checks it against `SHA256SUMS.txt`, and installs it. A file without a matching checksum is never installed.

---

## Key Features

### 1. Platform-Optimized Safe Information Capture (Zero Ban Risk)
Each platform uses its best native OS mechanism — never injecting into or hooking chat binaries:
- **Android Version:**
  - **Native Kotlin `NotificationListenerService`**: Captures real-time notifications from **WeChat (`com.tencent.mm`), WeCom, QQ (`com.tencent.mobileqq`), TIM, WhatsApp, Instagram, Facebook, Messenger, Gmail, Outlook**, and any custom app you add.
  - **Android Share Sheet**: Share any text from any chat directly into Help to Watch.
  - **LAN Sync Forwarder**: Pushes mobile notifications straight to your Windows PC over local Wi-Fi.
- **Windows x64 Version:**
  - **Windows Notification Center Watcher**: Safely reads a temporary read-only copy of `%LOCALAPPDATA%\Microsoft\Windows\Notifications\wpndatabase.db` to capture Windows Toast notifications (WhatsApp Desktop, QQ PC, Chrome/Edge web notifications for Gmail/Facebook/Instagram/WhatsApp Web, Outlook).
  - **Safe Read-Only Desktop Chat Window Monitor**: Watches WeChat PC & QQ PC unread title badges without memory hooks.
  - **Global Quick-Capture Hotkey (`Ctrl+Alt+H`)** + opt-in **Smart Clipboard Watcher**: Copy any chat message on Windows and press `Ctrl+Alt+H` to analyze & create a reminder instantly.
  - **System Tray Background Daemon** & **Start with Windows** option.
  - **LAN Sync Receiver Server**: Displays your PC's LAN IP & Pairing PIN so your Android phone forwards WeChat/QQ/WhatsApp/IG/FB messages directly to your PC in real time.
- **Direct Email (Both Windows & Android):**
  - Built-in read-only **TLS IMAP4rev1** client (`BODY.PEEK`, never marks unread emails as read) with 1-click presets for **Gmail (App Password), Outlook, QQ Mail, 163 Mail, iCloud, and Custom IMAP**.

### 2. Hybrid Bilingual Intelligence (Offline + Optional AI API)
- **Built-in Offline EN + 中文 Engine (100% Free & Private):**
  - Parses English & Chinese dates/times (`tomorrow at 2:30pm`, `in 2 hours`, `Dec 18 16:45`, `明天下午三点半`, `下周一上午9点`, `半小时后`, `12月15日晚上8点15分`).
  - Filters out OTP verification codes (`验证码`) & promotional spam while boosting **VIP Contacts** and custom priority keywords.
- **Optional AI LLM Refinement:**
  - Plug in your own API key in **Settings** for **OpenAI**, **Google Gemini**, **DeepSeek**, **Local Ollama**, or any **OpenAI-compatible endpoint** for deeper semantic summaries and fuzzy schedule reasoning.

### 3. Call-Style Ringing Alarm & Remarks
- **Android**: Exact `AlarmManager.setAlarmClock` (survives Doze mode & device reboot) launches a **Lock-Screen Incoming-Call Activity** with looping system ringtone, vibration, and **Android Text-to-Speech (EN/中文)** reading the task and your remark aloud.
- **Windows x64**: Restores from System Tray as an **Always-On-Top Call-Style Ringing Overlay** with synthesized looping ringtone (`PlaySoundW`), taskbar flashing, and **Windows SAPI Voice Synthesis (EN/中文)**.
- **Remarks Workspace**: Every auto-detected or manual reminder includes editable Remarks/Memos, categories (`Meeting`, `Deadline`, `Finance`, `Travel`, `Work`, `Personal`), snoozing, and full original message traceability.

### 4. Instant Bilingual UI (`English` / `简体中文`)
Switch between **English** and **Simplified Chinese** anytime with one tap.

---

## Quick Setup Guide

See [`docs/SETUP_GUIDE.md`](docs/SETUP_GUIDE.md) for step-by-step setup instructions for:
1. Android Notification Access & Battery Optimization exemption
2. Windows x64 Quick-Capture (`Ctrl+Alt+H`) & System Tray setup
3. Connecting Gmail with a Google App Password
4. Pairing Android ↔ Windows over Local Wi-Fi (LAN Sync)
5. Optional AI API setup (OpenAI / Gemini / DeepSeek / Ollama)

---

## Building from Source

```bash
# Prerequisites: Flutter 3.38+ (tested on Flutter 3.50 / Dart 3.14)
flutter pub get
flutter analyze
flutter test

# Build Android APK
flutter build apk --release

# Build Windows x64 (on Windows)
flutter build windows --release
```
