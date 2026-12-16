#include <windows.h>  // <-- This must be the first Windows header

#include <cwchar>
#include <iterator>

#include "foreground.hpp"

/// How long to wait for a window to be shown after an asynchronous ShowWindow.
constexpr ULONGLONG kShowWaitMs = 300;

/// How long to wait for a window to become the foreground window, which happens on its own thread.
constexpr ULONGLONG kForegroundWaitMs = 100;

constexpr DWORD kPollMs = 10;

/// Calls [done] until it returns true or [timeoutMs] has passed.
template <typename Done> static void waitUntil(Done done, ULONGLONG timeoutMs) {
  const auto deadline = GetTickCount64() + timeoutMs;
  while (!done() && GetTickCount64() < deadline) Sleep(kPollMs);
}

HWND pickAppWindow(const std::vector<WindowCandidate>& windows) {
  HWND hiddenRunner = nullptr;
  HWND firstVisible = nullptr;
  for (const auto& candidate : windows) {
    if (candidate.owned) continue;
    if (candidate.flutterRunner && candidate.visible) return candidate.window;
    if (candidate.flutterRunner && hiddenRunner == nullptr) hiddenRunner = candidate.window;
    if (candidate.visible && firstVisible == nullptr) firstVisible = candidate.window;
  }
  return hiddenRunner != nullptr ? hiddenRunner : firstVisible;
}

static BOOL CALLBACK addCandidate(HWND window, LPARAM param) {
  DWORD process = 0;
  GetWindowThreadProcessId(window, &process);
  if (process != GetCurrentProcessId()) return TRUE;
  wchar_t className[64] {};
  GetClassNameW(window, className, static_cast<int>(std::size(className)));
  auto& candidates = *reinterpret_cast<std::vector<WindowCandidate>*>(param);
  candidates.push_back(
    {window, GetWindow(window, GW_OWNER) != nullptr, IsWindowVisible(window) != FALSE,
     wcscmp(className, kFlutterRunnerWindowClass) == 0}
  );
  return TRUE;
}

HWND findAppWindow() {
  std::vector<WindowCandidate> candidates;
  EnumWindows(addCandidate, reinterpret_cast<LPARAM>(&candidates));
  const auto window = pickAppWindow(candidates);
  return window != nullptr ? GetAncestor(window, GA_ROOT) : nullptr;
}

int showCommand(bool iconic, bool visible) {
  if (iconic) return SW_RESTORE;
  if (!visible) return SW_SHOW;
  return -1;
}

int showInactiveCommand(bool iconic, bool visible) {
  return iconic || !visible ? SW_SHOWNOACTIVATE : -1;
}

void bringWindowToFront(HWND window) {
  if (window == nullptr) return;
  const auto exists = [window] { return IsWindow(window) != FALSE; };
  const auto isShown = [window] { return IsWindowVisible(window) && !IsIconic(window); };
  const auto isForeground = [window] { return GetForegroundWindow() == window; };

  const auto show = showCommand(IsIconic(window), IsWindowVisible(window));
  if (show >= 0) {
    ShowWindowAsync(window, show);
    waitUntil([&] { return !exists() || isShown(); }, kShowWaitMs);
  }
  if (!exists()) return;

  if (SetForegroundWindow(window)) {
    waitUntil([&] { return !exists() || isForeground(); }, kForegroundWaitMs);
  }
  if (!exists() || isForeground()) return;

  // Windows did not let the app take the foreground: at least show the window behind the active
  // one, and flash its taskbar button until the user switches to it.
  const auto inactive = showInactiveCommand(IsIconic(window), IsWindowVisible(window));
  if (inactive >= 0) ShowWindowAsync(window, inactive);
  FLASHWINFO flash {};
  flash.cbSize = sizeof(flash);
  flash.hwnd = window;
  flash.dwFlags = FLASHW_TRAY | FLASHW_TIMERNOFG;
  FlashWindowEx(&flash);
}
