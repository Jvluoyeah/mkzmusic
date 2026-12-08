#include "desktop_lyrics_overlay.h"

#include <algorithm>
#include <cmath>

using std::max;
using std::min;
#include <gdiplus.h>

namespace {

constexpr wchar_t kLyricsWindowClass[] = L"MIKAZSUKI_DESKTOP_LYRICS_WND";

void AddRoundedRectPath(Gdiplus::GraphicsPath* path,
                        const Gdiplus::RectF& rect, float radius) {
  const float d = radius * 2.0f;
  path->AddArc(rect.X, rect.Y, d, d, 180.0f, 90.0f);
  path->AddArc(rect.X + rect.Width - d, rect.Y, d, d, 270.0f, 90.0f);
  path->AddArc(rect.X + rect.Width - d, rect.Y + rect.Height - d, d, d, 0.0f,
               90.0f);
  path->AddArc(rect.X, rect.Y + rect.Height - d, d, d, 90.0f, 90.0f);
  path->CloseFigure();
}

}  // namespace

DesktopLyricsOverlay::DesktopLyricsOverlay() {
  Gdiplus::GdiplusStartupInput input;
  Gdiplus::GdiplusStartup(&gdiplus_token_, &input, nullptr);
}

DesktopLyricsOverlay::~DesktopLyricsOverlay() {
  if (hwnd_) {
    DestroyWindow(hwnd_);
    hwnd_ = nullptr;
  }
  if (gdiplus_token_) {
    Gdiplus::GdiplusShutdown(gdiplus_token_);
    gdiplus_token_ = 0;
  }
}

bool DesktopLyricsOverlay::EnsureWindow() {
  if (hwnd_) return true;

  WNDCLASSEXW wc = {};
  wc.cbSize = sizeof(WNDCLASSEXW);
  wc.lpfnWndProc = DesktopLyricsOverlay::WndProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = kLyricsWindowClass;
  wc.hCursor = LoadCursorW(nullptr, IDC_SIZEALL);
  RegisterClassExW(&wc);

  const DWORD ex_style =
      WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
  hwnd_ = CreateWindowExW(ex_style, kLyricsWindowClass,
                          L"Mikazsuki's Playlist Lyrics", WS_POPUP, 0, 0,
                          width_, height_, nullptr, nullptr,
                          GetModuleHandleW(nullptr), this);
  if (!hwnd_) return false;

  ApplyModeAndPosition();
  return true;
}

void DesktopLyricsOverlay::Show() {
  if (!EnsureWindow()) return;
  visible_ = true;
  UpdateExtendedStyle();
  ApplyModeAndPosition();
  RenderLayered();
  ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
  SetWindowPos(hwnd_, HWND_TOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

void DesktopLyricsOverlay::Hide() {
  visible_ = false;
  if (hwnd_) {
    ShowWindow(hwnd_, SW_HIDE);
  }
}

void DesktopLyricsOverlay::SetFloatingPosition(int x, int y) {
  floating_x_ = x;
  floating_y_ = y;
  has_custom_floating_pos_ = true;
  if (hwnd_ && visible_ && mode_ == "floating") {
    ApplyModeAndPosition();
  }
}

bool DesktopLyricsOverlay::GetFloatingPosition(int* out_x, int* out_y) const {
  if (!has_custom_floating_pos_) return false;
  if (out_x) *out_x = floating_x_;
  if (out_y) *out_y = floating_y_;
  return true;
}

void DesktopLyricsOverlay::Update(const std::wstring& main_text,
                                  const std::wstring& translation_text,
                                  const std::string& mode, bool locked,
                                  float font_size, uint32_t accent_argb) {
  const bool mode_changed = (mode_ != mode);
  const bool lock_changed = (locked_ != locked);
  const bool size_changed = (std::abs(font_size_ - font_size) > 0.2f);

  main_text_ = main_text.empty() ? L"Mikazsuki's Playlist" : main_text;
  translation_text_ = translation_text;
  mode_ = mode.empty() ? "floating" : mode;
  locked_ = locked;
  font_size_ = std::clamp(font_size, 14.0f, 36.0f);
  accent_argb_ = accent_argb;

  if (!visible_) return;
  if (!EnsureWindow()) return;

  if (lock_changed) {
    UpdateExtendedStyle();
  }
  if (mode_changed || size_changed) {
    ApplyModeAndPosition();
  }
  RenderLayered();
  if (mode_ == "taskbar") {
    SetWindowPos(hwnd_, HWND_TOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
  }
}

void DesktopLyricsOverlay::UpdateExtendedStyle() {
  if (!hwnd_) return;
  LONG_PTR ex_style = GetWindowLongPtrW(hwnd_, GWL_EXSTYLE);
  ex_style |=
      (WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE);
  if (locked_) {
    ex_style |= WS_EX_TRANSPARENT;
  } else {
    ex_style &= ~static_cast<LONG_PTR>(WS_EX_TRANSPARENT);
  }
  SetWindowLongPtrW(hwnd_, GWL_EXSTYLE, ex_style);
}

void DesktopLyricsOverlay::ApplyModeAndPosition() {
  if (!hwnd_) return;

  const int screen_w = GetSystemMetrics(SM_CXSCREEN);
  const int screen_h = GetSystemMetrics(SM_CYSCREEN);
  RECT work_area = {};
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &work_area, 0);

  if (mode_ == "taskbar") {
    RECT tb_rect = {};
    HWND taskbar = FindWindowW(L"Shell_TrayWnd", nullptr);
    int tb_top = work_area.bottom;
    int tb_h = screen_h - work_area.bottom;
    if (taskbar && GetWindowRect(taskbar, &tb_rect)) {
      const int rect_h = tb_rect.bottom - tb_rect.top;
      if (rect_h >= 24 && rect_h <= 120) {
        tb_top = tb_rect.top;
        tb_h = rect_h;
      }
    }
    if (tb_h < 36) {
      tb_h = 44;
      tb_top = screen_h - tb_h;
    }

    width_ = min(560, max(340, screen_w / 3));
    height_ = max(36, tb_h - 4);
    int x = has_custom_taskbar_x_ ? taskbar_x_ : 16;
    x = std::clamp(x, 4, max(4, screen_w - width_ - 4));
    const int y = tb_top + (tb_h - height_) / 2;

    SetWindowPos(hwnd_, HWND_TOPMOST, x, y, width_, height_, SWP_NOACTIVATE);
  } else {
    width_ = min(820, max(540, screen_w * 48 / 100));
    height_ = static_cast<int>(font_size_ * 3.4f) + 34;
    if (!has_custom_floating_pos_) {
      floating_x_ = (screen_w - width_) / 2;
      floating_y_ = max(40, static_cast<int>(work_area.bottom) - height_ - 36);
    }
    floating_x_ = std::clamp(floating_x_, 0, max(0, screen_w - width_));
    floating_y_ = std::clamp(floating_y_, 0, max(0, screen_h - height_));

    SetWindowPos(hwnd_, HWND_TOPMOST, floating_x_, floating_y_, width_, height_,
                 SWP_NOACTIVATE);
  }
}

void DesktopLyricsOverlay::RenderLayered() {
  if (!hwnd_ || width_ <= 0 || height_ <= 0) return;

  HDC screen_dc = GetDC(nullptr);
  HDC mem_dc = CreateCompatibleDC(screen_dc);

  BITMAPINFO bmi = {};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = width_;
  bmi.bmiHeader.biHeight = -height_;  // top-down
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  void* bits = nullptr;
  HBITMAP dib =
      CreateDIBSection(mem_dc, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
  HGDIOBJ old_bmp = SelectObject(mem_dc, dib);

  {
    Gdiplus::Graphics g(mem_dc);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    g.Clear(Gdiplus::Color(0, 0, 0, 0));

    const BYTE ar = static_cast<BYTE>((accent_argb_ >> 16) & 0xFF);
    const BYTE ag = static_cast<BYTE>((accent_argb_ >> 8) & 0xFF);
    const BYTE ab = static_cast<BYTE>(accent_argb_ & 0xFF);

    const bool is_taskbar = (mode_ == "taskbar");
    const float radius = is_taskbar ? 12.0f : 22.0f;
    const Gdiplus::RectF bg_rect(2.0f, 2.0f, static_cast<float>(width_ - 4),
                                 static_cast<float>(height_ - 4));

    Gdiplus::GraphicsPath bg_path;
    AddRoundedRectPath(&bg_path, bg_rect, radius);

    const BYTE bg_alpha = is_taskbar ? 195 : (locked_ ? 120 : 180);
    Gdiplus::SolidBrush bg_brush(Gdiplus::Color(bg_alpha, 18, 20, 26));
    g.FillPath(&bg_brush, &bg_path);

    const BYTE border_alpha = is_taskbar ? 95 : (locked_ ? 70 : 135);
    Gdiplus::Pen border_pen(Gdiplus::Color(border_alpha, ar, ag, ab), 1.4f);
    g.DrawPath(&border_pen, &bg_path);

    Gdiplus::FontFamily family(L"Microsoft YaHei UI");
    Gdiplus::StringFormat fmt;
    fmt.SetAlignment(is_taskbar ? Gdiplus::StringAlignmentNear
                                : Gdiplus::StringAlignmentCenter);
    fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    fmt.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
    fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);

    const bool has_trans = !translation_text_.empty();
    const float main_pt =
        is_taskbar ? min(font_size_ * 0.68f, has_trans ? 13.5f : 16.0f)
                   : font_size_;
    const float trans_pt =
        is_taskbar ? max(10.5f, main_pt - 2.5f) : max(12.5f, font_size_ * 0.66f);

    Gdiplus::Font main_font(&family, main_pt, Gdiplus::FontStyleBold,
                            Gdiplus::UnitPixel);
    Gdiplus::Font trans_font(&family, trans_pt, Gdiplus::FontStyleRegular,
                             Gdiplus::UnitPixel);

    Gdiplus::SolidBrush shadow_brush(Gdiplus::Color(170, 0, 0, 0));
    Gdiplus::SolidBrush main_brush(Gdiplus::Color(255, 255, 255, 255));
    Gdiplus::SolidBrush accent_dot(Gdiplus::Color(255, ar, ag, ab));
    Gdiplus::SolidBrush trans_brush(Gdiplus::Color(225, 226, 232, 240));

    float left_pad = is_taskbar ? 18.0f : 22.0f;
    if (is_taskbar) {
      g.FillEllipse(&accent_dot, 10.0f, static_cast<float>(height_) / 2.0f - 4.0f,
                    8.0f, 8.0f);
      left_pad = 24.0f;
    }

    const float text_w = static_cast<float>(width_) - left_pad - 18.0f;
    if (has_trans) {
      const float top_h = static_cast<float>(height_) * 0.56f;
      const float bot_h = static_cast<float>(height_) * 0.40f;
      const Gdiplus::RectF main_rect(left_pad, 2.0f, text_w, top_h);
      const Gdiplus::RectF main_shadow(left_pad + 1.0f, 3.0f, text_w, top_h);
      const Gdiplus::RectF trans_rect(left_pad, top_h - 2.0f, text_w, bot_h);

      g.DrawString(main_text_.c_str(), -1, &main_font, main_shadow, &fmt,
                   &shadow_brush);
      g.DrawString(main_text_.c_str(), -1, &main_font, main_rect, &fmt,
                   &main_brush);
      g.DrawString(translation_text_.c_str(), -1, &trans_font, trans_rect, &fmt,
                   &trans_brush);
    } else {
      const Gdiplus::RectF main_rect(left_pad, 0.0f, text_w,
                                     static_cast<float>(height_));
      const Gdiplus::RectF main_shadow(left_pad + 1.0f, 1.5f, text_w,
                                       static_cast<float>(height_));
      g.DrawString(main_text_.c_str(), -1, &main_font, main_shadow, &fmt,
                   &shadow_brush);
      g.DrawString(main_text_.c_str(), -1, &main_font, main_rect, &fmt,
                   &main_brush);
    }
  }

  POINT src_pt = {0, 0};
  SIZE wnd_size = {width_, height_};
  BLENDFUNCTION blend = {};
  blend.BlendOp = AC_SRC_OVER;
  blend.SourceConstantAlpha = 255;
  blend.AlphaFormat = AC_SRC_ALPHA;

  UpdateLayeredWindow(hwnd_, screen_dc, nullptr, &wnd_size, mem_dc, &src_pt, 0,
                      &blend, ULW_ALPHA);

  SelectObject(mem_dc, old_bmp);
  DeleteObject(dib);
  DeleteDC(mem_dc);
  ReleaseDC(nullptr, screen_dc);
}

LRESULT CALLBACK DesktopLyricsOverlay::WndProc(HWND hwnd, UINT message,
                                               WPARAM wparam,
                                               LPARAM lparam) noexcept {
  DesktopLyricsOverlay* self = nullptr;
  if (message == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
    self = static_cast<DesktopLyricsOverlay*>(cs->lpCreateParams);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
  } else {
    self = reinterpret_cast<DesktopLyricsOverlay*>(
        GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  }
  if (self) {
    return self->HandleMessage(hwnd, message, wparam, lparam);
  }
  return DefWindowProcW(hwnd, message, wparam, lparam);
}

LRESULT DesktopLyricsOverlay::HandleMessage(HWND hwnd, UINT message,
                                            WPARAM wparam,
                                            LPARAM lparam) noexcept {
  switch (message) {
    case WM_NCHITTEST:
      return locked_ ? HTTRANSPARENT : HTCAPTION;
    case WM_EXITSIZEMOVE: {
      RECT rect = {};
      if (GetWindowRect(hwnd, &rect)) {
        if (mode_ == "taskbar") {
          taskbar_x_ = rect.left;
          has_custom_taskbar_x_ = true;
          ApplyModeAndPosition();
        } else {
          floating_x_ = rect.left;
          floating_y_ = rect.top;
          has_custom_floating_pos_ = true;
        }
      }
      return 0;
    }
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;
    default:
      return DefWindowProcW(hwnd, message, wparam, lparam);
  }
}
