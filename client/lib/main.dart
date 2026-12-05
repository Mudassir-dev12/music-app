import 'dart:async';
import 'dart:convert';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api/models.dart';
import 'app.dart';
import 'core/diagnostics/error_log.dart';
import 'player/audio_handler.dart';
import 'player/player_controller.dart';
import 'session/session_controller.dart';
import 'session/token_store.dart';

void main() {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // Keep a larger decoded image cache on Web (no disk cache) while bounding mobile RAM
    PaintingBinding.instance.imageCache.maximumSize = kIsWeb ? 3000 : 500;
    PaintingBinding.instance.imageCache.maximumSizeBytes =
        kIsWeb ? (250 << 20) : (120 << 20);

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

    Future<MelodiaAudioHandler?> initAudio() async {
      if (kIsWeb) return null;
      try {
        return await AudioService.init<MelodiaAudioHandler>(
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
        return null;
      }
    }

    Future<({UserOut? user, String? refreshToken})> preloadSession() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final rawUser = prefs.getString(SessionController.kCachedUserKey);
        final user = (rawUser != null && rawUser.isNotEmpty)
            ? UserOut.fromJson(jsonDecode(rawUser) as Map<String, dynamic>)
            : null;
        final refreshToken = await const TokenStore().loadRefreshToken();
        return (user: user, refreshToken: refreshToken);
      } catch (_) {
        return (user: null, refreshToken: null);
      }
    }

    final startupResults = await Future.wait<dynamic>([
      initAudio(),
      preloadSession(),
    ]);
    final audioHandler = startupResults[0] as MelodiaAudioHandler?;
    final preloadedSession =
        startupResults[1] as ({UserOut? user, String? refreshToken});

    runApp(
      ProviderScope(
        overrides: [
          if (audioHandler != null)
            audioHandlerProvider.overrideWithValue(audioHandler),
          preloadedStartupSessionProvider.overrideWithValue(preloadedSession),
        ],
        child: const MelodiaApp(),
      ),
    );
  }, (error, stack) {
    errorLogService.record(error, stack, errorType: 'ZoneError');
  });
}
