import 'dart:async';
import 'dart:ui';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'core/diagnostics/error_log.dart';
import 'player/audio_handler.dart';
import 'player/player_controller.dart';

void main() {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // Bound decoded image memory to keep RAM usage predictable on mobile devices
    PaintingBinding.instance.imageCache.maximumSize = 250;
    PaintingBinding.instance.imageCache.maximumSizeBytes = 100 << 20; // 100 MB

    // Capture Flutter framework & platform errors locally (no third-party services)
    errorLogService.init();
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      errorLogService.record(
        details.exception,
        details.stack,
        errorType: 'FlutterError',
      );
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      errorLogService.record(error, stack, errorType: 'PlatformError');
      return true;
    };

    const isE2E = bool.fromEnvironment('E2E', defaultValue: false);
    if (isE2E) {
      SemanticsBinding.instance.ensureSemantics();
    }

    MelodiaAudioHandler? audioHandler;
    try {
      audioHandler = await AudioService.init<MelodiaAudioHandler>(
        builder: () => MelodiaAudioHandler(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'app.melodia.melodia.channel.audio',
          androidNotificationChannelName: 'Melodia Playback',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
          androidNotificationIcon: 'mipmap/ic_launcher',
        ),
      );
    } catch (e, st) {
      errorLogService.record(e, st, errorType: 'AudioServiceInit');
    }

    runApp(
      ProviderScope(
        overrides: [
          if (audioHandler != null)
            audioHandlerProvider.overrideWithValue(audioHandler),
        ],
        child: const MelodiaApp(),
      ),
    );
  }, (error, stack) {
    errorLogService.record(error, stack, errorType: 'ZoneError');
  });
}
