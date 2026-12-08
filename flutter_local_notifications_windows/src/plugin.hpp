#pragma once

#include <string>
#include <optional>

#include <windows.h>  // <-- This must be the first Windows header
#include <winrt/Windows.UI.Notifications.h>

#include "ffi_api.h"
#include "worker.hpp"

using std::optional;
using std::string;
using namespace winrt::Windows::UI::Notifications;

/// Passed to the app when pressing a notification launches it, the same as the Windows App SDK.
constexpr wchar_t kNotificationActivatedArgument[] = L"----AppNotificationActivated:";

/// The C++ container object for WinRT handles.
///
/// Note that this must be a struct as it was forward-declared as a struct in
/// `ffi_api.h`, which cannot use classes as it must be C-compatible.
struct NativePlugin {
  /// Whether the plugin has been properly initialized.
  bool isReady = false;

  /// Whether the current application has package identity (ie, was packaged with an MSIX).
  ///
  /// See [hasPackageIdentity].
  bool hasIdentity = false;

  /// The app user model ID. Used instead of package identity when [hasIdentity] is false.
  ///
  /// For more details, see https://learn.microsoft.com/en-us/windows/win32/shell/appids
  winrt::hstring aumid;

  /// The group assigned to notifications when [hasIdentity] is false, needed to remove them by tag.
  winrt::hstring group;

  /// The API responsible for showing notifications. Null if [isReady] is false.
  optional<ToastNotifier> notifier;

  /// A callback to run when a notification is pressed, when the app is or is not running.
  NativeNotificationCallback callback;

  /// The cookie from `CoRegisterClassObject`. Zero until the callback is registered.
  DWORD registration = 0;

  /// Owns the apartment every WinRT handle above was created in. See [NotificationWorker].
  NotificationWorker worker;

  NativePlugin() {}

  // [worker] is destroyed first and tears its apartment down, so everything created
  // in that apartment is released on the worker beforehand.
  ~NativePlugin() {
    worker.invoke([this] {
      if (registration != 0) CoRevokeClassObject(registration);
      notifier.reset();
    });
  }

  /// Registers the given [callback] to run when a notification is pressed.
  bool registerApp(
    const string& aumid, const string& appName, const string& guid,
    const optional<string>& iconPath, NativeNotificationCallback callback
  );
};
