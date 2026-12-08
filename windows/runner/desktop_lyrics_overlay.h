#ifndef RUNNER_DESKTOP_LYRICS_OVERLAY_H_
#define RUNNER_DESKTOP_LYRICS_OVERLAY_H_

#include <windows.h>

#include <cstdint>
#include <string>

class DesktopLyricsOverlay {
 public:
  DesktopLyricsOverlay();
  ~DesktopLyricsOverlay();

  void Show();
  void Hide();
  void Update(const std::wstring& main_text,
              const std::wstring& translation_text,
              const std::string& mode,
              bool locked,
              float font_size,
              uint32_t accent_argb);
  void SetFloatingPosition(int x, int y);
  bool GetFloatingPosition(int* out_x, int* out_y) const;

 private:
  bool EnsureWindow();
  void ApplyModeAndPosition();
  void UpdateExtendedStyle();
  void RenderLayered();

  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam) noexcept;
  LRESULT HandleMessage(HWND hwnd, UINT message, WPARAM wparam,
                        LPARAM lparam) noexcept;

  HWND hwnd_ = nullptr;
  ULONG_PTR gdiplus_token_ = 0;
  bool visible_ = false;
  bool locked_ = false;
  std::string mode_ = "floating";
  std::wstring main_text_ = L"Mikazsuki's Playlist";
  std::wstring translation_text_;
  float font_size_ = 22.0f;
  uint32_t accent_argb_ = 0xFF1ED760;

  int width_ = 780;
  int height_ = 112;
  int floating_x_ = -1;
  int floating_y_ = -1;
  int taskbar_x_ = -1;
  bool has_custom_floating_pos_ = false;
  bool has_custom_taskbar_x_ = false;
};

#endif  // RUNNER_DESKTOP_LYRICS_OVERLAY_H_
