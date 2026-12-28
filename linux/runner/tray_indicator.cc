#include "tray_indicator.h"

#include <pango/pangocairo.h>
#include <utility>

namespace {

// Leave room for the panel's margins. GNOME Shell chooses its own font.
constexpr int kTitleWidth = 232 * PANGO_SCALE;
constexpr guint kHoldMs = 2000;
constexpr guint kStepMs = 220;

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
                     if (lost) {
                       self->menu_open_ = false;
                       self->ResetScroll();
                     }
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
  if (scroll_timer_) g_source_remove(scroll_timer_);
  if (root_) {
    g_signal_handlers_disconnect_by_data(root_, this);
    g_clear_object(&root_);
  }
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

void TrayIndicator::SetTitle(const std::string& title) {
  if (title == title_) return;
  ResetScroll();
  title_ = title;
  glyphs_.clear();
  PangoContext* context =
      pango_font_map_create_context(pango_cairo_font_map_get_default());
  g_autoptr(PangoLayout) layout = pango_layout_new(context);
  // The layout retains the context. Pango 1.52 lacks its autoptr cleanup.
  g_object_unref(context);
  g_autoptr(PangoFontDescription) font =
      pango_font_description_from_string("Sans 11");
  pango_layout_set_font_description(layout, font);
  pango_layout_set_text(layout, title.c_str(), -1);
  int width = 0;
  pango_layout_get_size(layout, &width, nullptr);
  if (width <= kTitleWidth) return;

  // Measure once per song. Cursor boundaries keep emoji and accents intact.
  const auto* attrs = pango_layout_get_log_attrs_readonly(layout, nullptr);
  const char* start = title.c_str();
  const char* cursor = start;
  int index = 0;
  while (*cursor) {
    const char* next = cursor;
    do {
      next = g_utf8_next_char(next);
      ++index;
    } while (*next && !attrs[index].is_cursor_position);
    PangoRectangle rect;
    pango_layout_index_to_pos(layout, cursor - start, &rect);
    glyphs_.push_back({std::string(cursor, next), ABS(rect.width)});
    cursor = next;
  }
  // Separate the end of the artist name from the next loop.
  glyphs_.push_back({"\u3000", 15 * PANGO_SCALE});
  glyphs_.push_back({"\u3000", 15 * PANGO_SCALE});
}

void TrayIndicator::ResetScroll() {
  if (scroll_timer_) {
    g_source_remove(scroll_timer_);
    scroll_timer_ = 0;
  }
  position_ = 0;
  if (title_item_ && !glyphs_.empty()) {
    dbusmenu_menuitem_property_set(title_item_, DBUSMENU_MENUITEM_PROP_LABEL,
                                  TitleFrame().c_str());
    ScheduleScroll();
  }
}

void TrayIndicator::ScheduleScroll() {
  if (!menu_open_ || glyphs_.empty() || scroll_timer_) return;
  scroll_timer_ = g_timeout_add(position_ == 0 ? kHoldMs : kStepMs,
      [](gpointer data) -> gboolean {
        auto* self = static_cast<TrayIndicator*>(data);
        self->scroll_timer_ = 0;
        self->AdvanceTitle();
        return G_SOURCE_REMOVE;
      }, this);
}

void TrayIndicator::AdvanceTitle() {
  position_ = (position_ + 1) % glyphs_.size();
  dbusmenu_menuitem_property_set(title_item_, DBUSMENU_MENUITEM_PROP_LABEL,
                                TitleFrame().c_str());
  ScheduleScroll();
}

std::string TrayIndicator::TitleFrame() const {
  if (glyphs_.empty()) return title_;
  std::string frame;
  int remaining = kTitleWidth;
  for (size_t n = 0; n < glyphs_.size(); ++n) {
    const auto& glyph = glyphs_[(position_ + n) % glyphs_.size()];
    if (glyph.width > remaining && n > 0) break;
    frame += glyph.text;
    remaining -= glyph.width;
  }
  // Thin spaces reduce width changes at wide glyph boundaries.
  while (remaining >= 3 * PANGO_SCALE) {
    frame += "\u2009";
    remaining -= 3 * PANGO_SCALE;
  }
  return frame;
}

void TrayIndicator::Update(const std::vector<Item>& items) {
  // The library exports these objects once. Mutate them in place so already
  // connected panels see song, playback and lyrics changes.
  auto* menu = app_indicator_get_menu(indicator_);
  auto* actions = G_ACTION_MAP(app_indicator_get_actions(indicator_));
  g_menu_remove_all(menu);
  ClearActions();
  if (root_) {
    g_signal_handlers_disconnect_by_data(root_, this);
    g_clear_object(&root_);
  }
  title_item_ = nullptr;
  root_ = dbusmenu_menuitem_new();
  g_signal_connect(root_, DBUSMENU_MENUITEM_SIGNAL_EVENT,
      G_CALLBACK(+[](DbusmenuMenuitem*, const gchar* event, GVariant*, guint,
                     TrayIndicator* self) -> gboolean {
        if (g_str_equal(event, DBUSMENU_MENUITEM_EVENT_OPENED)) {
          self->menu_open_ = true;
          self->ScheduleScroll();
        } else if (g_str_equal(event, DBUSMENU_MENUITEM_EVENT_CLOSED)) {
          self->menu_open_ = false;
          self->ResetScroll();
        }
        return FALSE;
      }), this);
  SetTitle(!items.empty() && items.front().action.empty() ? items.front().label
                                                         : "");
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
      const bool is_title = &entry == &items.front() && !enabled;
      if (is_title) title_item_ = item;
      const auto label = is_title ? TitleFrame() : entry.label;
      g_menu_append(section, label.c_str(), (std::string("indicator.") + name).c_str());
      dbusmenu_menuitem_property_set(item, DBUSMENU_MENUITEM_PROP_LABEL, label.c_str());
      dbusmenu_menuitem_property_set_bool(item, DBUSMENU_MENUITEM_PROP_ENABLED, enabled);
    }
    dbusmenu_menuitem_child_append(root_, item);
    g_object_unref(item);
  }
  dbusmenu_server_set_root(legacy_menu_, root_);
  ScheduleScroll();
  app_indicator_set_secondary_activate_target(
      indicator_, g_action_map_lookup_action(actions, "show") ? "show" : nullptr);
  app_indicator_set_status(indicator_, APP_INDICATOR_STATUS_ACTIVE);
}
