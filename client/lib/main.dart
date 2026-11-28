import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'core/diagnostics/error_log.dart';

void main() {
  runZonedGuarded(() {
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

    runApp(const ProviderScope(child: MelodiaApp()));
  }, (error, stack) {
    errorLogService.record(error, stack, errorType: 'ZoneError');
  });
}
