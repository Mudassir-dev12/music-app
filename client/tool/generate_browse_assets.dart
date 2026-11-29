// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'dart:math';
import 'package:image/image.dart' as img;

class _CoverSpec {
  const _CoverSpec(this.name, this.c1, this.c2, this.accent, this.motif);
  final String name;
  final int c1;
  final int c2;
  final int accent;
  final int motif; // 0=vinyl, 1=bars, 2=waves, 3=sunburst, 4=diamonds, 5=stripes
}

const _specs = <_CoverSpec>[
  _CoverSpec('chill', 0xFF0F766E, 0xFF2DD4BF, 0xFFCCFBF1, 2),
  _CoverSpec('christmas', 0xFF991B1B, 0xFFDC2626, 0xFFFDE047, 3),
  _CoverSpec('commute', 0xFF312E81, 0xFF4F46E5, 0xFFFBBF24, 5),
  _CoverSpec('energize', 0xFF9D174D, 0xFFEC4899, 0xFFFDE047, 4),
  _CoverSpec('feel_good', 0xFF047857, 0xFF34D399, 0xFFFEF08A, 3),
  _CoverSpec('focus', 0xFF1E3A8A, 0xFF3B82F6, 0xFFBAE6FD, 4),
  _CoverSpec('gaming', 0xFF0E7490, 0xFF8B5CF6, 0xFF67E8F9, 4),
  _CoverSpec('hanukkah', 0xFF1D4ED8, 0xFF60A5FA, 0xFFEFF6FF, 3),
  _CoverSpec('party', 0xFF6D28D9, 0xFFD946EF, 0xFFFDE047, 3),
  _CoverSpec('romance', 0xFFBE123C, 0xFFFB7185, 0xFFFFE4E6, 0),
  _CoverSpec('sad', 0xFF334155, 0xFF64748B, 0xFFCBD5E1, 2),
  _CoverSpec('sleep', 0xFF1E1B4B, 0xFF4338CA, 0xFFE0E7FF, 0),
  _CoverSpec('workout', 0xFF3F6212, 0xFF84CC16, 0xFFECFCCB, 1),
  _CoverSpec('african', 0xFFB45309, 0xFFF59E0B, 0xFFFEF3C7, 3),
  _CoverSpec('arabic', 0xFF0F766E, 0xFF0EA5E9, 0xFFFDE68A, 4),
  _CoverSpec('blues', 0xFF1E3A8A, 0xFF92400E, 0xFFFCD34D, 0),
  _CoverSpec('bollywood', 0xFFEA580C, 0xFFDB2777, 0xFFFEF08A, 3),
  _CoverSpec('brazilian', 0xFF15803D, 0xFFEAB308, 0xFFDCFCE7, 2),
  _CoverSpec('christian', 0xFF166534, 0xFF22C55E, 0xFFFEF9C3, 3),
  _CoverSpec('classical', 0xFF1E293B, 0xFF475569, 0xFFFDE68A, 2),
  _CoverSpec('country', 0xFF7C2D12, 0xFFD97706, 0xFFFFEDD5, 5),
  _CoverSpec('dance', 0xFF7E22CE, 0xFF06B6D4, 0xFFE0F2FE, 1),
  _CoverSpec('decades', 0xFF0F766E, 0xFFF43F5E, 0xFFFFE4E6, 0),
  _CoverSpec('desi', 0xFFC2410C, 0xFFF97316, 0xFFFEF08A, 3),
  _CoverSpec('folk', 0xFF365314, 0xFFCA8A04, 0xFFFEF9C3, 2),
  _CoverSpec('hip_hop', 0xFF1F2937, 0xFFEF4444, 0xFFFCA5A5, 5),
  _CoverSpec('indie', 0xFF9A3412, 0xFF0D9488, 0xFFCCFBF1, 4),
  _CoverSpec('jazz', 0xFF451A03, 0xFFD97706, 0xFFFEF3C7, 0),
  _CoverSpec('jpop', 0xFFDB2777, 0xFF38BDF8, 0xFFFCE7F3, 3),
  _CoverSpec('kpop', 0xFF7C3AED, 0xFFF472B6, 0xFFFDF2F8, 4),
  _CoverSpec('latin', 0xFFE11D48, 0xFFF59E0B, 0xFFFEF3C7, 2),
  _CoverSpec('metal', 0xFF18181B, 0xFF991B1B, 0xFFFCA5A5, 5),
  _CoverSpec('pop', 0xFF0284C7, 0xFFEC4899, 0xFFE0F2FE, 0),
  _CoverSpec('punjabi', 0xFFD97706, 0xFFDC2626, 0xFFFEF08A, 1),
  _CoverSpec('rnb', 0xFF581C87, 0xFFBE185D, 0xFFFCE7F3, 2),
  _CoverSpec('reggae', 0xFF15803D, 0xFFEAB308, 0xFFEF4444, 5),
  _CoverSpec('rock', 0xFF7F1D1D, 0xFF27272A, 0xFFFECACA, 5),
  _CoverSpec('soul', 0xFF9A3412, 0xFFEA580C, 0xFFFFEDD5, 0),
  _CoverSpec('soundtracks', 0xFF134E4A, 0xFF0F172A, 0xFFFDE047, 1),
  _CoverSpec('charts', 0xFF5B21B6, 0xFFA855F7, 0xFFF3E8FF, 1),
  _CoverSpec('default_cover', 0xFFFA233B, 0xFF7C3AED, 0xFFFFFFFF, 1),
];

void main() {
  const size = 256;
  final outDir = Directory('assets/browse');
  if (!outDir.existsSync()) {
    outDir.createSync(recursive: true);
  }

  for (final spec in _specs) {
    final image = img.Image(width: size, height: size, numChannels: 4);
    final r1 = (spec.c1 >> 16) & 0xFF;
    final g1 = (spec.c1 >> 8) & 0xFF;
    final b1 = spec.c1 & 0xFF;
    final r2 = (spec.c2 >> 16) & 0xFF;
    final g2 = (spec.c2 >> 8) & 0xFF;
    final b2 = spec.c2 & 0xFF;
    final ra = (spec.accent >> 16) & 0xFF;
    final ga = (spec.accent >> 8) & 0xFF;
    final ba = spec.accent & 0xFF;

    for (int y = 0; y < size; y++) {
      for (int x = 0; x < size; x++) {
        final t = ((x + y) / (2.0 * (size - 1))).clamp(0.0, 1.0);
        int r = (r1 * (1 - t) + r2 * t).round();
        int g = (g1 * (1 - t) + g2 * t).round();
        int b = (b1 * (1 - t) + b2 * t).round();

        final dx = x - size * 0.5;
        final dy = y - size * 0.5;
        final dist = sqrt(dx * dx + dy * dy);
        double overlay = 0.0;

        switch (spec.motif) {
          case 0: // Vinyl / concentric rings
            if (dist < 92 && dist > 82) overlay = 0.75;
            if (dist < 68 && dist > 62) overlay = 0.45;
            if (dist < 46 && dist > 42) overlay = 0.35;
            if (dist < 22) overlay = 0.85;
            break;
          case 1: // Equalizer bars
            final bx = (x - 44) ~/ 36;
            final inBar = (x - 44) % 36;
            if (bx >= 0 && bx < 5 && inBar >= 0 && inBar < 22 && x >= 44) {
              const heights = [0.35, 0.65, 0.82, 0.55, 0.42];
              final halfH = size * heights[bx] * 0.5;
              if (dy.abs() < halfH) overlay = 0.78;
            }
            break;
          case 2: // Sine waves
            final wave1 = sin(x * 0.045) * 28 + size * 0.42;
            final wave2 = sin(x * 0.045 + 1.4) * 28 + size * 0.62;
            if ((y - wave1).abs() < 6 || (y - wave2).abs() < 5) {
              overlay = 0.72;
            }
            break;
          case 3: // Sunburst rays + core
            final angle = atan2(dy, dx);
            if (dist < 42) {
              overlay = 0.85;
            } else if (((angle * 6 / pi).floor() % 2 == 0) && dist < 115) {
              overlay = 0.32;
            }
            break;
          case 4: // Nested diamonds
            final manhattan = dx.abs() + dy.abs();
            if ((manhattan - 95).abs() < 7 || (manhattan - 55).abs() < 6) {
              overlay = 0.75;
            } else if (manhattan < 22) {
              overlay = 0.85;
            }
            break;
          case 5: // Bold diagonal stripes
            final band = ((x - y + size) ~/ 36) % 2;
            if (band == 0 && dist < 110) overlay = 0.42;
            break;
        }

        if (overlay > 0) {
          r = (r * (1 - overlay) + ra * overlay).round();
          g = (g * (1 - overlay) + ga * overlay).round();
          b = (b * (1 - overlay) + ba * overlay).round();
        }
        image.setPixelRgba(x, y, r.clamp(0, 255), g.clamp(0, 255), b.clamp(0, 255), 255);
      }
    }

    File('${outDir.path}/${spec.name}.png').writeAsBytesSync(img.encodePng(image));
  }
  stdout.writeln('Generated ${_specs.length} Browse category PNGs in ${outDir.path}');
}
