#ifndef LINUX_RUNNER_DIRECT_NETWORK_H_
#define LINUX_RUNNER_DIRECT_NETWORK_H_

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
    const char* upper = std::getenv("NO_PROXY");
    const char* lower = std::getenv("no_proxy");
    if (upper != nullptr) {
      state.has_upper = true;
      state.upper = upper;
    }
    if (lower != nullptr) {
      state.has_lower = true;
      state.lower = lower;
    }
    state.captured = true;
  }

  if (!enabled) {
    if (state.has_upper) {
      setenv("NO_PROXY", state.upper.c_str(), 1);
    } else {
      unsetenv("NO_PROXY");
    }
    if (state.has_lower) {
      setenv("no_proxy", state.lower.c_str(), 1);
    } else {
      unsetenv("no_proxy");
    }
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

  setenv("NO_PROXY", current.c_str(), 1);
  setenv("no_proxy", current.c_str(), 1);
}

}  // namespace direct_network

#endif  // LINUX_RUNNER_DIRECT_NETWORK_H_
