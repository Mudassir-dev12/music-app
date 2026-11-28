// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'dart:math';
import 'package:image/image.dart' as img;

/// Generates original placeholder brand icons (1024x1024) for Melodia:
/// - client/assets/brand/icon.png (full icon with gradient background)
/// - client/assets/brand/icon_foreground.png (adaptive foreground on transparent)
/// - client/assets/brand/icon_monochrome.png (themed monochrome silhouette)
void main() {
  const size = 1024;
  final full = img.Image(width: size, height: size, numChannels: 4);
  final fg = img.Image(width: size, height: size, numChannels: 4);
  final mono = img.Image(width: size, height: size, numChannels: 4);

  // Gradient background (#FA233B -> #D4143D) for full icon
  for (int y = 0; y < size; y++) {
    final t = y / (size - 1);
    final r = (250 * (1 - t) + 195 * t).round();
    final g = (35 * (1 - t) + 18 * t).round();
    final b = (59 * (1 - t) + 60 * t).round();
    for (int x = 0; x < size; x++) {
      full.setPixelRgba(x, y, r, g, b, 255);
      fg.setPixelRgba(x, y, 0, 0, 0, 0);
      mono.setPixelRgba(x, y, 0, 0, 0, 0);
    }
  }

  // Draw an original minimalist sound-wave / music-bar emblem (5 rounded vertical bars)
  const barWidths = 76;
  const barGap = 44;
  final heights = [220, 380, 500, 340, 200];
  final totalWidth = heights.length * barWidths + (heights.length - 1) * barGap;
  final startX = (size - totalWidth) ~/ 2;
  const centerY = size ~/ 2;
  const radius = barWidths / 2;

  for (int i = 0; i < heights.length; i++) {
    final bx = startX + i * (barWidths + barGap);
    final h = heights[i];
    final topY = centerY - h ~/ 2;
    final bottomY = centerY + h ~/ 2;

    for (int y = topY; y <= bottomY; y++) {
      for (int x = bx; x < bx + barWidths; x++) {
        bool inside = true;
        if (y < topY + radius) {
          final dx = x - (bx + radius);
          final dy = y - (topY + radius);
          inside = sqrt(dx * dx + dy * dy) <= radius;
        } else if (y > bottomY - radius) {
          final dx = x - (bx + radius);
          final dy = y - (bottomY - radius);
          inside = sqrt(dx * dx + dy * dy) <= radius;
        }
        if (inside) {
          full.setPixelRgba(x, y, 255, 255, 255, 255);
          fg.setPixelRgba(x, y, 255, 255, 255, 255);
          mono.setPixelRgba(x, y, 255, 255, 255, 255);
        }
      }
    }
  }

  Directory('assets/brand').createSync(recursive: true);
  File('assets/brand/icon.png').writeAsBytesSync(img.encodePng(full));
  File('assets/brand/icon_foreground.png').writeAsBytesSync(img.encodePng(fg));
  File('assets/brand/icon_monochrome.png').writeAsBytesSync(img.encodePng(mono));
  stdout.writeln('Generated 1024x1024 placeholder brand icons in assets/brand/');
}
