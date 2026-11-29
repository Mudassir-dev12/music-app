import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Spotify-style mood/genre category card with vibrant background,
/// top-left title, and a tilted bottom-right bundled static cover image.
class BrowseCategoryCard extends StatelessWidget {
  const BrowseCategoryCard({
    super.key,
    required this.title,
    required this.params,
    required this.onTap,
  });

  final String title;
  final String params;
  final VoidCallback onTap;

  static const List<String> _fallbackAssets = [
    'assets/browse/pop.png',
    'assets/browse/chill.png',
    'assets/browse/energize.png',
    'assets/browse/dance.png',
    'assets/browse/hip_hop.png',
    'assets/browse/feel_good.png',
    'assets/browse/party.png',
    'assets/browse/romance.png',
    'assets/browse/rock.png',
    'assets/browse/indie.png',
  ];

  String _assetForCategory(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('chill') || lower.contains('lofi') || lower.contains('ambient')) {
      return 'assets/browse/chill.png';
    }
    if (lower.contains('christmas') || lower.contains('holiday')) {
      return 'assets/browse/christmas.png';
    }
    if (lower.contains('commute') || lower.contains('drive') || lower.contains('road')) {
      return 'assets/browse/commute.png';
    }
    if (lower.contains('energiz') || lower.contains('energy')) {
      return 'assets/browse/energize.png';
    }
    if (lower.contains('feel good') || lower.contains('happy') || lower.contains('good')) {
      return 'assets/browse/feel_good.png';
    }
    if (lower.contains('focus') || lower.contains('study')) {
      return 'assets/browse/focus.png';
    }
    if (lower.contains('gaming') || lower.contains('game')) {
      return 'assets/browse/gaming.png';
    }
    if (lower.contains('hanukkah')) {
      return 'assets/browse/hanukkah.png';
    }
    if (lower.contains('party') || lower.contains('club')) {
      return 'assets/browse/party.png';
    }
    if (lower.contains('romance') || lower.contains('love')) {
      return 'assets/browse/romance.png';
    }
    if (lower.contains('sad') || lower.contains('melancholy') || lower.contains('heartbreak')) {
      return 'assets/browse/sad.png';
    }
    if (lower.contains('sleep') || lower.contains('bed') || lower.contains('night')) {
      return 'assets/browse/sleep.png';
    }
    if (lower.contains('workout') || lower.contains('fitness') || lower.contains('gym')) {
      return 'assets/browse/workout.png';
    }
    if (lower.contains('african') || lower.contains('afro')) {
      return 'assets/browse/african.png';
    }
    if (lower.contains('arabic') || lower.contains('middle east')) {
      return 'assets/browse/arabic.png';
    }
    if (lower.contains('blues')) {
      return 'assets/browse/blues.png';
    }
    if (lower.contains('bollywood') || lower.contains('indian') || lower.contains('hindi')) {
      return 'assets/browse/bollywood.png';
    }
    if (lower.contains('brazil') || lower.contains('samba') || lower.contains('sertanejo')) {
      return 'assets/browse/brazilian.png';
    }
    if (lower.contains('christian') || lower.contains('gospel')) {
      return 'assets/browse/christian.png';
    }
    if (lower.contains('classical') || lower.contains('opera')) {
      return 'assets/browse/classical.png';
    }
    if (lower.contains('country') || lower.contains('americana')) {
      return 'assets/browse/country.png';
    }
    if (lower.contains('dance') || lower.contains('electronic') || lower.contains('edm')) {
      return 'assets/browse/dance.png';
    }
    if (lower.contains('decade') || lower.contains('80s') || lower.contains('90s') || lower.contains('70s')) {
      return 'assets/browse/decades.png';
    }
    if (lower.contains('desi')) {
      return 'assets/browse/desi.png';
    }
    if (lower.contains('folk') || lower.contains('acoustic')) {
      return 'assets/browse/folk.png';
    }
    if (lower.contains('hip') || lower.contains('rap')) {
      return 'assets/browse/hip_hop.png';
    }
    if (lower.contains('indie') || lower.contains('alt')) {
      return 'assets/browse/indie.png';
    }
    if (lower.contains('jazz')) {
      return 'assets/browse/jazz.png';
    }
    if (lower.contains('j-pop') || lower.contains('jpop') || lower.contains('japanese')) {
      return 'assets/browse/jpop.png';
    }
    if (lower.contains('k-pop') || lower.contains('kpop') || lower.contains('korean')) {
      return 'assets/browse/kpop.png';
    }
    if (lower.contains('latin') || lower.contains('reggaeton') || lower.contains('salsa')) {
      return 'assets/browse/latin.png';
    }
    if (lower.contains('metal') || lower.contains('punk')) {
      return 'assets/browse/metal.png';
    }
    if (lower.contains('punjabi')) {
      return 'assets/browse/punjabi.png';
    }
    if (lower.contains('r&b') || lower.contains('rnb')) {
      return 'assets/browse/rnb.png';
    }
    if (lower.contains('reggae') || lower.contains('caribbean')) {
      return 'assets/browse/reggae.png';
    }
    if (lower.contains('rock')) {
      return 'assets/browse/rock.png';
    }
    if (lower.contains('soul') || lower.contains('funk')) {
      return 'assets/browse/soul.png';
    }
    if (lower.contains('soundtrack') || lower.contains('film') || lower.contains('musical')) {
      return 'assets/browse/soundtracks.png';
    }
    if (lower.contains('chart') || lower.contains('top')) {
      return 'assets/browse/charts.png';
    }
    if (lower.contains('pop')) {
      return 'assets/browse/pop.png';
    }
    final hash = name.codeUnits.fold<int>(0, (acc, c) => (acc * 31 + c) & 0x7fffffff);
    return _fallbackAssets[hash % _fallbackAssets.length];
  }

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
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final bgColor = _cardColor(title);
    final assetPath = _assetForCategory(title);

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
                // Tilted bottom-right bundled static cover image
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
                        child: Image.asset(
                          assetPath,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.high,
                          isAntiAlias: true,
                          cacheWidth: 320,
                          cacheHeight: 320,
                        ),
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
