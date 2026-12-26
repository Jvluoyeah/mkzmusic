#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <map>

#include "desktop_lyrics_overlay.h"
#include "win32_window.h"

constexpr UINT kActivatePlayer = WM_APP + 313;

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  bool SetTray(bool enabled);
  bool tray_added_ = false;
  bool tray_menu_open_ = false;
  std::shared_ptr<bool> alive_ = std::make_shared<bool>(true);
  POINT tray_point_{};
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> tray_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> meter_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      network_channel_;
  void SetupDesktopLyricsChannel();
  void ClearPlayerKeys();
  std::map<int, std::string> player_keys_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> keys_channel_;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Native Windows desktop lyrics overlay and its MethodChannel.
  std::unique_ptr<DesktopLyricsOverlay> desktop_lyrics_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      lyrics_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
