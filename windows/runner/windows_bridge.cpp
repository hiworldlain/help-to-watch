#include "windows_bridge.h"

#include <mmsystem.h>

#include <algorithm>
#include <cwchar>
#include <cwctype>
#include <variant>
#include <vector>

#include "resource.h"

struct SpeechProcessState {
  CRITICAL_SECTION lock;
  HANDLE active_process = nullptr;

  SpeechProcessState() { ::InitializeCriticalSection(&lock); }
  ~SpeechProcessState() {
    CancelAndClose();
    ::DeleteCriticalSection(&lock);
  }

  void SetProcess(HANDLE proc) {
    ::EnterCriticalSection(&lock);
    if (active_process != nullptr) {
      ::TerminateProcess(active_process, 0);
      ::CloseHandle(active_process);
    }
    active_process = proc;
    ::LeaveCriticalSection(&lock);
  }

  void ClearIfMatch(HANDLE proc) {
    ::EnterCriticalSection(&lock);
    if (active_process == proc) {
      ::CloseHandle(active_process);
      active_process = nullptr;
    }
    ::LeaveCriticalSection(&lock);
  }

  void CancelAndClose() {
    ::EnterCriticalSection(&lock);
    if (active_process != nullptr) {
      ::TerminateProcess(active_process, 0);
      ::CloseHandle(active_process);
      active_process = nullptr;
    }
    ::LeaveCriticalSection(&lock);
  }
};

namespace {

struct WindowEnumContext {
  flutter::EncodableList* list;
};

struct SpeechThreadPayload {
  HWND hwnd;
  UINT done_msg;
  unsigned int generation;
  bool resume_ringtone;
  std::wstring neural_wav_path;
  std::wstring ps_command;
  std::shared_ptr<SpeechProcessState> state;
};

DWORD WINAPI SpeechWorkerThread(LPVOID param) {
  std::unique_ptr<SpeechThreadPayload> task(
      static_cast<SpeechThreadPayload*>(param));
  if (!task) return 0;

  bool played_neural = false;
  if (!task->neural_wav_path.empty()) {
    DWORD attrs = ::GetFileAttributesW(task->neural_wav_path.c_str());
    if (attrs != INVALID_FILE_ATTRIBUTES) {
      BOOL ok = ::PlaySoundW(task->neural_wav_path.c_str(), nullptr,
                             SND_FILENAME | SND_SYNC | SND_NODEFAULT);
      played_neural = (ok != 0);
    }
  }

  if (!played_neural && !task->ps_command.empty()) {
    std::vector<wchar_t> cmd_buf(task->ps_command.begin(),
                                 task->ps_command.end());
    cmd_buf.push_back(L'\0');

    STARTUPINFOW si = {};
    si.cb = sizeof(STARTUPINFOW);
    si.dwFlags = STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    PROCESS_INFORMATION pi = {};
    if (::CreateProcessW(nullptr, cmd_buf.data(), nullptr, nullptr, FALSE,
                         CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
      ::CloseHandle(pi.hThread);
      HANDLE wait_handle = nullptr;
      if (::DuplicateHandle(::GetCurrentProcess(), pi.hProcess,
                            ::GetCurrentProcess(), &wait_handle, SYNCHRONIZE,
                            FALSE, 0)) {
        if (task->state) {
          task->state->SetProcess(pi.hProcess);
        } else {
          ::CloseHandle(pi.hProcess);
        }
        ::WaitForSingleObject(wait_handle, 25000);
        ::CloseHandle(wait_handle);
        if (task->state) {
          task->state->ClearIfMatch(pi.hProcess);
        }
      } else {
        ::WaitForSingleObject(pi.hProcess, 25000);
        ::CloseHandle(pi.hProcess);
      }
    }
  }

  if (task->resume_ringtone && ::IsWindow(task->hwnd)) {
    ::PostMessageW(task->hwnd, task->done_msg,
                   static_cast<WPARAM>(task->generation), 0);
  }
  return 0;
}

bool ContainsCaseInsensitive(const std::wstring& haystack,
                             const std::wstring& needle) {
  auto it = std::search(
      haystack.begin(), haystack.end(), needle.begin(), needle.end(),
      [](wchar_t a, wchar_t b) { return std::towlower(a) == std::towlower(b); });
  return it != haystack.end();
}

void ScanVoiceRegistryKey(const wchar_t* subkey,
                          int* count,
                          bool* has_zh,
                          bool* has_en) {
  HKEY root = nullptr;
  if (::RegOpenKeyExW(HKEY_LOCAL_MACHINE, subkey, 0, KEY_READ, &root) !=
      ERROR_SUCCESS) {
    return;
  }
  DWORD idx = 0;
  wchar_t name_buf[256] = {};
  DWORD name_len = 255;
  while (::RegEnumKeyExW(root, idx, name_buf, &name_len, nullptr, nullptr,
                         nullptr, nullptr) == ERROR_SUCCESS) {
    std::wstring token_name(name_buf, name_len);
    (*count)++;
    if (ContainsCaseInsensitive(token_name, L"zh-CN") ||
        ContainsCaseInsensitive(token_name, L"zh-TW") ||
        ContainsCaseInsensitive(token_name, L"zh-HK") ||
        ContainsCaseInsensitive(token_name, L"Huihui") ||
        ContainsCaseInsensitive(token_name, L"Yaoyao") ||
        ContainsCaseInsensitive(token_name, L"Kangkang") ||
        ContainsCaseInsensitive(token_name, L"Xiaoxiao") ||
        ContainsCaseInsensitive(token_name, L"Yunxi")) {
      *has_zh = true;
    }
    if (ContainsCaseInsensitive(token_name, L"en-US") ||
        ContainsCaseInsensitive(token_name, L"en-GB") ||
        ContainsCaseInsensitive(token_name, L"David") ||
        ContainsCaseInsensitive(token_name, L"Zira") ||
        ContainsCaseInsensitive(token_name, L"Mark") ||
        ContainsCaseInsensitive(token_name, L"Aria")) {
      *has_en = true;
    }
    idx++;
    name_len = 255;
  }
  ::RegCloseKey(root);
}

BOOL CALLBACK EnumChatWindowsProc(HWND hwnd, LPARAM lparam) {
  if (!::IsWindowVisible(hwnd)) {
    return TRUE;
  }
  wchar_t title_buf[256] = {};
  int title_len = ::GetWindowTextW(hwnd, title_buf, 255);
  if (title_len <= 0) {
    return TRUE;
  }
  wchar_t class_buf[128] = {};
  ::GetClassNameW(hwnd, class_buf, 127);

  std::wstring title(title_buf);
  std::wstring cls(class_buf);

  bool relevant = ContainsCaseInsensitive(cls, L"WeChat") ||
                  ContainsCaseInsensitive(cls, L"TXGuiFoundation") ||
                  ContainsCaseInsensitive(title, L"WeChat") ||
                  title.find(L"\u5FAE\u4FE1") != std::wstring::npos ||
                  ContainsCaseInsensitive(title, L"QQ") ||
                  ContainsCaseInsensitive(title, L"WhatsApp") ||
                  ContainsCaseInsensitive(title, L"Messenger") ||
                  ContainsCaseInsensitive(title, L"Instagram") ||
                  ContainsCaseInsensitive(title, L"Facebook") ||
                  ContainsCaseInsensitive(title, L"Gmail") ||
                  ContainsCaseInsensitive(title, L"Outlook");

  if (!relevant) {
    return TRUE;
  }

  auto* ctx = reinterpret_cast<WindowEnumContext*>(lparam);
  auto wide_to_utf8 = [](const std::wstring& w) -> std::string {
    if (w.empty()) return std::string();
    int len = ::WideCharToMultiByte(CP_UTF8, 0, w.c_str(),
                                    static_cast<int>(w.size()), nullptr, 0,
                                    nullptr, nullptr);
    if (len <= 0) return std::string();
    std::string out(static_cast<size_t>(len), '\0');
    ::WideCharToMultiByte(CP_UTF8, 0, w.c_str(), static_cast<int>(w.size()),
                          &out[0], len, nullptr, nullptr);
    return out;
  };

  flutter::EncodableMap entry;
  entry[flutter::EncodableValue("className")] =
      flutter::EncodableValue(wide_to_utf8(cls));
  entry[flutter::EncodableValue("title")] =
      flutter::EncodableValue(wide_to_utf8(title));
  ctx->list->push_back(flutter::EncodableValue(entry));
  return TRUE;
}

std::string GetStringArg(const flutter::EncodableMap& args,
                         const char* key,
                         const std::string& fallback = "") {
  auto it = args.find(flutter::EncodableValue(key));
  if (it != args.end()) {
    if (const auto* val = std::get_if<std::string>(&it->second)) {
      return *val;
    }
  }
  return fallback;
}

bool GetBoolArg(const flutter::EncodableMap& args,
                const char* key,
                bool fallback) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it != args.end()) {
    if (const auto* val = std::get_if<bool>(&it->second)) {
      return *val;
    }
  }
  return fallback;
}

}  // namespace

WindowsBridge::WindowsBridge(HWND hwnd, flutter::FlutterEngine* engine)
    : hwnd_(hwnd),
      engine_(engine),
      speech_state_(std::make_shared<SpeechProcessState>()) {}

WindowsBridge::~WindowsBridge() {
  Shutdown();
}

void WindowsBridge::Initialize() {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      engine_->messenger(), "com.hiworldlain.help_to_watch/native",
      &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleMethodCall(call, std::move(result)); });

  AddTrayIcon();
  hotkey_registered_ =
      ::RegisterHotKey(hwnd_, kHotkeyQuickCapture, MOD_CONTROL | MOD_ALT, 'H') !=
      0;
}

void WindowsBridge::Shutdown() {
  call_alert_active_ = false;
  speech_generation_++;
  CancelActiveSpeech();
  StopRingtone();
  if (hotkey_registered_) {
    ::UnregisterHotKey(hwnd_, kHotkeyQuickCapture);
    hotkey_registered_ = false;
  }
  RemoveTrayIcon();
  channel_.reset();
}

bool WindowsBridge::HandleWindowMessage(HWND hwnd,
                                        UINT message,
                                        WPARAM wparam,
                                        LPARAM lparam,
                                        LRESULT* result) {
  switch (message) {
    case kTrayCallbackMessage: {
      UINT event_msg = LOWORD(lparam);
      if (event_msg == WM_LBUTTONUP || event_msg == WM_LBUTTONDBLCLK) {
        RestoreAndFocusWindow(false);
        *result = 0;
        return true;
      }
      if (event_msg == WM_RBUTTONUP || event_msg == WM_CONTEXTMENU) {
        ShowTrayContextMenu();
        *result = 0;
        return true;
      }
      return false;
    }

    case kSpeechDoneMessage: {
      unsigned int finished_gen = static_cast<unsigned int>(wparam);
      if (call_alert_active_ && call_play_ringtone_ &&
          finished_gen == speech_generation_) {
        StartRingtone(current_ringtone_wav_);
      }
      *result = 0;
      return true;
    }

    case WM_COMMAND: {
      UINT cmd = LOWORD(wparam);
      if (cmd == kMenuOpenId) {
        RestoreAndFocusWindow(false);
        *result = 0;
        return true;
      }
      if (cmd == kMenuQuitId) {
        allow_real_close_ = true;
        ::PostMessageW(hwnd, WM_CLOSE, 0, 0);
        *result = 0;
        return true;
      }
      return false;
    }

    case WM_HOTKEY: {
      if (static_cast<int>(wparam) == kHotkeyQuickCapture) {
        HandleQuickCaptureHotkey();
        *result = 0;
        return true;
      }
      return false;
    }

    case WM_CLOSE: {
      if (minimize_to_tray_on_close_ && !allow_real_close_ && tray_added_) {
        ::ShowWindow(hwnd, SW_HIDE);
        *result = 0;
        return true;
      }
      return false;
    }

    default:
      return false;
  }
}

void WindowsBridge::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  const auto* args =
      call.arguments() ? std::get_if<flutter::EncodableMap>(call.arguments())
                       : nullptr;

  if (method == "getStatus") {
    flutter::EncodableMap status;
    status[flutter::EncodableValue("windowsBridgeReady")] =
        flutter::EncodableValue(true);
    status[flutter::EncodableValue("hotkeyRegistered")] =
        flutter::EncodableValue(hotkey_registered_);
    status[flutter::EncodableValue("startWithWindowsEnabled")] =
        flutter::EncodableValue(IsStartWithWindowsEnabled());
    result->Success(flutter::EncodableValue(status));
    return;
  }

  if (method == "getTtsDiagnostics") {
    result->Success(flutter::EncodableValue(CollectTtsDiagnostics()));
    return;
  }

  if (method == "openTtsSettings") {
    HINSTANCE exec_res = ::ShellExecuteW(hwnd_, L"open", L"ms-settings:speech",
                                         nullptr, nullptr, SW_SHOWNORMAL);
    bool opened = reinterpret_cast<INT_PTR>(exec_res) > 32;
    result->Success(flutter::EncodableValue(opened));
    return;
  }

  if (method == "configureWindows" && args != nullptr) {
    minimize_to_tray_on_close_ =
        GetBoolArg(*args, "minimizeToTrayOnClose", true);
    bool start_win = GetBoolArg(*args, "startWithWindows", false);
    SetStartWithWindows(start_win);
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method == "startCallAlert" && args != nullptr) {
    std::wstring title = Utf8ToWide(GetStringArg(*args, "title", "Help to Watch"));
    std::wstring body = Utf8ToWide(GetStringArg(*args, "body", ""));
    std::wstring wav_path = Utf8ToWide(GetStringArg(*args, "wavPath", ""));
    bool play_ringtone = GetBoolArg(*args, "playRingtone", true);
    std::wstring speak_text = Utf8ToWide(GetStringArg(*args, "speakText", ""));
    std::wstring speak_lang = Utf8ToWide(GetStringArg(*args, "speakLang", "en"));
    std::wstring neural_wav =
        Utf8ToWide(GetStringArg(*args, "neuralAudioPath", ""));

    call_alert_active_ = true;
    call_play_ringtone_ = play_ringtone;
    current_ringtone_wav_ = wav_path;
    RestoreAndFocusWindow(true);
    ShowTrayBalloon(title, body);

    if (!speak_text.empty() || !neural_wav.empty()) {
      // Speak clearly first (no ringtone clash), then resume ringtone only if playRingtone is enabled
      SpeakOrPlayAsync(speak_text, speak_lang, neural_wav, play_ringtone);
    } else if (play_ringtone) {
      StartRingtone(wav_path);
    } else {
      StopRingtone();
    }
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method == "stopCallAlert") {
    call_alert_active_ = false;
    call_play_ringtone_ = false;
    speech_generation_++;
    CancelActiveSpeech();
    StopRingtone();
    ClearTopmost();
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method == "showNotice" && args != nullptr) {
    std::wstring title = Utf8ToWide(GetStringArg(*args, "title", "Help to Watch"));
    std::wstring body = Utf8ToWide(GetStringArg(*args, "body", ""));
    ShowTrayBalloon(title, body);
    ::PlaySoundW(L"SystemNotification", nullptr, SND_ALIAS | SND_ASYNC);
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method == "speakText" && args != nullptr) {
    std::wstring text = Utf8ToWide(GetStringArg(*args, "text", ""));
    std::wstring lang = Utf8ToWide(GetStringArg(*args, "languageCode", "en"));
    std::wstring audio_wav =
        Utf8ToWide(GetStringArg(*args, "audioFilePath", ""));
    if (!text.empty() || !audio_wav.empty()) {
      SpeakOrPlayAsync(text, lang, audio_wav,
                       call_alert_active_ && call_play_ringtone_);
    }
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method == "getDesktopChatWindows") {
    result->Success(flutter::EncodableValue(CollectDesktopChatWindows()));
    return;
  }

  if (method == "openUrl" && args != nullptr) {
    std::string url_utf8 = GetStringArg(*args, "url", "");
    bool is_http = url_utf8.rfind("https://", 0) == 0 ||
                   url_utf8.rfind("http://", 0) == 0;
    if (!is_http) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    std::wstring url_wide = Utf8ToWide(url_utf8);
    HINSTANCE exec_res = ::ShellExecuteW(hwnd_, L"open", url_wide.c_str(),
                                         nullptr, nullptr, SW_SHOWNORMAL);
    bool opened = reinterpret_cast<INT_PTR>(exec_res) > 32;
    result->Success(flutter::EncodableValue(opened));
    return;
  }

  if (method == "installUpdate" && args != nullptr) {
    std::string path_utf8 = GetStringArg(*args, "filePath", "");
    bool exit_app = GetBoolArg(*args, "exitApp", true);
    std::wstring path_wide = Utf8ToWide(path_utf8);

    DWORD attrs = path_wide.empty()
                      ? INVALID_FILE_ATTRIBUTES
                      : ::GetFileAttributesW(path_wide.c_str());
    bool is_exe =
        path_wide.size() > 4 &&
        _wcsicmp(path_wide.c_str() + (path_wide.size() - 4), L".exe") == 0;

    flutter::EncodableMap res;
    if (attrs == INVALID_FILE_ATTRIBUTES ||
        (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0 || !is_exe) {
      res[flutter::EncodableValue("status")] =
          flutter::EncodableValue("error");
      res[flutter::EncodableValue("message")] =
          flutter::EncodableValue("Windows installer .exe not found or invalid");
      result->Success(flutter::EncodableValue(res));
      return;
    }

    HINSTANCE exec_res = ::ShellExecuteW(
        hwnd_, L"open", path_wide.c_str(),
        L"/SILENT /CLOSEAPPLICATIONS", nullptr, SW_SHOWNORMAL);
    bool launched = reinterpret_cast<INT_PTR>(exec_res) > 32;
    if (launched) {
      res[flutter::EncodableValue("status")] =
          flutter::EncodableValue("launched");
      result->Success(flutter::EncodableValue(res));
      if (exit_app && ::IsWindow(hwnd_)) {
        allow_real_close_ = true;
        ::PostMessageW(hwnd_, WM_CLOSE, 0, 0);
      }
    } else {
      res[flutter::EncodableValue("status")] =
          flutter::EncodableValue("error");
      res[flutter::EncodableValue("message")] =
          flutter::EncodableValue("Failed to launch Windows setup installer");
      result->Success(flutter::EncodableValue(res));
    }
    return;
  }

  result->NotImplemented();
}

void WindowsBridge::AddTrayIcon() {
  if (tray_added_) return;
  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  nid.uCallbackMessage = kTrayCallbackMessage;
  nid.hIcon = ::LoadIconW(::GetModuleHandleW(nullptr),
                          MAKEINTRESOURCEW(IDI_APP_ICON));
  if (!nid.hIcon) {
    nid.hIcon = ::LoadIconW(nullptr, IDI_APPLICATION);
  }
  wcsncpy_s(nid.szTip, L"Help to Watch - Smart Message Radar", _TRUNCATE);
  tray_added_ = ::Shell_NotifyIconW(NIM_ADD, &nid) != 0;
}

void WindowsBridge::RemoveTrayIcon() {
  if (!tray_added_) return;
  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  ::Shell_NotifyIconW(NIM_DELETE, &nid);
  tray_added_ = false;
}

void WindowsBridge::ShowTrayContextMenu() {
  HMENU menu = ::CreatePopupMenu();
  if (!menu) return;
  ::AppendMenuW(menu, MF_STRING, kMenuOpenId, L"Open Help to Watch");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kMenuQuitId, L"Exit");

  POINT pt = {};
  ::GetCursorPos(&pt);
  ::SetForegroundWindow(hwnd_);
  ::TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN, pt.x, pt.y, 0,
                   hwnd_, nullptr);
  ::DestroyMenu(menu);
}

void WindowsBridge::ShowTrayBalloon(const std::wstring& title,
                                    const std::wstring& body) {
  if (!tray_added_) AddTrayIcon();
  if (!tray_added_) return;

  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_INFO;
  nid.dwInfoFlags = NIIF_INFO;
  wcsncpy_s(nid.szInfoTitle, title.c_str(), _TRUNCATE);
  wcsncpy_s(nid.szInfo, body.c_str(), _TRUNCATE);
  ::Shell_NotifyIconW(NIM_MODIFY, &nid);
}

void WindowsBridge::RestoreAndFocusWindow(bool topmost) {
  if (!::IsWindowVisible(hwnd_)) {
    ::ShowWindow(hwnd_, SW_SHOW);
  }
  if (::IsIconic(hwnd_)) {
    ::ShowWindow(hwnd_, SW_RESTORE);
  }
  if (topmost) {
    ::SetWindowPos(hwnd_, HWND_TOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
  }
  ::SetForegroundWindow(hwnd_);

  FLASHWINFO fwi = {};
  fwi.cbSize = sizeof(FLASHWINFO);
  fwi.hwnd = hwnd_;
  fwi.dwFlags = FLASHW_ALL | FLASHW_TIMERNOFG;
  fwi.uCount = 5;
  ::FlashWindowEx(&fwi);
}

void WindowsBridge::ClearTopmost() {
  ::SetWindowPos(hwnd_, HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

void WindowsBridge::StartRingtone(const std::wstring& wav_path) {
  StopRingtone();
  if (!wav_path.empty()) {
    BOOL ok = ::PlaySoundW(wav_path.c_str(), nullptr,
                           SND_FILENAME | SND_ASYNC | SND_LOOP | SND_NODEFAULT);
    if (ok) return;
  }
  ::PlaySoundW(L"SystemExclamation", nullptr, SND_ALIAS | SND_ASYNC);
}

void WindowsBridge::StopRingtone() {
  ::PlaySoundW(nullptr, nullptr, 0);
}

void WindowsBridge::CancelActiveSpeech() {
  if (speech_state_) {
    speech_state_->CancelAndClose();
  }
}

void WindowsBridge::SpeakOrPlayAsync(const std::wstring& text,
                                     const std::wstring& lang,
                                     const std::wstring& neural_wav_path,
                                     bool resume_ringtone_after) {
  CancelActiveSpeech();
  StopRingtone();
  speech_generation_++;
  unsigned int gen = speech_generation_;

  std::wstring clean = text;
  for (auto& ch : clean) {
    if (ch == L'\'' || ch == L'\r' || ch == L'\n') {
      ch = L' ';
    }
  }
  if (clean.size() > 420) {
    clean.resize(420);
  }

  // Detect CJK directly in case caller passed fallback 'en'
  bool has_cjk = false;
  for (wchar_t ch : clean) {
    if (ch >= 0x4E00 && ch <= 0x9FFF) {
      has_cjk = true;
      break;
    }
  }
  std::wstring lang_prefix =
      (has_cjk || ContainsCaseInsensitive(lang, L"zh")) ? L"zh" : L"en";

  // Dual-engine PowerShell 5.1-safe script:
  // 1) Try WinRT OneCore natural voices matching $want* via DataReader -> MemoryStream -> SoundPlayer
  // 2) Fallback to SAPI5 System.Speech matching $want* (or default voice if language pack missing)
  std::wstring ps_cmd;
  if (!clean.empty()) {
    std::wstring ps_script =
        L"$text = '" + clean + L"'; "
        L"$want = '" + lang_prefix + L"'; "
        L"$spoken = $false; "
        L"try { "
        L"  [void][Windows.Media.SpeechSynthesis.SpeechSynthesizer,Windows.Media.SpeechSynthesis,ContentType=WindowsRuntime]; "
        L"  [void][Windows.Storage.Streams.DataReader,Windows.Storage.Streams,ContentType=WindowsRuntime]; "
        L"  $v = [Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices | Where-Object { $_.Language -like \"$want*\" } | Select-Object -First 1; "
        L"  if ($v) { "
        L"    $synth = New-Object Windows.Media.SpeechSynthesis.SpeechSynthesizer; "
        L"    $synth.Voice = $v; "
        L"    $op = $synth.SynthesizeTextToStreamAsync($text); "
        L"    $tries = 0; while ($op.Status -eq 0 -and $tries -lt 300) { Start-Sleep -Milliseconds 25; $tries++; } "
        L"    if ($op.Status -eq 1) { "
        L"      $stream = $op.GetResults(); "
        L"      $size = [uint32]$stream.Size; "
        L"      if ($size -gt 44) { "
        L"        $reader = New-Object Windows.Storage.Streams.DataReader($stream.GetInputStreamAt(0)); "
        L"        $loadOp = $reader.LoadAsync($size); "
        L"        $lt = 0; while ($loadOp.Status -eq 0 -and $lt -lt 200) { Start-Sleep -Milliseconds 20; $lt++; } "
        L"        $bytes = New-Object byte[] $size; "
        L"        $reader.ReadBytes($bytes); "
        L"        $ms = New-Object System.IO.MemoryStream(,$bytes); "
        L"        $player = New-Object System.Media.SoundPlayer($ms); "
        L"        $player.PlaySync(); "
        L"        $player.Dispose(); $ms.Dispose(); $reader.Dispose(); $stream.Dispose(); "
        L"        $spoken = $true; "
        L"      } "
        L"    } "
        L"    $synth.Dispose(); "
        L"  } "
        L"} catch {} "
        L"if (-not $spoken) { "
        L"  Add-Type -AssemblyName System.Speech; "
        L"  $s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
        L"  $s.Volume = 100; $s.Rate = 0; "
        L"  $sv = $s.GetInstalledVoices() | Where-Object { $_.Enabled -and $_.VoiceInfo.Culture.Name -like \"$want*\" } | Select-Object -First 1; "
        L"  if ($sv) { $s.SelectVoice($sv.VoiceInfo.Name); } "
        L"  $s.Speak($text); $s.Dispose(); "
        L"}";

    std::string encoded = Base64EncodeUtf16Le(ps_script);
    ps_cmd =
        L"powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand " +
        Utf8ToWide(encoded);
  }

  auto* payload = new SpeechThreadPayload{
      hwnd_,
      kSpeechDoneMessage,
      gen,
      resume_ringtone_after,
      neural_wav_path,
      ps_cmd,
      speech_state_,
  };
  HANDLE th = ::CreateThread(nullptr, 0, SpeechWorkerThread, payload, 0, nullptr);
  if (th != nullptr) {
    ::CloseHandle(th);
  } else {
    delete payload;
  }
}

flutter::EncodableMap WindowsBridge::CollectTtsDiagnostics() const {
  int count = 0;
  bool has_zh = false;
  bool has_en = false;
  ScanVoiceRegistryKey(
      L"SOFTWARE\\Microsoft\\Speech_OneCore\\Voices\\Tokens", &count, &has_zh,
      &has_en);
  ScanVoiceRegistryKey(L"SOFTWARE\\Microsoft\\Speech\\Voices\\Tokens", &count,
                       &has_zh, &has_en);

  flutter::EncodableMap out;
  out[flutter::EncodableValue("available")] =
      flutter::EncodableValue(count > 0);
  out[flutter::EncodableValue("engineName")] =
      flutter::EncodableValue("Windows OneCore + SAPI5");
  out[flutter::EncodableValue("hasChineseVoice")] =
      flutter::EncodableValue(has_zh);
  out[flutter::EncodableValue("hasEnglishVoice")] =
      flutter::EncodableValue(has_en);
  out[flutter::EncodableValue("installedVoiceCount")] =
      flutter::EncodableValue(count);
  out[flutter::EncodableValue("details")] = flutter::EncodableValue(
      std::string("Windows Speech Voices: ") + std::to_string(count));
  return out;
}

void WindowsBridge::HandleQuickCaptureHotkey() {
  std::wstring source_hint;
  HWND fg = ::GetForegroundWindow();
  if (fg != nullptr && fg != hwnd_) {
    wchar_t buf[256] = {};
    int len = ::GetWindowTextW(fg, buf, 255);
    if (len > 0) {
      source_hint.assign(buf, static_cast<size_t>(len));
    }
  }

  std::wstring clip_text;
  if (::OpenClipboard(hwnd_)) {
    HANDLE hdata = ::GetClipboardData(CF_UNICODETEXT);
    if (hdata != nullptr) {
      const wchar_t* locked = static_cast<const wchar_t*>(::GlobalLock(hdata));
      if (locked != nullptr) {
        clip_text = locked;
        ::GlobalUnlock(hdata);
      }
    }
    ::CloseClipboard();
  }

  RestoreAndFocusWindow(false);

  if (!clip_text.empty() && channel_) {
    flutter::EncodableMap payload;
    payload[flutter::EncodableValue("type")] =
        flutter::EncodableValue("hotkey_capture");
    payload[flutter::EncodableValue("text")] =
        flutter::EncodableValue(WideToUtf8(clip_text));
    payload[flutter::EncodableValue("sourceHint")] =
        flutter::EncodableValue(WideToUtf8(source_hint));
    channel_->InvokeMethod(
        "onNativeEvent",
        std::make_unique<flutter::EncodableValue>(payload));
  }
}

bool WindowsBridge::SetStartWithWindows(bool enable) {
  HKEY hkey = nullptr;
  LONG open_res = ::RegOpenKeyExW(
      HKEY_CURRENT_USER,
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", 0, KEY_SET_VALUE,
      &hkey);
  if (open_res != ERROR_SUCCESS) return false;

  bool ok = false;
  if (enable) {
    wchar_t exe_path[MAX_PATH] = {};
    DWORD len = ::GetModuleFileNameW(nullptr, exe_path, MAX_PATH);
    if (len > 0 && len < MAX_PATH) {
      std::wstring value = L"\"" + std::wstring(exe_path) + L"\"";
      DWORD bytes = static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t));
      ok = ::RegSetValueExW(hkey, L"HelpToWatch", 0, REG_SZ,
                            reinterpret_cast<const BYTE*>(value.c_str()),
                            bytes) == ERROR_SUCCESS;
    }
  } else {
    LONG del = ::RegDeleteValueW(hkey, L"HelpToWatch");
    ok = (del == ERROR_SUCCESS || del == ERROR_FILE_NOT_FOUND);
  }
  ::RegCloseKey(hkey);
  return ok;
}

bool WindowsBridge::IsStartWithWindowsEnabled() const {
  HKEY hkey = nullptr;
  LONG open_res = ::RegOpenKeyExW(
      HKEY_CURRENT_USER,
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", 0, KEY_QUERY_VALUE,
      &hkey);
  if (open_res != ERROR_SUCCESS) return false;
  DWORD type = 0;
  LONG q = ::RegQueryValueExW(hkey, L"HelpToWatch", nullptr, &type, nullptr,
                              nullptr);
  ::RegCloseKey(hkey);
  return q == ERROR_SUCCESS;
}

flutter::EncodableList WindowsBridge::CollectDesktopChatWindows() const {
  flutter::EncodableList list;
  WindowEnumContext ctx{&list};
  ::EnumWindows(EnumChatWindowsProc, reinterpret_cast<LPARAM>(&ctx));
  return list;
}

std::wstring WindowsBridge::Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int len = ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                  static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(len), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                        static_cast<int>(utf8.size()), &out[0], len);
  return out;
}

std::string WindowsBridge::WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  int len = ::WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                                  static_cast<int>(wide.size()), nullptr, 0,
                                  nullptr, nullptr);
  if (len <= 0) return std::string();
  std::string out(static_cast<size_t>(len), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                        static_cast<int>(wide.size()), &out[0], len, nullptr,
                        nullptr);
  return out;
}

std::string WindowsBridge::Base64EncodeUtf16Le(const std::wstring& text) {
  static constexpr char kTable[] =
      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  const auto* bytes = reinterpret_cast<const unsigned char*>(text.data());
  size_t len = text.size() * sizeof(wchar_t);
  std::string out;
  out.reserve(((len + 2) / 3) * 4);

  for (size_t i = 0; i < len; i += 3) {
    unsigned int n = static_cast<unsigned int>(bytes[i]) << 16;
    if (i + 1 < len) n |= static_cast<unsigned int>(bytes[i + 1]) << 8;
    if (i + 2 < len) n |= static_cast<unsigned int>(bytes[i + 2]);

    out.push_back(kTable[(n >> 18) & 0x3F]);
    out.push_back(kTable[(n >> 12) & 0x3F]);
    out.push_back(i + 1 < len ? kTable[(n >> 6) & 0x3F] : '=');
    out.push_back(i + 2 < len ? kTable[n & 0x3F] : '=');
  }
  return out;
}
