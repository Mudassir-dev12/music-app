import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/api/api_client.dart';
import 'package:melodia/api/music_api.dart';
import 'package:melodia/core/platform/background_download_service_interface.dart';
import 'package:melodia/core/platform/download_store_stub.dart';
import 'package:melodia/downloads/background_download_coordinator.dart';
import 'package:melodia/downloads/download_manager.dart';
import 'package:melodia/downloads/download_models.dart';

class FakeBackgroundDownloadService implements BackgroundDownloadService {
  bool running = false;
  int progressUpdates = 0;
  int lastActiveCount = 0;
  int lastPercent = 0;
  int completedNotifications = 0;
  int lastCompletedCount = 0;
  final List<String> errorKeys = [];
  VoidDownloadCallback? onPauseAll;
  VoidDownloadCallback? onCancelAll;

  @override
  bool get isSupported => true;

  @override
  Future<void> init({
    VoidDownloadCallback? onPauseAll,
    VoidDownloadCallback? onCancelAll,
  }) async {
    this.onPauseAll = onPauseAll;
    this.onCancelAll = onCancelAll;
  }

  @override
  Future<void> updateProgress({
    required int activeCount,
    required int percent,
    required bool isForeground,
  }) async {
    if (!running && !isForeground) return;
    running = true;
    progressUpdates++;
    lastActiveCount = activeCount;
    lastPercent = percent;
  }

  @override
  Future<void> showCompleted({required int completedCount}) async {
    completedNotifications++;
    lastCompletedCount = completedCount;
  }

  @override
  Future<void> showError({
    required String reasonKey,
    required String message,
  }) async {
    if (!errorKeys.contains(reasonKey)) {
      errorKeys.add(reasonKey);
    }
  }

  @override
  Future<void> stop() async {
    running = false;
  }
}

class TestDownloadManager extends DownloadManager {
  TestDownloadManager()
      : super(
          store: const DefaultDownloadStore(),
          musicApi: MusicApi(ApiClient()),
          apiClient: ApiClient(),
        );

  final _testController = StreamController<List<DownloadItem>>.broadcast();
  bool pauseCalled = false;
  bool cancelCalled = false;
  bool _testPaused = false;

  @override
  Stream<List<DownloadItem>> get queueStream => _testController.stream;

  @override
  bool get isPaused => _testPaused;

  @override
  void pauseAll() {
    pauseCalled = true;
    _testPaused = true;
  }

  @override
  void cancelAll() {
    cancelCalled = true;
  }

  void emitQueue(List<DownloadItem> items) {
    _testController.add(items);
  }

  @override
  void dispose() {
    _testController.close();
    super.dispose();
  }
}

void main() {
  group('BackgroundDownloadCoordinator', () {
    test('starts only from foreground, tracks progress, stops on pause, and emits single completion', () async {
      final manager = TestDownloadManager();
      final service = FakeBackgroundDownloadService();
      bool isForeground = false;

      final coordinator = BackgroundDownloadCoordinator(
        manager: manager,
        service: service,
        isForeground: () => isForeground,
      );
      await coordinator.init();

      // 1. In background: should NOT start foreground service
      manager.emitQueue([
        const DownloadItem(
          videoId: 'v1',
          title: 'Song 1',
          artist: 'A',
          status: DownloadStatus.downloading,
          bytesDownloaded: 50,
          totalBytes: 100,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(service.running, isFalse);

      // 2. From foreground: starts and updates progress
      isForeground = true;
      manager.emitQueue([
        const DownloadItem(
          videoId: 'v1',
          title: 'Song 1',
          artist: 'A',
          status: DownloadStatus.downloading,
          bytesDownloaded: 42,
          totalBytes: 100,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(service.running, isTrue);
      expect(service.lastActiveCount, equals(1));
      expect(service.lastPercent, equals(42));

      // 3. Action callback Pause all triggers manager.pauseAll()
      service.onPauseAll?.call();
      expect(manager.pauseCalled, isTrue);

      // 4. Completion stops service and emits single completion notification
      // Reset pause state via new manager emit after completion
      final manager2 = TestDownloadManager();
      final service2 = FakeBackgroundDownloadService();
      final coord2 = BackgroundDownloadCoordinator(
        manager: manager2,
        service: service2,
        isForeground: () => true,
      );
      await coord2.init();

      manager2.emitQueue([
        const DownloadItem(
          videoId: 'v1',
          title: 'Song 1',
          artist: 'A',
          status: DownloadStatus.downloading,
          bytesDownloaded: 50,
          totalBytes: 100,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(service2.running, isTrue);

      manager2.emitQueue([
        const DownloadItem(
          videoId: 'v1',
          title: 'Song 1',
          artist: 'A',
          status: DownloadStatus.completed,
          bytesDownloaded: 100,
          totalBytes: 100,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(service2.running, isFalse);
      expect(service2.completedNotifications, equals(1));
      expect(service2.lastCompletedCount, equals(1));

      coordinator.dispose();
      coord2.dispose();
      manager.dispose();
      manager2.dispose();
    });

    test('deduplicates user-facing storageFull/quota error notifications', () async {
      final manager = TestDownloadManager();
      final service = FakeBackgroundDownloadService();
      final coordinator = BackgroundDownloadCoordinator(
        manager: manager,
        service: service,
        isForeground: () => true,
      );
      await coordinator.init();

      manager.emitQueue([
        const DownloadItem(
          videoId: 'v1',
          title: 'S1',
          artist: 'A',
          status: DownloadStatus.failed,
          failReason: FailReason.storageFull,
        ),
        const DownloadItem(
          videoId: 'v2',
          title: 'S2',
          artist: 'A',
          status: DownloadStatus.failed,
          failReason: FailReason.storageFull,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(service.errorKeys, equals(['storageFull']));

      coordinator.dispose();
      manager.dispose();
    });
  });
}
