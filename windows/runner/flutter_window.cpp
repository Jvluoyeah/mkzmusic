#include "app_name.h"
#include "direct_network.h"
#include "flutter_window.h"
#include <shellapi.h>
#include "resource.h"
#include "session_level.h"

constexpr UINT kTrayMessage = WM_APP + 312;
constexpr UINT kExitPlayer = WM_APP + 314;

bool FlutterWindow::SetTray(bool enabled) {
  if (enabled == tray_added_) return true;
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(data);
  data.hWnd = GetHandle();
  data.uID = 1;
  data.uCallbackMessage = kTrayMessage;
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  data.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  wcscpy_s(data.szTip, AppDisplayName());
  tray_added_ = enabled && Shell_NotifyIconW(NIM_ADD, &data);
  if (!enabled) Shell_NotifyIconW(NIM_DELETE, &data);
  return tray_added_ == enabled;
}


#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int size = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                       static_cast<int>(utf8.size()), nullptr,
                                       0);
  if (size <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(size), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()),
                      out.data(), size);
  return out;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetupDesktopLyricsChannel();
  using Value = flutter::EncodableValue;
  meter_channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "lunote/session_level",
      &flutter::StandardMethodCodec::GetInstance());
  meter_channel_->SetMethodCallHandler(
      [meter = std::make_shared<SessionLevel>()](
          const flutter::MethodCall<Value>& call,
          std::unique_ptr<flutter::MethodResult<Value>> result) {
        if (call.method_name() == "peak") {
          result->Success(Value(meter->Read()));
        } else {
          result->NotImplemented();
        }
      });
  network_channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "lunote/network",
      &flutter::StandardMethodCodec::GetInstance());
  network_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<Value>& call,
         std::unique_ptr<flutter::MethodResult<Value>> result) {
        if (call.method_name() == "setDirectBypass") {
          const auto* enabled = std::get_if<bool>(call.arguments());
          direct_network::SetDirectNeteaseNoProxy(enabled == nullptr ||
                                                  *enabled);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
  tray_channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "mikazsuki/tray",
      &flutter::StandardMethodCodec::GetInstance());
  tray_channel_->SetMethodCallHandler(
      [this, alive = alive_](
          const flutter::MethodCall<Value>& call,
          std::unique_ptr<flutter::MethodResult<Value>> result) {
        const std::shared_ptr<bool> alive_guard = alive;
        if (!*alive_guard) return;
        HWND window = GetHandle();
        if (call.method_name() == "enable") {
          const auto* enabled = std::get_if<bool>(call.arguments());
          if (!enabled) {
            result->Error("invalid", "Expected a boolean");
            return;
          }
          if (!*enabled && tray_added_) ShowWindow(window, SW_SHOW);
          result->Success(Value(SetTray(*enabled)));
        } else if (call.method_name() == "quit") {
          SetTray(false);
          result->Success();
          PostMessageW(window, kExitPlayer, 0, 0);
        } else if (call.method_name() == "menu" && tray_added_) {
          if (tray_menu_open_) {
            result->Success(Value(-1));
            return;
          }
          const auto* labels =
              std::get_if<flutter::EncodableList>(call.arguments());
          if (!labels) {
            result->Error("invalid", "Expected a menu label list");
            return;
          }
          HMENU menu = CreatePopupMenu();
          if (!menu) {
            result->Success(Value(-1));
            return;
          }
          UINT id = 0;
          for (const auto& label : *labels) {
            const auto* text = std::get_if<std::string>(&label);
            auto title = Utf8ToWide(text ? *text : std::string());
            UINT flags = title.empty() ? MF_SEPARATOR : MF_STRING;
            if (!id) flags |= MF_DISABLED;
            AppendMenuW(menu, flags, ++id, title.c_str());
          }
          tray_menu_open_ = true;
          SetForegroundWindow(window);
          int selected = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
              tray_point_.x, tray_point_.y, 0, window, nullptr);
          DestroyMenu(menu);
          if (!*alive_guard) {
            return;
          }
          tray_menu_open_ = false;
          PostMessageW(window, WM_NULL, 0, 0);
          if (flutter_controller_) {
            result->Success(Value(selected - 1));
          }
        } else {
          result->NotImplemented();
        }
      });
  keys_channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "mikazsuki/player_keys",
      &flutter::StandardMethodCodec::GetInstance());
  keys_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<Value>& call,
             std::unique_ptr<flutter::MethodResult<Value>> result) {
        if (call.method_name() != "replace") {
          result->NotImplemented();
          return;
        }
        const auto* keys = std::get_if<flutter::EncodableMap>(call.arguments());
        if (!keys) {
          result->Error("invalid", "Expected a key map");
          return;
        }
        ClearPlayerKeys();
        flutter::EncodableList conflicts;
        for (const auto& entry : *keys) {
          const auto* name = std::get_if<std::string>(&entry.first);
          const auto* key = std::get_if<int32_t>(&entry.second);
          if (!name || !key || *key <= 0 || *key > 0xfff) continue;
          const int id = 0x4000 + *key;
          if (RegisterHotKey(GetHandle(), id, (*key >> 8) | MOD_NOREPEAT,
                             *key & 0xff)) {
            player_keys_[id] = *name;
          } else {
            conflicts.push_back(entry.first);
          }
        }
        result->Success(Value(conflicts));
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetupDesktopLyricsChannel() {
  desktop_lyrics_ = std::make_unique<DesktopLyricsOverlay>();
  lyrics_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "mikazsuki/desktop_lyrics",
          &flutter::StandardMethodCodec::GetInstance());

  desktop_lyrics_->SetActionCallback([this](const std::string& action) {
    if (lyrics_channel_) {
      lyrics_channel_->InvokeMethod(
          "onAction", std::make_unique<flutter::EncodableValue>(action));
    }
  });

  lyrics_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (!desktop_lyrics_) {
          result->Success();
          return;
        }
        const auto& method = call.method_name();
        if (method == "listFonts") {
          flutter::EncodableList fonts;
          for (const auto& name : desktop_lyrics_->SystemFonts()) {
            fonts.emplace_back(name);
          }
          result->Success(flutter::EncodableValue(fonts));
          return;
        }
        if (method == "show") {
          desktop_lyrics_->Show();
          result->Success();
          return;
        }
        if (method == "hide") {
          desktop_lyrics_->Hide();
          result->Success();
          return;
        }
        if (method == "update") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args) {
            std::string text;
            std::string translation;
            std::string mode = "floating";
            bool locked = false;
            bool playing = false;
            float progress = 0.0f;
            float font_size = 22.0f;
            uint32_t accent = 0xFF1ED760;

            auto it = args->find(flutter::EncodableValue("text"));
            if (it != args->end() &&
                std::holds_alternative<std::string>(it->second)) {
              text = std::get<std::string>(it->second);
            }
            it = args->find(flutter::EncodableValue("translation"));
            if (it != args->end() &&
                std::holds_alternative<std::string>(it->second)) {
              translation = std::get<std::string>(it->second);
            }
            it = args->find(flutter::EncodableValue("mode"));
            if (it != args->end() &&
                std::holds_alternative<std::string>(it->second)) {
              mode = std::get<std::string>(it->second);
            }
            it = args->find(flutter::EncodableValue("locked"));
            if (it != args->end() && std::holds_alternative<bool>(it->second)) {
              locked = std::get<bool>(it->second);
            }
            it = args->find(flutter::EncodableValue("playing"));
            if (it != args->end() && std::holds_alternative<bool>(it->second)) {
              playing = std::get<bool>(it->second);
            }
            it = args->find(flutter::EncodableValue("progress"));
            if (it != args->end()) {
              if (std::holds_alternative<double>(it->second)) {
                progress = static_cast<float>(std::get<double>(it->second));
              } else if (std::holds_alternative<int>(it->second)) {
                progress = static_cast<float>(std::get<int>(it->second));
              }
            }
            it = args->find(flutter::EncodableValue("fontSize"));
            if (it != args->end()) {
              if (std::holds_alternative<double>(it->second)) {
                font_size = static_cast<float>(std::get<double>(it->second));
              } else if (std::holds_alternative<int>(it->second)) {
                font_size = static_cast<float>(std::get<int>(it->second));
              }
            }
            it = args->find(flutter::EncodableValue("accentColor"));
            if (it != args->end()) {
              if (std::holds_alternative<int64_t>(it->second)) {
                accent = static_cast<uint32_t>(std::get<int64_t>(it->second));
              } else if (std::holds_alternative<int32_t>(it->second)) {
                accent = static_cast<uint32_t>(std::get<int32_t>(it->second));
              }
            }

            std::wstring font = L"Microsoft YaHei UI";
            uint32_t outline = 0xC80C0E14;
            it = args->find(flutter::EncodableValue("font"));
            if (it != args->end() && std::holds_alternative<std::string>(it->second)) {
              font = Utf8ToWide(std::get<std::string>(it->second));
            }
            it = args->find(flutter::EncodableValue("outline"));
            if (it != args->end()) {
              if (std::holds_alternative<int64_t>(it->second)) {
                outline = static_cast<uint32_t>(std::get<int64_t>(it->second));
              } else if (std::holds_alternative<int32_t>(it->second)) {
                outline = static_cast<uint32_t>(std::get<int32_t>(it->second));
              }
            }
            int taskbar_percent = 40;
            it = args->find(flutter::EncodableValue("taskbarFontPercent"));
            if (it != args->end() && std::holds_alternative<int32_t>(it->second)) {
              taskbar_percent = std::get<int32_t>(it->second);
            }
            int width_percent = 0;
            it = args->find(flutter::EncodableValue("widthPercent"));
            if (it != args->end() && std::holds_alternative<int32_t>(it->second)) {
              width_percent = std::get<int32_t>(it->second);
            }
            int cross_size = 0;
            it = args->find(flutter::EncodableValue("crossSize"));
            if (it != args->end() && std::holds_alternative<int32_t>(it->second)) {
              cross_size = std::get<int32_t>(it->second);
            }
            auto read_argb = [&](const char* key, uint32_t fallback) -> uint32_t {
              auto found = args->find(flutter::EncodableValue(key));
              if (found != args->end()) {
                if (std::holds_alternative<int64_t>(found->second)) {
                  return static_cast<uint32_t>(std::get<int64_t>(found->second));
                }
                if (std::holds_alternative<int32_t>(found->second)) {
                  return static_cast<uint32_t>(std::get<int32_t>(found->second));
                }
              }
              return fallback;
            };
            const uint32_t played_start = read_argb("playedStart", 0);
            const uint32_t played_end = read_argb("playedEnd", 0);
            const uint32_t unplayed_start = read_argb("unplayedStart", 0);
            const uint32_t unplayed_end = read_argb("unplayedEnd", 0);
            bool gradient_vertical = false;
            it = args->find(flutter::EncodableValue("gradientVertical"));
            if (it != args->end() && std::holds_alternative<bool>(it->second)) {
              gradient_vertical = std::get<bool>(it->second);
            }
            bool taskbar_stacked_translation = false;
            it = args->find(flutter::EncodableValue("taskbarStackedTranslation"));
            if (it != args->end() && std::holds_alternative<bool>(it->second)) {
              taskbar_stacked_translation = std::get<bool>(it->second);
            }
            desktop_lyrics_->Update(Utf8ToWide(text), Utf8ToWide(translation),
                                    mode, locked, playing, progress, font_size,
                                    accent, font, outline, taskbar_percent,
                                    width_percent, cross_size, played_start,
                                    played_end, unplayed_start, unplayed_end,
                                    gradient_vertical,
                                    taskbar_stacked_translation);
          }
          result->Success();
          return;
        }
        if (method == "setPosition") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args) {
            auto vx = args->find(flutter::EncodableValue("vx"));
            auto vy = args->find(flutter::EncodableValue("vy"));
            if (vx != args->end() && vy != args->end() &&
                std::holds_alternative<int>(vx->second) && std::holds_alternative<int>(vy->second)) {
              desktop_lyrics_->SetVerticalPosition(std::get<int>(vx->second), std::get<int>(vy->second));
            }
            auto tx = args->find(flutter::EncodableValue("taskbarX"));
            if (tx != args->end() && std::holds_alternative<int32_t>(tx->second)) {
              desktop_lyrics_->SetTaskbarX(std::get<int32_t>(tx->second));
            }
            auto ix = args->find(flutter::EncodableValue("x"));
            auto iy = args->find(flutter::EncodableValue("y"));
            if (ix != args->end() && std::holds_alternative<int>(ix->second) &&
                iy != args->end() && std::holds_alternative<int>(iy->second)) {
              desktop_lyrics_->SetFloatingPosition(std::get<int>(ix->second),
                                                   std::get<int>(iy->second));
            }
          }
          result->Success();
          return;
        }
        if (method == "getPosition") {
          int x = 0;
          int y = 0;
          flutter::EncodableMap map;
          map[flutter::EncodableValue("taskbarX")] =
              flutter::EncodableValue(desktop_lyrics_->TaskbarX());
          if (desktop_lyrics_->GetVerticalPosition(&x, &y)) {
            map[flutter::EncodableValue("vx")] = flutter::EncodableValue(x);
            map[flutter::EncodableValue("vy")] = flutter::EncodableValue(y);
          }
          if (desktop_lyrics_->GetFloatingPosition(&x, &y)) {
            map[flutter::EncodableValue("x")] = flutter::EncodableValue(x);
            map[flutter::EncodableValue("y")] = flutter::EncodableValue(y);
          }
          result->Success(flutter::EncodableValue(map));
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::ClearPlayerKeys() {
  for (const auto& entry : player_keys_) {
    UnregisterHotKey(GetHandle(), entry.first);
  }
  player_keys_.clear();
}

void FlutterWindow::OnDestroy() {
  *alive_ = false;
  ClearPlayerKeys();
  if (meter_channel_) meter_channel_->SetMethodCallHandler(nullptr);
  if (network_channel_) network_channel_->SetMethodCallHandler(nullptr);
  if (tray_channel_) tray_channel_->SetMethodCallHandler(nullptr);
  if (keys_channel_) keys_channel_->SetMethodCallHandler(nullptr);
  if (lyrics_channel_) lyrics_channel_->SetMethodCallHandler(nullptr);
  if (desktop_lyrics_) desktop_lyrics_->SetActionCallback(nullptr);
  meter_channel_ = nullptr;
  network_channel_ = nullptr;
  tray_channel_ = nullptr;
  keys_channel_ = nullptr;
  lyrics_channel_ = nullptr;
  desktop_lyrics_ = nullptr;

  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  static const UINT restart = RegisterWindowMessageW(L"TaskbarCreated");
  if (message == kActivatePlayer) {
    ShowWindow(hwnd, IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
    SetForegroundWindow(hwnd);
    return 0;
  }
  // Restart Manager asks before committing an update. A cancelled shutdown
  // must leave the tray and playback untouched.
  if (message == WM_QUERYENDSESSION && (lparam & ENDSESSION_CLOSEAPP)) {
    return TRUE;
  }
  if (message == kExitPlayer ||
      (message == WM_ENDSESSION && wparam && (lparam & ENDSESSION_CLOSEAPP))) {
    SetTray(false);
    DestroyWindow(hwnd);
    return 0;
  }
  if (message == WM_DESTROY) SetTray(false);
  if (message == restart && restart != 0) {
    if (tray_added_) {
      tray_added_ = false;
      if (!SetTray(true)) ShowWindow(hwnd, SW_SHOW);
    }
    if (desktop_lyrics_) {
      desktop_lyrics_->OnTaskbarCreated();
    }
  }
  if (tray_added_) {
    if (message == WM_CLOSE) {
      ShowWindow(hwnd, SW_HIDE);
      return 0;
    }
    if (message == kTrayMessage) {
      if (lparam == WM_LBUTTONUP) {
        ShowWindow(hwnd, IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
        SetForegroundWindow(hwnd);
      } else if (lparam == WM_RBUTTONUP && tray_channel_ && !tray_menu_open_) {
        GetCursorPos(&tray_point_);
        tray_channel_->InvokeMethod("requestMenu", nullptr);
      }
      return 0;
    }
  }
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (message == WM_HOTKEY && keys_channel_) {
    const auto it = player_keys_.find(static_cast<int>(wparam));
    if (it != player_keys_.end()) {
      keys_channel_->InvokeMethod("pressed",
          std::make_unique<flutter::EncodableValue>(it->second));
      return 0;
    }
  }
  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
