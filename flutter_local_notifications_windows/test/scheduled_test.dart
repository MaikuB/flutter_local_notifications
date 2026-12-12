import 'package:flutter_local_notifications_platform_interface/flutter_local_notifications_platform_interface.dart';
import 'package:flutter_local_notifications_windows/flutter_local_notifications_windows.dart';
import 'package:test/test.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/standalone.dart';

const WindowsInitializationSettings settings = WindowsInitializationSettings(
  appName: 'Test app',
  appUserModelId: 'com.test.test',
  guid: 'a8c22b55-049e-422f-b30f-863694de08c8',
);

void main() => group('Schedules', () {
  final FlutterLocalNotificationsWindows plugin =
      FlutterLocalNotificationsWindows();
  setUpAll(initializeTimeZones);
  setUpAll(() => plugin.initialize(settings: settings));
  tearDownAll(() async {
    await plugin.cancelAll();
    plugin.dispose();
  });

  Future<int> countPending() async =>
      (await plugin.pendingNotificationRequests()).length;
  late final Location location = getLocation('US/Eastern');

  test(
    'rescheduling replaces an id and cancellation removes every schedule',
    () async {
      final TZDateTime later = TZDateTime.now(
        location,
      ).add(const Duration(days: 1));
      await plugin.cancelAll();
      for (final int id in <int>[301, 301, 302]) {
        await plugin.zonedSchedule(
          id: id,
          scheduledDate: later,
          title: 'Scheduled',
        );
      }
      expect(
        (await plugin.pendingNotificationRequests()).map(
          (PendingNotificationRequest request) => request.id,
        ),
        unorderedEquals(<int>[301, 302]),
      );
      await plugin.cancel(id: 301);
      expect(
        (await plugin.pendingNotificationRequests()).map(
          (PendingNotificationRequest request) => request.id,
        ),
        <int>[302],
      );
      await plugin.cancelAll();
      expect(await countPending(), 0);
    },
  );

  test('do not work with earlier time', () async {
    final TZDateTime now = TZDateTime.now(location);
    final TZDateTime earlier = now.subtract(const Duration(days: 1));
    await plugin.cancelAll();
    expect(await countPending(), 0);
    expect(
      plugin.zonedSchedule(
        id: 302,
        title: null,
        body: null,
        scheduledDate: now,
        payload: null,
      ),
      throwsArgumentError,
    );
    expect(
      plugin.zonedSchedule(
        id: 302,
        title: null,
        body: null,
        scheduledDate: earlier,
        payload: null,
      ),
      throwsArgumentError,
    );
  });
});
