import 'background_download_service_interface.dart';

class DefaultBackgroundDownloadService implements BackgroundDownloadService {
  @override
  bool get isSupported => false;

  @override
  Future<void> init({
    VoidDownloadCallback? onPauseAll,
    VoidDownloadCallback? onCancelAll,
  }) async {}

  @override
  Future<void> updateProgress({
    required int activeCount,
    required int percent,
    required bool isForeground,
  }) async {}

  @override
  Future<void> showCompleted({required int completedCount}) async {}

  @override
  Future<void> showError({
    required String reasonKey,
    required String message,
  }) async {}

  @override
  Future<void> stop() async {}
}

BackgroundDownloadService createBackgroundDownloadService() =>
    DefaultBackgroundDownloadService();
