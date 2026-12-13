#include "flutter_window.h"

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
            if (it != args->end() && std::holds_alternative<int64_t>(it->second)) {
              outline = static_cast<uint32_t>(std::get<int64_t>(it->second));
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
            desktop_lyrics_->Update(Utf8ToWide(text), Utf8ToWide(translation),
                                    mode, locked, playing, progress, font_size,
                                    accent, font, outline, taskbar_percent, width_percent, cross_size);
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
  ClearPlayerKeys();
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
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
