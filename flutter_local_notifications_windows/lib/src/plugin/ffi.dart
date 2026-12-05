import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import '../details.dart';
import '../details/notification_to_xml.dart';
import '../ffi/bindings.dart';
import '../ffi/utils.dart';

import 'base.dart';

const String _nativeLibraryName = 'flutter_local_notifications_windows.dll';

// Deleting the plugin joins its worker, so it runs on a helper isolate.
void _disposeNativePlugin(int pluginAddress) {
  NotificationsPluginBindings(
    DynamicLibrary.open(_nativeLibraryName),
  ).disposePlugin(Pointer<NativePlugin>.fromAddress(pluginAddress));
}

final RegExp _guidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

extension on String {
  bool get isValidGuid => _guidPattern.hasMatch(this);
}

/// The Windows implementation of `package:flutter_local_notifications`.
class FlutterLocalNotificationsWindows extends WindowsNotificationsBase {
  /// Creates an instance of the native plugin.
  FlutterLocalNotificationsWindows();

  /// Registers the Windows implementation with Flutter.
  static void registerWith() {
    FlutterLocalNotificationsPlatform.instance =
        FlutterLocalNotificationsWindows();
  }

  /// The most recently initialized instance, cleared after native disposal.
  static FlutterLocalNotificationsWindows? instance;

  /// The FFI generated bindings to the native code.
  late final NotificationsPluginBindings _bindings =
      NotificationsPluginBindings(_library);

  late final DynamicLibrary _library = DynamicLibrary.open(_nativeLibraryName);

  /// A pointer to the C++ handler class.
  Pointer<NativePlugin> _plugin = nullptr;

  bool _isReady = false;

  /// Completes once a pending [initialize] finishes; null when none is pending.
  Future<bool>? _initialization;
  int _blockingCalls = 0;
  bool _disposeRequested = false;
  bool _nativeDisposalStarted = false;

  /// Completes with whether native teardown succeeded; null when none is pending.
  Completer<bool>? _teardown;
  NativeCallable<NativeNotificationCallbackFunction>? _launchCallback;

  /// The last recorded launch details, if any.
  ///
  /// If the app is opened with a notification, this can be read with
  /// [getNotificationAppLaunchDetails]. If a notification is pressed while the
  /// app is running, this will be passed to [userCallback].
  NativeLaunchDetails? _details;

  /// A callback from [initialize] to run when a notification is pressed.
  DidReceiveNotificationResponseCallback? userCallback;

  /// Calls made while initializing share the first call's settings and result.
  /// After a false result, call [initialize] again to retry or [dispose].
  /// After [dispose], it waits for native teardown and starts over.
  @override
  Future<bool> initialize({
    required WindowsInitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  }) async {
    final Completer<bool>? teardown = _teardown;
    if (teardown != null) {
      if (!await teardown.future) {
        throw StateError(
          'Flutter Local Notifications could not be released; call dispose again',
        );
      }
      return initialize(
        settings: settings,
        onDidReceiveNotificationResponse: onDidReceiveNotificationResponse,
      );
    }
    if (_disposeRequested) {
      throw StateError(
        'Flutter Local Notifications could not be released; call dispose again',
      );
    }
    if (_isReady) {
      return true;
    }
    final Future<bool>? pending = _initialization;
    if (pending != null) {
      return pending;
    }
    // The C++ code will crash if there's an invalid GUID, so check it before
    // createPlugin starts the native worker thread.
    if (!settings.guid.isValidGuid) {
      throw ArgumentError.value(
        settings.guid,
        'GUID',
        'Invalid GUID. Please use xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx'
            ' format.\nYou can get one by searching GUID generators online',
      );
    }
    // Windows rejects empty groups and groups over 64 UTF-16 code units.
    // The group is only used by apps without package identity.
    if (!_bindings.hasPackageIdentity() &&
        (settings.groupName.isEmpty ||
            settings.groupName.length > 64 ||
            settings.groupName.contains('\u0000'))) {
      throw ArgumentError.value(
        settings.groupName,
        'groupName',
        'Must be between 1 and 64 UTF-16 code units long and contain no NUL characters',
      );
    }
    if (_plugin == nullptr) {
      _plugin = _bindings.createPlugin();
    }
    instance = this;
    userCallback = onDidReceiveNotificationResponse;
    final Completer<bool> completer = Completer<bool>();

    void finish(bool success) {
      _initialization = null;
      if (_disposeRequested) {
        completer.complete(false);
      } else if (success) {
        _isReady = true;
        completer.complete(true);
      } else {
        // Native registration was cleared on the worker; the same instance can retry.
        userCallback = null;
        _launchCallback?.keepIsolateAlive = false;
        final NativeLaunchDetails? details = _details;
        _details = null;
        if (details != null) {
          _bindings.freeLaunchDetails(details);
        }
        completer.complete(false);
      }
      _endBlockingCall();
    }

    late final NativeCallable<NativeInitCallbackFunction> onReady;
    onReady = NativeCallable<NativeInitCallbackFunction>.listener((
      bool success,
    ) {
      onReady.close();
      finish(success);
    });
    final NativeCallable<NativeNotificationCallbackFunction> callback =
        _launchCallback ??=
            NativeCallable<NativeNotificationCallbackFunction>.listener(
              (NativeLaunchDetails details) =>
                  _onDidReceiveNotificationResponse(details),
            );
    callback.keepIsolateAlive = true;
    _initialization = completer.future;
    // dispose() waits for the queued init, like any other in-flight native call.
    _beginBlockingCall();
    final bool queued;
    try {
      queued = using((Arena arena) {
        final Pointer<Utf8> appName = settings.appName.toNativeUtf8(
          allocator: arena,
        );
        final Pointer<Utf8> aumId = settings.appUserModelId.toNativeUtf8(
          allocator: arena,
        );
        final Pointer<Utf8> guid = settings.guid.toNativeUtf8(allocator: arena);
        final Pointer<Utf8> iconPath =
            settings.iconPath?.toNativeUtf8(allocator: arena) ?? nullptr;
        final Pointer<Utf8> groupName = settings.groupName.toNativeUtf8(
          allocator: arena,
        );
        return _bindings.init(
          _plugin,
          appName,
          aumId,
          guid,
          iconPath,
          groupName,
          callback.nativeFunction,
          onReady.nativeFunction,
        );
      });
    } catch (_) {
      onReady.close();
      finish(false);
      rethrow;
    }
    if (!queued) {
      onReady.close();
      finish(false);
    }
    return completer.future;
  }

  @override
  void dispose() {
    if (_plugin == nullptr) {
      return;
    }
    _isReady = false;
    _disposeRequested = true;
    userCallback = null;
    final NativeLaunchDetails? details = _details;
    _details = null;
    if (details != null) {
      _bindings.freeLaunchDetails(details);
    }
    _teardown ??= Completer<bool>();
    _finishDisposeIfIdle();
  }

  void _finishDisposeIfIdle() {
    if (!_disposeRequested || _nativeDisposalStarted || _blockingCalls != 0) {
      return;
    }
    _nativeDisposalStarted = true;
    // NativePlugin teardown can join a slow worker; never block the UI isolate.
    unawaited(_disposeNativePluginAsync(_plugin.address));
  }

  Future<void> _disposeNativePluginAsync(int pluginAddress) async {
    bool released = false;
    try {
      await Isolate.run(() => _disposeNativePlugin(pluginAddress));
      released = true;
    } catch (_) {
      // Keep the callback open until the native owner is released; calling
      // dispose again retries. Rethrowing here would surface as unhandled.
    }
    _nativeDisposalStarted = false;
    if (released) {
      _plugin = nullptr;
      _disposeRequested = false;
      _launchCallback?.close();
      _launchCallback = null;
      if (identical(instance, this)) {
        instance = null;
      }
    }
    final Completer<bool>? teardown = _teardown;
    _teardown = null;
    teardown?.complete(released);
  }

  void _beginBlockingCall() {
    _blockingCalls++;
  }

  void _endBlockingCall() {
    _blockingCalls--;
    assert(_blockingCalls >= 0);
    _finishDisposeIfIdle();
  }

  void _onDidReceiveNotificationResponse(NativeLaunchDetails details) {
    // A launch activation can arrive while init is still pending.
    final bool accepting =
        _isReady || (_initialization != null && !_disposeRequested);
    if (!accepting) {
      // dispose can be waiting for an in-flight native call. The callback stays
      // registered until then, so free late details instead of leaking them.
      _bindings.freeLaunchDetails(details);
      return;
    } else if (_details != null) {
      _bindings.freeLaunchDetails(_details!);
    }
    _details = details;
    final Map<String, String> data = details.data.toMap();
    final String payload = _payloadOf(details);
    final NotificationResponse response = NotificationResponse(
      notificationResponseType: getResponseType(details.launchType),
      payload: payload,
      actionId: payload,
      data: data,
    );
    userCallback?.call(response);
  }

  @override
  Future<void> cancel({required int id}) async {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    _bindings.cancelNotification(_plugin, id);
  }

  @override
  Future<void> cancelAll() async {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    _bindings.cancelAll(_plugin);
  }

  @override
  Future<List<ActiveNotification>> getActiveNotifications() async {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    final List<int> ids = await _queryNotificationIds(
      _bindings.getActiveNotifications,
    );
    return <ActiveNotification>[
      for (final int id in ids) ActiveNotification(id: id),
    ];
  }

  @override
  Future<List<PendingNotificationRequest>> pendingNotificationRequests() async {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    final List<int> ids = await _queryNotificationIds(
      _bindings.getPendingNotifications,
    );
    return <PendingNotificationRequest>[
      for (final int id in ids)
        PendingNotificationRequest(id, null, null, null),
    ];
  }

  /// Queues [query] behind every earlier call; the calling isolate never waits.
  Future<List<int>> _queryNotificationIds(
    bool Function(Pointer<NativePlugin>, NativeQueryCallback) query,
  ) {
    final Completer<List<int>> completer = Completer<List<int>>();
    late final NativeCallable<NativeQueryCallbackFunction> onResult;
    onResult = NativeCallable<NativeQueryCallbackFunction>.listener((
      Pointer<NativeNotificationDetails> array,
      int length,
    ) {
      onResult.close();
      if (length < 0 || (length > 0 && array == nullptr)) {
        completer.completeError(
          StateError('Invalid native notification query array'),
        );
      } else {
        completer.complete(<int>[
          for (int index = 0; index < length; index++) array[index].id,
        ]);
      }
      _bindings.freeDetailsArray(array);
      _endBlockingCall();
    });
    _queueNativeCall(onResult, () => query(_plugin, onResult.nativeFunction));
    return completer.future;
  }

  /// Counts [call] as in flight until its [onResult] runs, so [dispose] waits.
  void _queueNativeCall(
    NativeCallable<Function> onResult,
    bool Function() call,
  ) {
    _beginBlockingCall();
    if (!call()) {
      onResult.close();
      _endBlockingCall();
      throw StateError('Flutter Local Notifications is shutting down');
    }
  }

  @override
  Future<NotificationAppLaunchDetails?>
  getNotificationAppLaunchDetails() async {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    final NativeLaunchDetails? details = _details;
    if (details == null) {
      return null;
    }
    final Map<String, String> data = details.data.toMap();
    final String payload = _payloadOf(details);
    return NotificationAppLaunchDetails(
      details.didLaunch,
      notificationResponse: NotificationResponse(
        notificationResponseType: getResponseType(details.launchType),
        payload: payload,
        actionId: payload,
        data: data,
      ),
    );
  }

  /// Native code sends a null payload when the toast had none. It is
  /// coalesced to an empty string to stay consistent with other platforms.
  static String _payloadOf(NativeLaunchDetails details) =>
      details.payload == nullptr ? '' : details.payload.toDartString();

  @override
  Future<void> periodicallyShow({
    required int id,
    String? title,
    String? body,
    String? payload,
    required RepeatInterval repeatInterval,
    WindowsNotificationDetails? notificationDetails,
  }) async {
    throw UnsupportedError(
      'Windows devices cannot periodically show notifications',
    );
  }

  @override
  Future<void> periodicallyShowWithDuration({
    required int id,
    String? title,
    String? body,
    required Duration repeatDurationInterval,
  }) async {
    throw UnsupportedError(
      'Windows devices cannot periodically show notifications',
    );
  }

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    String? payload,
    WindowsNotificationDetails? notificationDetails,
  }) async => using((Arena arena) {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    final Map<String, String> bindings = <String, String>{
      if (notificationDetails != null) ...notificationDetails.bindings,
      for (final WindowsProgressBar progressBar
          in notificationDetails?.progressBars ?? <WindowsProgressBar>[])
        ...progressBar.data,
    };
    final NativeStringMap nativeMap = bindings.toNativeMap(arena);
    final String xml = notificationToXml(
      title: title,
      body: body,
      payload: payload,
      notificationDetails: notificationDetails,
    );
    final bool result = _bindings.showNotification(
      _plugin,
      id,
      xml.toNativeUtf8(allocator: arena),
      nativeMap,
    );
    if (!result) {
      throw Exception(
        'Flutter Local Notifications could not show notification',
      );
    }
  });

  @override
  Future<void> showRawXml({
    required int id,
    required String xml,
    Map<String, String> bindings = const <String, String>{},
  }) async => using((Arena arena) {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    final bool result = _bindings.showNotification(
      _plugin,
      id,
      xml.toNativeUtf8(allocator: arena),
      bindings.toNativeMap(arena),
    );
    if (!result) {
      throw ArgumentError('Flutter Local Notifications: Invalid XML');
    }
  });

  @override
  bool isValidXml(String xml) => using((Arena arena) {
    final Pointer<Utf8> nativeXml = xml.toNativeUtf8(allocator: arena);
    return _bindings.isValidXml(nativeXml);
  });

  @override
  Future<void> zonedSchedule({
    required int id,
    String? title,
    String? body,
    required TZDateTime scheduledDate,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
    WindowsNotificationDetails? notificationDetails,
  }) async => using((Arena arena) {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    if (scheduledDate.isBefore(DateTime.now())) {
      throw ArgumentError(
        'Flutter Local Notifications cannot'
        ' schedule notifications in the past',
      );
    }
    final String xml = notificationToXml(
      title: title,
      body: body,
      payload: payload,
      notificationDetails: notificationDetails,
    );
    final int secondsSinceEpoch = scheduledDate.millisecondsSinceEpoch ~/ 1000;
    _bindings.scheduleNotification(
      _plugin,
      id,
      xml.toNativeUtf8(allocator: arena),
      secondsSinceEpoch,
    );
  });

  @override
  Future<void> zonedScheduleRawXml({
    required int id,
    required String xml,
    required TZDateTime scheduledDate,
  }) async => using((Arena arena) {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    if (scheduledDate.isBefore(DateTime.now())) {
      throw ArgumentError(
        'Flutter Local Notifications cannot'
        ' schedule notifications in the past',
      );
    }
    final int secondsSinceEpoch = scheduledDate.millisecondsSinceEpoch ~/ 1000;
    _bindings.scheduleNotification(
      _plugin,
      id,
      xml.toNativeUtf8(allocator: arena),
      secondsSinceEpoch,
    );
  });

  @override
  Future<NotificationUpdateResult> updateBindings({
    required int id,
    required Map<String, String> bindings,
  }) async {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    final Completer<NotificationUpdateResult> completer =
        Completer<NotificationUpdateResult>();
    late final NativeCallable<NativeUpdateCallbackFunction> onResult;
    onResult = NativeCallable<NativeUpdateCallbackFunction>.listener((
      int result,
    ) {
      onResult.close();
      completer.complete(getUpdateResult(NativeUpdateResult.fromValue(result)));
      _endBlockingCall();
    });
    // updateNotification copies the bindings before it returns.
    _queueNativeCall(
      onResult,
      () => using(
        (Arena arena) => _bindings.updateNotification(
          _plugin,
          id,
          bindings.toNativeMap(arena),
          onResult.nativeFunction,
        ),
      ),
    );
    return completer.future;
  }
}
