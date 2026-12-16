#include "tray_manager.h"

#include <cstring>

namespace {

constexpr char kTrayChannelName[] = "mikazsuki/tray";
constexpr char kActionDataKey[] = "mikazsuki-tray-action";

std::string ResolveTrayIconName() {
  GtkIconTheme* theme = gtk_icon_theme_get_default();
  if (theme != nullptr && gtk_icon_theme_has_icon(theme, APPLICATION_ID)) {
    return APPLICATION_ID;
  }
  return "audio-x-generic";
}

void FreeActionString(gpointer data) {
  delete static_cast<std::string*>(data);
}

}  // namespace

TrayManager::TrayManager(GtkWindow* window, FlBinaryMessenger* messenger)
    : window_(window) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  channel_ = fl_method_channel_new(messenger, kTrayChannelName,
                                   FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel_, OnMethodCall, this,
                                            nullptr);
}

TrayManager::~TrayManager() {
  if (channel_ != nullptr) {
    fl_method_channel_set_method_call_handler(channel_, nullptr, nullptr,
                                              nullptr);
    g_clear_object(&channel_);
  }
  SetEnabled(false);
}

bool TrayManager::ShouldInterceptClose() const {
  return enabled_ && indicator_ != nullptr;
}

void TrayManager::ShowWindow() {
  if (window_ == nullptr) return;
  gtk_widget_show(GTK_WIDGET(window_));
  gtk_window_deiconify(window_);
  gtk_window_present(window_);
}

void TrayManager::OnMethodCall(FlMethodChannel* channel,
                               FlMethodCall* method_call,
                               gpointer user_data) {
  (void)channel;
  auto* self = static_cast<TrayManager*>(user_data);
  if (self != nullptr) {
    self->HandleMethodCall(method_call);
  }
}

void TrayManager::OnMenuItemActivated(GtkMenuItem* item, gpointer user_data) {
  auto* self = static_cast<TrayManager*>(user_data);
  if (self == nullptr) return;
  auto* action = static_cast<std::string*>(
      g_object_get_data(G_OBJECT(item), kActionDataKey));
  if (action == nullptr || action->empty()) return;
  self->DispatchAction(*action);
}

void TrayManager::HandleMethodCall(FlMethodCall* method_call) {
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  if (std::strcmp(method, "enable") == 0) {
    if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_BOOL) {
      fl_method_call_respond_error(method_call, "invalid_args",
                                   "Expected boolean argument", nullptr,
                                   nullptr);
      return;
    }
    bool requested = fl_value_get_bool(args);
    bool ok = SetEnabled(requested);
    g_autoptr(FlValue) result = fl_value_new_bool(ok);
    fl_method_call_respond_success(method_call, result, nullptr);
    return;
  }

  if (std::strcmp(method, "updateMenu") == 0) {
    if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_LIST) {
      fl_method_call_respond_error(method_call, "invalid_args",
                                   "Expected list argument", nullptr, nullptr);
      return;
    }
    std::vector<MenuItemData> parsed;
    const size_t len = fl_value_get_length(args);
    parsed.reserve(len);
    for (size_t i = 0; i < len; ++i) {
      FlValue* entry = fl_value_get_list_value(args, i);
      if (entry == nullptr || fl_value_get_type(entry) != FL_VALUE_TYPE_MAP) {
        continue;
      }
      FlValue* label_val = fl_value_lookup_string(entry, "label");
      FlValue* action_val = fl_value_lookup_string(entry, "action");
      std::string label =
          (label_val != nullptr &&
           fl_value_get_type(label_val) == FL_VALUE_TYPE_STRING)
              ? fl_value_get_string(label_val)
              : "";
      std::string action =
          (action_val != nullptr &&
           fl_value_get_type(action_val) == FL_VALUE_TYPE_STRING)
              ? fl_value_get_string(action_val)
              : "";
      parsed.push_back({std::move(label), std::move(action)});
    }
    UpdateMenu(parsed);
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }

  if (std::strcmp(method, "quit") == 0) {
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    QuitApplication();
    return;
  }

  fl_method_call_respond_not_implemented(method_call, nullptr);
}

bool TrayManager::SetEnabled(bool enabled) {
  if (enabled) {
    if (indicator_ == nullptr) {
      const std::string icon_name = ResolveTrayIconName();
      indicator_ = app_indicator_new(APPLICATION_ID, icon_name.c_str(),
                                     APP_INDICATOR_CATEGORY_APPLICATION_STATUS);
      if (indicator_ == nullptr) {
        enabled_ = false;
        return false;
      }
      app_indicator_set_title(indicator_, "Mikazsuki's Playlist");
    }
    enabled_ = true;
    RebuildMenu();
    app_indicator_set_status(indicator_, APP_INDICATOR_STATUS_ACTIVE);
    return true;
  }

  bool was_enabled = enabled_;
  enabled_ = false;
  if (indicator_ != nullptr) {
    app_indicator_set_status(indicator_, APP_INDICATOR_STATUS_PASSIVE);
    g_clear_object(&indicator_);
  }
  if (menu_ != nullptr) {
    gtk_widget_destroy(menu_);
    menu_ = nullptr;
  }
  if (was_enabled) {
    ShowWindow();
  }
  return true;
}

void TrayManager::UpdateMenu(const std::vector<MenuItemData>& items) {
  menu_items_ = items;
  if (enabled_ && indicator_ != nullptr) {
    RebuildMenu();
  }
}

void TrayManager::RebuildMenu() {
  if (indicator_ == nullptr) return;

  GtkWidget* new_menu = gtk_menu_new();
  GtkWidget* primary_show_item = nullptr;

  std::vector<MenuItemData> items = menu_items_;
  if (items.empty()) {
    items = {
        {"Mikazsuki's Playlist", ""},
        {"", ""},
        {"显示主窗口", "show"},
        {"退出", "quit"},
    };
  }

  for (const auto& entry : items) {
    GtkWidget* item = nullptr;
    if (entry.label.empty()) {
      item = gtk_separator_menu_item_new();
    } else {
      item = gtk_menu_item_new_with_label(entry.label.c_str());
      if (entry.action.empty()) {
        gtk_widget_set_sensitive(item, FALSE);
      } else {
        auto* action_copy = new std::string(entry.action);
        g_object_set_data_full(G_OBJECT(item), kActionDataKey, action_copy,
                               FreeActionString);
        g_signal_connect(item, "activate", G_CALLBACK(OnMenuItemActivated),
                         this);
        if (entry.action == "show" && primary_show_item == nullptr) {
          primary_show_item = item;
        }
      }
    }
    gtk_menu_shell_append(GTK_MENU_SHELL(new_menu), item);
  }

  gtk_widget_show_all(new_menu);
  app_indicator_set_menu(indicator_, GTK_MENU(new_menu));
  if (primary_show_item != nullptr) {
    app_indicator_set_secondary_activate_target(indicator_, primary_show_item);
  }

  if (menu_ != nullptr) {
    gtk_widget_destroy(menu_);
  }
  menu_ = new_menu;
}

void TrayManager::QuitApplication() {
  enabled_ = false;
  if (indicator_ != nullptr) {
    app_indicator_set_status(indicator_, APP_INDICATOR_STATUS_PASSIVE);
    g_clear_object(&indicator_);
  }
  if (menu_ != nullptr) {
    gtk_widget_destroy(menu_);
    menu_ = nullptr;
  }
  if (window_ != nullptr) {
    gtk_window_close(window_);
  }
}

void TrayManager::DispatchAction(const std::string& action) {
  if (action == "show") {
    ShowWindow();
    return;
  }
  if (channel_ != nullptr) {
    g_autoptr(FlValue) arg = fl_value_new_string(action.c_str());
    fl_method_channel_invoke_method(channel_, "onAction", arg, nullptr, nullptr,
                                    nullptr);
    return;
  }
  if (action == "quit") {
    QuitApplication();
  }
}
