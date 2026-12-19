#pragma once
#include <windows.h>

inline const wchar_t* AppDisplayName() {
  return PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_CHINESE
             ? L"\u6708\u5F8B"
             : L"Lunote";
}
