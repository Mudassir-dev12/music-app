import 'notification_permission_interface.dart';

class WebNotificationPermissionService
    implements NotificationPermissionService {
  @override
  Future<NotificationPermissionStatus> checkStatus() async =>
      NotificationPermissionStatus.unsupported;

  @override
  Future<NotificationPermissionStatus> requestPermission() async =>
      NotificationPermissionStatus.unsupported;
}

NotificationPermissionService createNotificationPermissionService() =>
    WebNotificationPermissionService();
