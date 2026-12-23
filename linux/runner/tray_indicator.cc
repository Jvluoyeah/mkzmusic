#include "tray_indicator.h"

#include <utility>

namespace {

// Mirror Ayatana 2.0's Menu object path for panels that only speak DBusMenu.
std::string MenuPath(std::string id) {
  for (char& c : id) {
    if (!g_ascii_isalnum(c)) c = '_';
  }
  return "/org/ayatana/appindicator/" + id;
}

void ActivateLegacyItem(DbusmenuMenuitem*, guint, GSimpleAction* action) {
  g_action_activate(G_ACTION(action), nullptr);
}

}  // namespace

TrayIndicator::TrayIndicator(const char* id, const char* icon, const char* title,
                             Dispatch dispatch)
    : dispatch_(std::move(dispatch)),
      indicator_(app_indicator_new(id, icon, APP_INDICATOR_CATEGORY_APPLICATION_STATUS)),
      legacy_menu_(dbusmenu_server_new(MenuPath(id).c_str())) {
  // Unlike the old GTK library, the GLib library has no fallback tray icon.
  g_signal_connect(indicator_, "connection-changed",
                   G_CALLBACK(+[](AppIndicator*, gboolean connected, TrayIndicator* self) {
                     const bool lost = self->connected_ && !connected;
                     self->connected_ = connected;
                     if (lost && self->window_hidden_) {
                       self->dispatch_("show");
                     }
                   }), this);
  app_indicator_set_title(indicator_, title);
  g_autoptr(GMenu) menu = g_menu_new();
  g_autoptr(GSimpleActionGroup) actions = g_simple_action_group_new();
  app_indicator_set_menu(indicator_, menu);
  app_indicator_set_actions(indicator_, actions);
  g_signal_connect(indicator_, "activate",
                   G_CALLBACK(+[](AppIndicator*, gint, gint, TrayIndicator* self) {
                     self->dispatch_("show");
                   }), this);
}

TrayIndicator::~TrayIndicator() {
  app_indicator_set_status(indicator_, APP_INDICATOR_STATUS_PASSIVE);
  g_signal_handlers_disconnect_by_data(indicator_, this);
  ClearActions();
  g_clear_object(&legacy_menu_);
  g_clear_object(&indicator_);
}

void TrayIndicator::ClearActions() {
  auto* group = app_indicator_get_actions(indicator_);
  g_auto(GStrv) names = g_action_group_list_actions(G_ACTION_GROUP(group));
  for (auto** name = names; *name; ++name) {
    auto* action = g_action_map_lookup_action(G_ACTION_MAP(group), *name);
    g_signal_handlers_disconnect_by_data(action, this);
    g_action_map_remove_action(G_ACTION_MAP(group), *name);
  }
}

void TrayIndicator::Update(const std::vector<Item>& items) {
  // The library exports these objects once. Mutate them in place so already
  // connected panels see song, playback and lyrics changes.
  auto* menu = app_indicator_get_menu(indicator_);
  auto* actions = G_ACTION_MAP(app_indicator_get_actions(indicator_));
  g_menu_remove_all(menu);
  ClearActions();
  auto* root = dbusmenu_menuitem_new();
  g_autoptr(GMenu) section = nullptr;
  for (const auto& entry : items) {
    auto* item = dbusmenu_menuitem_new();
    if (entry.label.empty()) {
      g_clear_object(&section);
      dbusmenu_menuitem_property_set(item, DBUSMENU_MENUITEM_PROP_TYPE, "separator");
    } else {
      if (!section) {
        section = g_menu_new();
        g_menu_append_section(menu, nullptr, G_MENU_MODEL(section));
      }
      const bool enabled = !entry.action.empty();
      const char* name = enabled ? entry.action.c_str() : "title";
      g_autoptr(GSimpleAction) action = g_simple_action_new(name, nullptr);
      g_simple_action_set_enabled(action, enabled);
      if (enabled) {
        g_signal_connect(action, "activate",
                         G_CALLBACK(+[](GSimpleAction* source, GVariant*, TrayIndicator* self) {
                           self->dispatch_(g_action_get_name(G_ACTION(source)));
                         }), this);
        g_signal_connect_object(item, DBUSMENU_MENUITEM_SIGNAL_ITEM_ACTIVATED,
                                G_CALLBACK(ActivateLegacyItem), action, G_CONNECT_DEFAULT);
      }
      g_action_map_add_action(actions, G_ACTION(action));
      g_menu_append(section, entry.label.c_str(), (std::string("indicator.") + name).c_str());
      dbusmenu_menuitem_property_set(item, DBUSMENU_MENUITEM_PROP_LABEL, entry.label.c_str());
      dbusmenu_menuitem_property_set_bool(item, DBUSMENU_MENUITEM_PROP_ENABLED, enabled);
    }
    dbusmenu_menuitem_child_append(root, item);
    g_object_unref(item);
  }
  dbusmenu_server_set_root(legacy_menu_, root);
  g_object_unref(root);
  app_indicator_set_secondary_activate_target(
      indicator_, g_action_map_lookup_action(actions, "show") ? "show" : nullptr);
  app_indicator_set_status(indicator_, APP_INDICATOR_STATUS_ACTIVE);
}
