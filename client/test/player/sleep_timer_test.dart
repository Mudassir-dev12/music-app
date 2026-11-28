import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/player/player_controller.dart';
import 'package:melodia/player/player_state.dart';
import 'package:melodia/player/queue.dart';
import 'package:melodia/player/sleep_timer.dart';
import 'package:melodia/theme/app_theme.dart';
import 'package:melodia/ui/widgets/sleep_timer_sheet.dart';

class FakePlayerController extends PlayerController {
  final List<double> volumeChanges = [];
  int pauseCalls = 0;

  @override
  PlayerStateData build() {
    return PlayerStateData(
      status: PlayerStatus.playing,
      volume: 0.8,
      queue: QueueState.empty(),
    );
  }

  @override
  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    volumeChanges.add(clamped);
    state = state.copyWith(volume: clamped);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    state = state.copyWith(status: PlayerStatus.paused);
  }
}

void main() {
  group('SleepTimerController', () {
    test('duration timer counts down, fades volume over 5s, pauses, and restores volume', () {
      fakeAsync((async) {
        DateTime fakeNow = DateTime(2026, 11, 28, 12, 0, 0);
        final fakePlayer = FakePlayerController();
        final container = ProviderContainer(
          overrides: [
            sleepTimerClockProvider.overrideWithValue(() => fakeNow),
            playerControllerProvider.overrideWith(() => fakePlayer),
          ],
        );
        addTearDown(container.dispose);

        final timer = container.read(sleepTimerProvider.notifier);
        timer.start(const Duration(seconds: 10));

        expect(container.read(sleepTimerProvider).isActive, isTrue);
        expect(container.read(sleepTimerProvider).mode, equals(SleepTimerMode.duration));

        // Advance 6 seconds -> 4 seconds remaining (<= 5s fadeDuration)
        for (int i = 0; i < 6; i++) {
          fakeNow = fakeNow.add(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
        }

        // Volume should be fading below 0.8
        expect(fakePlayer.volumeChanges, isNotEmpty);
        expect(fakePlayer.volumeChanges.last, lessThan(0.8));

        // Advance remaining 5 seconds so diff <= 0
        for (int i = 0; i < 5; i++) {
          fakeNow = fakeNow.add(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
        }

        // Paused, volume restored to 0.8, and endedMessage set
        expect(fakePlayer.pauseCalls, equals(1));
        expect(container.read(playerControllerProvider).volume, closeTo(0.8, 0.001));
        expect(container.read(sleepTimerProvider).isActive, isFalse);
        expect(container.read(sleepTimerProvider).endedMessage, equals('Sleep timer ended'));
      });
    });

    test('end-of-song timer pauses on track end', () async {
      final fakePlayer = FakePlayerController();
      final container = ProviderContainer(
        overrides: [
          playerControllerProvider.overrideWith(() => fakePlayer),
        ],
      );
      addTearDown(container.dispose);

      final timer = container.read(sleepTimerProvider.notifier);
      timer.startEndOfSong();

      expect(container.read(sleepTimerProvider).isActive, isTrue);
      expect(container.read(sleepTimerProvider).isEndOfSong, isTrue);

      final handled = await timer.onTrackEnded();
      expect(handled, isTrue);
      expect(fakePlayer.pauseCalls, equals(1));
      expect(container.read(sleepTimerProvider).isActive, isFalse);
      expect(container.read(sleepTimerProvider).endedMessage, equals('Sleep timer ended'));
    });

    test('cancel stops active timer and replace overrides previous timer', () {
      fakeAsync((async) {
        DateTime fakeNow = DateTime(2026, 11, 28, 12, 0, 0);
        final fakePlayer = FakePlayerController();
        final container = ProviderContainer(
          overrides: [
            sleepTimerClockProvider.overrideWithValue(() => fakeNow),
            playerControllerProvider.overrideWith(() => fakePlayer),
          ],
        );
        addTearDown(container.dispose);

        final timer = container.read(sleepTimerProvider.notifier);
        timer.start(const Duration(minutes: 15));
        expect(container.read(sleepTimerProvider).remainingMinutes, equals(15));

        timer.start(const Duration(minutes: 30));
        expect(container.read(sleepTimerProvider).remainingMinutes, equals(30));

        timer.cancel();
        expect(container.read(sleepTimerProvider).isActive, isFalse);

        fakeNow = fakeNow.add(const Duration(minutes: 35));
        async.elapse(const Duration(minutes: 35));
        expect(fakePlayer.pauseCalls, equals(0));
      });
    });
  });

  group('SleepTimerSheet widget', () {
    testWidgets('renders all presets, End of song, and Custom input', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.dark,
            home: const Scaffold(body: SleepTimerSheet()),
          ),
        ),
      );

      expect(find.text('Sleep timer'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('15 minutes'), findsOneWidget);
      expect(find.text('30 minutes'), findsOneWidget);
      expect(find.text('45 minutes'), findsOneWidget);
      expect(find.text('60 minutes'), findsOneWidget);
      expect(find.text('End of song'), findsOneWidget);
      expect(find.text('Custom (1–240 min)'), findsOneWidget);
    });
  });
}
