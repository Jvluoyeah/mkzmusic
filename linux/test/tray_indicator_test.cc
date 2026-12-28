#include "tray_indicator.h"

#include <string>
#include <vector>

namespace {

constexpr char kPath[] = "/org/ayatana/appindicator/org_example_Player";
constexpr char kItem[] = "org.kde.StatusNotifierItem";
constexpr char kLegacy[] = "com.canonical.dbusmenu";

// Call our own session bus exports asynchronously so GLib can serve the call.
GVariant* Call(GDBusConnection* bus, const char* interface, const char* method,
               GVariant* args) {
  GVariant* reply = nullptr;
  g_dbus_connection_call(
      bus, g_dbus_connection_get_unique_name(bus), kPath, interface, method,
      args, nullptr, G_DBUS_CALL_FLAGS_NONE, 3000, nullptr,
      [](GObject* source, GAsyncResult* result, gpointer data) {
        g_autoptr(GError) error = nullptr;
        *static_cast<GVariant**>(data) = g_dbus_connection_call_finish(
            G_DBUS_CONNECTION(source), result, &error);
        g_assert_no_error(error);
      }, &reply);
  while (!reply) g_main_context_iteration(nullptr, TRUE);
  return reply;
}

// Emulate a panel restart on the private bus used by dbus-run-session.
guint RegisterWatcher(GDBusConnection* bus) {
  g_autoptr(GDBusNodeInfo) node = g_dbus_node_info_new_for_xml(
      "<node><interface name='org.kde.StatusNotifierWatcher'>"
      "<method name='RegisterStatusNotifierItem'><arg type='s' direction='in'/>"
      "</method></interface></node>", nullptr);
  static const GDBusInterfaceVTable vtable = {
      [](GDBusConnection*, const char*, const char*, const char*, const char*,
         GVariant* args, GDBusMethodInvocation* call, gpointer) {
        const char* path = nullptr;
        g_variant_get(args, "(&s)", &path);
        g_assert_cmpstr(path, ==, kPath);
        g_dbus_method_invocation_return_value(call, nullptr);
      }, nullptr, nullptr, {}};
  const guint registration = g_dbus_connection_register_object(
      bus, "/StatusNotifierWatcher", node->interfaces[0], &vtable, nullptr,
      nullptr, nullptr);
  g_assert_cmpuint(registration, !=, 0);
  return registration;
}

std::string ReadTitle(GDBusConnection* bus) {
  g_autoptr(GVariant) layout = Call(bus, kLegacy, "GetLayout",
      g_variant_new("(iias)", 0, 1, nullptr));
  g_autoptr(GVariant) root = g_variant_get_child_value(layout, 1);
  g_autoptr(GVariant) children = g_variant_get_child_value(root, 2);
  g_autoptr(GVariant) first = nullptr;
  g_variant_get_child(children, 0, "v", &first);
  g_autoptr(GVariant) props = g_variant_get_child_value(first, 1);
  const char* label = nullptr;
  g_assert_true(g_variant_lookup(props, "label", "&s", &label));
  return label;
}

void WaitForMenu(guint milliseconds) {
  g_autoptr(GMainLoop) loop = g_main_loop_new(nullptr, FALSE);
  g_timeout_add(milliseconds, [](gpointer data) -> gboolean {
    g_main_loop_quit(static_cast<GMainLoop*>(data));
    return G_SOURCE_REMOVE;
  }, loop);
  g_main_loop_run(loop);
}

}  // namespace

int main() {
  g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  g_assert_nonnull(bus);
  const guint registration = RegisterWatcher(bus);
  const guint timeout = g_timeout_add_seconds(10, [](gpointer) -> gboolean {
    g_error("Timed out waiting for the tray watcher");
  }, nullptr);
  std::vector<std::string> events;
  for (int i = 0; i < 2; ++i) {
    TrayIndicator tray("org.example.Player", "audio-x-generic", "Player",
                       [&](const std::string& action) { events.push_back(action); });
    tray.Update({{"Song", ""}, {"", ""}, {"Show", "show"}, {"Play", "play"}});
    g_assert_false(tray.connected());
    // Let Ayatana acquire the bus before introducing the watcher.
    WaitForMenu(50);
    const guint owner = g_bus_own_name_on_connection(
        bus, "org.kde.StatusNotifierWatcher", G_BUS_NAME_OWNER_FLAGS_NONE,
        nullptr, nullptr, nullptr, nullptr);
    // Wait for actual registration, not just an empty main-loop queue.
    while (!tray.connected()) g_main_context_iteration(nullptr, TRUE);
    g_autoptr(GVariant) primary = Call(bus, kItem, "Activate", g_variant_new("(ii)", 0, 0));
    g_autoptr(GVariant) secondary = Call(bus, kItem, "SecondaryActivate", g_variant_new("(ii)", 0, 0));
    g_autoptr(GVariant) play = Call(bus, "org.gtk.Actions", "Activate",
        g_variant_new("(sava{sv})", "play", nullptr, nullptr));
    g_assert_true(ReadTitle(bus) == "Song");
    const std::string title = "👩‍🎤月律 · " + std::string(80, 'W') + " / 歌手";
    tray.Update({{title, ""}, {"", ""}, {"Show", "show"}, {"Pause", "play"}});
    const auto initial = ReadTitle(bus);
    g_assert_true(initial.size() < title.size());
    g_assert_true(g_str_has_prefix(initial.c_str(), "👩‍🎤月律"));
    g_autoptr(GVariant) layout = Call(bus, kLegacy, "GetLayout",
        g_variant_new("(iias)", 0, -1, nullptr));
    g_autoptr(GVariant) root = g_variant_get_child_value(layout, 1);
    g_autoptr(GVariant) children = g_variant_get_child_value(root, 2);
    g_assert_cmpuint(g_variant_n_children(children), ==, 4);
    g_autoptr(GVariant) last = nullptr;
    g_variant_get_child(children, 3, "v", &last);
    gint id;
    g_variant_get_child(last, 0, "i", &id);
    g_autoptr(GVariant) props = g_variant_get_child_value(last, 1);
    const char* label = nullptr;
    g_assert_true(g_variant_lookup(props, "label", "&s", &label));
    g_assert_cmpstr(label, ==, "Pause");
    if (i == 0) {
      g_autoptr(GVariant) opened = Call(bus, kLegacy, "Event",
          g_variant_new("(isvu)", 0, "opened", g_variant_new_int32(0), 0));
      WaitForMenu(500);
      g_assert_true(ReadTitle(bus) == initial);
      WaitForMenu(1800);
      g_assert_true(ReadTitle(bus) != initial);
      g_autoptr(GVariant) closed = Call(bus, kLegacy, "Event",
          g_variant_new("(isvu)", 0, "closed", g_variant_new_int32(0), 0));
      WaitForMenu(300);
      g_assert_true(ReadTitle(bus) == initial);
    }
    // The action ID captured before scrolling must remain valid.
    g_autoptr(GVariant) click = Call(bus, kLegacy, "Event",
        g_variant_new("(isvu)", id, "clicked", g_variant_new_int32(0), 0));
    const std::vector<std::string> expected{"show", "show", "play", "play"};
    g_assert_true(events == expected);
    events.clear();
    const bool hidden = i == 1;
    tray.SetWindowHidden(hidden);
    g_bus_unown_name(owner);
    while (tray.connected()) g_main_context_iteration(nullptr, TRUE);
    g_assert_cmpuint(events.size(), ==, hidden ? 1 : 0);
    if (hidden) g_assert_cmpstr(events.front().c_str(), ==, "show");
    events.clear();
  }
  g_source_remove(timeout);
  g_dbus_connection_unregister_object(bus, registration);
  return 0;
}
