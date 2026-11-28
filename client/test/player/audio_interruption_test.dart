import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/player/audio_handler.dart';

void main() {
  group('AudioInterruptionCoordinator', () {
    late bool playing;
    late double volume;
    late int pauseCount;
    late int resumeCount;
    late DateTime fakeNow;
    late AudioInterruptionCoordinator coordinator;

    setUp(() {
      playing = true;
      volume = 0.8;
      pauseCount = 0;
      resumeCount = 0;
      fakeNow = DateTime(2026, 11, 28, 12, 0, 0);

      coordinator = AudioInterruptionCoordinator(
        isPlaying: () => playing,
        getVolume: () => volume,
        onPause: () async {
          playing = false;
          pauseCount++;
        },
        onResume: () async {
          playing = true;
          resumeCount++;
        },
        onSetVolume: (v) async {
          volume = v;
        },
        clock: () => fakeNow,
      );
    });

    test('pauses on becomingNoisy (headphones unplugged) and does not auto-resume', () async {
      await coordinator.handleBecomingNoisy();
      expect(playing, isFalse);
      expect(pauseCount, equals(1));
      expect(coordinator.wasPlayingBeforeInterruption, isFalse);
    });

    test('pauses on transient interruption and resumes if short (<= 15s)', () async {
      await coordinator.handleInterruption(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      expect(playing, isFalse);
      expect(pauseCount, equals(1));

      fakeNow = fakeNow.add(const Duration(seconds: 8));
      await coordinator.handleInterruption(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      expect(playing, isTrue);
      expect(resumeCount, equals(1));
    });

    test('pauses on long interruption (> 15s) and stays paused when focus returns', () async {
      await coordinator.handleInterruption(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      expect(playing, isFalse);

      fakeNow = fakeNow.add(const Duration(seconds: 30));
      await coordinator.handleInterruption(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      expect(playing, isFalse);
      expect(resumeCount, equals(0));
    });

    test('ducks volume to 30% on duck interruption and restores previous volume on end', () async {
      await coordinator.handleInterruption(
        AudioInterruptionEvent(true, AudioInterruptionType.duck),
      );
      expect(volume, closeTo(0.24, 0.001));

      await coordinator.handleInterruption(
        AudioInterruptionEvent(false, AudioInterruptionType.duck),
      );
      expect(volume, closeTo(0.8, 0.001));
    });
  });
}
