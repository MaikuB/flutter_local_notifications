// Native test for src/foreground.cpp, not run by `flutter test`. From a Visual Studio developer
// prompt, in flutter_local_notifications_windows:
//
//   cl /nologo /std:c++20 /EHsc /W4 /Fe:build\foreground_test.exe /Fo:build\ ^
//     test\native\foreground_test.cpp src\foreground.cpp user32.lib && build\foreground_test.exe

#include <windows.h>  // <-- This must be the first Windows header

#include <atomic>
#include <cstdio>
#include <thread>

#include "../../src/foreground.hpp"

static int failures = 0;

#define CHECK(condition)                                                                           \
  do {                                                                                             \
    if (!(condition)) {                                                                            \
      std::printf("FAILED line %d: %s\n", __LINE__, #condition);                                   \
      failures++;                                                                                  \
    }                                                                                              \
  } while (false)

static HWND fake(int id) { return reinterpret_cast<HWND>(static_cast<INT_PTR>(id)); }

static void testPickAppWindow() {
  // Nothing to pick.
  CHECK(pickAppWindow({}) == nullptr);
  CHECK(pickAppWindow({{fake(1), false, false, false}}) == nullptr);
  // A visible runner window wins over any other window, even one above it.
  CHECK(pickAppWindow({{fake(1), false, true, false}, {fake(2), false, true, true}}) == fake(2));
  // A hidden runner window (an app in the tray) wins over other visible windows.
  CHECK(pickAppWindow({{fake(1), false, true, false}, {fake(2), false, false, true}}) == fake(2));
  // But a visible runner window wins over a hidden one.
  CHECK(pickAppWindow({{fake(1), false, false, true}, {fake(2), false, true, true}}) == fake(2));
  // Without a runner window, the first visible window, in Z-order.
  CHECK(
    pickAppWindow(
      {{fake(1), false, false, false}, {fake(2), false, true, false}, {fake(3), false, true, false}}
    )
    == fake(2)
  );
  // Owned windows, like dialogs, are never picked.
  CHECK(pickAppWindow({{fake(1), true, true, true}}) == nullptr);
  CHECK(pickAppWindow({{fake(1), true, true, true}, {fake(2), false, true, false}}) == fake(2));
}

static void testShowCommands() {
  CHECK(showCommand(true, true) == SW_RESTORE);
  CHECK(showCommand(true, false) == SW_RESTORE);
  CHECK(showCommand(false, false) == SW_SHOW);
  CHECK(showCommand(false, true) == -1);
  CHECK(showInactiveCommand(true, true) == SW_SHOWNOACTIVATE);
  CHECK(showInactiveCommand(false, false) == SW_SHOWNOACTIVATE);
  CHECK(showInactiveCommand(false, true) == -1);
}

static HWND createWindow(const wchar_t* className, DWORD style, HWND owner = nullptr) {
  return CreateWindowExW(
    0, className, L"foreground_test", style, 100, 100, 300, 200, owner, nullptr,
    GetModuleHandleW(nullptr), nullptr
  );
}

static void registerClass(const wchar_t* name) {
  WNDCLASSW windowClass {};
  windowClass.lpfnWndProc = DefWindowProcW;
  windowClass.hInstance = GetModuleHandleW(nullptr);
  windowClass.lpszClassName = name;
  RegisterClassW(&windowClass);
}

static void pumpMessages() {
  MSG message;
  while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) DispatchMessageW(&message);
}

static void testFindAppWindow() {
  registerClass(kFlutterRunnerWindowClass);
  registerClass(L"OTHER_WINDOW");

  CHECK(findAppWindow() == nullptr);

  const auto hidden = createWindow(L"OTHER_WINDOW", WS_OVERLAPPEDWINDOW);
  CHECK(findAppWindow() == nullptr);

  const auto other = createWindow(L"OTHER_WINDOW", WS_OVERLAPPEDWINDOW | WS_VISIBLE);
  CHECK(findAppWindow() == other);

  // Hidden, like an app that was closed to the tray.
  const auto runner = createWindow(kFlutterRunnerWindowClass, WS_OVERLAPPEDWINDOW);
  CHECK(findAppWindow() == runner);

  // A visible dialog owned by the runner window, even of the same class, is not picked.
  const auto dialog =
    createWindow(kFlutterRunnerWindowClass, WS_OVERLAPPEDWINDOW | WS_VISIBLE, runner);
  CHECK(findAppWindow() == runner);

  DestroyWindow(dialog);
  DestroyWindow(runner);
  CHECK(findAppWindow() == other);
  DestroyWindow(other);
  DestroyWindow(hidden);
  CHECK(findAppWindow() == nullptr);
}

/// Runs [bringWindowToFront] on another thread, like the COM thread of a notification click, while
/// this thread, which owns [window], handles its messages.
static void bringToFrontFromOtherThread(HWND window) {
  std::atomic<bool> done {false};
  std::thread thread([&] {
    bringWindowToFront(window);
    done = true;
  });
  while (!done) {
    pumpMessages();
    Sleep(1);
  }
  thread.join();
  // The last ShowWindowAsync may still be queued.
  const auto deadline = GetTickCount64() + 500;
  while ((IsIconic(window) || !IsWindowVisible(window)) && GetTickCount64() < deadline) {
    pumpMessages();
    Sleep(1);
  }
}

static void testBringWindowToFront() {
  // Whether Windows lets this process take the foreground depends on how it was started, so only
  // what is always done is checked: the window is restored and shown.
  const auto minimized =
    createWindow(kFlutterRunnerWindowClass, WS_OVERLAPPEDWINDOW | WS_VISIBLE | WS_MINIMIZE);
  pumpMessages();
  CHECK(IsIconic(minimized));
  bringToFrontFromOtherThread(minimized);
  CHECK(!IsIconic(minimized));
  CHECK(IsWindowVisible(minimized));
  DestroyWindow(minimized);

  const auto hidden = createWindow(kFlutterRunnerWindowClass, WS_OVERLAPPEDWINDOW);
  CHECK(!IsWindowVisible(hidden));
  bringToFrontFromOtherThread(hidden);
  CHECK(IsWindowVisible(hidden));
  CHECK(!IsIconic(hidden));
  DestroyWindow(hidden);

  // Nothing to do, and no crash.
  bringWindowToFront(nullptr);
}

int main() {
  testPickAppWindow();
  testShowCommands();
  testFindAppWindow();
  testBringWindowToFront();
  if (failures == 0) std::printf("All tests passed\n");
  return failures == 0 ? 0 : 1;
}
