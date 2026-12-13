/// Marks an exception whose [message] is written for display in the UI.
abstract interface class UserFacingException implements Exception {
  String get message;
}

/// Simple exception carrying a copy-reviewed user-facing message.
class UserMessageException implements UserFacingException {
  const UserMessageException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}
