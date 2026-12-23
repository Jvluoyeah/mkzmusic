# Build only the shared C library. Distribution packages for the GTK-free
# implementation are not yet available on all of our Linux build hosts.
enable_language(C)
include(GNUInstallDirs)
pkg_check_modules(DEPS REQUIRED gio-2.0 gobject-2.0)
set(AYATANA_REV 4fa65d8ce1a7f1a1f22cefe3d5bdd47667f188d0) # 2.0.3
set(AYATANA_ARCHIVE "${CMAKE_BINARY_DIR}/libayatana-appindicator-glib-2.0.3.tar.gz")
set(AYATANA_SRC "${CMAKE_BINARY_DIR}/libayatana-appindicator-glib-${AYATANA_REV}")
file(DOWNLOAD
  "https://codeload.github.com/AyatanaIndicators/libayatana-appindicator-glib/tar.gz/${AYATANA_REV}"
  "${AYATANA_ARCHIVE}" TLS_VERIFY ON
  EXPECTED_HASH SHA256=8e7e76556fd95cdda9d11407a692700ec4f74179fad80aec2c655c5c7cfe68cc)
if(NOT EXISTS "${AYATANA_SRC}/src/CMakeLists.txt")
  execute_process(COMMAND "${CMAKE_COMMAND}" -E tar xzf "${AYATANA_ARCHIVE}"
    WORKING_DIRECTORY "${CMAKE_BINARY_DIR}" RESULT_VARIABLE result)
  if(NOT result EQUAL 0)
    message(FATAL_ERROR "Could not extract Ayatana AppIndicator GLib")
  endif()
endif()
add_subdirectory("${AYATANA_SRC}/src" ayatana-glib EXCLUDE_FROM_ALL)
# Keep the library's log domain private to its own compilation units.
set_property(TARGET ayatana-appindicator-glib PROPERTY INTERFACE_COMPILE_DEFINITIONS "")
