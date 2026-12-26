#ifndef RUNNER_DIRECT_NETWORK_H_
#define RUNNER_DIRECT_NETWORK_H_

#include <windows.h>

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <string>
#include <vector>

namespace direct_network {

struct OriginalNoProxyState {
  bool captured = false;
  bool has_upper = false;
  bool has_lower = false;
  std::string upper;
  std::string lower;
};

inline OriginalNoProxyState& SavedState() {
  static OriginalNoProxyState state;
  return state;
}

inline bool TryReadEnvVar(const char* name, std::string* out) {
  const DWORD required = GetEnvironmentVariableA(name, nullptr, 0);
  if (required == 0) {
    if (GetLastError() == ERROR_ENVVAR_NOT_FOUND) {
      out->clear();
      return false;
    }
    out->clear();
    return true;
  }
  std::string buffer(static_cast<size_t>(required), '\0');
  const DWORD written = GetEnvironmentVariableA(name, buffer.data(), required);
  if (written == 0 || written >= required) {
    out->clear();
    return false;
  }
  buffer.resize(static_cast<size_t>(written));
  *out = std::move(buffer);
  return true;
}

inline void WriteEnvVar(const char* name, const std::string* value) {
  if (value == nullptr) {
    SetEnvironmentVariableA(name, nullptr);
    _putenv_s(name, "");
  } else {
    SetEnvironmentVariableA(name, value->c_str());
    _putenv_s(name, value->c_str());
  }
}

inline std::string TrimLowerAscii(const std::string& raw) {
  size_t start = 0;
  while (start < raw.size() &&
         std::isspace(static_cast<unsigned char>(raw[start]))) {
    ++start;
  }
  size_t end = raw.size();
  while (end > start &&
         std::isspace(static_cast<unsigned char>(raw[end - 1]))) {
    --end;
  }
  std::string out;
  out.reserve(end - start);
  for (size_t i = start; i < end; ++i) {
    out.push_back(static_cast<char>(
        std::tolower(static_cast<unsigned char>(raw[i]))));
  }
  return out;
}

// Keep suffixes in sync with lib/common/netease_network.dart.
inline void SetDirectNeteaseNoProxy(bool enabled) {
  static const char* const kNeteaseBypassEntries[] = {
      "126.net",      ".126.net",      "163.com",      ".163.com",
      "127.net",      ".127.net",      "netease.com",  ".netease.com",
      "163yun.com",   ".163yun.com",   "126.com",      ".126.com",
      "163.cn",       ".163.cn",       "163jiasu.com", ".163jiasu.com",
      "166cdn.com",   ".166cdn.com",   "ydstatic.com", ".ydstatic.com",
  };

  auto& state = SavedState();
  if (!state.captured) {
    state.has_upper = TryReadEnvVar("NO_PROXY", &state.upper);
    state.has_lower = TryReadEnvVar("no_proxy", &state.lower);
    state.captured = true;
  }

  if (!enabled) {
    WriteEnvVar("NO_PROXY", state.has_upper ? &state.upper : nullptr);
    WriteEnvVar("no_proxy", state.has_lower ? &state.lower : nullptr);
    return;
  }

  std::string current = state.has_upper ? state.upper : state.lower;
  std::vector<std::string> existing;
  size_t pos = 0;
  while (pos < current.size()) {
    const size_t comma = current.find(',', pos);
    const std::string token = (comma == std::string::npos)
                                  ? current.substr(pos)
                                  : current.substr(pos, comma - pos);
    std::string normalized = TrimLowerAscii(token);
    if (!normalized.empty()) {
      existing.push_back(std::move(normalized));
    }
    if (comma == std::string::npos) break;
    pos = comma + 1;
  }

  for (const char* entry : kNeteaseBypassEntries) {
    if (std::find(existing.begin(), existing.end(), entry) == existing.end()) {
      if (!current.empty() && current.back() != ',') {
        current.push_back(',');
      }
      current.append(entry);
      existing.emplace_back(entry);
    }
  }

  WriteEnvVar("NO_PROXY", &current);
  WriteEnvVar("no_proxy", &current);
}

}  // namespace direct_network

#endif  // RUNNER_DIRECT_NETWORK_H_
