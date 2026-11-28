import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/api/models.dart';
import 'package:melodia/data/user_data_providers.dart';
import 'package:melodia/downloads/download_repository.dart';
import 'package:melodia/player/player_controller.dart';
import 'package:melodia/player/player_state.dart';
import 'package:melodia/player/queue.dart';
import 'package:melodia/theme/app_theme.dart';
import 'package:melodia/ui/screens/library_screen.dart';
import 'package:melodia/ui/screens/settings_screen.dart';
import 'package:melodia/ui/shell/mini_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayerController extends PlayerController {
  @override
  PlayerStateData build() {
    const track = Track(
      videoId: 't1',
      title: 'A Very Long Track Title That Should Not Overflow At 200% Scale',
      artists: [Artist(name: 'Artist Name')],
      artist: 'Artist Name',
      isExplicit: false,
    );
    return const PlayerStateData(
      status: PlayerStatus.playing,
      duration: Duration(minutes: 3),
      position: Duration(minutes: 1),
      queue: QueueState(
        queue: [track],
        currentIndex: 0,
        playNextQueue: [],
        history: [],
        shuffle: false,
        repeat: RepeatMode.off,
        originalOrder: [track],
      ),
    );
  }
}

class _FakePlaylistsNotifier extends PlaylistsNotifier {
  @override
  Future<List<Playlist>> build() async => const [];
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget wrapWith200PercentTextScale(Widget child) {
    return ProviderScope(
      overrides: [
        playerControllerProvider.overrideWith(_FakePlayerController.new),
        playlistsProvider.overrideWith(_FakePlaylistsNotifier.new),
        downloadLimitsProvider.overrideWith(
          (_) async => const DownloadLimits(
            dailyDownloadMbLimit: 1000,
            dailyDownloadMbRemaining: 990,
            maxDownloadTrackMb: 80,
            maxConcurrentDownloadsPerUser: 2,
            maxConcurrentDownloadsGlobal: 4,
            remainingDownloadMb: 990,
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.dark,
        builder: (context, widget) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2.0),
          ),
          child: widget!,
        ),
        home: child,
      ),
    );
  }

  testWidgets('MiniPlayer renders cleanly at 200% text scale with >=44px touch targets',
      (tester) async {
    await tester.pumpWidget(
      wrapWith200PercentTextScale(
        const Scaffold(body: Center(child: MiniPlayer())),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final playButton = find.byTooltip('Pause');
    expect(playButton, findsOneWidget);
    final size = tester.getSize(playButton);
    expect(size.width, greaterThanOrEqualTo(44.0));
    expect(size.height, greaterThanOrEqualTo(44.0));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('LibraryScreen renders without overflow at 200% text scale',
      (tester) async {
    await tester.pumpWidget(wrapWith200PercentTextScale(const LibraryScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Library'), findsWidgets);
  });

  testWidgets('SettingsScreen renders without overflow at 200% text scale',
      (tester) async {
    await tester.pumpWidget(wrapWith200PercentTextScale(const SettingsScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Settings'), findsOneWidget);
  });
}
