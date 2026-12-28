#include "desktop_lyrics_overlay.h"

#include <gtk-layer-shell/gtk-layer-shell.h>
#include <pango/pangocairo.h>

#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

constexpr char kLyricsChannelName[] = "mikazsuki/desktop_lyrics";
constexpr int kToolbarHeight = 34;

double ClampDouble(double v, double lo, double hi) {
  return std::max(lo, std::min(hi, v));
}

int ClampInt(int v, int lo, int hi) {
  return std::max(lo, std::min(hi, v));
}

void DrawRoundedRect(cairo_t* cr,
                     double x,
                     double y,
                     double w,
                     double h,
                     double r) {
  const double radius = std::min(r, std::min(w, h) * 0.5);
  const double pi = 3.14159265358979323846;
  cairo_new_sub_path(cr);
  cairo_arc(cr, x + w - radius, y + radius, radius, -pi / 2.0, 0.0);
  cairo_arc(cr, x + w - radius, y + h - radius, radius, 0.0, pi / 2.0);
  cairo_arc(cr, x + radius, y + h - radius, radius, pi / 2.0, pi);
  cairo_arc(cr, x + radius, y + radius, radius, pi, 3.0 * pi / 2.0);
  cairo_close_path(cr);
}

void ArgbToRgba(uint32_t argb, double* r, double* g, double* b, double* a) {
  *a = static_cast<double>((argb >> 24) & 0xFF) / 255.0;
  *r = static_cast<double>((argb >> 16) & 0xFF) / 255.0;
  *g = static_cast<double>((argb >> 8) & 0xFF) / 255.0;
  *b = static_cast<double>(argb & 0xFF) / 255.0;
}

struct CalibratedOutline {
  double r;
  double g;
  double b;
  double a;
  double width;
};

CalibratedOutline CalibrateOutline(uint32_t argb, double base_width) {
  double r, g, b, a;
  ArgbToRgba(argb, &r, &g, &b, &a);
  if (a <= 0.01 || base_width <= 0.0) {
    return {0.0, 0.0, 0.0, 0.0, 0.0};
  }
  const double lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  if (lum <= 0.42) {
    return {r, g, b, a, base_width};
  }
  const double t = ClampDouble((lum - 0.42) / 0.58, 0.0, 1.0);
  const double max_a = ClampDouble((255.0 - 71.0 * t) / 255.0, 0.62, 1.0);
  return {r, g, b, std::min(a, max_a), base_width * (1.0 - 0.22 * t)};
}

enum class VerticalRunKind { kUpright, kRotatedPunct, kSideways, kSpace };

struct VerticalRun {
  std::string text;
  VerticalRunKind kind;
  double advance;
  double layout_w;
  double layout_h;
};

uint32_t FirstCodePointUtf8(const std::string& s) {
  if (s.empty()) return 0u;
  const unsigned char b0 = static_cast<unsigned char>(s[0]);
  if (b0 < 0x80u) return b0;
  if ((b0 & 0xE0u) == 0xC0u && s.size() >= 2) {
    return ((b0 & 0x1Fu) << 6) | (static_cast<unsigned char>(s[1]) & 0x3Fu);
  }
  if ((b0 & 0xF0u) == 0xE0u && s.size() >= 3) {
    return ((b0 & 0x0Fu) << 12) |
           ((static_cast<unsigned char>(s[1]) & 0x3Fu) << 6) |
           (static_cast<unsigned char>(s[2]) & 0x3Fu);
  }
  if ((b0 & 0xF8u) == 0xF0u && s.size() >= 4) {
    return ((b0 & 0x07u) << 18) |
           ((static_cast<unsigned char>(s[1]) & 0x3Fu) << 12) |
           ((static_cast<unsigned char>(s[2]) & 0x3Fu) << 6) |
           (static_cast<unsigned char>(s[3]) & 0x3Fu);
  }
  return b0;
}

bool IsVerticalSpace(uint32_t cp) {
  return cp == 0x20u || cp == 0x09u || cp == 0x3000u;
}

bool IsVerticalRotatedPunct(uint32_t cp) {
  return cp == 0x30FCu || cp == 0x2013u || cp == 0x2014u || cp == 0x2015u ||
         cp == 0x2026u || cp == 0x22EFu || cp == 0x301Cu || cp == 0xFF5Eu ||
         cp == 0xFF0Du || (cp >= 0x3008u && cp <= 0x3011u) ||
         (cp >= 0x3014u && cp <= 0x301Bu) || cp == 0xFF08u || cp == 0xFF09u ||
         cp == 0xFF1Cu || cp == 0xFF1Eu || cp == 0xFF3Bu || cp == 0xFF3Du ||
         cp == 0xFF5Bu || cp == 0xFF5Du;
}

bool IsVerticalSideways(uint32_t cp) {
  return (cp >= 0x21u && cp <= 0x7Eu) ||
         (cp >= 0x00A1u && cp <= 0x024Fu && cp != 0x00B7u) ||
         (cp >= 0x0370u && cp <= 0x04FFu) ||
         (cp >= 0x2018u && cp <= 0x201Fu);
}

std::vector<VerticalRun> BuildVerticalRuns(const std::string& column_text) {
  std::vector<std::string> graphemes;
  size_t pos = 0;
  while (pos < column_text.size()) {
    const size_t end = std::min(column_text.size(), column_text.find('\n', pos));
    if (end > pos) {
      graphemes.push_back(column_text.substr(pos, end - pos));
    }
    if (end == column_text.size()) break;
    pos = end + 1;
  }
  std::vector<VerticalRunKind> kinds;
  kinds.reserve(graphemes.size());
  for (const auto& g : graphemes) {
    const uint32_t cp = FirstCodePointUtf8(g);
    if (IsVerticalSpace(cp)) {
      kinds.push_back(VerticalRunKind::kSpace);
    } else if (IsVerticalRotatedPunct(cp)) {
      kinds.push_back(VerticalRunKind::kRotatedPunct);
    } else if (IsVerticalSideways(cp)) {
      kinds.push_back(VerticalRunKind::kSideways);
    } else {
      kinds.push_back(VerticalRunKind::kUpright);
    }
  }
  std::vector<VerticalRun> runs;
  size_t i = 0;
  while (i < graphemes.size()) {
    const VerticalRunKind kind = kinds[i];
    if (kind == VerticalRunKind::kSpace) {
      while (i < graphemes.size() && kinds[i] == VerticalRunKind::kSpace) {
        ++i;
      }
      if (!runs.empty() && i < graphemes.size()) {
        runs.push_back({" ", VerticalRunKind::kSpace, 0.0, 0.0, 0.0});
      }
      continue;
    }
    if (kind == VerticalRunKind::kSideways) {
      std::string merged = graphemes[i++];
      while (i < graphemes.size()) {
        if (kinds[i] == VerticalRunKind::kSideways) {
          merged += graphemes[i++];
        } else if (kinds[i] == VerticalRunKind::kSpace) {
          size_t look = i;
          while (look < graphemes.size() &&
                 kinds[look] == VerticalRunKind::kSpace) {
            ++look;
          }
          if (look < graphemes.size() &&
              kinds[look] == VerticalRunKind::kSideways) {
            merged += ' ';
            i = look;
          } else {
            break;
          }
        } else {
          break;
        }
      }
      runs.push_back(
          {std::move(merged), VerticalRunKind::kSideways, 0.0, 0.0, 0.0});
      continue;
    }
    runs.push_back({graphemes[i], kind, 0.0, 0.0, 0.0});
    ++i;
  }
  return runs;
}

std::string LookupString(FlValue* map,
                         const char* key,
                         const std::string& fallback) {
  FlValue* val = fl_value_lookup_string(map, key);
  if (val != nullptr && fl_value_get_type(val) == FL_VALUE_TYPE_STRING) {
    return fl_value_get_string(val);
  }
  return fallback;
}

bool LookupBool(FlValue* map, const char* key, bool fallback) {
  FlValue* val = fl_value_lookup_string(map, key);
  if (val != nullptr && fl_value_get_type(val) == FL_VALUE_TYPE_BOOL) {
    return fl_value_get_bool(val);
  }
  return fallback;
}

int LookupInt(FlValue* map, const char* key, int fallback) {
  FlValue* val = fl_value_lookup_string(map, key);
  if (val == nullptr) return fallback;
  if (fl_value_get_type(val) == FL_VALUE_TYPE_INT) {
    return static_cast<int>(fl_value_get_int(val));
  }
  if (fl_value_get_type(val) == FL_VALUE_TYPE_FLOAT) {
    return static_cast<int>(fl_value_get_float(val));
  }
  return fallback;
}

int64_t LookupInt64(FlValue* map, const char* key, int64_t fallback) {
  FlValue* val = fl_value_lookup_string(map, key);
  if (val == nullptr) return fallback;
  if (fl_value_get_type(val) == FL_VALUE_TYPE_INT) {
    return fl_value_get_int(val);
  }
  return fallback;
}

double LookupDouble(FlValue* map, const char* key, double fallback) {
  FlValue* val = fl_value_lookup_string(map, key);
  if (val == nullptr) return fallback;
  if (fl_value_get_type(val) == FL_VALUE_TYPE_FLOAT) {
    return fl_value_get_float(val);
  }
  if (fl_value_get_type(val) == FL_VALUE_TYPE_INT) {
    return static_cast<double>(fl_value_get_int(val));
  }
  return fallback;
}

}  // namespace

DesktopLyricsOverlay::Backend DesktopLyricsOverlay::DetectBackend() {
  GdkDisplay* display = gdk_display_get_default();
  if (display == nullptr) {
    return Backend::kNone;
  }
#ifdef GDK_WINDOWING_X11
  if (GDK_IS_X11_DISPLAY(display)) {
    return Backend::kX11;
  }
#endif
  if (gtk_layer_is_supported()) {
    return Backend::kWaylandLayerShell;
  }
#ifdef GDK_WINDOWING_WAYLAND
  if (GDK_IS_WAYLAND_DISPLAY(display)) {
    return Backend::kWaylandToplevel;
  }
#endif
  return Backend::kNone;
}

DesktopLyricsOverlay::DesktopLyricsOverlay(GtkWindow* parent_window,
                                           FlBinaryMessenger* messenger)
    : parent_window_(parent_window), backend_(DetectBackend()) {
  if (parent_window_ != nullptr) {
    g_object_add_weak_pointer(G_OBJECT(parent_window_),
                              reinterpret_cast<gpointer*>(&parent_window_));
  }
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  channel_ = fl_method_channel_new(messenger, kLyricsChannelName,
                                   FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel_, OnMethodCall, this,
                                            nullptr);
}

DesktopLyricsOverlay::~DesktopLyricsOverlay() {
  if (parent_window_ != nullptr) {
    g_object_remove_weak_pointer(G_OBJECT(parent_window_),
                                 reinterpret_cast<gpointer*>(&parent_window_));
    parent_window_ = nullptr;
  }
  if (font_dialog_ != nullptr) {
    g_signal_handlers_disconnect_by_data(font_dialog_, this);
    gtk_widget_destroy(font_dialog_);
    font_dialog_ = nullptr;
  }
  if (pending_font_call_ != nullptr) {
    fl_method_call_respond_success(pending_font_call_, nullptr, nullptr);
    g_clear_object(&pending_font_call_);
  }
  if (channel_ != nullptr) {
    fl_method_channel_set_method_call_handler(channel_, nullptr, nullptr,
                                              nullptr);
    g_clear_object(&channel_);
  }
  if (drawing_area_ != nullptr) {
    g_signal_handlers_disconnect_by_data(drawing_area_, this);
    drawing_area_ = nullptr;
  }
  if (window_ != nullptr) {
    g_signal_handlers_disconnect_by_data(window_, this);
    gtk_widget_destroy(window_);
    window_ = nullptr;
  }
}

bool DesktopLyricsOverlay::IsSupported() const {
  return backend_ != Backend::kNone;
}

void DesktopLyricsOverlay::OnMethodCall(FlMethodChannel* channel,
                                        FlMethodCall* method_call,
                                        gpointer user_data) {
  (void)channel;
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self != nullptr) {
    self->HandleMethodCall(method_call);
  }
}

void DesktopLyricsOverlay::HandleMethodCall(FlMethodCall* method_call) {
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  if (std::strcmp(method, "capabilities") == 0) {
    g_autoptr(FlValue) result = fl_value_new_map();
    fl_value_set_string_take(result, "supported",
                             fl_value_new_bool(IsSupported()));
    const char* name = backend_ == Backend::kX11
                           ? "x11"
                           : (backend_ == Backend::kWaylandLayerShell
                                  ? "wayland"
                                  : (backend_ == Backend::kWaylandToplevel
                                         ? "wayland-toplevel"
                                         : "none"));
    fl_value_set_string_take(result, "backend", fl_value_new_string(name));
    fl_method_call_respond_success(method_call, result, nullptr);
    return;
  }

  if (std::strcmp(method, "listFonts") == 0) {
    // Font enumeration on Linux is handled via native GtkFontChooserDialog
    // (or fc-list fallback) to avoid blocking the GTK main loop.
    g_autoptr(FlValue) list = fl_value_new_list();
    fl_method_call_respond_success(method_call, list, nullptr);
    return;
  }

  if (std::strcmp(method, "pickFont") == 0) {
    std::string current = font_;
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_STRING) {
      current = fl_value_get_string(args);
    }
    if (current.empty() || current == "Microsoft YaHei UI") {
      current = "Sans";
    }
    OpenFontDialog(method_call, current);
    return;
  }

  if (!IsSupported()) {
    if (std::strcmp(method, "getPosition") == 0) {
      g_autoptr(FlValue) empty = fl_value_new_map();
      fl_method_call_respond_success(method_call, empty, nullptr);
      return;
    }
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }

  if (std::strcmp(method, "show") == 0) {
    Show();
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }

  if (std::strcmp(method, "hide") == 0) {
    Hide();
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }

  if (std::strcmp(method, "setPosition") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* x = fl_value_lookup_string(args, "x");
      FlValue* y = fl_value_lookup_string(args, "y");
      if (x != nullptr && y != nullptr &&
          fl_value_get_type(x) == FL_VALUE_TYPE_INT &&
          fl_value_get_type(y) == FL_VALUE_TYPE_INT) {
        pos_x_ = static_cast<int>(fl_value_get_int(x));
        pos_y_ = static_cast<int>(fl_value_get_int(y));
        has_pos_ = true;
      }
      FlValue* vx = fl_value_lookup_string(args, "vx");
      FlValue* vy = fl_value_lookup_string(args, "vy");
      if (vx != nullptr && vy != nullptr &&
          fl_value_get_type(vx) == FL_VALUE_TYPE_INT &&
          fl_value_get_type(vy) == FL_VALUE_TYPE_INT) {
        vpos_x_ = static_cast<int>(fl_value_get_int(vx));
        vpos_y_ = static_cast<int>(fl_value_get_int(vy));
        has_vpos_ = true;
      }
      if (visible_) {
        ApplyPosition();
      }
    }
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }

  if (std::strcmp(method, "getPosition") == 0) {
    g_autoptr(FlValue) map = fl_value_new_map();
    if (has_pos_) {
      fl_value_set_string_take(map, "x", fl_value_new_int(pos_x_));
      fl_value_set_string_take(map, "y", fl_value_new_int(pos_y_));
    }
    if (has_vpos_) {
      fl_value_set_string_take(map, "vx", fl_value_new_int(vpos_x_));
      fl_value_set_string_take(map, "vy", fl_value_new_int(vpos_y_));
    }
    fl_method_call_respond_success(method_call, map, nullptr);
    return;
  }

  if (std::strcmp(method, "resetPosition") == 0) {
    ResetPosition();
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }

  if (std::strcmp(method, "update") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      const std::string prev_mode = mode_;
      const bool prev_locked = locked_;
      const double prev_font_size = font_size_;
      const int prev_width_pct = width_percent_;
      const int prev_cross = cross_size_;

      text_ = LookupString(args, "text", text_);
      translation_ = LookupString(args, "translation", "");
      std::string next_mode = LookupString(args, "mode", "floating");
      mode_ = (next_mode == "vertical") ? "vertical" : "floating";
      locked_ = LookupBool(args, "locked", locked_);
      playing_ = LookupBool(args, "playing", playing_);
      progress_ = ClampDouble(LookupDouble(args, "progress", progress_), 0.0,
                              1.0);
      font_size_ =
          ClampDouble(LookupDouble(args, "fontSize", font_size_), 12.0, 64.0);
      width_percent_ = LookupInt(args, "widthPercent", width_percent_);
      cross_size_ = LookupInt(args, "crossSize", cross_size_);
      font_ = LookupString(args, "font", font_);
      if (font_.empty() || font_ == "Microsoft YaHei UI") {
        font_ = "Sans";
      }
      outline_argb_ =
          static_cast<uint32_t>(LookupInt64(args, "outline", outline_argb_));
      accent_argb_ =
          static_cast<uint32_t>(LookupInt64(args, "accentColor", accent_argb_));
      played_start_argb_ = static_cast<uint32_t>(
          LookupInt64(args, "playedStart", accent_argb_));
      played_end_argb_ = static_cast<uint32_t>(
          LookupInt64(args, "playedEnd", played_start_argb_));
      unplayed_start_argb_ = static_cast<uint32_t>(
          LookupInt64(args, "unplayedStart", 0xF5FAFCFF));
      unplayed_end_argb_ = static_cast<uint32_t>(
          LookupInt64(args, "unplayedEnd", unplayed_start_argb_));
      gradient_vertical_ =
          LookupBool(args, "gradientVertical", gradient_vertical_);

      if (locked_) {
        hovered_ = false;
        dragging_ = false;
      }

      if (window_ != nullptr) {
        if (prev_mode != mode_ || prev_font_size != font_size_ ||
            prev_width_pct != width_percent_ || prev_cross != cross_size_) {
          ApplyGeometry();
          ApplyPosition();
        }
        if (prev_locked != locked_) {
          ApplyClickThrough();
        }
        if (drawing_area_ != nullptr) {
          gtk_widget_queue_draw(drawing_area_);
        }
        gtk_widget_queue_draw(window_);
      }
    }
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }

  fl_method_call_respond_not_implemented(method_call, nullptr);
}

void DesktopLyricsOverlay::EnsureWindow() {
  if (window_ != nullptr || !IsSupported()) return;

  window_ = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  gtk_window_set_title(GTK_WINDOW(window_), "月律 桌面歌词");
  gtk_window_set_decorated(GTK_WINDOW(window_), FALSE);
  gtk_window_set_resizable(GTK_WINDOW(window_), FALSE);
  gtk_window_set_accept_focus(GTK_WINDOW(window_), FALSE);
  gtk_window_set_focus_on_map(GTK_WINDOW(window_), FALSE);
  gtk_widget_set_app_paintable(window_, TRUE);

  // Clear GTK theme background/shadows (notably Adwaita on GNOME) so the
  // frameless lyrics surface stays truly transparent.
  g_autoptr(GtkCssProvider) css = gtk_css_provider_new();
  gtk_css_provider_load_from_data(
      css,
      ".lunote-lyrics-overlay { background-color: transparent; "
      "background-image: none; border: none; box-shadow: none; }",
      -1, nullptr);
  GtkStyleContext* ctx = gtk_widget_get_style_context(window_);
  gtk_style_context_add_class(ctx, "lunote-lyrics-overlay");
  gtk_style_context_add_provider(ctx, GTK_STYLE_PROVIDER(css),
                                 GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);

  OnScreenChanged(window_, nullptr, this);

  if (backend_ == Backend::kWaylandLayerShell) {
    gtk_layer_init_for_window(GTK_WINDOW(window_));
    gtk_layer_set_layer(GTK_WINDOW(window_), GTK_LAYER_SHELL_LAYER_OVERLAY);
    gtk_layer_set_keyboard_mode(GTK_WINDOW(window_),
                                GTK_LAYER_SHELL_KEYBOARD_MODE_NONE);
    gtk_layer_set_namespace(GTK_WINDOW(window_), "mikazsuki-desktop-lyrics");
    gtk_layer_set_anchor(GTK_WINDOW(window_), GTK_LAYER_SHELL_EDGE_TOP, TRUE);
    gtk_layer_set_anchor(GTK_WINDOW(window_), GTK_LAYER_SHELL_EDGE_LEFT, TRUE);
    gtk_layer_set_anchor(GTK_WINDOW(window_), GTK_LAYER_SHELL_EDGE_RIGHT,
                         FALSE);
    gtk_layer_set_anchor(GTK_WINDOW(window_), GTK_LAYER_SHELL_EDGE_BOTTOM,
                         FALSE);
  } else if (backend_ == Backend::kX11) {
    gtk_window_set_keep_above(GTK_WINDOW(window_), TRUE);
    gtk_window_set_skip_taskbar_hint(GTK_WINDOW(window_), TRUE);
    gtk_window_set_skip_pager_hint(GTK_WINDOW(window_), TRUE);
    gtk_window_stick(GTK_WINDOW(window_));
  } else if (backend_ == Backend::kWaylandToplevel) {
    gtk_window_set_type_hint(GTK_WINDOW(window_), GDK_WINDOW_TYPE_HINT_UTILITY);
    gtk_window_set_keep_above(GTK_WINDOW(window_), TRUE);
    gtk_window_set_skip_taskbar_hint(GTK_WINDOW(window_), TRUE);
    gtk_window_set_skip_pager_hint(GTK_WINDOW(window_), TRUE);
    gtk_window_stick(GTK_WINDOW(window_));
  }

  drawing_area_ = gtk_drawing_area_new();
  gtk_container_add(GTK_CONTAINER(window_), drawing_area_);

  gtk_widget_add_events(window_, GDK_BUTTON_PRESS_MASK |
                                     GDK_BUTTON_RELEASE_MASK |
                                     GDK_POINTER_MOTION_MASK |
                                     GDK_ENTER_NOTIFY_MASK |
                                     GDK_LEAVE_NOTIFY_MASK);

  g_signal_connect(drawing_area_, "draw", G_CALLBACK(OnDraw), this);
  g_signal_connect(window_, "button-press-event", G_CALLBACK(OnButtonPress),
                   this);
  g_signal_connect(window_, "button-release-event", G_CALLBACK(OnButtonRelease),
                   this);
  g_signal_connect(window_, "motion-notify-event", G_CALLBACK(OnMotionNotify),
                   this);
  g_signal_connect(window_, "enter-notify-event", G_CALLBACK(OnEnterNotify),
                   this);
  g_signal_connect(window_, "leave-notify-event", G_CALLBACK(OnLeaveNotify),
                   this);
  g_signal_connect(window_, "realize", G_CALLBACK(OnRealize), this);
  g_signal_connect(window_, "screen-changed", G_CALLBACK(OnScreenChanged),
                   this);
  g_signal_connect(window_, "delete-event", G_CALLBACK(OnDeleteEvent), this);
  g_signal_connect(window_, "destroy", G_CALLBACK(OnWindowDestroy), this);

  ApplyGeometry();
  ApplyPosition();
}

void DesktopLyricsOverlay::Show() {
  if (!IsSupported()) return;
  EnsureWindow();
  if (window_ == nullptr) return;
  visible_ = true;
  ApplyGeometry();
  ApplyPosition();
  gtk_widget_show_all(window_);
  ApplyClickThrough();
  if (drawing_area_ != nullptr) {
    gtk_widget_queue_draw(drawing_area_);
  }
}

void DesktopLyricsOverlay::Hide() {
  visible_ = false;
  hovered_ = false;
  dragging_ = false;
  if (window_ != nullptr) {
    gtk_widget_hide(window_);
  }
}

void DesktopLyricsOverlay::GetWorkArea(GdkRectangle* rect) const {
  rect->x = 0;
  rect->y = 0;
  rect->width = 1280;
  rect->height = 720;
  GdkDisplay* display = gdk_display_get_default();
  if (display == nullptr) return;
  GdkMonitor* monitor = gdk_display_get_primary_monitor(display);
  if (monitor == nullptr) {
    monitor = gdk_display_get_monitor(display, 0);
  }
  if (monitor != nullptr) {
    gdk_monitor_get_workarea(monitor, rect);
  }
}

void DesktopLyricsOverlay::ApplyGeometry() {
  GdkRectangle work;
  GetWorkArea(&work);

  const bool vertical = (mode_ == "vertical");
  if (vertical) {
    const int auto_w =
        ClampInt(static_cast<int>(font_size_ * 2.6 + 24.0), 110, 280);
    win_width_ =
        (cross_size_ > 0) ? ClampInt(cross_size_, 110, 360) : auto_w;
    win_height_ = (width_percent_ > 0)
                      ? ClampInt(work.height * width_percent_ / 100, 260,
                                 work.height - 40)
                      : ClampInt(work.height * 64 / 100, 360, 760);
  } else {
    win_width_ = (width_percent_ > 0)
                     ? ClampInt(work.width * width_percent_ / 100, 360,
                                work.width - 40)
                     : ClampInt(work.width * 56 / 100, 480, 960);
    const int auto_h =
        ClampInt(static_cast<int>(font_size_ * 3.5 + 52.0), 96, 260);
    win_height_ =
        (cross_size_ > 0) ? ClampInt(cross_size_, 88, 360) : auto_h;
  }

  if (window_ != nullptr) {
    gtk_widget_set_size_request(window_, win_width_, win_height_);
    gtk_window_resize(GTK_WINDOW(window_), win_width_, win_height_);
  }
}

void DesktopLyricsOverlay::ApplyPosition() {
  GdkRectangle work;
  GetWorkArea(&work);

  const bool vertical = (mode_ == "vertical");
  int target_x = 0;
  int target_y = 0;
  if (vertical) {
    if (has_vpos_) {
      target_x = vpos_x_;
      target_y = vpos_y_;
    } else {
      target_x = work.x + work.width - win_width_ - 36;
      target_y = work.y + (work.height - win_height_) / 2;
      vpos_x_ = target_x;
      vpos_y_ = target_y;
    }
  } else {
    if (has_pos_) {
      target_x = pos_x_;
      target_y = pos_y_;
    } else {
      target_x = work.x + (work.width - win_width_) / 2;
      target_y = work.y + work.height - win_height_ - 84;
      pos_x_ = target_x;
      pos_y_ = target_y;
    }
  }

  MoveTo(target_x, target_y);
}

void DesktopLyricsOverlay::MoveTo(int x, int y) {
  GdkRectangle work;
  GetWorkArea(&work);
  const int max_x = std::max(work.x, work.x + work.width - win_width_);
  const int max_y = std::max(work.y, work.y + work.height - win_height_);
  const int clamped_x = ClampInt(x, work.x, max_x);
  const int clamped_y = ClampInt(y, work.y, max_y);

  if (mode_ == "vertical") {
    vpos_x_ = clamped_x;
    vpos_y_ = clamped_y;
  } else {
    pos_x_ = clamped_x;
    pos_y_ = clamped_y;
  }

  if (window_ == nullptr) return;
  if (backend_ == Backend::kWaylandLayerShell) {
    gtk_layer_set_margin(GTK_WINDOW(window_), GTK_LAYER_SHELL_EDGE_LEFT,
                         clamped_x - work.x);
    gtk_layer_set_margin(GTK_WINDOW(window_), GTK_LAYER_SHELL_EDGE_TOP,
                         clamped_y - work.y);
  } else if (backend_ == Backend::kX11) {
    gtk_window_move(GTK_WINDOW(window_), clamped_x, clamped_y);
  }
}

void DesktopLyricsOverlay::ApplyClickThrough() {
  if (window_ == nullptr) return;
  if (locked_) {
    cairo_region_t* empty = cairo_region_create();
    gtk_widget_input_shape_combine_region(window_, empty);
    cairo_region_destroy(empty);
  } else {
    gtk_widget_input_shape_combine_region(window_, nullptr);
  }
}

void DesktopLyricsOverlay::ResetPosition() {
  if (mode_ == "vertical") {
    has_vpos_ = false;
  } else {
    has_pos_ = false;
  }
  ApplyPosition();
  SendAction("moved");
}

void DesktopLyricsOverlay::SendAction(const std::string& action) {
  if (channel_ == nullptr) return;
  g_autoptr(FlValue) arg = fl_value_new_string(action.c_str());
  fl_method_channel_invoke_method(channel_, "onAction", arg, nullptr, nullptr,
                                  nullptr);
}

void DesktopLyricsOverlay::OpenFontDialog(FlMethodCall* method_call,
                                          const std::string& current_font) {
  if (font_dialog_ != nullptr) {
    gtk_window_present(GTK_WINDOW(font_dialog_));
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }

  font_dialog_ =
      gtk_font_chooser_dialog_new("选择桌面歌词字体", parent_window_);
  if (font_dialog_ == nullptr) {
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }

  PangoFontDescription* initial =
      pango_font_description_from_string(current_font.c_str());
  if (initial == nullptr) {
    initial = pango_font_description_new();
    pango_font_description_set_family(initial, current_font.c_str());
  }
  pango_font_description_set_size(
      initial, static_cast<gint>(std::round(font_size_)) * PANGO_SCALE);
  gtk_font_chooser_set_font_desc(GTK_FONT_CHOOSER(font_dialog_), initial);
  pango_font_description_free(initial);

  gtk_font_chooser_set_preview_text(
      GTK_FONT_CHOOSER(font_dialog_),
      "此刻听见的歌词  月律  123");

  pending_font_call_ = FL_METHOD_CALL(g_object_ref(method_call));
  g_signal_connect(font_dialog_, "response", G_CALLBACK(OnFontDialogResponse),
                   this);
  gtk_widget_show(font_dialog_);
}

void DesktopLyricsOverlay::OnFontDialogResponse(GtkDialog* dialog,
                                                gint response_id,
                                                gpointer user_data) {
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self == nullptr) {
    gtk_widget_destroy(GTK_WIDGET(dialog));
    return;
  }

  std::string chosen;
  if (response_id == GTK_RESPONSE_OK) {
    PangoFontDescription* desc =
        gtk_font_chooser_get_font_desc(GTK_FONT_CHOOSER(dialog));
    if (desc != nullptr) {
      pango_font_description_unset_fields(desc, PANGO_FONT_MASK_SIZE);
      gchar* serialized = pango_font_description_to_string(desc);
      if (serialized != nullptr && serialized[0] != '\0') {
        chosen = serialized;
      }
      g_free(serialized);
      pango_font_description_free(desc);
    }
  }

  self->font_dialog_ = nullptr;
  gtk_widget_destroy(GTK_WIDGET(dialog));

  if (self->pending_font_call_ != nullptr) {
    FlMethodCall* call = self->pending_font_call_;
    self->pending_font_call_ = nullptr;
    if (!chosen.empty()) {
      g_autoptr(FlValue) result = fl_value_new_string(chosen.c_str());
      fl_method_call_respond_success(call, result, nullptr);
    } else {
      fl_method_call_respond_success(call, nullptr, nullptr);
    }
    g_object_unref(call);
  }
}

std::vector<DesktopLyricsOverlay::ToolbarButton>
DesktopLyricsOverlay::BuildToolbarButtons(int width) const {
  const std::vector<std::string> actions = {
      "prev", "toggle", "next", "lock", "close",
  };
  const int count = static_cast<int>(actions.size());
  const double pad = 8.0;
  const double usable_w = std::max(80.0, static_cast<double>(width) - pad * 2);
  double gap = 6.0;
  double btn_w = 30.0;
  if (count * btn_w + (count - 1) * gap > usable_w) {
    gap = 4.0;
    btn_w = std::max(16.0, (usable_w - (count - 1) * gap) / count);
  }
  const double btn_h = 24.0;
  const double total_w = count * btn_w + (count - 1) * gap;
  double start_x = std::max(pad, (static_cast<double>(width) - total_w) * 0.5);
  const double y = 5.0;

  std::vector<ToolbarButton> buttons;
  buttons.reserve(actions.size());
  for (const auto& action : actions) {
    buttons.push_back({start_x, y, btn_w, btn_h, action});
    start_x += btn_w + gap;
  }
  return buttons;
}

void DesktopLyricsOverlay::DrawToolbarIcon(cairo_t* cr,
                                           const ToolbarButton& btn) const {
  const double cx = btn.x + btn.w * 0.5;
  const double cy = btn.y + btn.h * 0.5;
  const double s = std::min(btn.w, btn.h) * 0.24;

  cairo_save(cr);
  cairo_set_source_rgba(cr, 0.96, 0.97, 0.99, 0.96);
  cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
  cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);

  if (btn.action == "prev") {
    // Bar on the left + left-pointing triangle
    cairo_rectangle(cr, cx - s * 1.15, cy - s * 0.95, s * 0.34, s * 1.9);
    cairo_fill(cr);
    cairo_move_to(cr, cx - s * 0.55, cy);
    cairo_line_to(cr, cx + s * 1.05, cy - s * 0.95);
    cairo_line_to(cr, cx + s * 1.05, cy + s * 0.95);
    cairo_close_path(cr);
    cairo_fill(cr);
  } else if (btn.action == "toggle") {
    if (playing_) {
      // Pause: two vertical bars
      cairo_rectangle(cr, cx - s * 0.85, cy - s * 0.95, s * 0.52, s * 1.9);
      cairo_rectangle(cr, cx + s * 0.33, cy - s * 0.95, s * 0.52, s * 1.9);
      cairo_fill(cr);
    } else {
      // Play: right-pointing triangle
      cairo_move_to(cr, cx - s * 0.65, cy - s * 1.0);
      cairo_line_to(cr, cx + s * 1.05, cy);
      cairo_line_to(cr, cx - s * 0.65, cy + s * 1.0);
      cairo_close_path(cr);
      cairo_fill(cr);
    }
  } else if (btn.action == "next") {
    // Right-pointing triangle + bar on the right
    cairo_move_to(cr, cx - s * 1.05, cy - s * 0.95);
    cairo_line_to(cr, cx + s * 0.55, cy);
    cairo_line_to(cr, cx - s * 1.05, cy + s * 0.95);
    cairo_close_path(cr);
    cairo_fill(cr);
    cairo_rectangle(cr, cx + s * 0.81, cy - s * 0.95, s * 0.34, s * 1.9);
    cairo_fill(cr);
  } else if (btn.action == "lock") {
    // Padlock shackle + rounded body
    const double pi = 3.14159265358979323846;
    cairo_set_line_width(cr, 1.7);
    cairo_arc(cr, cx, cy - s * 0.25, s * 0.52, pi, 2.0 * pi);
    cairo_stroke(cr);
    DrawRoundedRect(cr, cx - s * 0.82, cy - s * 0.2, s * 1.64, s * 1.25, 2.0);
    cairo_fill(cr);
  } else if (btn.action == "close") {
    // Cross mark
    cairo_set_line_width(cr, 1.85);
    cairo_move_to(cr, cx - s * 0.8, cy - s * 0.8);
    cairo_line_to(cr, cx + s * 0.8, cy + s * 0.8);
    cairo_move_to(cr, cx + s * 0.8, cy - s * 0.8);
    cairo_line_to(cr, cx - s * 0.8, cy + s * 0.8);
    cairo_stroke(cr);
  }

  cairo_restore(cr);
}

void DesktopLyricsOverlay::DrawTextWithOutline(cairo_t* cr,
                                               PangoLayout* layout,
                                               double x,
                                               double y,
                                               double progress,
                                               bool is_accent_line) const {
  PangoRectangle ink_rect;
  PangoRectangle logical_rect;
  pango_layout_get_pixel_extents(layout, &ink_rect, &logical_rect);

  const double gx =
      x + (ink_rect.width > 0 ? ink_rect.x : logical_rect.x);
  const double gy =
      y + (ink_rect.height > 0 ? ink_rect.y : logical_rect.y);
  const double gw =
      static_cast<double>(ink_rect.width > 0 ? ink_rect.width : logical_rect.width);
  const double gh =
      static_cast<double>(ink_rect.height > 0 ? ink_rect.height : logical_rect.height);

  auto set_fill_source = [&](uint32_t start_argb, uint32_t end_argb,
                             double alpha_scale) {
    double r1, g1, b1, a1;
    ArgbToRgba(start_argb, &r1, &g1, &b1, &a1);
    a1 *= alpha_scale;
    if (start_argb == end_argb || gw < 1.0 || gh < 1.0) {
      cairo_set_source_rgba(cr, r1, g1, b1, a1);
      return;
    }
    double r2, g2, b2, a2;
    ArgbToRgba(end_argb, &r2, &g2, &b2, &a2);
    a2 *= alpha_scale;
    cairo_pattern_t* pat = gradient_vertical_
        ? cairo_pattern_create_linear(gx, gy, gx, gy + gh)
        : cairo_pattern_create_linear(gx, gy, gx + gw, gy);
    cairo_pattern_add_color_stop_rgba(pat, 0.0, r1, g1, b1, a1);
    cairo_pattern_add_color_stop_rgba(pat, 1.0, r2, g2, b2, a2);
    cairo_set_source(cr, pat);
    cairo_pattern_destroy(pat);
  };

  const double base_stroke = is_accent_line
      ? ClampDouble(font_size_ * 0.088, 1.5, 2.5)
      : ClampDouble(font_size_ * 0.072, 1.15, 1.9);
  const CalibratedOutline cal = CalibrateOutline(outline_argb_, base_stroke);

  // Stroke outline first
  cairo_save(cr);
  cairo_move_to(cr, x, y);
  pango_cairo_layout_path(cr, layout);
  if (cal.a > 0.01 && cal.width > 0.0) {
    cairo_set_source_rgba(cr, cal.r, cal.g, cal.b, cal.a);
    cairo_set_line_width(cr, cal.width);
    cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
    cairo_stroke(cr);
  }
  cairo_restore(cr);

  const bool sweeping = is_accent_line && progress > 0.005 &&
                        logical_rect.width > 0 && logical_rect.height > 0;
  if (!sweeping) {
    cairo_save(cr);
    cairo_move_to(cr, x, y);
    pango_cairo_layout_path(cr, layout);
    set_fill_source(unplayed_start_argb_, unplayed_end_argb_,
                    is_accent_line ? 1.0 : 0.90);
    cairo_fill(cr);
    cairo_restore(cr);
    return;
  }

  const double rx = x + logical_rect.x - 4.0;
  const double ry = y + logical_rect.y - 4.0;
  const double rw = logical_rect.width + 8.0;
  const double rh = logical_rect.height + 8.0;
  const double split_x = rx + rw * progress;

  // Played clip
  cairo_save(cr);
  cairo_rectangle(cr, rx, ry, std::max(0.0, split_x - rx), rh);
  cairo_clip(cr);
  cairo_move_to(cr, x, y);
  pango_cairo_layout_path(cr, layout);
  set_fill_source(played_start_argb_, played_end_argb_, 1.0);
  cairo_fill(cr);
  cairo_restore(cr);

  // Unplayed clip
  cairo_save(cr);
  cairo_rectangle(cr, split_x, ry, std::max(0.0, rx + rw - split_x), rh);
  cairo_clip(cr);
  cairo_move_to(cr, x, y);
  pango_cairo_layout_path(cr, layout);
  set_fill_source(unplayed_start_argb_, unplayed_end_argb_, 1.0);
  cairo_fill(cr);
  cairo_restore(cr);
}

void DesktopLyricsOverlay::DrawVerticalColumn(cairo_t* cr,
                                              const std::string& text,
                                              PangoFontDescription* desc,
                                              double cx,
                                              double top,
                                              double avail_h,
                                              double progress,
                                              bool is_accent_line) const {
  std::vector<VerticalRun> runs = BuildVerticalRuns(text);
  if (runs.empty() || avail_h <= 4.0) return;

  const double pi = 3.14159265358979323846;
  const double base_em =
      static_cast<double>(pango_font_description_get_size(desc)) / PANGO_SCALE;
  PangoLayout* layout = pango_cairo_create_layout(cr);
  PangoFontDescription* work_desc = pango_font_description_copy(desc);

  auto measure = [&](double sz) -> double {
    pango_font_description_set_absolute_size(work_desc, sz * PANGO_SCALE);
    pango_layout_set_font_description(layout, work_desc);
    double total = 0.0;
    for (auto& run : runs) {
      if (run.kind == VerticalRunKind::kSpace) {
        run.advance = sz * 0.48;
        run.layout_w = 0.0;
        run.layout_h = 0.0;
      } else {
        pango_layout_set_text(layout, run.text.c_str(), -1);
        int pw = 0;
        int ph = 0;
        pango_layout_get_pixel_size(layout, &pw, &ph);
        run.layout_w = static_cast<double>(pw);
        run.layout_h = static_cast<double>(ph);
        if (run.kind == VerticalRunKind::kUpright) {
          run.advance = sz * 1.08;
        } else if (run.kind == VerticalRunKind::kRotatedPunct) {
          run.advance = sz * 1.04;
        } else {
          run.advance = std::max(sz * 0.48, run.layout_w + sz * 0.14);
        }
      }
      total += run.advance;
    }
    return total;
  };

  const double pad_v = 4.0;
  const double area = std::max(24.0, avail_h - pad_v * 2.0);
  double sz = base_em;
  double extent = measure(sz);
  if (extent > area) {
    const double scale =
        extent <= area * 1.22 ? std::max(0.84, area / extent) : 0.92;
    sz = std::max(12.0, base_em * scale);
    extent = measure(sz);
  }

  const double scroll = ClampDouble(progress * extent - area * 0.5, 0.0,
                                    std::max(0.0, extent - area));
  const double start_y =
      top + pad_v + std::max(0.0, (area - extent) * 0.5) - scroll;
  const double sweep_y = start_y + progress * extent;
  const double base_stroke = is_accent_line
      ? ClampDouble(sz * 0.088, 1.4, 2.4)
      : ClampDouble(sz * 0.072, 1.1, 1.8);
  const CalibratedOutline cal = CalibrateOutline(outline_argb_, base_stroke);
  const double alpha_scale = is_accent_line ? 1.0 : 0.90;

  auto set_fill = [&](uint32_t start_argb, uint32_t end_argb, double gx,
                      double gy, double gw, double gh) {
    double r1, g1, b1, a1;
    ArgbToRgba(start_argb, &r1, &g1, &b1, &a1);
    a1 *= alpha_scale;
    if (start_argb == end_argb || gw < 1.0 || gh < 1.0) {
      cairo_set_source_rgba(cr, r1, g1, b1, a1);
      return;
    }
    double r2, g2, b2, a2;
    ArgbToRgba(end_argb, &r2, &g2, &b2, &a2);
    a2 *= alpha_scale;
    cairo_pattern_t* pat = gradient_vertical_
        ? cairo_pattern_create_linear(gx, gy, gx, gy + gh)
        : cairo_pattern_create_linear(gx, gy, gx + gw, gy);
    cairo_pattern_add_color_stop_rgba(pat, 0.0, r1, g1, b1, a1);
    cairo_pattern_add_color_stop_rgba(pat, 1.0, r2, g2, b2, a2);
    cairo_set_source(cr, pat);
    cairo_pattern_destroy(pat);
  };

  const int widget_w = gtk_widget_get_allocated_width(drawing_area_);
  cairo_save(cr);
  cairo_rectangle(cr, 0.0, top, static_cast<double>(widget_w), avail_h);
  cairo_clip(cr);

  double y = start_y;
  for (const auto& run : runs) {
    const double y0 = y;
    const double y1 = y + run.advance;
    y = y1;
    if (run.kind == VerticalRunKind::kSpace) continue;
    if (y1 < top - sz || y0 > top + avail_h + sz) continue;

    const double mid_y = (y0 + y1) * 0.5;
    const bool rotated = run.kind == VerticalRunKind::kRotatedPunct ||
                         run.kind == VerticalRunKind::kSideways;
    pango_layout_set_text(layout, run.text.c_str(), -1);

    auto trace_run = [&]() {
      if (rotated) {
        cairo_translate(cr, cx, mid_y);
        cairo_rotate(cr, pi / 2.0);
        cairo_move_to(cr, -run.layout_w * 0.5, -run.layout_h * 0.5);
      } else {
        cairo_move_to(cr, cx - run.layout_w * 0.5, mid_y - run.layout_h * 0.5);
      }
      pango_cairo_layout_path(cr, layout);
    };

    const double box_w = rotated ? run.layout_h : run.layout_w;
    const double box_h = rotated ? run.layout_w : run.layout_h;
    const double gx = cx - box_w * 0.5;
    const double gy = mid_y - box_h * 0.5;

    if (cal.a > 0.01 && cal.width > 0.0) {
      cairo_save(cr);
      trace_run();
      cairo_set_source_rgba(cr, cal.r, cal.g, cal.b, cal.a);
      cairo_set_line_width(cr, cal.width);
      cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
      cairo_stroke(cr);
      cairo_restore(cr);
    }

    auto fill_with = [&](uint32_t s_argb, uint32_t e_argb) {
      cairo_save(cr);
      set_fill(s_argb, e_argb, gx, gy, box_w, box_h);
      trace_run();
      cairo_fill(cr);
      cairo_restore(cr);
    };

    const bool sweeping = is_accent_line && progress > 0.005;
    if (!sweeping || sweep_y <= y0) {
      fill_with(unplayed_start_argb_, unplayed_end_argb_);
    } else if (sweep_y >= y1) {
      fill_with(played_start_argb_, played_end_argb_);
    } else {
      cairo_save(cr);
      cairo_rectangle(cr, 0.0, top, static_cast<double>(widget_w),
                      std::max(0.0, sweep_y - top));
      cairo_clip(cr);
      fill_with(played_start_argb_, played_end_argb_);
      cairo_restore(cr);

      cairo_save(cr);
      cairo_rectangle(cr, 0.0, sweep_y, static_cast<double>(widget_w),
                      std::max(0.0, top + avail_h - sweep_y));
      cairo_clip(cr);
      fill_with(unplayed_start_argb_, unplayed_end_argb_);
      cairo_restore(cr);
    }
  }

  cairo_restore(cr);
  pango_font_description_free(work_desc);
  g_object_unref(layout);
}

void DesktopLyricsOverlay::Draw(cairo_t* cr) {
  const int width = gtk_widget_get_allocated_width(drawing_area_);
  const int height = gtk_widget_get_allocated_height(drawing_area_);

  // Clear transparent background
  cairo_save(cr);
  cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
  if (composited_) {
    cairo_set_source_rgba(cr, 0.0, 0.0, 0.0, 0.0);
  } else {
    cairo_set_source_rgba(cr, 0.08, 0.09, 0.12, 1.0);
  }
  cairo_paint(cr);
  cairo_restore(cr);

  // Hover backdrop + toolbar when unlocked
  if (!locked_ && hovered_) {
    DrawRoundedRect(cr, 2.0, 2.0, width - 4.0, height - 4.0, 14.0);
    cairo_set_source_rgba(cr, 0.07, 0.08, 0.11, 0.58);
    cairo_fill_preserve(cr);
    cairo_set_source_rgba(cr, 1.0, 1.0, 1.0, 0.16);
    cairo_set_line_width(cr, 1.0);
    cairo_stroke(cr);

    const auto buttons = BuildToolbarButtons(width);
    for (const auto& btn : buttons) {
      DrawRoundedRect(cr, btn.x, btn.y, btn.w, btn.h, 6.0);
      cairo_set_source_rgba(cr, 1.0, 1.0, 1.0, 0.14);
      cairo_fill(cr);
      DrawToolbarIcon(cr, btn);
    }
  }

  const bool vertical = (mode_ == "vertical");
  const int top_offset = (!locked_ && hovered_) ? kToolbarHeight : 8;
  const int content_h = std::max(24, height - top_offset - 8);
  const int content_w = std::max(24, width - 24);

  // Main lyric layout
  PangoLayout* main_layout = pango_cairo_create_layout(cr);
  PangoFontDescription* main_desc =
      pango_font_description_from_string(font_.c_str());
  if (main_desc == nullptr) {
    main_desc = pango_font_description_new();
    pango_font_description_set_family(main_desc, font_.c_str());
  }
  if ((pango_font_description_get_set_fields(main_desc) &
       PANGO_FONT_MASK_WEIGHT) == 0) {
    pango_font_description_set_weight(main_desc, PANGO_WEIGHT_BOLD);
  }
  pango_font_description_set_absolute_size(main_desc, font_size_ * PANGO_SCALE);
  pango_layout_set_font_description(main_layout, main_desc);
  pango_layout_set_alignment(main_layout, PANGO_ALIGN_CENTER);
  if (!vertical) {
    pango_layout_set_width(main_layout, content_w * PANGO_SCALE);
    pango_layout_set_ellipsize(main_layout, PANGO_ELLIPSIZE_END);
  }
  pango_layout_set_text(main_layout, text_.c_str(), -1);

  int main_w = 0;
  int main_h = 0;
  pango_layout_get_pixel_size(main_layout, &main_w, &main_h);

  const bool has_trans = !translation_.empty();
  PangoLayout* trans_layout = nullptr;
  PangoFontDescription* trans_desc = nullptr;
  int trans_w = 0;
  int trans_h = 0;

  if (has_trans) {
    trans_layout = pango_cairo_create_layout(cr);
    trans_desc = pango_font_description_from_string(font_.c_str());
    if (trans_desc == nullptr) {
      trans_desc = pango_font_description_new();
      pango_font_description_set_family(trans_desc, font_.c_str());
    }
    if ((pango_font_description_get_set_fields(trans_desc) &
         PANGO_FONT_MASK_WEIGHT) == 0) {
      pango_font_description_set_weight(trans_desc, PANGO_WEIGHT_SEMIBOLD);
    }
    const double trans_size = std::max(12.0, font_size_ * 0.62);
    pango_font_description_set_absolute_size(trans_desc,
                                             trans_size * PANGO_SCALE);
    pango_layout_set_font_description(trans_layout, trans_desc);
    pango_layout_set_alignment(trans_layout, PANGO_ALIGN_CENTER);
    if (!vertical) {
      pango_layout_set_width(trans_layout, content_w * PANGO_SCALE);
      pango_layout_set_ellipsize(trans_layout, PANGO_ELLIPSIZE_END);
    }
    pango_layout_set_text(trans_layout, translation_.c_str(), -1);
    pango_layout_get_pixel_size(trans_layout, &trans_w, &trans_h);
  }

  if (vertical) {
    const double center = static_cast<double>(width) * 0.5;
    const double trans_size = std::max(12.0, font_size_ * 0.62);
    const double gap =
        3.0 + std::max(0.0, static_cast<double>(width) -
                                std::max(110.0, font_size_ * 2.6 + 18.0)) *
                  0.18;
    const double main_cx =
        has_trans ? (center + trans_size * 0.62 + gap) : center;
    DrawVerticalColumn(cr, text_, main_desc, main_cx,
                       static_cast<double>(top_offset),
                       static_cast<double>(content_h), progress_, true);
    if (has_trans && trans_desc != nullptr) {
      const double trans_cx = center - font_size_ * 0.62 - gap;
      DrawVerticalColumn(cr, translation_, trans_desc, trans_cx,
                         static_cast<double>(top_offset),
                         static_cast<double>(content_h), 0.0, false);
    }
  } else {
    const double gap = has_trans ? 6.0 : 0.0;
    const double total_h = static_cast<double>(main_h + trans_h) + gap;
    const double main_y =
        top_offset + std::max(0.0, (content_h - total_h) * 0.5);
    DrawTextWithOutline(cr, main_layout, 12.0, main_y, progress_, true);
    if (has_trans && trans_layout != nullptr) {
      DrawTextWithOutline(cr, trans_layout, 12.0, main_y + main_h + gap, 0.0,
                          false);
    }
  }

  if (trans_desc != nullptr) pango_font_description_free(trans_desc);
  if (trans_layout != nullptr) g_object_unref(trans_layout);
  pango_font_description_free(main_desc);
  g_object_unref(main_layout);
}

gboolean DesktopLyricsOverlay::OnDraw(GtkWidget* widget,
                                      cairo_t* cr,
                                      gpointer user_data) {
  (void)widget;
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self != nullptr) {
    self->Draw(cr);
  }
  return FALSE;
}

gboolean DesktopLyricsOverlay::OnButtonPress(GtkWidget* widget,
                                             GdkEventButton* event,
                                             gpointer user_data) {
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self == nullptr || self->locked_ || event->button != GDK_BUTTON_PRIMARY) {
    return FALSE;
  }

  const int width = gtk_widget_get_allocated_width(widget);
  if (self->hovered_) {
    for (const auto& btn : self->BuildToolbarButtons(width)) {
      if (event->x >= btn.x && event->x <= btn.x + btn.w &&
          event->y >= btn.y && event->y <= btn.y + btn.h) {
        self->SendAction(btn.action);
        return TRUE;
      }
    }
  }

  if (self->backend_ == Backend::kWaylandToplevel) {
    gtk_window_begin_move_drag(
        GTK_WINDOW(widget), static_cast<gint>(event->button),
        static_cast<gint>(std::round(event->x_root)),
        static_cast<gint>(std::round(event->y_root)), event->time);
    return TRUE;
  }

  self->dragging_ = true;
  self->drag_moved_ = false;
  self->drag_offset_x_ = event->x;
  self->drag_offset_y_ = event->y;
  self->drag_start_root_x_ = event->x_root;
  self->drag_start_root_y_ = event->y_root;
  self->drag_start_win_x_ =
      (self->mode_ == "vertical") ? self->vpos_x_ : self->pos_x_;
  self->drag_start_win_y_ =
      (self->mode_ == "vertical") ? self->vpos_y_ : self->pos_y_;
  return TRUE;
}

gboolean DesktopLyricsOverlay::OnButtonRelease(GtkWidget* widget,
                                               GdkEventButton* event,
                                               gpointer user_data) {
  (void)widget;
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self == nullptr || event->button != GDK_BUTTON_PRIMARY) return FALSE;
  if (self->dragging_) {
    self->dragging_ = false;
    if (self->drag_moved_) {
      if (self->mode_ == "vertical") {
        self->has_vpos_ = true;
      } else {
        self->has_pos_ = true;
      }
      self->SendAction("moved");
    }
    return TRUE;
  }
  return FALSE;
}

gboolean DesktopLyricsOverlay::OnMotionNotify(GtkWidget* widget,
                                              GdkEventMotion* event,
                                              gpointer user_data) {
  (void)widget;
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self == nullptr || self->locked_ || !self->dragging_) return FALSE;

  if (self->backend_ == Backend::kX11) {
    const int target_x = self->drag_start_win_x_ +
                         static_cast<int>(std::round(event->x_root -
                                                     self->drag_start_root_x_));
    const int target_y = self->drag_start_win_y_ +
                         static_cast<int>(std::round(event->y_root -
                                                     self->drag_start_root_y_));
    const int cur_x =
        (self->mode_ == "vertical") ? self->vpos_x_ : self->pos_x_;
    const int cur_y =
        (self->mode_ == "vertical") ? self->vpos_y_ : self->pos_y_;
    if (target_x == cur_x && target_y == cur_y) return TRUE;
    self->drag_moved_ = true;
    self->MoveTo(target_x, target_y);
    return TRUE;
  }

  const int dx = static_cast<int>(std::round(event->x - self->drag_offset_x_));
  const int dy = static_cast<int>(std::round(event->y - self->drag_offset_y_));
  if (dx == 0 && dy == 0) return TRUE;

  self->drag_moved_ = true;
  const int cur_x = (self->mode_ == "vertical") ? self->vpos_x_ : self->pos_x_;
  const int cur_y = (self->mode_ == "vertical") ? self->vpos_y_ : self->pos_y_;
  self->MoveTo(cur_x + dx, cur_y + dy);
  return TRUE;
}

gboolean DesktopLyricsOverlay::OnEnterNotify(GtkWidget* widget,
                                             GdkEventCrossing* event,
                                             gpointer user_data) {
  (void)widget;
  (void)event;
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self == nullptr || self->locked_) return FALSE;
  self->hovered_ = true;
  if (self->drawing_area_ != nullptr) {
    gtk_widget_queue_draw(self->drawing_area_);
  }
  return FALSE;
}

gboolean DesktopLyricsOverlay::OnLeaveNotify(GtkWidget* widget,
                                             GdkEventCrossing* event,
                                             gpointer user_data) {
  (void)widget;
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self == nullptr || self->dragging_) return FALSE;
  if (event->detail == GDK_NOTIFY_INFERIOR) return FALSE;
  self->hovered_ = false;
  if (self->drawing_area_ != nullptr) {
    gtk_widget_queue_draw(self->drawing_area_);
  }
  return FALSE;
}

void DesktopLyricsOverlay::OnRealize(GtkWidget* widget, gpointer user_data) {
  (void)widget;
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self != nullptr) {
    self->ApplyClickThrough();
  }
}

void DesktopLyricsOverlay::OnScreenChanged(GtkWidget* widget,
                                           GdkScreen* old_screen,
                                           gpointer user_data) {
  (void)old_screen;
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self == nullptr) return;
  GdkScreen* screen = gtk_widget_get_screen(widget);
  if (screen == nullptr) return;
  GdkVisual* visual = gdk_screen_get_rgba_visual(screen);
  if (visual != nullptr) {
    gtk_widget_set_visual(widget, visual);
    self->composited_ = gdk_screen_is_composited(screen) == TRUE;
  } else {
    self->composited_ = false;
  }
}

gboolean DesktopLyricsOverlay::OnDeleteEvent(GtkWidget* widget,
                                             GdkEvent* event,
                                             gpointer user_data) {
  (void)widget;
  (void)event;
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self != nullptr) {
    self->Hide();
    self->SendAction("close");
  }
  return TRUE;
}

void DesktopLyricsOverlay::OnWindowDestroy(GtkWidget* widget,
                                           gpointer user_data) {
  auto* self = static_cast<DesktopLyricsOverlay*>(user_data);
  if (self == nullptr) return;
  if (widget == self->window_) {
    self->window_ = nullptr;
    self->drawing_area_ = nullptr;
    self->visible_ = false;
    self->hovered_ = false;
    self->dragging_ = false;
  }
}
