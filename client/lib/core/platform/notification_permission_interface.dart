enum NotificationPermissionStatus {
  granted,
  denied,
  unsupported,
}

abstract class NotificationPermissionService {
  Future<NotificationPermissionStatus> checkStatus();
  Future<NotificationPermissionStatus> requestPermission();
}
