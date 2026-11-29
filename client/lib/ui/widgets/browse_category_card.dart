import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/discovery_providers.dart';
import '../../theme/tokens.dart';

/// Spotify-style mood/genre category card with vibrant background,
/// top-left title, and a tilted bottom-right playlist cover image.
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
    final thumbAsync = (params.isNotEmpty || title.isNotEmpty)
        ? ref.watch(categoryThumbnailProvider((params: params, title: title)))
        : const AsyncValue<String?>.data(null);
    final thumbUrl = thumbAsync.valueOrNull;

    final placeholderBox = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [badgeAccent, badgeDark],
        ),
      ),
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
                // Tilted bottom-right playlist cover image (matches reference pic 2)
                Positioned(
                  right: -6,
                  bottom: -6,
                  child: Transform.rotate(
                    angle: 0.40, // ~23 degrees
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(MelodiaTokens.radiusArtworkSm + 2),
                        boxShadow: tokens.cardShadows,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(MelodiaTokens.radiusArtworkSm + 2),
                        child: thumbUrl != null && thumbUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: thumbUrl,
                                fit: BoxFit.cover,
                                memCacheWidth: 160,
                                memCacheHeight: 160,
                                placeholder: (_, __) => placeholderBox,
                                errorWidget: (_, __, ___) => placeholderBox,
                              )
                            : placeholderBox,
                      ),
                    ),
                  ),
                ),

                // Top-left category title
                Padding(
                  padding: const EdgeInsets.only(
                    left: MelodiaTokens.spacingMd,
                    top: MelodiaTokens.spacingMd,
                    right: 56,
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
