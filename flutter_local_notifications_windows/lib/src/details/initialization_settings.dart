/// Plugin initialization settings for Windows.
class WindowsInitializationSettings {
  /// Creates a new settings object for initializing this plugin on Windows.
  const WindowsInitializationSettings({
    required this.appName,
    required this.appUserModelId,
    required this.guid,
    this.iconPath,
    this.groupName,
  });

  /// The name of the app that should be shown in the notification toast.
  final String appName;

  /// The unique app user model ID that identifies the app,
  /// in the form of CompanyName.ProductName.SubProduct.VersionInformation.
  ///
  /// See https://docs.microsoft.com/en-us/windows/win32/shell/appids
  /// for more information.
  final String appUserModelId;

  /// The GUID that identifies the notification activation callback.
  final String guid;

  /// The path to the icon of the notification.
  final String? iconPath;

  /// The group assigned to every notification when the app has no package
  /// identity (i.e. is not packaged as an MSIX).
  ///
  /// Windows requires a group to remove a notification by tag for such apps,
  /// so [cancel] only removes shown notifications when this is set. Ignored
  /// for apps with package identity.
  ///
  /// If your app already shows notifications without this, setting it in an
  /// update affects the ones still in the notification center from before the
  /// update: showing a notification with the same ID adds a second one
  /// instead of replacing it, and [cancel] can't remove them. Call [cancelAll]
  /// once after the update to clear them, which also removes every other
  /// notification from your app.
  ///
  /// For apps without package identity, this must be between 1 and 64
  /// UTF-16 code units long and contain no NUL characters, otherwise
  /// [initialize] throws an [ArgumentError].
  final String? groupName;
}
