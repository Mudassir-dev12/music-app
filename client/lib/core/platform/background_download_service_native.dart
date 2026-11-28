import 'dart:io';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'background_download_service_interface.dart';

class NativeBackgroundDownloadService implements BackgroundDownloadService {
  static const int _ongoingNotificationId = 7001;
  static const int _statusNotificationId = 7002;
  static const String _channelId = 'melodia_downloads';
  static const String _channelName = 'Downloads';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _isRunning = false;
  VoidDownloadCallback? _onPauseAll;
  VoidDownloadCallback? _onCancelAll;
  final Set<String> _shownErrorKeys = {};

  @override
  bool get isSupported => Platform.isAndroid;

  @override
  Future<void> init({
    VoidDownloadCallback? onPauseAll,
    VoidDownloadCallback? onCancelAll,
  }) async {
    _onPauseAll = onPauseAll;
    _onCancelAll = onCancelAll;
    if (!isSupported || _initialized) return;

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);
    await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        if (response.actionId == 'pause_all') {
          _onPauseAll?.call();
        } else if (response.actionId == 'cancel_all') {
          _onCancelAll?.call();
        }
      },
    );
    _initialized = true;
  }

  @override
  Future<void> updateProgress({
    required int activeCount,
    required int percent,
    required bool isForeground,
  }) async {
    if (!isSupported) return;
    if (!_initialized) await init(onPauseAll: _onPauseAll, onCancelAll: _onCancelAll);

    // Start foreground service only when initiated from foreground
    if (!_isRunning && !isForeground) {
      return;
    }

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;

    final clamped = percent.clamp(0, 100);
    final details = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'Offline music download progress',
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      onlyAlertOnce: true,
      showProgress: true,
      maxProgress: 100,
      progress: clamped,
      actions: const [
        AndroidNotificationAction(
          'pause_all',
          'Pause all',
          showsUserInterface: false,
        ),
        AndroidNotificationAction(
          'cancel_all',
          'Cancel',
          showsUserInterface: false,
        ),
      ],
    );

    final title = 'Downloading $activeCount ${activeCount == 1 ? 'song' : 'songs'} ($clamped%)';

    if (!_isRunning) {
      _isRunning = true;
      await android.startForegroundService(
        id: _ongoingNotificationId,
        title: title,
        body: 'Saving for offline playback',
        notificationDetails: details,
        foregroundServiceTypes: {
          AndroidServiceForegroundType.foregroundServiceTypeDataSync,
        },
      );
    } else {
      await _plugin.show(
        id: _ongoingNotificationId,
        title: title,
        body: 'Saving for offline playback',
        notificationDetails: NotificationDetails(android: details),
      );
    }
  }

  @override
  Future<void> showCompleted({required int completedCount}) async {
    if (!isSupported || completedCount <= 0) return;
    _shownErrorKeys.clear();
    const details = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'Offline music download status',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    );
    await _plugin.show(
      id: _statusNotificationId,
      title: 'Downloads complete',
      body: '$completedCount ${completedCount == 1 ? 'song' : 'songs'} ready offline',
      notificationDetails: const NotificationDetails(android: details),
    );
  }

  @override
  Future<void> showError({
    required String reasonKey,
    required String message,
  }) async {
    if (!isSupported) return;
    if (_shownErrorKeys.contains(reasonKey)) return;
    _shownErrorKeys.add(reasonKey);

    const details = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'Offline music download alerts',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    );
    await _plugin.show(
      id: _statusNotificationId,
      title: 'Download paused',
      body: message,
      notificationDetails: const NotificationDetails(android: details),
    );
  }

  @override
  Future<void> stop() async {
    if (!isSupported || !_isRunning) return;
    _isRunning = false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.stopForegroundService();
  }
}

BackgroundDownloadService createBackgroundDownloadService() =>
    NativeBackgroundDownloadService();
