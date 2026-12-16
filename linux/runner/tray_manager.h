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
  TrayManager(GtkWindow* window, FlBinaryMessenger* messenger);
  ~TrayManager();

  bool ShouldInterceptClose() const;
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

  void HandleMethodCall(FlMethodCall* method_call);
  bool SetEnabled(bool enabled);
  void UpdateMenu(const std::vector<MenuItemData>& items);
  void RebuildMenu();
  void QuitApplication();
  void DispatchAction(const std::string& action);

  GtkWindow* window_;
  FlMethodChannel* channel_;
  AppIndicator* indicator_ = nullptr;
  GtkWidget* menu_ = nullptr;
  bool enabled_ = false;
  std::vector<MenuItemData> menu_items_;
};

#endif  // RUNNER_TRAY_MANAGER_H_
