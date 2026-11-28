typedef VoidDownloadCallback = void Function();

abstract class BackgroundDownloadService {
  bool get isSupported;

  Future<void> init({
    VoidDownloadCallback? onPauseAll,
    VoidDownloadCallback? onCancelAll,
  });

  Future<void> updateProgress({
    required int activeCount,
    required int percent,
    required bool isForeground,
  });

  Future<void> showCompleted({required int completedCount});

  Future<void> showError({
    required String reasonKey,
    required String message,
  });

  Future<void> stop();
}
