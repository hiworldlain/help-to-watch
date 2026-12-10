#ifndef RUNNER_WINDOWS_BRIDGE_H_
#define RUNNER_WINDOWS_BRIDGE_H_

#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <shellapi.h>

#include <memory>
#include <string>

struct SpeechProcessState;

// Native Win32 bridge for Help to Watch on Windows x64:
// - System Tray icon & close-to-tray background operation
// - Always-on-top Call-Style Alarm with Ring -> Pause -> Speak (Neural WAV / OneCore / SAPI5) -> Resume Ringtone
// - Device TTS voice diagnostics & Windows Speech Settings launcher
// - Global Quick-Capture Hotkey (Ctrl+Alt+H) reading clipboard + foreground window hint
// - Safe read-only EnumWindows monitor for WeChat / QQ / WhatsApp desktop windows
// - Start with Windows (HKCU Run registry)
class WindowsBridge {
 public:
  static constexpr UINT kTrayCallbackMessage = WM_APP + 101;
  static constexpr UINT kSpeechDoneMessage = WM_APP + 102;
  static constexpr UINT kTrayIconId = 1;
  static constexpr UINT kMenuOpenId = 40001;
  static constexpr UINT kMenuQuitId = 40002;
  static constexpr int kHotkeyQuickCapture = 9001;

  WindowsBridge(HWND hwnd, flutter::FlutterEngine* engine);
  ~WindowsBridge();

  void Initialize();
  void Shutdown();

  // Returns true if the message was completely handled and should not be passed on.
  bool HandleWindowMessage(HWND hwnd,
                           UINT message,
                           WPARAM wparam,
                           LPARAM lparam,
                           LRESULT* result);

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void AddTrayIcon();
  void RemoveTrayIcon();
  void ShowTrayContextMenu();
  void ShowTrayBalloon(const std::wstring& title, const std::wstring& body);
  void RestoreAndFocusWindow(bool topmost);
  void ClearTopmost();
  void StartRingtone(const std::wstring& wav_path);
  void StopRingtone();
  void CancelActiveSpeech();
  void SpeakOrPlayAsync(const std::wstring& text,
                        const std::wstring& lang,
                        const std::wstring& neural_wav_path,
                        bool resume_ringtone_after);
  flutter::EncodableMap CollectTtsDiagnostics() const;
  void HandleQuickCaptureHotkey();
  bool SetStartWithWindows(bool enable);
  bool IsStartWithWindowsEnabled() const;
  flutter::EncodableList CollectDesktopChatWindows() const;

  static std::wstring Utf8ToWide(const std::string& utf8);
  static std::string WideToUtf8(const std::wstring& wide);
  static std::string Base64EncodeUtf16Le(const std::wstring& text);

  HWND hwnd_;
  flutter::FlutterEngine* engine_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::shared_ptr<SpeechProcessState> speech_state_;
  bool tray_added_ = false;
  bool hotkey_registered_ = false;
  bool minimize_to_tray_on_close_ = true;
  bool allow_real_close_ = false;
  bool call_alert_active_ = false;
  bool call_play_ringtone_ = true;
  unsigned int speech_generation_ = 0;
  std::wstring current_ringtone_wav_;
};

#endif  // RUNNER_WINDOWS_BRIDGE_H_
