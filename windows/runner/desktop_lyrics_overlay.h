#include "app_name.h"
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
  void OnTaskbarCreated();
  void Update(const std::wstring& main_text,
              const std::wstring& translation_text,
              const std::string& mode,
              bool locked,
              bool playing,
              float progress,
              float font_size,
              uint32_t accent_argb, const std::wstring& font, uint32_t outline,
              int taskbar_percent, int width_percent, int cross_size = 0,
              uint32_t played_start = 0, uint32_t played_end = 0,
              uint32_t unplayed_start = 0, uint32_t unplayed_end = 0,
              bool gradient_vertical = false,
              bool taskbar_stacked_translation = false);
  std::vector<std::string> SystemFonts() const;
  void SetVerticalPosition(int x, int y) { vertical_pos_ = {x, y}; has_vertical_ = true; }
  bool GetVerticalPosition(int* x, int* y) const {
    if (!has_vertical_) return false;
    *x = vertical_pos_.x;
    *y = vertical_pos_.y;
    return true;
  }
  void SetTaskbarX(int x) { taskbar_x_ = x; }
  int TaskbarX() const { return taskbar_x_; }
  void SetFloatingPosition(int x, int y);
  bool GetFloatingPosition(int* out_x, int* out_y) const;

 private:
  struct ButtonHitBox {
    RECT rect;
    std::string action;
  };

  bool EnsureWindow();
  void AttachOrDetachTaskbar();
  void ApplyModeAndPosition();
  void UpdateExtendedStyle();
  void RenderLayered();
  std::string HitTestButton(int x, int y) const;

  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam) noexcept;
  LRESULT HandleMessage(HWND hwnd, UINT message, WPARAM wparam,
                        LPARAM lparam) noexcept;

  HWND hwnd_ = nullptr;
  HWND taskbar_hwnd_ = nullptr;
  bool is_embedded_in_taskbar_ = false;
  ULONG_PTR gdiplus_token_ = 0;
  ActionCallback action_callback_;

  bool visible_ = false;
  bool locked_ = false;
  bool playing_ = false;
  bool hovered_ = false;
  bool tracking_mouse_ = false;
  bool dragging_taskbar_ = false;
  int drag_start_mouse_x_ = 0;
  int drag_start_taskbar_x_ = 0;
  float progress_ = 0.0f;
  int hovered_btn_index_ = -1;

  std::string mode_ = "floating";
  std::wstring main_text_ = AppDisplayName();
  std::wstring translation_text_;
  std::wstring font_ = L"Microsoft YaHei UI";
  uint32_t outline_ = 0xC80C0E14;
  float font_size_ = 24.0f;
  uint32_t accent_argb_ = 0xFF1ED760;
  uint32_t played_start_argb_ = 0xFF50FF92;
  uint32_t played_end_argb_ = 0xFF73FFB5;
  uint32_t unplayed_start_argb_ = 0xF5FAFCFF;
  uint32_t unplayed_end_argb_ = 0xF5FAFCFF;
  bool gradient_vertical_ = false;
  bool taskbar_stacked_translation_ = false;

  int taskbar_percent_ = 40;
  int width_percent_ = 0;
  int cross_size_ = 0;
  int taskbar_height_ = 0;
  int taskbar_width_ = 0;
  int width_ = 820;
  int height_ = 128;
  POINT vertical_pos_{};
  bool has_vertical_ = false;
  int floating_x_ = -1;
  int floating_y_ = -1;
  int taskbar_x_ = 12;
  bool has_custom_floating_pos_ = false;
  uint32_t anim_tick_ = 0;

  std::vector<ButtonHitBox> buttons_;
};

#endif  // RUNNER_DESKTOP_LYRICS_OVERLAY_H_
