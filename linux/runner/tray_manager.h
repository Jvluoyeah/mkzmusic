#ifndef RUNNER_TRAY_MANAGER_H_
#define RUNNER_TRAY_MANAGER_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>
#include <libayatana-appindicator/app-indicator.h>

#include <string>
#include <utility>
#include <vector>

class TrayManager {
 public:
  TrayManager(GtkWindow* window, FlView* view, FlBinaryMessenger* messenger);
  ~TrayManager();

  bool ShouldInterceptClose() const;
  void HideWindow();
  void ShowWindow();

 private:
  struct MenuItemData {
    std::string label;
    std::string action;
  };

  static void OnMethodCall(FlMethodChannel* channel,
                           FlMethodCall* method_call,
                           gpointer user_data);
  static void OnMenuItemActivated(GtkMenuItem* item, gpointer user_data);
  static gboolean OnRestoreRefresh(gpointer user_data);
  static gboolean OnRestoreSizeBounce(gpointer user_data);

  void HandleMethodCall(FlMethodCall* method_call);
  bool SetEnabled(bool enabled);
  void UpdateMenu(const std::vector<MenuItemData>& items);
  void RebuildMenu();
  void QuitApplication();
  void DispatchAction(const std::string& action);
  void CancelRestoreTimers();

  GtkWindow* window_;
  FlView* view_;
  FlMethodChannel* channel_;
  AppIndicator* indicator_ = nullptr;
  GtkWidget* menu_ = nullptr;
  bool enabled_ = false;
  int saved_width_ = 0;
  int saved_height_ = 0;
  bool was_maximized_ = false;
  guint restore_timer_id_ = 0;
  guint bounce_idle_id_ = 0;
  std::vector<MenuItemData> menu_items_;
};

#endif  // RUNNER_TRAY_MANAGER_H_
