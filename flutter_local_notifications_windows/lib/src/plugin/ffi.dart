import 'dart:async';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

import '../details.dart';
import '../details/notification_to_xml.dart';
import '../ffi/bindings.dart';
import '../ffi/utils.dart';

import 'base.dart';

void _globalLaunchCallback(NativeLaunchDetails details) {
  FlutterLocalNotificationsWindows.instance?._onDidReceiveNotificationResponse(
    details,
  );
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

  /// The global instance of this plugin. Used in [_globalLaunchCallback].
  static FlutterLocalNotificationsWindows? instance;

  /// The FFI generated bindings to the native code.
  late final NotificationsPluginBindings _bindings =
      NotificationsPluginBindings(_library);

  late final DynamicLibrary _library = DynamicLibrary.open(
    'flutter_local_notifications_windows.dll',
  );

  /// A pointer to the C++ handler class.
  late Pointer<NativePlugin> _plugin;

  bool _isReady = false;

  /// Completes once a pending [initialize] finishes; null when none is pending.
  Future<bool>? _initialization;

  /// The last recorded launch details, if any.
  ///
  /// If the app is opened with a notification, this can be read with
  /// [getNotificationAppLaunchDetails]. If a notification is pressed while the
  /// app is running, this will be passed to [userCallback].
  NativeLaunchDetails? _details;

  /// Completes when the press that launched the app arrives. Null if a
  /// notification press didn't launch the app.
  Completer<void>? _launch;

  /// Whether an instance in this process already waited for the launch press.
  static bool _launchClaimed = false;

  void _releaseLaunch() {
    if (_launch == null) {
      return;
    }
    _launch = null;
    _launchClaimed = false;
  }

  /// A callback from [initialize] to run when a notification is pressed.
  DidReceiveNotificationResponseCallback? userCallback;

  /// Calls made while initializing share the first call's settings and result.
  @override
  Future<bool> initialize({
    required WindowsInitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  }) async {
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
    final String? group = settings.groupName;
    if (group != null &&
        !_bindings.hasPackageIdentity() &&
        (group.isEmpty || group.length > 64 || group.contains('\u0000'))) {
      throw ArgumentError.value(
        group,
        'groupName',
        'Must be between 1 and 64 UTF-16 code units long and contain no NUL characters',
      );
    }
    final Pointer<NativePlugin> plugin = _bindings.createPlugin();
    _plugin = plugin;
    instance = this;
    if (!_launchClaimed && _bindings.wasLaunchedByNotification()) {
      _launchClaimed = true;
      _launch = Completer<void>();
    }
    userCallback = onDidReceiveNotificationResponse;
    final Completer<bool> completer = Completer<bool>();
    final NativeCallable<NativeNotificationCallbackFunction> launchCallback =
        NativeCallable<NativeNotificationCallbackFunction>.listener(
          _globalLaunchCallback,
        );

    void finish(bool success) {
      // A dispose() while pending already released the plugin.
      if (!identical(_initialization, completer.future)) {
        completer.complete(false);
        return;
      }
      _initialization = null;
      if (success) {
        _isReady = true;
      } else {
        _releaseLaunch();
        _bindings.disposePlugin(plugin);
        // Native code may still hold it until disposal finishes, so it stays open.
        launchCallback.keepIsolateAlive = false;
        final NativeLaunchDetails? details = _details;
        _details = null;
        if (details != null) {
          _bindings.freeLaunchDetails(details);
        }
        if (identical(instance, this)) {
          instance = null;
        }
      }
      completer.complete(success);
    }

    late final NativeCallable<NativeInitCallbackFunction> onReady;
    onReady = NativeCallable<NativeInitCallbackFunction>.listener((
      bool success,
    ) {
      onReady.close();
      finish(success);
    });
    _initialization = completer.future;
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
        final Pointer<Utf8> groupName =
            settings.groupName?.toNativeUtf8(allocator: arena) ?? nullptr;
        return _bindings.init(
          plugin,
          appName,
          aumId,
          guid,
          iconPath,
          groupName,
          launchCallback.nativeFunction,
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
      launchCallback.close();
      finish(false);
    }
    return completer.future;
  }

  @override
  void dispose() {
    if (_initialization != null) {
      // The worker finishes the queued init before releasing the plugin.
      _initialization = null;
      _releaseLaunch();
      _bindings.disposePlugin(_plugin);
      if (identical(instance, this)) {
        instance = null;
      }
      return;
    }
    if (!_isReady) {
      return;
    }
    _bindings.disposePlugin(_plugin);
    if (identical(instance, this)) {
      instance = null;
    }
    _isReady = false;
  }

  void _onDidReceiveNotificationResponse(NativeLaunchDetails details) {
    // A launch activation can arrive before init reports back.
    if (!_isReady && _initialization == null) {
      return;
    } else if (_details != null) {
      _bindings.freeLaunchDetails(_details!);
    }
    _details = details;
    final Completer<void>? launch = _launch;
    if (launch != null && !launch.isCompleted) {
      launch.complete();
    }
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
  Future<List<ActiveNotification>> getActiveNotifications() async =>
      using((Arena arena) {
        if (!_isReady) {
          throw StateError(
            'Flutter Local Notifications must be initialized before use',
          );
        }
        final Pointer<Int> length = arena<Int>();
        final Pointer<NativeNotificationDetails> array = _bindings
            .getActiveNotifications(_plugin, length);
        final List<ActiveNotification> result = array.asActiveNotifications(
          length.value,
        );
        _bindings.freeDetailsArray(array, length.value);
        return result;
      });

  @override
  Future<List<PendingNotificationRequest>>
  pendingNotificationRequests() async => using((Arena arena) {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    final Pointer<Int> length = arena<Int>();
    final Pointer<NativeNotificationDetails> array = _bindings
        .getPendingNotifications(_plugin, length);
    final List<PendingNotificationRequest> result = array.asPendingRequests(
      length.value,
    );
    _bindings.freeDetailsArray(array, length.value);
    return result;
  });

  @override
  Future<NotificationAppLaunchDetails?>
  getNotificationAppLaunchDetails() async {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    final Completer<void>? launch = _launch;
    if (launch != null && !launch.isCompleted) {
      // Same timeout as the Windows App SDK.
      await launch.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () => launch.complete(),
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
  }) async => using((Arena arena) {
    if (!_isReady) {
      throw StateError(
        'Flutter Local Notifications must be initialized before use',
      );
    }
    final NativeUpdateResult result = _bindings.updateNotification(
      _plugin,
      id,
      bindings.toNativeMap(arena),
    );
    return getUpdateResult(result);
  });
}
