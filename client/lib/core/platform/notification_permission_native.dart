import 'dart:io';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'notification_permission_interface.dart';

class NativeNotificationPermissionService
    implements NotificationPermissionService {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> _ensureInit() async {
    if (_initialized) return;
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const settings = InitializationSettings(
      android: androidInit,
      iOS: darwinInit,
      macOS: darwinInit,
    );
    await _plugin.initialize(settings: settings);
    _initialized = true;
  }

  @override
  Future<NotificationPermissionStatus> checkStatus() async {
    if (!Platform.isAndroid) {
      return NotificationPermissionStatus.granted;
    }
    await _ensureInit();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return NotificationPermissionStatus.unsupported;
    final enabled = await android.areNotificationsEnabled() ?? true;
    return enabled
        ? NotificationPermissionStatus.granted
        : NotificationPermissionStatus.denied;
  }

  @override
  Future<NotificationPermissionStatus> requestPermission() async {
    if (!Platform.isAndroid) {
      return NotificationPermissionStatus.granted;
    }
    await _ensureInit();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return NotificationPermissionStatus.unsupported;
    final granted = await android.requestNotificationsPermission() ?? false;
    return granted
        ? NotificationPermissionStatus.granted
        : NotificationPermissionStatus.denied;
  }
}

NotificationPermissionService createNotificationPermissionService() =>
    NativeNotificationPermissionService();
