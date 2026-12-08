#include "desktop_lyrics_overlay.h"

#include <windowsx.h>

#include <algorithm>
#include <cmath>

using std::max;
using std::min;
#include <gdiplus.h>

namespace {

constexpr wchar_t kLyricsWindowClass[] = L"MIKAZSUKI_DESKTOP_LYRICS_WND";
constexpr UINT_PTR kTaskbarKeepAliveTimerId = 1001;

void AddRoundedRectPath(Gdiplus::GraphicsPath* path,
                        const Gdiplus::RectF& rect, float radius) {
  const float r = min(radius, min(rect.Width, rect.Height) / 2.0f);
  const float d = r * 2.0f;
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
    KillTimer(hwnd_, kTaskbarKeepAliveTimerId);
    DestroyWindow(hwnd_);
    hwnd_ = nullptr;
  }
  if (gdiplus_token_) {
    Gdiplus::GdiplusShutdown(gdiplus_token_);
    gdiplus_token_ = 0;
  }
}

void DesktopLyricsOverlay::SetActionCallback(ActionCallback callback) {
  action_callback_ = std::move(callback);
}

bool DesktopLyricsOverlay::EnsureWindow() {
  if (hwnd_) return true;

  WNDCLASSEXW wc = {};
  wc.cbSize = sizeof(WNDCLASSEXW);
  wc.lpfnWndProc = DesktopLyricsOverlay::WndProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = kLyricsWindowClass;
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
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
  SetTimer(hwnd_, kTaskbarKeepAliveTimerId, 750, nullptr);
}

void DesktopLyricsOverlay::Hide() {
  visible_ = false;
  hovered_ = false;
  tracking_mouse_ = false;
  if (hwnd_) {
    KillTimer(hwnd_, kTaskbarKeepAliveTimerId);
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
                                  bool playing, float progress, float font_size,
                                  uint32_t accent_argb) {
  const bool mode_changed = (mode_ != mode);
  const bool lock_changed = (locked_ != locked);
  const bool size_changed = (std::abs(font_size_ - font_size) > 0.2f);

  main_text_ = main_text.empty() ? L"Mikazsuki's Playlist" : main_text;
  translation_text_ = translation_text;
  mode_ = mode.empty() ? "floating" : mode;
  locked_ = locked;
  playing_ = playing;
  progress_ = std::clamp(progress, 0.0f, 1.0f);
  font_size_ = std::clamp(font_size, 14.0f, 36.0f);
  accent_argb_ = accent_argb;
  if (playing_) {
    anim_tick_++;
  }

  if (!visible_) return;
  if (!EnsureWindow()) return;

  if (lock_changed) {
    if (locked_) {
      hovered_ = false;
      hovered_btn_index_ = -1;
    }
    UpdateExtendedStyle();
  }
  if (mode_changed || size_changed) {
    ApplyModeAndPosition();
  }
  RenderLayered();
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

    width_ = min(560, max(340, screen_w * 30 / 100));
    height_ = max(36, tb_h - 4);
    int x = has_custom_taskbar_x_ ? taskbar_x_ : 12;
    x = std::clamp(x, 4, max(4, screen_w - width_ - 4));
    const int y = tb_top + (tb_h - height_) / 2;

    SetWindowPos(hwnd_, HWND_TOPMOST, x, y, width_, height_, SWP_NOACTIVATE);
  } else {
    width_ = min(840, max(560, screen_w * 50 / 100));
    height_ = static_cast<int>(font_size_ * 3.4f) + 52;
    if (!has_custom_floating_pos_) {
      floating_x_ = (screen_w - width_) / 2;
      floating_y_ = max(40, static_cast<int>(work_area.bottom) - height_ - 32);
    }
    floating_x_ = std::clamp(floating_x_, 0, max(0, screen_w - width_));
    floating_y_ = std::clamp(floating_y_, 0, max(0, screen_h - height_));

    SetWindowPos(hwnd_, HWND_TOPMOST, floating_x_, floating_y_, width_, height_,
                 SWP_NOACTIVATE);
  }
}

std::string DesktopLyricsOverlay::HitTestButton(int x, int y) const {
  POINT pt = {x, y};
  for (const auto& btn : buttons_) {
    if (PtInRect(&btn.rect, pt)) {
      return btn.action;
    }
  }
  return {};
}

void DesktopLyricsOverlay::RenderLayered() {
  if (!hwnd_ || width_ <= 0 || height_ <= 0) return;

  buttons_.clear();

  HDC screen_dc = GetDC(nullptr);
  HDC mem_dc = CreateCompatibleDC(screen_dc);

  BITMAPINFO bmi = {};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = width_;
  bmi.bmiHeader.biHeight = -height_;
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
    // Lighten accent slightly for crisp dark-backdrop legibility
    const BYTE lr = static_cast<BYTE>(min(255, static_cast<int>(ar) + 45));
    const BYTE lg = static_cast<BYTE>(min(255, static_cast<int>(ag) + 45));
    const BYTE lb = static_cast<BYTE>(min(255, static_cast<int>(ab) + 45));

    const bool is_taskbar = (mode_ == "taskbar");
    const bool show_toolbar = (!is_taskbar && !locked_ && hovered_);

    // Background pill: subtle/transparent when locked floating, frosted glass when hovered or taskbar
    const float radius = is_taskbar ? 10.0f : 22.0f;
    const Gdiplus::RectF bg_rect(2.0f, 2.0f, static_cast<float>(width_ - 4),
                                 static_cast<float>(height_ - 4));
    Gdiplus::GraphicsPath bg_path;
    AddRoundedRectPath(&bg_path, bg_rect, radius);

    const BYTE bg_alpha = is_taskbar
                              ? (hovered_ ? 210 : 175)
                              : (locked_ ? 95 : (hovered_ ? 205 : 150));
    Gdiplus::SolidBrush bg_brush(Gdiplus::Color(bg_alpha, 16, 18, 24));
    g.FillPath(&bg_brush, &bg_path);

    const BYTE border_alpha =
        is_taskbar ? (hovered_ ? 140 : 80) : (hovered_ ? 165 : 85);
    Gdiplus::Pen border_pen(Gdiplus::Color(border_alpha, lr, lg, lb), 1.3f);
    g.DrawPath(&border_pen, &bg_path);

    Gdiplus::FontFamily family(L"Microsoft YaHei UI");
    Gdiplus::FontFamily sym_family(L"Segoe UI Symbol");

    // Hover mini control toolbar (floating mode only, inspired by SPlayer / AlgerMusicPlayer)
    float content_top = is_taskbar ? 0.0f : 28.0f;
    if (show_toolbar) {
      struct BtnSpec {
        const wchar_t* glyph;
        const char* action;
      };
      const BtnSpec specs[] = {
          {L"\x23EE", "prev"},
          {playing_ ? L"\x23F8" : L"\x25B6", "toggle"},
          {L"\x23ED", "next"},
          {L"\x2B07", "toggleMode"},
          {L"\xD83D\xDD12", "lock"},
          {L"\x2715", "close"},
      };
      constexpr int count = 6;
      const int btn_w = 30;
      const int btn_h = 22;
      const int gap = 6;
      const int total_w = count * btn_w + (count - 1) * gap;
      int bx = (width_ - total_w) / 2;
      const int by = 6;

      Gdiplus::Font btn_font(&sym_family, 12.0f, Gdiplus::FontStyleRegular,
                             Gdiplus::UnitPixel);
      Gdiplus::StringFormat center_fmt;
      center_fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
      center_fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);

      for (int i = 0; i < count; ++i) {
        RECT r = {bx, by, bx + btn_w, by + btn_h};
        buttons_.push_back({r, specs[i].action});

        const bool is_hot = (i == hovered_btn_index_);
        Gdiplus::RectF br(static_cast<float>(bx), static_cast<float>(by),
                          static_cast<float>(btn_w), static_cast<float>(btn_h));
        Gdiplus::GraphicsPath bp;
        AddRoundedRectPath(&bp, br, 7.0f);
        Gdiplus::SolidBrush bb(is_hot ? Gdiplus::Color(200, ar, ag, ab)
                                      : Gdiplus::Color(70, 255, 255, 255));
        g.FillPath(&bb, &bp);

        Gdiplus::SolidBrush tb(Gdiplus::Color(255, 255, 255, 255));
        g.DrawString(specs[i].glyph, -1, &btn_font, br, &center_fmt, &tb);
        bx += btn_w + gap;
      }
    }

    // Animated 3-bar equalizer wave on left in taskbar mode
    float left_pad = is_taskbar ? 30.0f : 24.0f;
    if (is_taskbar) {
      Gdiplus::SolidBrush bar_brush(Gdiplus::Color(255, lr, lg, lb));
      const float base_y = static_cast<float>(height_) * 0.72f;
      const float max_h = static_cast<float>(height_) * 0.44f;
      for (int b = 0; b < 3; ++b) {
        const float phase =
            playing_ ? std::sin(static_cast<float>(anim_tick_) * 0.55f +
                                static_cast<float>(b) * 1.4f) *
                               0.5f +
                           0.5f
                     : 0.25f;
        const float h = max(4.0f, max_h * (0.28f + 0.72f * phase));
        g.FillRectangle(&bar_brush, 10.0f + static_cast<float>(b) * 5.0f,
                        base_y - h, 3.2f, h);
      }
    }

    const float text_w = static_cast<float>(width_) - left_pad - 20.0f;
    const float avail_h = static_cast<float>(height_) - content_top - 4.0f;
    const bool has_trans = !translation_text_.empty();

    const float main_pt =
        is_taskbar ? min(font_size_ * 0.68f, has_trans ? 13.5f : 16.0f)
                   : font_size_;
    const float trans_pt =
        is_taskbar ? max(10.5f, main_pt - 2.5f) : max(13.0f, font_size_ * 0.65f);

    Gdiplus::Font main_font(&family, main_pt, Gdiplus::FontStyleBold,
                            Gdiplus::UnitPixel);
    Gdiplus::Font trans_font(&family, trans_pt, Gdiplus::FontStyleRegular,
                             Gdiplus::UnitPixel);

    Gdiplus::StringFormat fmt;
    fmt.SetAlignment(is_taskbar ? Gdiplus::StringAlignmentNear
                                : Gdiplus::StringAlignmentCenter);
    fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    fmt.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
    fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);

    Gdiplus::SolidBrush shadow_brush(Gdiplus::Color(185, 0, 0, 0));
    Gdiplus::SolidBrush base_brush(Gdiplus::Color(225, 240, 244, 248));
    Gdiplus::SolidBrush trans_brush(Gdiplus::Color(210, 210, 220, 232));

    const float main_h = has_trans ? avail_h * 0.58f : avail_h;
    const Gdiplus::RectF main_rect(left_pad, content_top, text_w, main_h);
    const Gdiplus::RectF main_shadow(left_pad + 1.2f, content_top + 1.4f,
                                     text_w, main_h);

    // Measure actual text bounds to compute accurate karaoke progress clip
    Gdiplus::RectF measured;
    g.MeasureString(main_text_.c_str(), -1, &main_font, main_rect, &fmt,
                    &measured);

    // 1) Shadow + base lyric
    g.DrawString(main_text_.c_str(), -1, &main_font, main_shadow, &fmt,
                 &shadow_brush);
    g.DrawString(main_text_.c_str(), -1, &main_font, main_rect, &fmt,
                 &base_brush);

    // 2) Karaoke progress sweep overlay (accent-tinted highlight clipped to exact progress)
    if (progress_ > 0.01f && measured.Width > 2.0f) {
      const float sweep_w = measured.Width * progress_;
      const Gdiplus::RectF clip_rect(measured.X, main_rect.Y, sweep_w,
                                     main_rect.Height);
      Gdiplus::GraphicsState state = g.Save();
      g.SetClip(clip_rect, Gdiplus::CombineModeIntersect);
      const BYTE kr = static_cast<BYTE>(min(255, static_cast<int>(lr) + 35));
      const BYTE kg = static_cast<BYTE>(min(255, static_cast<int>(lg) + 35));
      const BYTE kb = static_cast<BYTE>(min(255, static_cast<int>(lb) + 35));
      Gdiplus::LinearGradientBrush k_brush(
          Gdiplus::PointF(measured.X, main_rect.Y),
          Gdiplus::PointF(measured.X + max(20.0f, measured.Width), main_rect.Y),
          Gdiplus::Color(255, lr, lg, lb),
          Gdiplus::Color(255, kr, kg, kb));
      g.DrawString(main_text_.c_str(), -1, &main_font, main_rect, &fmt,
                   &k_brush);
      g.Restore(state);
    }

    // 3) Translation line
    if (has_trans) {
      const Gdiplus::RectF trans_rect(left_pad, content_top + main_h - 3.0f,
                                      text_w, avail_h * 0.42f);
      g.DrawString(translation_text_.c_str(), -1, &trans_font, trans_rect, &fmt,
                   &trans_brush);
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
      return locked_ ? HTTRANSPARENT : HTCLIENT;
    case WM_MOUSEMOVE: {
      if (!locked_) {
        if (!tracking_mouse_) {
          TRACKMOUSEEVENT tme = {};
          tme.cbSize = sizeof(TRACKMOUSEEVENT);
          tme.dwFlags = TME_LEAVE;
          tme.hwndTrack = hwnd;
          TrackMouseEvent(&tme);
          tracking_mouse_ = true;
        }
        const int x = GET_X_LPARAM(lparam);
        const int y = GET_Y_LPARAM(lparam);
        int hot = -1;
        POINT pt = {x, y};
        for (size_t i = 0; i < buttons_.size(); ++i) {
          if (PtInRect(&buttons_[i].rect, pt)) {
            hot = static_cast<int>(i);
            break;
          }
        }
        if (!hovered_ || hot != hovered_btn_index_) {
          hovered_ = true;
          hovered_btn_index_ = hot;
          RenderLayered();
        }
      }
      return 0;
    }
    case WM_MOUSELEAVE: {
      tracking_mouse_ = false;
      if (hovered_ || hovered_btn_index_ != -1) {
        hovered_ = false;
        hovered_btn_index_ = -1;
        RenderLayered();
      }
      return 0;
    }
    case WM_LBUTTONDOWN: {
      if (locked_) return 0;
      const int x = GET_X_LPARAM(lparam);
      const int y = GET_Y_LPARAM(lparam);
      const std::string action = HitTestButton(x, y);
      if (!action.empty()) {
        if (action_callback_) {
          action_callback_(action);
        }
        return 0;
      }
      ReleaseCapture();
      SendMessageW(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
      return 0;
    }
    case WM_TIMER: {
      if (wparam == kTaskbarKeepAliveTimerId && visible_) {
        if (mode_ == "taskbar") {
          SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0,
                       SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }
      }
      return 0;
    }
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
