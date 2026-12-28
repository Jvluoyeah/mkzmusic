#include "app_name.h"
#ifndef RUNNER_DESKTOP_LYRICS_OVERLAY_H_
#define RUNNER_DESKTOP_LYRICS_OVERLAY_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <cstdint>
#include <string>
#include <vector>

class DesktopLyricsOverlay {
 public:
  DesktopLyricsOverlay(GtkWindow* parent_window, FlBinaryMessenger* messenger);
  ~DesktopLyricsOverlay();

  bool IsSupported() const;

 private:
  enum class Backend {
    kNone,
    kX11,
    kWaylandLayerShell,
    kWaylandToplevel,
  };

  struct ToolbarButton {
    double x;
    double y;
    double w;
    double h;
    std::string action;
  };

  static Backend DetectBackend();
  static void OnMethodCall(FlMethodChannel* channel,
                           FlMethodCall* method_call,
                           gpointer user_data);
  static void OnFontDialogResponse(GtkDialog* dialog,
                                   gint response_id,
                                   gpointer user_data);
  static gboolean OnDraw(GtkWidget* widget, cairo_t* cr, gpointer user_data);
  static gboolean OnButtonPress(GtkWidget* widget,
                                GdkEventButton* event,
                                gpointer user_data);
  static gboolean OnButtonRelease(GtkWidget* widget,
                                  GdkEventButton* event,
                                  gpointer user_data);
  static gboolean OnMotionNotify(GtkWidget* widget,
                                 GdkEventMotion* event,
                                 gpointer user_data);
  static gboolean OnEnterNotify(GtkWidget* widget,
                                GdkEventCrossing* event,
                                gpointer user_data);
  static gboolean OnLeaveNotify(GtkWidget* widget,
                                GdkEventCrossing* event,
                                gpointer user_data);
  static void OnRealize(GtkWidget* widget, gpointer user_data);
  static void OnScreenChanged(GtkWidget* widget,
                              GdkScreen* old_screen,
                              gpointer user_data);
  static gboolean OnDeleteEvent(GtkWidget* widget,
                                GdkEvent* event,
                                gpointer user_data);
  static void OnWindowDestroy(GtkWidget* widget, gpointer user_data);

  void HandleMethodCall(FlMethodCall* method_call);
  void EnsureWindow();
  void Show();
  void Hide();
  void ApplyGeometry();
  void ApplyPosition();
  void MoveTo(int x, int y);
  void ApplyClickThrough();
  void ResetPosition();
  void GetWorkArea(GdkRectangle* rect) const;
  void SendAction(const std::string& action);
  void OpenFontDialog(FlMethodCall* method_call,
                      const std::string& current_font);
  std::vector<ToolbarButton> BuildToolbarButtons(int width) const;
  void Draw(cairo_t* cr);
  void DrawToolbarIcon(cairo_t* cr, const ToolbarButton& btn) const;
  void DrawTextWithOutline(cairo_t* cr,
                           PangoLayout* layout,
                           double x,
                           double y,
                           double progress,
                           bool is_accent_line) const;
  void DrawVerticalColumn(cairo_t* cr,
                          const std::string& text,
                          PangoFontDescription* desc,
                          double cx,
                          double top,
                          double avail_h,
                          double progress,
                          bool is_accent_line) const;

  GtkWindow* parent_window_ = nullptr;
  Backend backend_;
  FlMethodChannel* channel_ = nullptr;
  GtkWidget* window_ = nullptr;
  GtkWidget* drawing_area_ = nullptr;
  GtkWidget* font_dialog_ = nullptr;
  FlMethodCall* pending_font_call_ = nullptr;
  bool visible_ = false;
  bool composited_ = true;
  bool hovered_ = false;
  bool dragging_ = false;
  bool drag_moved_ = false;
  double drag_offset_x_ = 0.0;
  double drag_offset_y_ = 0.0;
  double drag_start_root_x_ = 0.0;
  double drag_start_root_y_ = 0.0;
  int drag_start_win_x_ = 0;
  int drag_start_win_y_ = 0;

  // Render state synced from Dart
  std::string text_ = app_display_name();
  std::string translation_;
  std::string mode_ = "floating";
  bool locked_ = false;
  bool playing_ = false;
  double progress_ = 0.0;
  double font_size_ = 22.0;
  int width_percent_ = 0;
  int cross_size_ = 0;
  std::string font_ = "Noto Sans CJK SC";
  uint32_t outline_argb_ = 0xC80C0E14;
  uint32_t accent_argb_ = 0xFF1ED760;
  uint32_t played_start_argb_ = 0xFF50FF92;
  uint32_t played_end_argb_ = 0xFF73FFB5;
  uint32_t unplayed_start_argb_ = 0xF5FAFCFF;
  uint32_t unplayed_end_argb_ = 0xF5FAFCFF;
  bool gradient_vertical_ = false;

  // Cached window geometry and saved positions
  int win_width_ = 640;
  int win_height_ = 128;
  bool has_pos_ = false;
  int pos_x_ = 0;
  int pos_y_ = 0;
  bool has_vpos_ = false;
  int vpos_x_ = 0;
  int vpos_y_ = 0;
};

#endif  // RUNNER_DESKTOP_LYRICS_OVERLAY_H_
