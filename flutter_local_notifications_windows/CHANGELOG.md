## [4.1.0]

* Enabled feature parity for Windows apps without package identity. Requires passing a `groupName` to `WindowsInitializationSettings`. Thanks to the PR from [Joel Jothiprakasam](https://github.com/jjoelj)
* `getActiveNotifications` skips notifications whose tag isn't an integer (written by something other than this plugin) instead of crashing. Thanks to the PR from [Joel Jothiprakasam](https://github.com/jjoelj)
* Runs every WinRT call on a dedicated worker thread to avoid performance issues where apps coould end freezing. Thanks to the PR from [palmoni5](https://github.com/palmoni5)
* Fixed code around freeing callback map strings.  Thanks to the PR from [palmoni5](https://github.com/palmoni5)
* Updated plugin to handle notifications activating apps when there is no payload. Thanks to the PR from [palmoni5](https://github.com/palmoni5)
* Updated plugin to correctly check that a valid GUID is specified to the `guid` parameter of the `WindowsInitializationSettings` class
* Fixed issue [#2866](https://github.com/MaikuB/flutter_local_notifications/issues/2666) where a crash could occur through desktop thread merging.  Thanks to the PR from [Joel Jothiprakasam](https://github.com/jjoelj)

## [4.0.1]

* Improved performance by deferring the native DLL loading until first use. Thanks to the PR from [palmoni5](https://github.com/palmoni5)
* Added missing changelog entry to 4.0.0 around how issue [#2777](https://github.com/MaikuB/flutter_local_notifications/issues/2777) has been fixed

## [4.0.0]

* **Breaking change** bumped minimum Flutter SDK requirement to 3.44.0 and Dart SDK requirement to 3.12.0
* **Breaking change** bumped CMake minimum version to 3.14 and requires the plugin to compile with at least C++ 20 (i.e. `CXX_STANDARD 20`)
* Fixed issue [#2777](https://github.com/MaikuB/flutter_local_notifications/issues/2777) to ensure future MSVC toolchain compatibility through code changes rather than suppressing a warning. Thanks to [Dragonloverlord](https://github.com/dragonloverlord)

## [3.1.1]

* Suppress warning around usage of experimental coroutines. This is to fix issue [#2777](https://github.com/MaikuB/flutter_local_notifications/issues/2777)

## [3.1.0]

* Updated `periodicallyShow()` to accept `payload` and `notificationDetails` as optional parameters
* Bumped `xml` dependency so that supported range is `>=6.5.0 <8.0.0`
* Bumped dependency on `flutter_local_notifications_platform_interface`

## [3.0.0]

* **Breaking change** bumped minimum Flutter SDK requirement to 3.38.1 and Dart SDK requirement to 3.10.0
* Bumped `timezone` dependency

## [2.0.1]

* Non-functional change: addressed the [`use_null_aware_elements`](https://dart.dev/tools/diagnostics/use_null_aware_elements) linter issue
  
## [2.0.0]

* **Breaking change** bumped minimum Flutter SDK requirement to 3.32.0 and Dart SDK requirement to 3.8.0
* **Breaking changes** the positional parameters in the following methods have now been converted to named parameters
  * `initialize()`
  * `show()`
  * `showRawXml()`
  * `periodicallyShow()`
  * `periodicallyShowWithDuration()`
  * `cancel()`
  * `zonedSchedule()`
  * `zonedScheduleRawXml()`
* **Breaking changes** to align with the main the plugin, the following parameters have been renamed
  * the `details` parameter in the `show()` and `zonedSchedule()` methods has been renamed to `notificationDetails`
  * the `onNotificationReceived` in the `initialize()` method has been renamed to `onDidReceiveNotificationResponse`
* **Breaking change** removed the `details` parameter from the `zonedScheduleRawXml()` method as it was not actually used. Thanks to the PR from [Levi Lesches](https://github.com/Levi-Lesches)
* Bumped `ffigen` and regenerated bindings. Credits to [Levi Lesches](https://github.com/Levi-Lesches) who originally looked at this before the plugin had its minimum Flutter version bumped
* Added `flutter_lints` to apply linter rules

## [1.0.3]

* Fixed issue where non-ASCII characters for the notification [application name](https://pub.dev/documentation/flutter_local_notifications/latest/flutter_local_notifications/WindowsInitializationSettings/appName.html) weren't being displayed properly. Thanks to the PR from [yoyoIU](https://github.com/yoyo930021)

## [1.0.2]

* Fixed issue [#2648](https://github.com/MaikuB/flutter_local_notifications/issues/2648) where non-ASCII characters in the notification payload were not being handled properly. Thanks to the PR from [yoyoIU](https://github.com/yoyo930021)

## [1.0.1]

* Fixed issue [#2651](https://github.com/MaikuB/flutter_local_notifications/issues/2651) where unresolved symbols occurred with changes in introduced in newer Windows SDKs. Thanks to the PR from [Sebastien](https://github.com/Sebastien-VZN)

## [1.0.0]

* Initial release for Windows. Thanks to PR [Levi Lesches](https://github.com/Levi-Lesches) that continued the work done initially done by [Kenneth](https://github.com/kennethnym) and [lightrabbit](https://github.com/lightrabbit)