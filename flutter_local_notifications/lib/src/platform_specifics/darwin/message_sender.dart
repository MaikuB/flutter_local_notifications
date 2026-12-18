import 'dart:typed_data';

/// The person a message notification comes from on Darwin-based operating
/// systems such as iOS and macOS.
///
/// See [DarwinNotificationDetails.messageSender].
class DarwinMessageSender {
  /// Constructs an instance of [DarwinMessageSender].
  const DarwinMessageSender({required this.id, required this.name, this.image});

  /// Identifies the sender, such as their user ID in the app.
  final String id;

  /// The sender's name, shown as the notification's title.
  final String name;

  /// The sender's picture as PNG or JPEG bytes, shown in place of the app
  /// icon.
  final Uint8List? image;
}
