import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/platform/notification_permission.dart';

final notificationPermissionServiceProvider =
    Provider<NotificationPermissionService>((ref) {
  return createNotificationPermissionService();
});

final notificationPermissionStatusProvider =
    StateProvider<NotificationPermissionStatus>(
        (ref) => NotificationPermissionStatus.granted);

class NotificationPermissionHelper {
  static const String _kPromptedKey = 'notif_perm_prompted_v1';

  static Future<bool> shouldShowPrePrompt(WidgetRef ref) async {
    final service = ref.read(notificationPermissionServiceProvider);
    final status = await service.checkStatus();
    ref.read(notificationPermissionStatusProvider.notifier).state = status;
    if (status != NotificationPermissionStatus.denied) return false;

    final prefs = await SharedPreferences.getInstance();
    final prompted = prefs.getBool(_kPromptedKey) ?? false;
    return !prompted;
  }

  static Future<void> markPrompted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPromptedKey, true);
  }
}
