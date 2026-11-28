import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Bound decoded image memory to keep RAM usage predictable on mobile devices
  PaintingBinding.instance.imageCache.maximumSize = 250;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 100 << 20; // 100 MB

  const isE2E = bool.fromEnvironment('E2E', defaultValue: false);
  if (isE2E) {
    SemanticsBinding.instance.ensureSemantics();
  }

  runApp(const ProviderScope(child: MelodiaApp()));
}
