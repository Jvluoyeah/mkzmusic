#ifndef RUNNER_DESKTOP_LYRICS_OVERLAY_H_
#define RUNNER_DESKTOP_LYRICS_OVERLAY_H_

#include <windows.h>

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

class DesktopLyricsOverlay {
 public:
  using ActionCallback = std::function<void(const std::string& action)>;

  DesktopLyricsOverlay();
  ~DesktopLyricsOverlay();

  void SetActionCallback(ActionCallback callback);
  void Show();
  void Hide();
  void Update(const std::wstring& main_text,
              const std::wstring& translation_text,
              const std::string& mode,
              bool locked,
              bool playing,
              float progress,
              float font_size,
              uint32_t accent_argb);
  void SetFloatingPosition(int x, int y);
  bool GetFloatingPosition(int* out_x, int* out_y) const;

 private:
  struct ButtonHitBox {
    RECT rect;
    std::string action;
  };

  bool EnsureWindow();
  void ApplyModeAndPosition();
  void UpdateExtendedStyle();
  void RenderLayered();
  std::string HitTestButton(int x, int y) const;

  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam) noexcept;
  LRESULT HandleMessage(HWND hwnd, UINT message, WPARAM wparam,
                        LPARAM lparam) noexcept;

  HWND hwnd_ = nullptr;
  ULONG_PTR gdiplus_token_ = 0;
  ActionCallback action_callback_;

  bool visible_ = false;
  bool locked_ = false;
  bool playing_ = false;
  bool hovered_ = false;
  bool tracking_mouse_ = false;
  float progress_ = 0.0f;
  int hovered_btn_index_ = -1;

  std::string mode_ = "floating";
  std::wstring main_text_ = L"Mikazsuki's Playlist";
  std::wstring translation_text_;
  float font_size_ = 22.0f;
  uint32_t accent_argb_ = 0xFF1ED760;

  int width_ = 800;
  int height_ = 128;
  int floating_x_ = -1;
  int floating_y_ = -1;
  int taskbar_x_ = -1;
  bool has_custom_floating_pos_ = false;
  bool has_custom_taskbar_x_ = false;
  uint32_t anim_tick_ = 0;

  std::vector<ButtonHitBox> buttons_;
};

#endif  // RUNNER_DESKTOP_LYRICS_OVERLAY_H_
