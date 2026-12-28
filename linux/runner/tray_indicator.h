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
  void SetTitle(const std::string& title);
  void ResetScroll();
  void ScheduleScroll();
  void AdvanceTitle();
  std::string TitleFrame() const;
  std::string title_;
  struct Glyph {
    std::string text;
    int width;
  };
  std::vector<Glyph> glyphs_;
  size_t position_ = 0;
  guint scroll_timer_ = 0;
  bool menu_open_ = false;
  DbusmenuMenuitem* root_ = nullptr;
  DbusmenuMenuitem* title_item_ = nullptr;  // Owned by root_.

  bool connected_ = false;
  bool window_hidden_ = false;
  Dispatch dispatch_;
  AppIndicator* indicator_;
  DbusmenuServer* legacy_menu_;
};

#endif  // RUNNER_TRAY_INDICATOR_H_
