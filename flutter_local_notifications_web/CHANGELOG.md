## [2.1.1]

* Plugin now recovers a lost service worker by registering it again prior to showing a notification. Thanks to the PR from [Влад Миннибаев](https://github.com/CreVL)

## [2.1.0]

* Clicking on notification now will focus on the the web app's tab. Thanks to the PR from [Karthikeyan Sankaran](https://github.com/coder-with-a-bushido)
* Initialisation now waita until service worker is activated with a 4 second timeout. Thanks to the PR from [Karthikeyan Sankaran](https://github.com/coder-with-a-bushido)
* Added `?v=<plugin_version>` to the service worker URL to avoid browsers service a cached and outdated service worker. Thanks to the PR from [Karthikeyan Sankaran](https://github.com/coder-with-a-bushido)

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
