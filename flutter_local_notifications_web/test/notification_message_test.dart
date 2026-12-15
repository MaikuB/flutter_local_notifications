@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_local_notifications_platform_interface/flutter_local_notifications_platform_interface.dart';
import 'package:flutter_local_notifications_web/src/plugin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  final web.ServiceWorkerContainer worker = web.window.navigator.serviceWorker;
  late JSAny? originalNotification;
  late bool hadNotification;
  late JSAny? originalRegister;
  late JSAny? originalHandler;
  late WebFlutterLocalNotificationsPlugin? originalInstance;
  late List<NotificationResponse> responses;
  late WebFlutterLocalNotificationsPlugin plugin;
  late JSObject registration;
  late List<String> shown;
  late int registrations;

  JSObject activeRegistration() {
    final JSObject result = JSObject();
    result['active'] = <String, String>{'state': 'activated'}.jsify();
    result['showNotification'] =
        ((JSString title, web.NotificationOptions options) {
          shown.add(options.tag);
          return Future<void>.value().toJS;
        }).toJS;
    return result;
  }

  setUp(() async {
    hadNotification = globalContext.hasProperty('Notification'.toJS).toDart;
    originalNotification = globalContext['Notification'];
    globalContext['Notification'] = JSObject();
    originalRegister = worker['register'];
    originalHandler = worker['onmessage'];
    originalInstance = WebFlutterLocalNotificationsPlugin.instance;
    responses = <NotificationResponse>[];
    shown = <String>[];
    registrations = 0;
    (globalContext['Notification']! as JSObject)['permission'] = 'granted'.toJS;
    worker['register'] = ((JSString scriptURL) {
      registrations++;
      registration = activeRegistration();
      return Future<JSObject>.value(registration).toJS;
    }).toJS;
    plugin = WebFlutterLocalNotificationsPlugin();
    expect(
      await plugin.initialize(onDidReceiveNotificationResponse: responses.add),
      isTrue,
    );
  });

  tearDown(() {
    if (hadNotification) {
      globalContext['Notification'] = originalNotification;
    } else {
      globalContext.delete('Notification'.toJS);
    }
    worker['register'] = originalRegister;
    worker['onmessage'] = originalHandler;
    WebFlutterLocalNotificationsPlugin.instance = originalInstance;
  });

  void handle(Object? data) {
    worker.onmessage!.callAsFunction(
      worker,
      web.MessageEvent('message', web.MessageEventInit(data: data.jsify())),
    );
  }

  test(
    'concurrent shows restore a lost registration once and retain clicks',
    () async {
      await plugin.show(id: 1);
      expect(registrations, 1);
      registration['active'] = null;

      await Future.wait(<Future<void>>[plugin.show(id: 2), plugin.show(id: 3)]);
      await plugin.show(id: 4);

      expect(registrations, 2);
      expect(shown, <String>['1', '2', '3', '4']);
      handle(<String, Object?>{'id': '2', 'payload': 'restored'});
      expect(responses.single.id, 2);
      expect(responses.single.payload, 'restored');
    },
  );

  test('waits for an installing worker without re-registering', () async {
    registration['active'] = null;
    registration['installing'] = <String, String>{
      'state': 'installing',
    }.jsify();
    final Future<void> pending = plugin.show(id: 1);
    await Future<void>.delayed(Duration.zero);
    expect(shown, isEmpty);
    registration['installing'] = null;
    registration['active'] = <String, String>{'state': 'activated'}.jsify();
    await pending;
    expect(registrations, 1);
    expect(shown, <String>['1']);
  });

  test('does not register without initialization or permission', () async {
    await expectLater(
      WebFlutterLocalNotificationsPlugin().show(id: 1),
      throwsStateError,
    );
    registration['active'] = null;
    (globalContext['Notification']! as JSObject)['permission'] = 'denied'.toJS;
    await expectLater(plugin.show(id: 2), throwsStateError);
    expect(registrations, 1);
    expect(shown, isEmpty);
  });

  test('failed recovery does not block a later show', () async {
    registration['active'] = null;
    final JSAny? register = worker['register'];
    final web.DOMException offline = web.DOMException(
      'offline',
      'NetworkError',
    );
    worker['register'] = ((JSString url) => JSPromise<JSObject>(
      ((JSFunction resolve, JSFunction reject) {
        reject.callAsFunction(null, offline);
      }).toJS,
    )).toJS;
    await expectLater(plugin.show(id: 1), throwsA(same(offline)));
    worker['register'] = register;
    await plugin.show(id: 2);
    expect(shown, <String>['2']);
  });

  test('ignores unrelated service worker messages without an id', () {
    handle(<String, Object?>{'type': 'unrelated-message'});
    expect(responses, isEmpty);
  });

  test('leaves unrelated messages available to other listeners', () {
    int received = 0;
    final JSFunction listener = ((web.Event event) {
      received++;
    }).toJS;
    worker.addEventListener('message', listener);
    addTearDown(() => worker.removeEventListener('message', listener));

    worker.dispatchEvent(
      web.MessageEvent(
        'message',
        web.MessageEventInit(data: <String, Object?>{'type': 'other'}.jsify()),
      ),
    );

    expect(received, 1);
    expect(responses, isEmpty);
  });

  test('ignores null, primitive and array messages', () {
    for (final Object? data in <Object?>[
      null,
      'message',
      42,
      true,
      <Object>[],
    ]) {
      handle(data);
    }
    expect(responses, isEmpty);
  });

  test('ignores null or non-string ids', () {
    for (final Object? id in <Object?>[null, 42, true, <String, Object>{}]) {
      handle(<String, Object?>{'id': id});
    }
    expect(responses, isEmpty);
  });

  test('ignores non-string optional fields', () {
    for (final String field in <String>['action', 'payload', 'reply']) {
      for (final Object value in <Object>[42, true, <String, Object>{}]) {
        handle(<String, Object?>{'id': '42', field: value});
      }
    }
    expect(responses, isEmpty);
  });

  test('preserves clicks before and after an unrelated message', () {
    handle(<String, Object?>{'id': '42', 'payload': 'control'});
    handle(<String, Object?>{'type': 'unrelated-message'});
    handle(<String, Object?>{
      'id': '7',
      'action': 'reply',
      'payload': 'message',
      'reply': 'answer',
    });
    expect(responses, hasLength(2));
    expect(responses.first.id, 42);
    expect(responses.first.payload, 'control');
    expect(
      responses.first.notificationResponseType,
      NotificationResponseType.selectedNotification,
    );
    expect(responses.last.id, 7);
    expect(responses.last.actionId, 'reply');
    expect(responses.last.payload, 'message');
    expect(responses.last.input, 'answer');
    expect(
      responses.last.notificationResponseType,
      NotificationResponseType.selectedNotificationAction,
    );
  });

  test(
    'preserves null and empty optional fields and non-numeric string ids',
    () {
      handle(<String, Object?>{
        'id': '1',
        'action': null,
        'payload': null,
        'reply': null,
      });
      handle(<String, Object?>{
        'id': 'not-a-number',
        'action': '',
        'payload': '',
        'reply': '',
      });
      expect(responses, hasLength(2));
      expect(responses.first.id, 1);
      expect(responses.last.id, isNull);
      for (final NotificationResponse response in responses) {
        expect(response.actionId, isNull);
        expect(response.payload, isNull);
        expect(response.input, isNull);
        expect(
          response.notificationResponseType,
          NotificationResponseType.selectedNotification,
        );
      }
    },
  );
}
