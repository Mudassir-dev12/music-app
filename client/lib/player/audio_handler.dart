import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../api/models.dart';

/// Buffering configuration named constants for instant (<0.5s) playback feel:
/// - kMinBufferDuration: minimum audio buffered before playback continues (500ms).
/// - kMaxBufferDuration: player forward buffer cap (60s forward buffer to absorb drops).
/// - kBufferForPlaybackDuration: playback starts after 150ms of audio is buffered for instant response.
/// - kBufferForPlaybackAfterRebufferDuration: after a network stall, wait for 400ms to resume.
/// - kDarwinPreferredForwardBufferDuration: iOS preferred forward buffer duration (45s).
const Duration kMinBufferDuration = Duration(milliseconds: 500);
const Duration kMaxBufferDuration = Duration(seconds: 60);
const Duration kBufferForPlaybackDuration = Duration(milliseconds: 150);
const Duration kBufferForPlaybackAfterRebufferDuration = Duration(milliseconds: 400);
const Duration kDarwinPreferredForwardBufferDuration = Duration(seconds: 45);

/// Coordinates audio interruptions (calls, other apps, ducking, headphone unplug).
class AudioInterruptionCoordinator {
  AudioInterruptionCoordinator({
    required this.isPlaying,
    required this.getVolume,
    required this.onPause,
    required this.onResume,
    required this.onSetVolume,
    DateTime Function()? clock,
    this.shortInterruptionThreshold = const Duration(seconds: 15),
  }) : _now = clock ?? DateTime.now;

  final bool Function() isPlaying;
  final double Function() getVolume;
  final Future<void> Function() onPause;
  final Future<void> Function() onResume;
  final Future<void> Function(double volume) onSetVolume;
  final DateTime Function() _now;
  final Duration shortInterruptionThreshold;

  bool _wasPlayingBeforeInterruption = false;
  DateTime? _interruptionStart;
  double? _preDuckVolume;

  bool get wasPlayingBeforeInterruption => _wasPlayingBeforeInterruption;

  Future<void> handleBecomingNoisy() async {
    _wasPlayingBeforeInterruption = false;
    _interruptionStart = null;
    if (isPlaying()) {
      await onPause();
    }
  }

  Future<void> handleInterruption(AudioInterruptionEvent event) async {
    if (event.begin) {
      switch (event.type) {
        case AudioInterruptionType.duck:
          _preDuckVolume ??= getVolume();
          await onSetVolume((_preDuckVolume! * 0.3).clamp(0.0, 1.0));
          break;
        case AudioInterruptionType.pause:
        case AudioInterruptionType.unknown:
          if (isPlaying()) {
            _wasPlayingBeforeInterruption = true;
            _interruptionStart = _now();
            await onPause();
          }
          break;
      }
    } else {
      switch (event.type) {
        case AudioInterruptionType.duck:
          if (_preDuckVolume != null) {
            final restore = _preDuckVolume!;
            _preDuckVolume = null;
            await onSetVolume(restore);
          }
          break;
        case AudioInterruptionType.pause:
        case AudioInterruptionType.unknown:
          if (_wasPlayingBeforeInterruption) {
            final start = _interruptionStart;
            final isShort = start != null &&
                _now().difference(start) <= shortInterruptionThreshold;
            _wasPlayingBeforeInterruption = false;
            _interruptionStart = null;
            if (isShort && event.type == AudioInterruptionType.pause) {
              await onResume();
            }
          }
          break;
      }
    }
  }
}

/// Wraps [just_audio.AudioPlayer] as an [audio_service.BaseAudioHandler].
///
/// Handles single-source and concatenating playback (URLs resolved lazily with tickets) and
/// maps lock-screen / notification controls to callbacks or internal state.
class MelodiaAudioHandler extends BaseAudioHandler with SeekHandler {
  MelodiaAudioHandler({AudioPlayer? player})
      : _player = player ??
            AudioPlayer(
              audioLoadConfiguration: const AudioLoadConfiguration(
                androidLoadControl: AndroidLoadControl(
                  minBufferDuration: kMinBufferDuration,
                  maxBufferDuration: kMaxBufferDuration,
                  bufferForPlaybackDuration: kBufferForPlaybackDuration,
                  bufferForPlaybackAfterRebufferDuration: kBufferForPlaybackAfterRebufferDuration,
                ),
                darwinLoadControl: DarwinLoadControl(
                  automaticallyWaitsToMinimizeStalling: false,
                  preferredForwardBufferDuration: kDarwinPreferredForwardBufferDuration,
                ),
              ),
            ) {
    _interruptionCoordinator = AudioInterruptionCoordinator(
      isPlaying: () => _player.playing,
      getVolume: () => _player.volume,
      onPause: pause,
      onResume: play,
      onSetVolume: setVolume,
    );
    _init();
  }

  final AudioPlayer _player;
  late final AudioInterruptionCoordinator _interruptionCoordinator;
  VoidCallback? onSkipToNext;
  VoidCallback? onSkipToPrevious;
  VoidCallback? onToggleLike;
  bool _isCurrentLiked = false;

  AudioPlayer get player => _player;

  void setLikedState(bool liked) {
    if (_isCurrentLiked == liked) return;
    _isCurrentLiked = liked;
    _broadcastPlaybackState(_player.currentIndex);
  }

  void _broadcastPlaybackState(int? currentIndex) {
    final playing = _player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.custom(
            androidIcon: _isCurrentLiked
                ? 'drawable/ic_heart_filled'
                : 'drawable/ic_heart_outline',
            label: _isCurrentLiked ? 'Unlike' : 'Like',
            name: 'toggle_like',
          ),
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[_player.processingState]!,
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: currentIndex,
      ),
    );
  }

  Future<void> _init() async {
    if (!kIsWeb) {
      try {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
        session.becomingNoisyEventStream.listen((_) {
          _interruptionCoordinator.handleBecomingNoisy();
        });
        session.interruptionEventStream.listen((event) {
          _interruptionCoordinator.handleInterruption(event);
        });
      } catch (_) {
        // Audio session configuration failed or unsupported
      }
    }

    // Broadcast playback events to AudioService
    _player.playbackEventStream.listen((PlaybackEvent event) {
      _broadcastPlaybackState(event.currentIndex);
    });
  }

  void updateCurrentMediaItem(Track track, Duration duration) {
    mediaItem.add(
      MediaItem(
        id: track.videoId,
        album: track.album ?? 'Single',
        title: track.title,
        artist: track.artist,
        duration: duration,
        artUri: track.thumbnail != null ? Uri.tryParse(track.thumbnail!) : null,
      ),
    );
  }

  Future<Duration?> playSource(AudioSource source, {Duration? initialPosition}) async {
    try {
      final duration = await _player.setAudioSource(source, initialPosition: initialPosition);
      await _player.play();
      return duration;
    } catch (e) {
      rethrow;
    }
  }

  Future<Duration?> playUrl(String url, {Duration? initialPosition}) async {
    try {
      final duration = await _player.setUrl(url);
      if (initialPosition != null && initialPosition > Duration.zero) {
        await _player.seek(initialPosition);
      }
      await _player.play();
      return duration;
    } catch (e) {
      rethrow;
    }
  }

  Future<Duration?> playFile(String filePath, {Duration? initialPosition}) async {
    try {
      final duration = await _player.setFilePath(filePath);
      if (initialPosition != null && initialPosition > Duration.zero) {
        await _player.seek(initialPosition);
      }
      await _player.play();
      return duration;
    } catch (e) {
      rethrow;
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() async {
    onSkipToNext?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    onSkipToPrevious?.call();
  }

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (name == 'toggle_like') {
      onToggleLike?.call();
    }
    return null;
  }

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    switch (button) {
      case MediaButton.media:
        if (_player.playing) {
          await pause();
        } else {
          await play();
        }
        break;
      case MediaButton.next:
        await skipToNext();
        break;
      case MediaButton.previous:
        await skipToPrevious();
        break;
    }
  }

  Future<void> setVolume(double volume) => _player.setVolume(volume);

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
}

