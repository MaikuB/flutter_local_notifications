#pragma once

#include <vector>

#include <windows.h>  // <-- This must be the first Windows header

/// The window class of the window created by Flutter's Windows runner template.
constexpr wchar_t kFlutterRunnerWindowClass[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// A top-level window of the current process, as seen by [findAppWindow].
struct WindowCandidate {
  HWND window;
  /// Whether the window has an owner, like a dialog or a popup.
  bool owned;
  bool visible;
  /// Whether the window's class is [kFlutterRunnerWindowClass].
  bool flutterRunner;
};

/// Picks the app's main window from [windows], given in Z-order.
///
/// Owned windows are skipped. The first Flutter runner window is preferred, a visible one over a
/// hidden one (an app hidden in the tray is still found). Otherwise, the first visible window.
/// Returns null when there is none.
HWND pickAppWindow(const std::vector<WindowCandidate>& windows);

/// Finds the main top-level window of the current process. See [pickAppWindow].
HWND findAppWindow();

/// The command that shows a window before it is brought forward: SW_RESTORE when it is minimized,
/// SW_SHOW when it is hidden, or -1 when it is already shown.
int showCommand(bool iconic, bool visible);

/// The command that shows a window without activating it, when Windows did not let it come to the
/// foreground: SW_SHOWNOACTIVATE when it is minimized or hidden, or -1 when it is already shown.
int showInactiveCommand(bool iconic, bool visible);

/// Shows [window] and brings it to the foreground, waiting briefly for both.
///
/// Called from a notification's activation callback, which is the only point where Windows lets
/// this process take the foreground. When Windows refuses, the window is shown without activation
/// and its taskbar button flashes instead.
///
/// The window belongs to another thread, so it is only changed with asynchronous calls: this
/// never waits on the UI thread.
void bringWindowToFront(HWND window);
