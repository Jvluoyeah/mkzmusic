#include "app_name.h"
#include "desktop_lyrics_overlay.h"

#include <windowsx.h>

#include <algorithm>
#include <cmath>
#include <memory>

using std::max;
using std::min;
#include <gdiplus.h>

namespace {

constexpr wchar_t kLyricsWindowClass[] = L"MIKAZSUKI_DESKTOP_LYRICS_WND";
constexpr UINT_PTR kTaskbarSyncTimerId = 1001;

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

uint32_t ScaleArgbAlpha(uint32_t argb, float factor) {
  const uint32_t a = (argb >> 24) & 0xFFu;
  const uint32_t scaled = static_cast<uint32_t>(
      std::clamp(static_cast<int>(a * factor), 0, 255));
  return (scaled << 24) | (argb & 0x00FFFFFFu);
}

void FillPathWithColorOrGradient(Gdiplus::Graphics* g,
                                 const Gdiplus::GraphicsPath& path,
                                 const Gdiplus::RectF& fallback_rect,
                                 uint32_t start_argb,
                                 uint32_t end_argb,
                                 bool vertical_gradient) {
  const Gdiplus::Color c1(start_argb);
  const Gdiplus::Color c2(end_argb);
  if (start_argb == end_argb) {
    Gdiplus::SolidBrush brush(c1);
    g->FillPath(&brush, &path);
    return;
  }
  Gdiplus::RectF bounds;
  if (path.GetBounds(&bounds) != Gdiplus::Ok || bounds.Width < 1.0f ||
      bounds.Height < 1.0f) {
    bounds = fallback_rect;
  }
  if (bounds.Width < 1.0f || bounds.Height < 1.0f) {
    Gdiplus::SolidBrush brush(c1);
    g->FillPath(&brush, &path);
    return;
  }
  const Gdiplus::PointF p0 = vertical_gradient
      ? Gdiplus::PointF(bounds.X, bounds.Y - 0.5f)
      : Gdiplus::PointF(bounds.X - 0.5f, bounds.Y);
  const Gdiplus::PointF p1 = vertical_gradient
      ? Gdiplus::PointF(bounds.X, bounds.Y + bounds.Height + 0.5f)
      : Gdiplus::PointF(bounds.X + bounds.Width + 0.5f, bounds.Y);
  Gdiplus::LinearGradientBrush brush(p0, p1, c1, c2);
  brush.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
  g->FillPath(&brush, &path);
}

void DrawOutlinedText(Gdiplus::Graphics* g, const std::wstring& text,
                      const Gdiplus::FontFamily& family, int font_style,
                      float em_size, const Gdiplus::RectF& rect,
                      const Gdiplus::StringFormat& fmt,
                      uint32_t fill_start_argb, uint32_t fill_end_argb,
                      bool vertical_gradient,
                      const Gdiplus::Color& outline_color,
                      float outline_width) {
  if (text.empty()) return;
  Gdiplus::GraphicsPath path;
  path.AddString(text.c_str(), -1, &family, font_style, em_size, rect, &fmt);

  // Soft drop shadow
  Gdiplus::Matrix shadow_mat;
  shadow_mat.Translate(1.4f, 1.8f);
  Gdiplus::GraphicsPath shadow_path;
  shadow_path.AddPath(&path, FALSE);
  shadow_path.Transform(&shadow_mat);
  Gdiplus::SolidBrush shadow_brush(Gdiplus::Color(150, 0, 0, 0));
  g->FillPath(&shadow_brush, &shadow_path);

  // Crisp stroke outline so frameless text is readable on both light and dark wallpapers
  if (outline_color.GetAlpha() > 0 && outline_width > 0.0f) {
    Gdiplus::Pen outline_pen(outline_color, outline_width);
    outline_pen.SetLineJoin(Gdiplus::LineJoinRound);
    g->DrawPath(&outline_pen, &path);
  }

  FillPathWithColorOrGradient(g, path, rect, fill_start_argb, fill_end_argb,
                              vertical_gradient);
}

void DrawToolbarVectorIcon(Gdiplus::Graphics* g, const Gdiplus::RectF& rect,
                           const char* action, bool playing) {
  const float cx = rect.X + rect.Width * 0.5f;
  const float cy = rect.Y + rect.Height * 0.5f;
  const float min_side = rect.Width < rect.Height ? rect.Width : rect.Height;
  const float s = min_side * 0.24f;

  Gdiplus::SolidBrush brush(Gdiplus::Color(245, 255, 255, 255));
  Gdiplus::Pen pen(Gdiplus::Color(245, 255, 255, 255), 1.7f);
  pen.SetStartCap(Gdiplus::LineCapRound);
  pen.SetEndCap(Gdiplus::LineCapRound);
  pen.SetLineJoin(Gdiplus::LineJoinRound);

  const std::string key(action);
  if (key == "prev") {
    g->FillRectangle(&brush, cx - s * 1.15f, cy - s * 0.95f, s * 0.34f,
                     s * 1.9f);
    const Gdiplus::PointF pts[3] = {
        {cx - s * 0.55f, cy},
        {cx + s * 1.05f, cy - s * 0.95f},
        {cx + s * 1.05f, cy + s * 0.95f},
    };
    g->FillPolygon(&brush, pts, 3);
  } else if (key == "toggle") {
    if (playing) {
      g->FillRectangle(&brush, cx - s * 0.85f, cy - s * 0.95f, s * 0.52f,
                       s * 1.9f);
      g->FillRectangle(&brush, cx + s * 0.33f, cy - s * 0.95f, s * 0.52f,
                       s * 1.9f);
    } else {
      const Gdiplus::PointF pts[3] = {
          {cx - s * 0.65f, cy - s * 1.0f},
          {cx + s * 1.05f, cy},
          {cx - s * 0.65f, cy + s * 1.0f},
      };
      g->FillPolygon(&brush, pts, 3);
    }
  } else if (key == "next") {
    const Gdiplus::PointF pts[3] = {
        {cx - s * 1.05f, cy - s * 0.95f},
        {cx + s * 0.55f, cy},
        {cx - s * 1.05f, cy + s * 0.95f},
    };
    g->FillPolygon(&brush, pts, 3);
    g->FillRectangle(&brush, cx + s * 0.81f, cy - s * 0.95f, s * 0.34f,
                     s * 1.9f);
  } else if (key == "toggleMode") {
    // Downward arrow into taskbar bar
    g->DrawLine(&pen, cx, cy - s * 0.95f, cx, cy + s * 0.35f);
    g->DrawLine(&pen, cx - s * 0.55f, cy - s * 0.15f, cx, cy + s * 0.4f);
    g->DrawLine(&pen, cx + s * 0.55f, cy - s * 0.15f, cx, cy + s * 0.4f);
    g->FillRectangle(&brush, cx - s * 0.95f, cy + s * 0.72f, s * 1.9f,
                     s * 0.32f);
  } else if (key == "lock") {
    // Padlock shackle and rounded body
    g->DrawArc(&pen, cx - s * 0.52f, cy - s * 0.82f, s * 1.04f, s * 1.04f,
               180.0f, 180.0f);
    Gdiplus::GraphicsPath body;
    AddRoundedRectPath(
        &body,
        Gdiplus::RectF(cx - s * 0.82f, cy - s * 0.2f, s * 1.64f, s * 1.25f),
        2.0f);
    g->FillPath(&brush, &body);
  } else if (key == "close") {
    g->DrawLine(&pen, cx - s * 0.78f, cy - s * 0.78f, cx + s * 0.78f,
                cy + s * 0.78f);
    g->DrawLine(&pen, cx + s * 0.78f, cy - s * 0.78f, cx - s * 0.78f,
                cy + s * 0.78f);
  }
}

}  // namespace

DesktopLyricsOverlay::DesktopLyricsOverlay() {
  Gdiplus::GdiplusStartupInput input;
  Gdiplus::GdiplusStartup(&gdiplus_token_, &input, nullptr);
}

DesktopLyricsOverlay::~DesktopLyricsOverlay() {
  if (hwnd_) {
    if (IsWindow(hwnd_)) {
      KillTimer(hwnd_, kTaskbarSyncTimerId);
      if (is_embedded_in_taskbar_) {
        SetParent(hwnd_, nullptr);
        is_embedded_in_taskbar_ = false;
      }
      DestroyWindow(hwnd_);
    }
    hwnd_ = nullptr;
    taskbar_hwnd_ = nullptr;
    is_embedded_in_taskbar_ = false;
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
  if (hwnd_) {
    if (IsWindow(hwnd_)) return true;
    hwnd_ = nullptr;
    taskbar_hwnd_ = nullptr;
    is_embedded_in_taskbar_ = false;
    hovered_ = false;
    tracking_mouse_ = false;
    dragging_taskbar_ = false;
  }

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
                          AppDisplayName(), WS_POPUP, 0, 0,
                          width_, height_, nullptr, nullptr,
                          GetModuleHandleW(nullptr), this);
  if (!hwnd_) return false;

  AttachOrDetachTaskbar();
  ApplyModeAndPosition();
  return true;
}

void DesktopLyricsOverlay::AttachOrDetachTaskbar() {
  if (!hwnd_) return;
  const bool want_taskbar = (mode_ == "taskbar");

  if (want_taskbar) {
    HWND tb = FindWindowW(L"Shell_TrayWnd", nullptr);
    if (tb && (!is_embedded_in_taskbar_ || taskbar_hwnd_ != tb)) {
      taskbar_hwnd_ = tb;
      LONG_PTR style = GetWindowLongPtrW(hwnd_, GWL_STYLE);
      style &= ~static_cast<LONG_PTR>(WS_POPUP);
      style |= (WS_CHILD | WS_CLIPSIBLINGS);
      SetWindowLongPtrW(hwnd_, GWL_STYLE, style);

      LONG_PTR ex_style = GetWindowLongPtrW(hwnd_, GWL_EXSTYLE);
      ex_style &= ~static_cast<LONG_PTR>(WS_EX_TOPMOST);
      ex_style |= (WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE);
      if (locked_) {
        ex_style |= WS_EX_TRANSPARENT;
      } else {
        ex_style &= ~static_cast<LONG_PTR>(WS_EX_TRANSPARENT);
      }
      SetWindowLongPtrW(hwnd_, GWL_EXSTYLE, ex_style);

      SetParent(hwnd_, taskbar_hwnd_);
      is_embedded_in_taskbar_ = true;
    }
  } else if (is_embedded_in_taskbar_) {
    SetParent(hwnd_, nullptr);
    taskbar_hwnd_ = nullptr;
    is_embedded_in_taskbar_ = false;

    LONG_PTR style = GetWindowLongPtrW(hwnd_, GWL_STYLE);
    style &= ~static_cast<LONG_PTR>(WS_CHILD | WS_CLIPSIBLINGS);
    style |= WS_POPUP;
    SetWindowLongPtrW(hwnd_, GWL_STYLE, style);

    UpdateExtendedStyle();
  }
}

void DesktopLyricsOverlay::Show() {
  if (!EnsureWindow()) return;
  visible_ = true;
  AttachOrDetachTaskbar();
  UpdateExtendedStyle();
  ApplyModeAndPosition();
  RenderLayered();
  ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
  if (!is_embedded_in_taskbar_) {
    SetWindowPos(hwnd_, HWND_TOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
  }
  SetTimer(hwnd_, kTaskbarSyncTimerId, 1200, nullptr);
}

void DesktopLyricsOverlay::Hide() {
  visible_ = false;
  hovered_ = false;
  tracking_mouse_ = false;
  dragging_taskbar_ = false;
  if (hwnd_ && IsWindow(hwnd_)) {
    KillTimer(hwnd_, kTaskbarSyncTimerId);
    ShowWindow(hwnd_, SW_HIDE);
  }
}

void DesktopLyricsOverlay::OnTaskbarCreated() {
  if (!visible_ || mode_ != "taskbar") return;
  if (hwnd_ && !IsWindow(hwnd_)) {
    hwnd_ = nullptr;
    taskbar_hwnd_ = nullptr;
    is_embedded_in_taskbar_ = false;
  }
  if (!EnsureWindow()) return;
  AttachOrDetachTaskbar();
  UpdateExtendedStyle();
  ApplyModeAndPosition();
  RenderLayered();
  ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
  SetTimer(hwnd_, kTaskbarSyncTimerId, 1200, nullptr);
}

std::vector<std::string> DesktopLyricsOverlay::SystemFonts() const {
  Gdiplus::InstalledFontCollection installed;
  const int count = installed.GetFamilyCount();
  std::vector<std::string> names;
  if (count <= 0) return names;
  auto families = std::make_unique<Gdiplus::FontFamily[]>(count);
  int found = 0;
  installed.GetFamilies(count, families.get(), &found);
  for (int i = 0; i < found; ++i) {
    wchar_t name[LF_FACESIZE] = {};
    if (families[i].GetFamilyName(name) != Gdiplus::Ok || !name[0] ||
        name[0] == L'@' || !families[i].IsStyleAvailable(Gdiplus::FontStyleRegular)) continue;
    char utf8[LF_FACESIZE * 4] = {};
    if (WideCharToMultiByte(CP_UTF8, 0, name, -1, utf8, sizeof(utf8), nullptr, nullptr))
      names.emplace_back(utf8);
  }
  return names;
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
                                  uint32_t accent_argb, const std::wstring& font, uint32_t outline,
                                  int taskbar_percent, int width_percent, int cross_size,
                                  uint32_t played_start, uint32_t played_end,
                                  uint32_t unplayed_start, uint32_t unplayed_end,
                                  bool gradient_vertical) {
  const bool width_changed = width_percent_ != width_percent || cross_size_ != cross_size;
  cross_size_ = std::clamp(cross_size, 0, 360);
  width_percent_ = std::clamp(width_percent, 0, 100);
  taskbar_percent_ = std::clamp(taskbar_percent, 30, 60);
  font_ = font;
  outline_ = outline;
  const bool mode_changed = (mode_ != mode);
  const bool lock_changed = (locked_ != locked);
  const bool size_changed = (std::abs(font_size_ - font_size) > 0.2f);

  main_text_ = main_text.empty() ? AppDisplayName() : main_text;
  translation_text_ = translation_text;
  mode_ = mode.empty() ? "floating" : mode;
  locked_ = locked;
  playing_ = playing;
  progress_ = std::clamp(progress, 0.0f, 1.0f);
  font_size_ = std::clamp(font_size, 14.0f, 60.0f);
  accent_argb_ = accent_argb;

  if (played_start != 0 || played_end != 0) {
    played_start_argb_ = played_start != 0 ? played_start : played_end;
    played_end_argb_ = played_end != 0 ? played_end : played_start;
  } else {
    const uint32_t ar = (accent_argb_ >> 16) & 0xFFu;
    const uint32_t ag = (accent_argb_ >> 8) & 0xFFu;
    const uint32_t ab = accent_argb_ & 0xFFu;
    const uint32_t lr = min(255u, ar + 50u);
    const uint32_t lg = min(255u, ag + 50u);
    const uint32_t lb = min(255u, ab + 50u);
    const uint32_t kr = min(255u, lr + 35u);
    const uint32_t kg = min(255u, lg + 35u);
    const uint32_t kb = min(255u, lb + 35u);
    played_start_argb_ = 0xFF000000u | (lr << 16) | (lg << 8) | lb;
    played_end_argb_ = 0xFF000000u | (kr << 16) | (kg << 8) | kb;
  }
  if (unplayed_start != 0 || unplayed_end != 0) {
    unplayed_start_argb_ = unplayed_start != 0 ? unplayed_start : unplayed_end;
    unplayed_end_argb_ = unplayed_end != 0 ? unplayed_end : unplayed_start;
  } else {
    unplayed_start_argb_ = 0xF5FAFCFFu;
    unplayed_end_argb_ = 0xF5FAFCFFu;
  }
  gradient_vertical_ = gradient_vertical;
  if (playing_) {
    anim_tick_++;
  }

  if (!visible_) return;
  if (!EnsureWindow()) return;

  if (mode_changed) {
    AttachOrDetachTaskbar();
  }
  if (lock_changed || mode_changed) {
    if (locked_) {
      hovered_ = false;
      hovered_btn_index_ = -1;
    }
    UpdateExtendedStyle();
  }
  if (mode_changed || size_changed || width_changed) {
    ApplyModeAndPosition();
  }
  RenderLayered();
}

void DesktopLyricsOverlay::UpdateExtendedStyle() {
  if (!hwnd_) return;
  LONG_PTR ex_style = GetWindowLongPtrW(hwnd_, GWL_EXSTYLE);
  ex_style |= (WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE);
  if (is_embedded_in_taskbar_) {
    ex_style &= ~static_cast<LONG_PTR>(WS_EX_TOPMOST);
  } else {
    ex_style |= WS_EX_TOPMOST;
  }
  if (locked_) {
    ex_style |= WS_EX_TRANSPARENT;
  } else {
    ex_style &= ~static_cast<LONG_PTR>(WS_EX_TRANSPARENT);
  }
  SetWindowLongPtrW(hwnd_, GWL_EXSTYLE, ex_style);
}

void DesktopLyricsOverlay::ApplyModeAndPosition() {
  if (!hwnd_) return;

  if (mode_ == "taskbar" && is_embedded_in_taskbar_ && taskbar_hwnd_) {
    RECT tb_client = {};
    if (!GetClientRect(taskbar_hwnd_, &tb_client)) return;
    const int tb_w = tb_client.right - tb_client.left;
    const int tb_h = tb_client.bottom - tb_client.top;
    if (tb_w < 1 || tb_h < 1) return;
    taskbar_width_ = tb_w;
    taskbar_height_ = tb_h;
    const int requested = width_percent_ > 0
        ? max(140, tb_w * width_percent_ / 100)
        : min(max(440, tb_h * 14), max(280, tb_w * 35 / 100));
    width_ = min(max(1, tb_w - 12), requested);
    height_ = max(1, tb_h - 2);
    const int x = std::clamp(taskbar_x_, 6, max(6, tb_w - width_ - 6));
    const int y = (tb_h - height_) / 2;

    SetWindowPos(hwnd_, HWND_TOP, x, y, width_, height_,
                 SWP_NOACTIVATE | SWP_FRAMECHANGED);
    return;
  }

  const bool vertical = mode_ == "vertical";
  const POINT preferred = vertical ? (has_vertical_ ? vertical_pos_ : POINT{0, 0})
      : has_custom_floating_pos_
      ? POINT{floating_x_, floating_y_} : POINT{0, 0};
  MONITORINFO monitor = {};
  monitor.cbSize = sizeof(monitor);
  if (!GetMonitorInfoW(MonitorFromPoint(preferred, MONITOR_DEFAULTTONEAREST),
                       &monitor)) return;
  const RECT& work_area = monitor.rcWork;
  const int left = work_area.left;
  const int top = work_area.top;
  const int screen_w = work_area.right - left;
  if (vertical) {
    const int screen_h = work_area.bottom - top;
    const int minimum = max(110, static_cast<int>(font_size_ * 2.1f) + 12);
    width_ = min(screen_w, max(minimum, cross_size_ ? cross_size_ :
        static_cast<int>(font_size_ * 2.6f) + 18));
    height_ = min(screen_h, max(160, screen_h * (width_percent_ ? width_percent_ : 65) / 100));
    const int x = has_vertical_ ? vertical_pos_.x : left + screen_w - width_ - 32;
    const int y = has_vertical_ ? vertical_pos_.y : top + (screen_h - height_) / 2;
    SetWindowPos(hwnd_, HWND_TOPMOST, std::clamp(x, left, left + screen_w - width_),
                 std::clamp(y, top, top + screen_h - height_), width_, height_,
                 SWP_NOACTIVATE | SWP_FRAMECHANGED);
    return;
  }
  const int requested = width_percent_ > 0
      ? max(240, screen_w * width_percent_ / 100)
      : min(860, max(560, screen_w * 52 / 100));
  width_ = min(screen_w, requested);
  const int minimum = static_cast<int>(font_size_ * 2.45f) + 40;
  height_ = min(static_cast<int>(work_area.bottom - top), max(minimum,
      cross_size_ ? cross_size_ : static_cast<int>(font_size_ * 3.5f) + 52));
  if (!has_custom_floating_pos_) {
    floating_x_ = left + (screen_w - width_) / 2;
    floating_y_ = static_cast<int>(work_area.bottom) - height_ - 32;
  }
  const int x = std::clamp(floating_x_, left, left + screen_w - width_);
  const int y = std::clamp(floating_y_, top,
      max(top, static_cast<int>(work_area.bottom) - height_));
  SetWindowPos(hwnd_, HWND_TOPMOST, x, y, width_, height_,
               SWP_NOACTIVATE | SWP_FRAMECHANGED);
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
  if (!hwnd_ || !IsWindow(hwnd_) || width_ <= 0 || height_ <= 0) return;

  buttons_.clear();

  HDC screen_dc = GetDC(nullptr);
  if (!screen_dc) return;
  HDC mem_dc = CreateCompatibleDC(screen_dc);
  if (!mem_dc) {
    ReleaseDC(nullptr, screen_dc);
    return;
  }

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
  if (!dib) {
    DeleteDC(mem_dc);
    ReleaseDC(nullptr, screen_dc);
    return;
  }
  HGDIOBJ old_bmp = SelectObject(mem_dc, dib);

  {
    Gdiplus::Graphics g(mem_dc);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    // Fully transparent canvas -- NO black background box!
    g.Clear(Gdiplus::Color(0, 0, 0, 0));

    const uint32_t ui_accent = played_end_argb_;
    const BYTE ar = static_cast<BYTE>((ui_accent >> 16) & 0xFF);
    const BYTE ag = static_cast<BYTE>((ui_accent >> 8) & 0xFF);
    const BYTE ab = static_cast<BYTE>(ui_accent & 0xFF);
    const BYTE lr = static_cast<BYTE>((played_start_argb_ >> 16) & 0xFF);
    const BYTE lg = static_cast<BYTE>((played_start_argb_ >> 8) & 0xFF);
    const BYTE lb = static_cast<BYTE>(played_start_argb_ & 0xFF);

    const bool is_taskbar =
        (mode_ == "taskbar" && is_embedded_in_taskbar_ && taskbar_height_ > 0);
    const bool show_toolbar = (!is_taskbar && !locked_ && hovered_);

    // Subtle hover pill ONLY when hovering in unlocked mode (completely invisible otherwise!)
    if (!locked_ && hovered_) {
      const Gdiplus::RectF hover_rect(2.0f, 2.0f, static_cast<float>(width_ - 4),
                                      static_cast<float>(height_ - 4));
      Gdiplus::GraphicsPath hp;
      AddRoundedRectPath(&hp, hover_rect, is_taskbar ? 8.0f : 18.0f);
      Gdiplus::SolidBrush hb(Gdiplus::Color(is_taskbar ? 55 : 42, 20, 22, 28));
      g.FillPath(&hb, &hp);
      Gdiplus::Pen hpen(Gdiplus::Color(85, lr, lg, lb), 1.0f);
      g.DrawPath(&hpen, &hp);
    }

    Gdiplus::FontFamily fallback(L"Microsoft YaHei UI");
    Gdiplus::FontFamily selected(font_.c_str());
    const auto& family = selected.IsAvailable() ? selected : fallback;
    const bool vertical = mode_ == "vertical";
    const int main_style = family.IsStyleAvailable(Gdiplus::FontStyleBold)
        ? Gdiplus::FontStyleBold : Gdiplus::FontStyleRegular;
    float content_top = is_taskbar ? 0.0f : (vertical ? 61.0f : 30.0f);
    if (show_toolbar) {
      const char* actions[] = {
          "prev", "toggle", "next", "toggleMode", "lock", "close",
      };
      constexpr int count = 6;
      const int columns = vertical ? 3 : count;
      const int btn_w = vertical ? 26 : 30;
      const int btn_h = 22;
      const int gap = 6;
      const int total_w = columns * btn_w + (columns - 1) * gap;
      const int left = (width_ - total_w) / 2;

      // Compact floating toolbar pill behind buttons only
      Gdiplus::RectF bar_r(static_cast<float>(left - 8), 2.0f,
                           static_cast<float>(total_w + 16), vertical ? 56.0f : 28.0f);
      Gdiplus::GraphicsPath bar_p;
      AddRoundedRectPath(&bar_p, bar_r, 14.0f);
      Gdiplus::SolidBrush bar_b(Gdiplus::Color(155, 18, 20, 26));
      g.FillPath(&bar_b, &bar_p);

      for (int i = 0; i < count; ++i) {
        const int bx = left + i % columns * (btn_w + gap);
        const int by = 5 + i / columns * (btn_h + gap);
        RECT r = {bx, by, bx + btn_w, by + btn_h};
        buttons_.push_back({r, actions[i]});

        const bool is_hot = (i == hovered_btn_index_);
        Gdiplus::RectF br(static_cast<float>(bx), static_cast<float>(by),
                          static_cast<float>(btn_w), static_cast<float>(btn_h));
        Gdiplus::GraphicsPath bp;
        AddRoundedRectPath(&bp, br, 8.0f);
        Gdiplus::SolidBrush bb(is_hot ? Gdiplus::Color(220, ar, ag, ab)
                                      : Gdiplus::Color(45, 255, 255, 255));
        g.FillPath(&bb, &bp);

        DrawToolbarVectorIcon(&g, br, actions[i], playing_);
      }
    }

    // Animated 3-bar accent equalizer wave directly embedded in taskbar
    float left_pad = is_taskbar ? 26.0f : 18.0f;
    if (is_taskbar) {
      const float base_y = static_cast<float>(height_) * 0.72f;
      const float max_h = static_cast<float>(height_) * 0.44f;
      Gdiplus::LinearGradientBrush bar_brush(
          Gdiplus::PointF(6.0f, base_y - max_h),
          Gdiplus::PointF(6.0f, base_y),
          Gdiplus::Color(245, lr, lg, lb),
          Gdiplus::Color(245, ar, ag, ab));
      for (int b = 0; b < 3; ++b) {
        const float phase =
            playing_ ? std::sin(static_cast<float>(anim_tick_) * 0.55f +
                                static_cast<float>(b) * 1.4f) *
                               0.5f +
                           0.5f
                     : 0.25f;
        const float h = max(4.0f, max_h * (0.28f + 0.72f * phase));
        g.FillRectangle(&bar_brush, 6.0f + static_cast<float>(b) * 5.0f,
                        base_y - h, 3.0f, h);
      }
    }

    const float text_w = static_cast<float>(width_) - left_pad - 12.0f;
    const float avail_h = static_cast<float>(height_) - content_top - 2.0f;
    const bool has_trans = !translation_text_.empty();

    const float main_pt = is_taskbar
        ? min(avail_h * 0.65f, taskbar_height_ * taskbar_percent_ / 100.0f)
        : font_size_;
    const float trans_pt = is_taskbar ? main_pt * 0.92f
                                      : max(13.5f, font_size_ * 0.62f);

    if (vertical) {
      // Each newline delimits one grapheme, including combining characters.
      Gdiplus::StringFormat cell;
      cell.SetAlignment(Gdiplus::StringAlignmentCenter);
      cell.SetLineAlignment(Gdiplus::StringAlignmentCenter);
      cell.SetFormatFlags(Gdiplus::StringFormatFlagsNoClip | Gdiplus::StringFormatFlagsNoWrap);
      const auto column = [&](const std::wstring& text, float cx, float em, bool primary) {
        const float count = 1.0f + static_cast<float>(std::count(text.begin(), text.end(), L'\n'));
        const float area = avail_h - 6;
        const float pitch = std::clamp(area / count, em * 0.94f, em * 1.22f);
        const float extent = pitch * count;
        const float start = content_top + max(0.0f, (area - extent) / 2) -
            std::clamp(progress_ * extent - area / 2, 0.0f, max(0.0f, extent - area));
        const float size = min(em, pitch * 0.91f);
        const auto saved = g.Save();
        g.SetClip(Gdiplus::RectF(0, content_top, static_cast<float>(width_), area));
        float y = start + pitch / 2;
        for (size_t pos = 0; pos < text.size() && y < content_top + area + pitch; y += pitch) {
          const size_t end = min(text.size(), text.find(L'\n', pos));
          const auto glyph = text.substr(pos, end - pos);
          pos = end + 1;
          if (y < content_top - pitch || glyph.empty() || glyph == L" ") continue;
          const Gdiplus::RectF rect(cx - em, y - em, em * 2, em * 2);
          const uint32_t base_s = primary
              ? unplayed_start_argb_
              : ScaleArgbAlpha(unplayed_start_argb_, 0.90f);
          const uint32_t base_e = primary
              ? unplayed_end_argb_
              : ScaleArgbAlpha(unplayed_end_argb_, 0.90f);
          DrawOutlinedText(&g, glyph, family, primary ? main_style : Gdiplus::FontStyleRegular,
                           size, rect, cell, base_s, base_e, gradient_vertical_,
                           Gdiplus::Color(outline_), primary ? 3.0f : 2.2f);
          const float through = start + progress_ * extent - rect.Y;
          if (primary && through > 0 && progress_ > 0) {
            const auto state = g.Save();
            g.SetClip(Gdiplus::RectF(rect.X, rect.Y, rect.Width, through),
                      Gdiplus::CombineModeIntersect);
            Gdiplus::GraphicsPath path;
            path.AddString(glyph.c_str(), -1, &family, main_style, size, rect, &cell);
            FillPathWithColorOrGradient(&g, path, rect, played_start_argb_,
                                        played_end_argb_, gradient_vertical_);
            g.Restore(state);
          }
        }
        g.Restore(saved);
      };
      const float center = width_ * 0.5f;
      const float gap = 3 + max(0.0f, width_ - max(110.0f, font_size_ * 2.6f + 18)) * 0.18f;
      column(main_text_, center + (has_trans ? trans_pt * 0.62f + gap : 0), main_pt, true);
      if (has_trans) column(translation_text_, center - main_pt * 0.62f - gap, trans_pt, false);
    } else {
      Gdiplus::StringFormat fmt;
      fmt.SetAlignment(is_taskbar ? Gdiplus::StringAlignmentNear
                                  : Gdiplus::StringAlignmentCenter);
      fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
      fmt.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
      fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);

      const float main_h = has_trans && !is_taskbar ? avail_h * 0.58f : avail_h;
      Gdiplus::RectF main_rect(left_pad, content_top, text_w, main_h);
      Gdiplus::RectF trans_rect(left_pad, content_top + main_h - 2.0f,
                                text_w, avail_h * 0.42f);
      Gdiplus::Font measure_font(&family, main_pt, main_style,
                                 Gdiplus::UnitPixel);
      if (is_taskbar && has_trans && text_w > 40.0f) {
        // Measure untrimmed runs so a short line leaves room for its neighbour.
        Gdiplus::Font translation_font(&family, trans_pt,
            Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);
        Gdiplus::RectF original, translated;
        const Gdiplus::PointF origin(0.0f, 0.0f);
        g.MeasureString(main_text_.c_str(), -1, &measure_font, origin, &original);
        g.MeasureString(translation_text_.c_str(), -1, &translation_font, origin,
                        &translated);
        const float gap = min(text_w * 0.08f, max(12.0f, main_pt * 0.85f));
        const float space = text_w - gap;
        const float wanted = original.Width + 3.0f;
        const float reserve = min(space * 0.43f, translated.Width + 3.0f);
        main_rect.Width = min(wanted, space - reserve);
        trans_rect = Gdiplus::RectF(left_pad + main_rect.Width + gap,
                                    content_top, space - main_rect.Width, main_h);
        const float divider = left_pad + main_rect.Width + gap / 2.0f;
        Gdiplus::Pen separator(Gdiplus::Color(165, 235, 239, 248), 1.4f);
        g.DrawLine(&separator, divider, avail_h * 0.32f, divider, avail_h * 0.68f);
      }

      // Measure the visible original only for karaoke progress clipping.
      Gdiplus::RectF measured;
      g.MeasureString(main_text_.c_str(), -1, &measure_font, main_rect, &fmt,
                      &measured);

      // 1) Crisp frameless outlined base lyric
      DrawOutlinedText(&g, main_text_, family, main_style, main_pt,
                       main_rect, fmt, unplayed_start_argb_, unplayed_end_argb_,
                       gradient_vertical_, Gdiplus::Color(outline_),
                       is_taskbar ? 1.8f : 3.0f);

      // 2) Karaoke progress sweep overlay
      if (progress_ > 0.01f && measured.Width > 2.0f) {
        const float sweep_w = measured.Width * progress_;
        const Gdiplus::RectF clip_rect(measured.X, main_rect.Y, sweep_w,
                                       main_rect.Height);
        Gdiplus::GraphicsState state = g.Save();
        g.SetClip(clip_rect, Gdiplus::CombineModeIntersect);

        Gdiplus::GraphicsPath k_path;
        k_path.AddString(main_text_.c_str(), -1, &family, main_style,
                         main_pt, main_rect, &fmt);

        FillPathWithColorOrGradient(&g, k_path, measured, played_start_argb_,
                                    played_end_argb_, gradient_vertical_);
        g.Restore(state);
      }

      // 3) Outlined frameless translation line
      if (has_trans && (!is_taskbar || text_w > 40.0f)) {
        DrawOutlinedText(&g, translation_text_, family, Gdiplus::FontStyleRegular,
                         trans_pt, trans_rect, fmt,
                         ScaleArgbAlpha(unplayed_start_argb_, 0.90f),
                         ScaleArgbAlpha(unplayed_end_argb_, 0.90f),
                         gradient_vertical_, Gdiplus::Color(outline_),
                         is_taskbar ? 1.4f : 2.2f);
      }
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
        if (dragging_taskbar_ && is_embedded_in_taskbar_) {
          POINT cursor = {};
          GetCursorPos(&cursor);
          taskbar_x_ = std::clamp(drag_start_taskbar_x_ +
              static_cast<int>(cursor.x) - drag_start_mouse_x_, 6,
              max(6, taskbar_width_ - width_ - 6));
          ApplyModeAndPosition();
          return 0;
        }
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
      if (is_embedded_in_taskbar_) {
        POINT cursor = {};
        GetCursorPos(&cursor);
        dragging_taskbar_ = true;
        drag_start_mouse_x_ = cursor.x;
        drag_start_taskbar_x_ = std::clamp(taskbar_x_, 6,
            max(6, taskbar_width_ - width_ - 6));
        SetCapture(hwnd);
        return 0;
      }
      ReleaseCapture();
      SendMessageW(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
      return 0;
    }
    case WM_CAPTURECHANGED:
    case WM_LBUTTONUP: {
      if (dragging_taskbar_) {
        dragging_taskbar_ = false;
        if (GetCapture() == hwnd) ReleaseCapture();
        if (action_callback_) action_callback_("moved");
      }
      return 0;
    }
    case WM_TIMER: {
      if (wparam == kTaskbarSyncTimerId && visible_ && mode_ == "taskbar") {
        HWND tb = FindWindowW(L"Shell_TrayWnd", nullptr);
        RECT bounds = {};
        if (tb && GetClientRect(tb, &bounds) &&
            (tb != taskbar_hwnd_ || bounds.right != taskbar_width_ ||
             bounds.bottom != taskbar_height_)) {
          if (tb != taskbar_hwnd_) AttachOrDetachTaskbar();
          ApplyModeAndPosition();
          RenderLayered();
        }
      }
      return 0;
    }
    case WM_EXITSIZEMOVE: {
      if (!is_embedded_in_taskbar_) {
        RECT rect = {};
        if (GetWindowRect(hwnd, &rect)) {
          if (mode_ == "vertical") {
            SetVerticalPosition(rect.left, rect.top);
          } else {
            floating_x_ = rect.left;
            floating_y_ = rect.top;
            has_custom_floating_pos_ = true;
          }
          ApplyModeAndPosition();
          RenderLayered();
          if (action_callback_) action_callback_("moved");
        }
      }
      return 0;
    }
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;
    case WM_NCDESTROY: {
      if (hwnd == hwnd_) {
        KillTimer(hwnd, kTaskbarSyncTimerId);
        hwnd_ = nullptr;
        taskbar_hwnd_ = nullptr;
        is_embedded_in_taskbar_ = false;
        hovered_ = false;
        tracking_mouse_ = false;
        dragging_taskbar_ = false;
      }
      SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
      return DefWindowProcW(hwnd, message, wparam, lparam);
    }
    default:
      return DefWindowProcW(hwnd, message, wparam, lparam);
  }
}
