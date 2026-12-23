#ifndef RUNNER_TRAY_INDICATOR_H_
#define RUNNER_TRAY_INDICATOR_H_

#include <ayatana-appindicator.h>
#include <libdbusmenu-glib/server.h>

#include <functional>
#include <string>
#include <vector>

class TrayIndicator {
 public:
  struct Item {
    std::string label;
    std::string action;
  };
  using Dispatch = std::function<void(const std::string&)>;

  TrayIndicator(const char* id, const char* icon, const char* title,
                Dispatch dispatch);
  ~TrayIndicator();
  TrayIndicator(const TrayIndicator&) = delete;
  TrayIndicator& operator=(const TrayIndicator&) = delete;

  bool connected() const { return connected_; }
  void SetWindowHidden(bool hidden) { window_hidden_ = hidden; }
  void Update(const std::vector<Item>& items);

 private:
  void ClearActions();
  bool connected_ = false;
  bool window_hidden_ = false;
  Dispatch dispatch_;
  AppIndicator* indicator_;
  DbusmenuServer* legacy_menu_;
};

#endif  // RUNNER_TRAY_INDICATOR_H_
