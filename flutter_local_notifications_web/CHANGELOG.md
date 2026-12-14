## [2.0.1]

* Fixed issue [#2879](https://github.com/MaikuB/flutter_local_notifications/issues/2879) where service worker messages unrelated to plugin caused a crash. Thanks to the PR from [Влад Миннибаев](https://github.com/CreVL)

## [2.0.0]

* **Breaking change** bumped minimum Flutter SDK requirement to 3.44.0 and Dart SDK requirement to 3.12.0

## 1.0.0

* Initial web platform implementation with support for:
  * Immediate notifications
  * Scheduled notifications
  * Periodic notifications
  * Notification actions
  * Foreground callbacks (`onDidReceiveNotificationResponse`)
  * Launch details support
  * Service worker integration for background handling
* Thanks to [Levi Lesches](https://github.com/Levi-Lesches) for the initial implementation and [Gaurav](https://github.com/Gaurav-CareMonitor) for completing the feature
