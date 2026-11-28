import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'player_controller.dart';

enum SleepTimerMode { off, duration, endOfSong }

final sleepTimerClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

class SleepTimerState {
  const SleepTimerState({
    this.mode = SleepTimerMode.off,
    this.remaining,
    this.targetEndTime,
    this.endedMessage,
  });

  final SleepTimerMode mode;
  final Duration? remaining;
  final DateTime? targetEndTime;
  final String? endedMessage;

  bool get isActive => mode != SleepTimerMode.off;
  bool get isEndOfSong => mode == SleepTimerMode.endOfSong;

  int get remainingMinutes => (remaining?.inSeconds ?? 0) ~/ 60;
  int get remainingSeconds => (remaining?.inSeconds ?? 0) % 60;

  String get formattedRemaining {
    if (mode == SleepTimerMode.endOfSong) return 'End of song';
    final totalSecs = remaining?.inSeconds ?? 0;
    if (totalSecs <= 0) return '0:00';
    final h = totalSecs ~/ 3600;
    final m = (totalSecs % 3600) ~/ 60;
    final s = totalSecs % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  SleepTimerState copyWith({
    SleepTimerMode? mode,
    Duration? remaining,
    DateTime? targetEndTime,
    String? endedMessage,
    bool clearRemaining = false,
    bool clearEndedMessage = false,
  }) {
    return SleepTimerState(
      mode: mode ?? this.mode,
      remaining: clearRemaining ? null : (remaining ?? this.remaining),
      targetEndTime: clearRemaining ? null : (targetEndTime ?? this.targetEndTime),
      endedMessage: clearEndedMessage ? null : (endedMessage ?? this.endedMessage),
    );
  }
}

final sleepTimerProvider =
    NotifierProvider<SleepTimerController, SleepTimerState>(
        SleepTimerController.new);

class SleepTimerController extends Notifier<SleepTimerState> {
  static const Duration fadeDuration = Duration(seconds: 5);

  Timer? _ticker;
  Timer? _fadeTimer;
  double? _savedVolume;
  bool _isFading = false;

  DateTime Function() get _now => ref.read(sleepTimerClockProvider);

  @override
  SleepTimerState build() {
    ref.onDispose(() {
      _ticker?.cancel();
      _fadeTimer?.cancel();
    });
    return const SleepTimerState();
  }

  void start(Duration duration) {
    _ticker?.cancel();
    _fadeTimer?.cancel();
    if (_isFading && _savedVolume != null) {
      ref.read(playerControllerProvider.notifier).setVolume(_savedVolume!);
    }
    _isFading = false;
    _savedVolume = null;

    final target = _now().add(duration);
    state = SleepTimerState(
      mode: SleepTimerMode.duration,
      remaining: duration,
      targetEndTime: target,
    );

    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) async {
      final diff = target.difference(_now());

      if (diff <= Duration.zero) {
        timer.cancel();
        await _completeFadeAndPause();
      } else {
        state = state.copyWith(remaining: diff);
        if (diff <= fadeDuration && !_isFading) {
          _startFadeOut(diff.inMilliseconds);
        }
      }
    });
  }

  void startEndOfSong() {
    _ticker?.cancel();
    _fadeTimer?.cancel();
    if (_isFading && _savedVolume != null) {
      ref.read(playerControllerProvider.notifier).setVolume(_savedVolume!);
    }
    _isFading = false;
    _savedVolume = null;

    state = const SleepTimerState(
      mode: SleepTimerMode.endOfSong,
    );
  }

  Future<bool> onTrackEnded() async {
    if (state.mode != SleepTimerMode.endOfSong) {
      return false;
    }
    final player = ref.read(playerControllerProvider.notifier);
    await player.pause();
    state = const SleepTimerState(
      mode: SleepTimerMode.off,
      endedMessage: 'Sleep timer ended',
    );
    return true;
  }

  void _startFadeOut(int remainingMs) {
    _isFading = true;
    final player = ref.read(playerControllerProvider.notifier);
    final currentVol = ref.read(playerControllerProvider).volume;
    _savedVolume = currentVol;

    const steps = 10;
    final intervalMs = (remainingMs ~/ steps).clamp(50, 1000);
    int currentStep = 0;

    _fadeTimer?.cancel();
    _fadeTimer = Timer.periodic(Duration(milliseconds: intervalMs), (t) {
      currentStep++;
      if (currentStep >= steps || !state.isActive) {
        t.cancel();
      } else {
        final fraction = (steps - currentStep) / steps;
        player.setVolume(currentVol * fraction);
      }
    });
  }

  Future<void> _completeFadeAndPause() async {
    _fadeTimer?.cancel();
    final player = ref.read(playerControllerProvider.notifier);
    await player.pause();
    if (_savedVolume != null) {
      await player.setVolume(_savedVolume!);
    }
    _isFading = false;
    _savedVolume = null;
    state = const SleepTimerState(
      mode: SleepTimerMode.off,
      endedMessage: 'Sleep timer ended',
    );
  }

  void cancel() {
    _ticker?.cancel();
    _fadeTimer?.cancel();
    if (_isFading && _savedVolume != null) {
      ref.read(playerControllerProvider.notifier).setVolume(_savedVolume!);
    }
    _isFading = false;
    _savedVolume = null;
    state = const SleepTimerState();
  }

  void clearEndedMessage() {
    if (state.endedMessage != null) {
      state = state.copyWith(clearEndedMessage: true);
    }
  }
}
