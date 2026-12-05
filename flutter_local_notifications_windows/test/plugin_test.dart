import 'package:flutter_local_notifications_platform_interface/flutter_local_notifications_platform_interface.dart';
import 'package:flutter_local_notifications_windows/flutter_local_notifications_windows.dart';
import 'package:test/test.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/standalone.dart';

const WindowsInitializationSettings goodSettings =
    WindowsInitializationSettings(
      appName: 'test',
      appUserModelId: 'com.test.test',
      guid: 'a8c22b55-049e-422f-b30f-863694de08c8',
    );

const WindowsInitializationSettings badSettings = WindowsInitializationSettings(
  appName: 'test',
  appUserModelId: 'com.test.test',
  guid: '123',
);

void main() => group('Plugin', () {
  setUpAll(initializeTimeZones);

  test('initializes safely', () async {
    final FlutterLocalNotificationsWindows plugin =
        FlutterLocalNotificationsWindows();
    final bool result = await plugin.initialize(settings: goodSettings);
    expect(result, isTrue);
    plugin.dispose();
  });

  test('concurrent initialize calls share one result', () async {
    final FlutterLocalNotificationsWindows plugin =
        FlutterLocalNotificationsWindows();
    final Future<bool> first = plugin.initialize(settings: goodSettings);
    final Future<bool> second = plugin.initialize(settings: goodSettings);
    expect(await Future.wait(<Future<bool>>[first, second]), <bool>[
      true,
      true,
    ]);
    plugin.dispose();
  });

  test('dispose while initializing reports failure', () async {
    final FlutterLocalNotificationsWindows plugin =
        FlutterLocalNotificationsWindows();
    final Future<bool> result = plugin.initialize(settings: goodSettings);
    plugin.dispose();
    expect(await result, isFalse);
    expect(plugin.cancelAll(), throwsStateError);
    expect(await plugin.initialize(settings: goodSettings), isTrue);
    plugin.dispose();
  });

  test('catches bad GUIDs', () async {
    final FlutterLocalNotificationsWindows plugin =
        FlutterLocalNotificationsWindows();
    await expectLater(
      plugin.initialize(settings: badSettings),
      throwsArgumentError,
    );
    expect(await plugin.initialize(settings: goodSettings), isTrue);
    plugin.dispose();
  });

  test('catches bad group names', () async {
    for (final String groupName in <String>[
      '',
      'a' * 65,
      '\u0000',
      'group\u0000suffix',
      '\u{1F600}' * 33,
    ]) {
      final FlutterLocalNotificationsWindows plugin =
          FlutterLocalNotificationsWindows();
      await expectLater(
        plugin.initialize(
          settings: WindowsInitializationSettings(
            appName: 'test',
            appUserModelId: 'com.test.test',
            guid: 'a8c22b55-049e-422f-b30f-863694de08c8',
            groupName: groupName,
          ),
        ),
        throwsArgumentError,
      );
      expect(await plugin.initialize(settings: goodSettings), isTrue);
      plugin.dispose();
    }
  });

  test('rejects GUIDs with non-hex digits', () async {
    final FlutterLocalNotificationsWindows plugin =
        FlutterLocalNotificationsWindows();
    await expectLater(
      plugin.initialize(
        settings: const WindowsInitializationSettings(
          appName: 'test',
          appUserModelId: 'com.test.test',
          guid: 'zzzzzzzz-049e-422f-b30f-863694de08c8',
        ),
      ),
      throwsArgumentError,
    );
    plugin.dispose();
  });

  test('cannot be used before initializing', () async {
    final FlutterLocalNotificationsWindows plugin =
        FlutterLocalNotificationsWindows();
    final WindowsProgressBar progress = WindowsProgressBar(
      id: 'progress',
      status: 'Testing',
      value: 0,
    );
    final TZDateTime now = TZDateTime.local(2024, 7, 18);
    expect(plugin.cancel(id: 0), throwsStateError);
    expect(plugin.cancelAll(), throwsStateError);
    expect(plugin.getActiveNotifications(), throwsStateError);
    expect(plugin.getNotificationAppLaunchDetails(), throwsStateError);
    expect(plugin.pendingNotificationRequests(), throwsStateError);
    expect(plugin.show(id: 0, title: 'Title', body: 'Body'), throwsStateError);
    expect(plugin.showRawXml(id: 0, xml: ''), throwsStateError);
    expect(
      plugin.updateBindings(id: 0, bindings: <String, String>{}),
      throwsStateError,
    );
    expect(
      plugin.updateProgressBar(progressBar: progress, notificationId: 0),
      throwsStateError,
    );
    expect(
      plugin.zonedSchedule(
        id: 0,
        title: null,
        body: null,
        scheduledDate: now,
        payload: null,
      ),
      throwsStateError,
    );
    plugin.dispose();
  });

  test(
    'dispose waits for in-flight native calls, then can reinitialize',
    () async {
      final FlutterLocalNotificationsWindows plugin =
          FlutterLocalNotificationsWindows();
      await plugin.initialize(settings: goodSettings);

      final Future<List<PendingNotificationRequest>> pending = plugin
          .pendingNotificationRequests();
      final Future<NotificationUpdateResult> update = plugin.updateBindings(
        id: -1,
        bindings: <String, String>{'value': '1'},
      );
      plugin.dispose();
      // A repeated dispose must not start a second teardown.
      plugin.dispose();

      await expectLater(pending, completes);
      await expectLater(update, completes);
      expect(plugin.pendingNotificationRequests(), throwsStateError);
      // Waits for the deferred teardown, then registers a new native plugin.
      expect(await plugin.initialize(settings: goodSettings), isTrue);
      await expectLater(plugin.getActiveNotifications(), completes);
      plugin.dispose();
    },
  );

  test(
    'notification queries and updates complete through the native worker',
    () async {
      final FlutterLocalNotificationsWindows plugin =
          FlutterLocalNotificationsWindows();
      await plugin.initialize(settings: goodSettings);

      await expectLater(plugin.getActiveNotifications(), completes);
      await expectLater(plugin.pendingNotificationRequests(), completes);
      await expectLater(
        plugin.updateBindings(id: -1, bindings: <String, String>{'value': '1'}),
        completes,
      );
      plugin.dispose();
    },
  );

  test('cannot be used after disposed', () async {
    final FlutterLocalNotificationsWindows plugin =
        FlutterLocalNotificationsWindows();
    final WindowsProgressBar progress = WindowsProgressBar(
      id: 'progress',
      status: 'Testing',
      value: 0,
    );
    final TZDateTime now = TZDateTime.local(2024, 7, 18);
    await plugin.initialize(settings: goodSettings);
    plugin.dispose();
    expect(plugin.cancel(id: 0), throwsStateError);
    expect(plugin.cancelAll(), throwsStateError);
    expect(plugin.getActiveNotifications(), throwsStateError);
    expect(plugin.getNotificationAppLaunchDetails(), throwsStateError);
    expect(plugin.pendingNotificationRequests(), throwsStateError);
    expect(plugin.show(id: 0, title: 'Title', body: 'Body'), throwsStateError);
    expect(plugin.showRawXml(id: 0, xml: ''), throwsStateError);
    expect(
      plugin.updateBindings(id: 0, bindings: <String, String>{}),
      throwsStateError,
    );
    expect(
      plugin.updateProgressBar(progressBar: progress, notificationId: 0),
      throwsStateError,
    );
    expect(
      plugin.zonedSchedule(
        id: 0,
        title: null,
        body: null,
        scheduledDate: now,
        payload: null,
      ),
      throwsStateError,
    );
    plugin.dispose();
  });

  test('does not support repeating notifications', () async {
    final FlutterLocalNotificationsWindows plugin =
        FlutterLocalNotificationsWindows();
    await plugin.initialize(settings: goodSettings);
    expect(
      plugin.periodicallyShow(
        id: 0,
        title: null,
        body: null,
        repeatInterval: RepeatInterval.everyMinute,
      ),
      throwsUnsupportedError,
    );
    expect(
      plugin.periodicallyShowWithDuration(
        id: 0,
        title: null,
        body: null,
        repeatDurationInterval: Duration.zero,
      ),
      throwsUnsupportedError,
    );
    plugin.dispose();
  });
});
