import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/discovery_providers.dart';
import '../../theme/tokens.dart';

/// Spotify/Apple-style mood/genre category card with vibrant background,
/// top-left title, and a tilted bottom-right artwork thumbnail (with vector fallback).
class BrowseCategoryCard extends ConsumerWidget {
  const BrowseCategoryCard({
    super.key,
    required this.title,
    required this.params,
    required this.onTap,
  });

  final String title;
  final String params;
  final VoidCallback onTap;

  Color _cardColor(String name) {
    final lower = name.toLowerCase();
    // Deterministic vibrant hues matching curated music category aesthetics
    final double hue;
    double sat = 0.72;
    double val = 0.76;

    if (lower.contains('pop')) {
      hue = 205;
      sat = 0.58;
      val = 0.68;
    } else if (lower.contains('hip') || lower.contains('rap')) {
      hue = 208;
      sat = 0.52;
      val = 0.64;
    } else if (lower.contains('desi') || lower.contains('bollywood') || lower.contains('hindi') || lower.contains('punjabi')) {
      hue = 14;
      sat = 0.88;
      val = 0.88;
    } else if (lower.contains('rock') || lower.contains('metal')) {
      hue = 352;
      sat = 0.78;
      val = 0.72;
    } else if (lower.contains('chill') || lower.contains('lofi') || lower.contains('ambient')) {
      hue = 175;
      sat = 0.68;
      val = 0.52;
    } else if (lower.contains('chart') || lower.contains('top')) {
      hue = 272;
      sat = 0.44;
      val = 0.66;
    } else if (lower.contains('workout') || lower.contains('fitness') || lower.contains('energy')) {
      hue = 82;
      sat = 0.78;
      val = 0.54;
    } else if (lower.contains('party') || lower.contains('dance') || lower.contains('electronic') || lower.contains('edm')) {
      hue = 276;
      sat = 0.82;
      val = 0.86;
    } else if (lower.contains('romance') || lower.contains('love')) {
      hue = 334;
      sat = 0.82;
      val = 0.88;
    } else if (lower.contains('sleep') || lower.contains('night')) {
      hue = 228;
      sat = 0.62;
      val = 0.46;
    } else if (lower.contains('jazz') || lower.contains('blues') || lower.contains('soul')) {
      hue = 28;
      sat = 0.68;
      val = 0.56;
    } else if (lower.contains('classical') || lower.contains('focus') || lower.contains('study')) {
      hue = 198;
      sat = 0.56;
      val = 0.58;
    } else {
      final hash = name.codeUnits.fold<int>(0, (acc, c) => (acc * 31 + c) & 0x7fffffff);
      hue = (hash % 360).toDouble();
      sat = 0.68;
      val = 0.68;
    }

    return HSVColor.fromAHSV(1.0, hue, sat, val).toColor();
  }

  IconData _categoryIcon(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('chart') || lower.contains('top') || lower.contains('trending')) {
      return Icons.trending_up_rounded;
    }
    if (lower.contains('hip') || lower.contains('rap') || lower.contains('mic')) {
      return Icons.mic_rounded;
    }
    if (lower.contains('live') || lower.contains('concert') || lower.contains('event')) {
      return Icons.stadium_rounded;
    }
    if (lower.contains('chill') || lower.contains('sleep') || lower.contains('night')) {
      return Icons.nightlight_round;
    }
    if (lower.contains('workout') || lower.contains('energy') || lower.contains('gym')) {
      return Icons.bolt_rounded;
    }
    if (lower.contains('romance') || lower.contains('love')) {
      return Icons.favorite_rounded;
    }
    if (lower.contains('party') || lower.contains('dance') || lower.contains('edm')) {
      return Icons.celebration_rounded;
    }
    if (lower.contains('focus') || lower.contains('study') || lower.contains('classical')) {
      return Icons.piano_rounded;
    }
    if (lower.contains('rock') || lower.contains('metal') || lower.contains('indie')) {
      return Icons.graphic_eq_rounded;
    }
    if (lower.contains('podcast') || lower.contains('audio') || lower.contains('comedy')) {
      return Icons.podcasts_rounded;
    }
    if (lower.contains('new') || lower.contains('release') || lower.contains('fresh')) {
      return Icons.auto_awesome_rounded;
    }
    if (lower.contains('desi') || lower.contains('bollywood') || lower.contains('hindi')) {
      return Icons.music_note_rounded;
    }
    return Icons.headphones_rounded;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final bgColor = _cardColor(title);
    final badgeAccent = HSVColor.fromColor(bgColor)
        .withSaturation(0.45)
        .withValue(0.95)
        .toColor();
    final badgeDark = HSVColor.fromColor(bgColor)
        .withValue(0.28)
        .toColor();
    final thumbUrl = params.isNotEmpty
        ? ref.watch(categoryThumbnailProvider(params)).valueOrNull
        : null;

    final fallbackBadge = Stack(
      alignment: Alignment.center,
      children: [
        CustomPaint(
          size: const Size(62, 62),
          painter: _VinylVectorPainter(
            ringColor: onPrimary.withValues(alpha: 0.22),
          ),
        ),
        Icon(
          _categoryIcon(title),
          size: 28,
          color: onPrimary,
        ),
      ],
    );

    return Semantics(
      button: true,
      label: '$title category',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
            boxShadow: tokens.cardShadows,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
            child: Stack(
              children: [
                // Subtle decorative wave/ring SVG-style vector background
                Positioned.fill(
                  child: CustomPaint(
                    painter: _CategoryBackdropPainter(
                      highlightColor: onPrimary.withValues(alpha: 0.12),
                    ),
                  ),
                ),

                // Tilted bottom-right mini artwork badge (matches reference pics 2 & 3)
                Positioned(
                  right: -8,
                  bottom: -6,
                  child: Transform.rotate(
                    angle: 0.36, // ~21 degrees
                    child: Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [badgeAccent, badgeDark],
                        ),
                        borderRadius: BorderRadius.circular(MelodiaTokens.radiusArtworkSm + 2),
                        border: Border.all(
                          color: onPrimary.withValues(alpha: 0.25),
                          width: 1,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(MelodiaTokens.radiusArtworkSm + 2),
                        child: thumbUrl != null && thumbUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: thumbUrl,
                                fit: BoxFit.cover,
                                memCacheWidth: 128,
                                memCacheHeight: 128,
                                placeholder: (_, __) => fallbackBadge,
                                errorWidget: (_, __, ___) => fallbackBadge,
                              )
                            : fallbackBadge,
                      ),
                    ),
                  ),
                ),

                // Top-left category title
                Padding(
                  padding: const EdgeInsets.only(
                    left: MelodiaTokens.spacingMd,
                    top: MelodiaTokens.spacingMd,
                    right: 52,
                    bottom: MelodiaTokens.spacingMd,
                  ),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Text(
                      title,
                      style: MelodiaTokens.headline.copyWith(
                        color: onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryBackdropPainter extends CustomPainter {
  const _CategoryBackdropPainter({required this.highlightColor});

  final Color highlightColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = highlightColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    canvas.drawCircle(
      Offset(size.width * 0.92, size.height * 0.95),
      size.height * 0.65,
      paint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.92, size.height * 0.95),
      size.height * 0.92,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _CategoryBackdropPainter oldDelegate) =>
      oldDelegate.highlightColor != highlightColor;
}

class _VinylVectorPainter extends CustomPainter {
  const _VinylVectorPainter({required this.ringColor});

  final Color ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final paint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    canvas.drawCircle(center, size.width * 0.36, paint);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: size.width * 0.44),
      -math.pi / 4,
      math.pi / 2,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _VinylVectorPainter oldDelegate) =>
      oldDelegate.ringColor != ringColor;
}
