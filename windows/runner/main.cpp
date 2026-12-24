#include "app_name.h"
#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <cstdlib>
#include <functional>
#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {
struct Instance {
  std::wstring name;
  HWND window = nullptr;
};

BOOL CALLBACK FindInstance(HWND hwnd, LPARAM param) {
  auto* app = reinterpret_cast<Instance*>(param);
  if (!GetPropW(hwnd, app->name.c_str())) return TRUE;
  app->window = hwnd;
  return FALSE;
}

// Keep the mutex owned by the UI thread until process exit, even when hidden.
bool ClaimInstance(Instance& app) {
  wchar_t path[32768];
  const DWORD length = GetModuleFileNameW(nullptr, path, ARRAYSIZE(path));
  if (!length || length >= ARRAYSIZE(path)) return true;
  CharLowerBuffW(path, length);
  app.name = L"Lunote.Main." +
             std::to_wstring(std::hash<std::wstring>{}(std::wstring(path, length)));
  const std::wstring key = L"Local\\" + app.name;
  const HANDLE mutex = CreateMutexW(nullptr, TRUE, key.c_str());
  if (!mutex || GetLastError() != ERROR_ALREADY_EXISTS) return true;

  // A simultaneous launch may arrive before the first window exists.
  for (int i = 0; i < 200; ++i) {
    const DWORD wait = WaitForSingleObject(mutex, 25);
    if (wait == WAIT_OBJECT_0 || wait == WAIT_ABANDONED) return true;
    EnumWindows(FindInstance, reinterpret_cast<LPARAM>(&app));
    if (app.window) {
      DWORD pid = 0;
      GetWindowThreadProcessId(app.window, &pid);
      AllowSetForegroundWindow(pid);
      PostMessageW(app.window, kActivatePlayer, 0, 0);
      break;
    }
  }
  CloseHandle(mutex);
  return false;
}
void ConfigureDirectNeteaseNoProxy() {
  const char* kNeteaseBypass =
      "126.net,.126.net,163.com,.163.com,127.net,.127.net,"
      "netease.com,.netease.com,163yun.com,.163yun.com";
  std::string current;
  char buffer[4096];
  DWORD len = GetEnvironmentVariableA("NO_PROXY", buffer, ARRAYSIZE(buffer));
  if (len == 0 || len >= ARRAYSIZE(buffer)) {
    len = GetEnvironmentVariableA("no_proxy", buffer, ARRAYSIZE(buffer));
  }
  if (len > 0 && len < ARRAYSIZE(buffer)) {
    current.assign(buffer, len);
  }
  if (current.find("126.net") == std::string::npos) {
    if (!current.empty() && current.back() != ',') {
      current.push_back(',');
    }
    current.append(kNeteaseBypass);
  }
  _putenv_s("NO_PROXY", current.c_str());
  _putenv_s("no_proxy", current.c_str());
}
}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  Instance app;
  if (!ClaimInstance(app)) return EXIT_SUCCESS;
  ConfigureDirectNeteaseNoProxy();
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(AppDisplayName(), origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);
  if (!app.name.empty()) {
    SetPropW(window.GetHandle(), app.name.c_str(), window.GetHandle());
  }

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
