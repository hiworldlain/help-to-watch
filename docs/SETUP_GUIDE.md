# Help to Watch — Setup Guide / 使用与配置指南

---

## 1. Android Setup (安卓手机配置)

1. Download and install `HelpToWatch-v1.0.0-android.apk` from [GitHub Releases](https://github.com/hiworldlain/help-to-watch/releases).
2. Open **Sources (`监控源`)** and tap **Grant (`去开启`)** on the permission checklist:
   - **Notification Access (`通知读取权限`)**: Required to monitor WeChat, QQ, WhatsApp, Instagram, Facebook, Messenger, and Gmail notifications.
   - **Notifications Permission (`系统通知权限`)**: Required on Android 13+ to display reminders and full-screen call alerts.
   - **Exact Alarm (`精准闹钟权限`)**: Ensures your Call-Style Alarm rings on the exact minute even in Doze mode.
   - **Ignore Battery Optimizations (`电池优化白名单`)**: Prevents Android from stopping background listening.
3. Make sure notifications are enabled inside **WeChat / QQ / WhatsApp / Instagram / Facebook** settings (and enable "Show message content in notifications" in WeChat/QQ so the analyzer can read the time and task).

---

## 2. Windows x64 Setup (Windows 电脑配置)

1. Run `HelpToWatch-v1.0.0-windows-x64-setup.exe` (or extract the portable `.zip` and run `help_to_watch.exe`).
2. In **Sources (`监控源`)**, enable:
   - **Windows Notification Center Watcher**: Automatically monitors Windows Toast notifications from WhatsApp Desktop, QQ PC, Outlook, and Chrome/Edge browser notifications (Gmail, Facebook, Instagram, WhatsApp Web).
   - **WeChat / QQ Desktop Window Monitor**: Safely monitors desktop unread activity.
   - **Minimize to System Tray**: Keeps Help to Watch watching 24/7 in your taskbar tray.
3. **Instant Quick-Capture (`Ctrl+Alt+H`)**:
   - Whenever you see an important message in WeChat PC, QQ PC, WhatsApp, Instagram, Facebook, or Gmail, press `Ctrl+C` to copy it, then press **`Ctrl+Alt+H`**.
   - Help to Watch immediately pops up, analyzes the time & urgency, and creates a reminder + remark!

---

## 3. Connecting Gmail / Email via IMAP (连接 Google 邮箱与其他邮箱)

Help to Watch connects via encrypted read-only TLS IMAP (`BODY.PEEK`) so your unread emails remain unread.

### Gmail App Password Steps:
1. Open [myaccount.google.com/security](https://myaccount.google.com/security).
2. Turn on **2-Step Verification (`两步验证`)**.
3. Search for **App passwords (`应用专用密码`)**, create one named `Help to Watch`, and copy the 16-character password.
4. In Help to Watch → **Sources (`监控源`)** → **Add Email Account (`添加邮箱账号`)**, choose **Gmail (Google)**, enter your Gmail address and the 16-character App Password, tap **Test (`测试`)**, then **Save (`保存`)**.

### QQ Mail / 163 Mail:
- Open QQ Mail Web → Settings → Account → Enable **IMAP/SMTP**, and paste the 16-character **Authorization Code (`授权码`)**.

---

## 4. Android ↔ Windows Local Wi-Fi Sync (手机与电脑局域网实时联动)

Since Android receives full push notifications from **WeChat, QQ, WhatsApp, Instagram, and Facebook**, pairing your Android phone to your Windows PC gives your PC 100% live visibility into every mobile app over your home/office Wi-Fi with zero cloud cost:

1. Connect both your Windows PC and Android phone to the **same Wi-Fi network**.
2. On **Windows PC**: Open **Sources (`监控源`)** → enable **LAN Sync Receiver Server (`开启本机接收服务`)**. Note the displayed **LAN IP** (e.g. `192.168.1.100`), **Port** (`58721`), and **Pairing PIN** (a random code created for your device, e.g. `K7M2QX9PRA`). Allow Windows Firewall private network access if prompted.
3. On **Android Phone**: Open **Sources (`监控源`)** → enter your PC's **LAN IP**, **Port**, and **Pairing PIN** → tap **Test Connection (`测试连接`)** → enable **Forward Captured Messages to PC (`开启推送到电脑`)**.

**Security notes (安全说明):**
- Each install gets its own random Pairing PIN on first launch. Tap **Random PIN (`随机强 PIN`)** to create a new one; the PIN must be at least 6 characters.
- The PIN is never sent over the network. Each request is signed with it (HMAC-SHA256) and stamped with the time, so **both devices' clocks must be within 5 minutes** of each other.
- After 10 wrong-PIN attempts from one device, the PC ignores that device for 10 minutes.
- Messages still travel unencrypted over your Wi-Fi, so only use LAN Sync on networks you trust (home or office, not public Wi-Fi).
- **Upgrading from v1.1.0 or older:** the old shared default PIN is replaced with a random one, and both devices must run the new version. Copy the PC's new PIN into the phone again.

---

## 5. Optional AI API Setup (可选 AI 大模型增强)

The built-in offline EN/中文 engine works with zero API keys. For complex multi-paragraph emails or fuzzy scheduling:
1. Go to **Settings (`设置`)** → **Hybrid Analyzer (`混合智能分析引擎`)**.
2. Pick **OpenAI**, **Google Gemini**, **DeepSeek**, **Local Ollama**, or any **Custom OpenAI-Compatible API**.
3. Enter your API key (stored locally on your device only) and tap **Test AI Connection (`测试 AI 连通性`)**.

---

## 6. Checking for GitHub Updates (版本自动更新检查)

- Help to Watch automatically checks GitHub Releases and the `main` branch on startup (configurable in **Settings → Updates**).
- You can also tap the **Update icon** in the top bar (mobile) / side rail (Windows) or open **Settings → Updates (GitHub main Sync) → Check for Updates** anytime.
- When a newer version is available, tap **Download Update (`立即下载更新`)** to open the direct `.apk` (Android) or `-setup.exe` (Windows x64) installer download immediately.

---

## 7. Android Release Signing (for maintainers / 维护者：安卓发布签名)

Android installs an update over an existing app only if both are signed with the **same key**. The release workflow therefore signs every APK with one permanent keystore stored in GitHub repository secrets. Create it **once** and keep a backup: if it is lost, every user has to uninstall and reinstall.

1. Create the keystore on your own computer (choose your own strong passwords):
   ```bash
   keytool -genkey -v -keystore help-to-watch-release.jks -storetype PKCS12 -keyalg RSA -keysize 4096 -validity 10000 -alias helptowatch
   ```
2. Encode it for GitHub:
   ```bash
   base64 -w0 help-to-watch-release.jks > keystore.b64
   ```
   (macOS: `base64 -i help-to-watch-release.jks -o keystore.b64`)
3. In the repository on GitHub, open **Settings → Secrets and variables → Actions** and add:
   - `ANDROID_KEYSTORE_BASE64` — the contents of `keystore.b64`
   - `ANDROID_KEYSTORE_PASSWORD` — the keystore password
   - `ANDROID_KEY_ALIAS` — `helptowatch` (or the alias you chose)
   - `ANDROID_KEY_PASSWORD` — the key password (for PKCS12, the same as the keystore password)
4. Store the `.jks` file and passwords in a password manager, then delete `keystore.b64`. Never commit either file.

The release workflow stops with an error if any of these secrets is missing, so it can never publish an APK that existing users cannot update to.

