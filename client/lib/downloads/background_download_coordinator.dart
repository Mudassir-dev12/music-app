import 'dart:async';
import 'package:flutter/widgets.dart';

import '../core/platform/background_download_service.dart';
import 'download_manager.dart';
import 'download_models.dart';

/// Bridges [DownloadManager] queue updates to [BackgroundDownloadService].
class BackgroundDownloadCoordinator {
  BackgroundDownloadCoordinator({
    required DownloadManager manager,
    required BackgroundDownloadService service,
    bool Function()? isForeground,
  })  : _manager = manager,
        _service = service,
        _isForeground = isForeground ?? _defaultIsForeground;

  final DownloadManager _manager;
  final BackgroundDownloadService _service;
  final bool Function() _isForeground;
  StreamSubscription<List<DownloadItem>>? _sub;
  bool _hadActiveBatch = false;
  int _batchCompletedCount = 0;

  static bool _defaultIsForeground() {
    try {
      return WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    } catch (_) {
      return true;
    }
  }

  Future<void> init() async {
    await _service.init(
      onPauseAll: _manager.pauseAll,
      onCancelAll: _manager.cancelAll,
    );
    _sub = _manager.queueStream.listen(_onQueueChanged);
  }

  void _onQueueChanged(List<DownloadItem> items) {
    final active = items.where((i) =>
        i.status == DownloadStatus.downloading ||
        i.status == DownloadStatus.queued).toList();
    final completed =
        items.where((i) => i.status == DownloadStatus.completed).toList();
    final userErrors = items.where((i) =>
        i.status == DownloadStatus.failed &&
        (i.failReason == FailReason.storageFull ||
            i.failReason == FailReason.quota));

    for (final err in userErrors) {
      _service.showError(
        reasonKey: err.failReason!.name,
        message: err.statusText,
      );
    }

    if (active.isNotEmpty && !_manager.isPaused) {
      _hadActiveBatch = true;
      _batchCompletedCount = completed.length;

      final totalBytes = items.fold<int>(0, (sum, i) => sum + i.totalBytes);
      final downloadedBytes =
          items.fold<int>(0, (sum, i) => sum + i.bytesDownloaded);
      final percent = totalBytes > 0
          ? ((downloadedBytes / totalBytes) * 100).round().clamp(0, 100)
          : (completed.isNotEmpty
              ? ((completed.length / items.length) * 100).round()
              : 0);

      _service.updateProgress(
        activeCount: active.length,
        percent: percent,
        isForeground: _isForeground(),
      );
    } else {
      _service.stop();
      if (_hadActiveBatch && !_manager.isPaused && completed.isNotEmpty) {
        final count = completed.length > _batchCompletedCount
            ? completed.length
            : _batchCompletedCount;
        _service.showCompleted(completedCount: count);
      }
      _hadActiveBatch = false;
      _batchCompletedCount = 0;
    }
  }

  void dispose() {
    _sub?.cancel();
    _service.stop();
  }
}
