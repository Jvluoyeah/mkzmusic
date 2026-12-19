#pragma once
#include <glib.h>

inline const char* app_display_name() {
  const char* locale = g_get_language_names()[0];
  return g_str_has_prefix(locale, "zh") ? "月律" : "Lunote";
}
