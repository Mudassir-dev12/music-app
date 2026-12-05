import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/discovery_models.dart';
import '../../api/preferences_api.dart';
import '../../player/player_controller.dart';
import '../../theme/tokens.dart';
import 'app_network_image.dart';

class MediaItemCard extends ConsumerWidget {
  const MediaItemCard({
    super.key,
    required this.item,
    this.onTap,
    this.width = 160,
  });

  final MediaItem item;
  final VoidCallback? onTap;
  final double width;

  void _defaultTap(BuildContext context, WidgetRef ref) {
    switch (item.type) {
      case MediaItemType.song:
        ref.read(playerControllerProvider.notifier).playTrack(item.toTrack());
        ref.read(preferencesApiProvider).logInteraction(
              videoId: item.id,
              source: 'home_feed',
              type: 'played',
            );
        break;
      case MediaItemType.album:
        final id = item.browseId ?? item.id;
        if (id.isNotEmpty) context.push('/album/$id');
        break;
      case MediaItemType.artist:
        final id = item.browseId ?? item.id;
        if (id.startsWith('search:')) {
          context.go('/search');
        } else if (id.isNotEmpty) {
          context.push('/artist/$id');
        }
        break;
      case MediaItemType.playlist:
        final id = item.playlistId ?? item.id;
        if (id.isNotEmpty) context.push('/ytplaylist/$id');
        break;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final isArtist = item.type == MediaItemType.artist;
    final cardWidth = isArtist ? (width > 110 ? 100.0 : width) : width;
    final imageSize = isArtist ? 88.0 : cardWidth;

    final imageWidget = Container(
      width: imageSize,
      height: imageSize,
      decoration: BoxDecoration(
        color: tokens.surface2,
        shape: isArtist ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isArtist
            ? null
            : BorderRadius.circular(MelodiaTokens.radiusCard),
        boxShadow: tokens.cardShadows,
      ),
      child: ClipRRect(
        borderRadius: isArtist
            ? BorderRadius.circular(imageSize / 2)
            : BorderRadius.circular(MelodiaTokens.radiusCard),
        child: item.thumbnail != null && item.thumbnail!.isNotEmpty
            ? AppNetworkImage(
                imageUrl: item.thumbnail!,
                cacheWidth: (imageSize * 2).round(),
                cacheHeight: (imageSize * 2).round(),
                fit: BoxFit.cover,
                placeholder: (_) => _FallbackThumb(
                  isArtist: isArtist,
                  title: item.title,
                  tokens: tokens,
                ),
                errorWidget: (_) => _FallbackThumb(
                  isArtist: isArtist,
                  title: item.title,
                  tokens: tokens,
                ),
              )
            : _FallbackThumb(
                isArtist: isArtist,
                title: item.title,
                tokens: tokens,
              ),
      ),
    );

    return Semantics(
      button: true,
      label: '${item.title}, ${item.subtitle ?? ""}',
      child: GestureDetector(
        onTap: onTap ?? () => _defaultTap(context, ref),
        child: SizedBox(
          width: cardWidth,
          child: Column(
            crossAxisAlignment: isArtist
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              imageWidget,
              const SizedBox(height: MelodiaTokens.spacingSm),
              Text(
                item.title,
                style: MelodiaTokens.subhead.copyWith(
                  color: tokens.text,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: isArtist ? TextAlign.center : TextAlign.start,
              ),
              if (item.subtitle != null && item.subtitle!.isNotEmpty) ...[
                const SizedBox(height: MelodiaTokens.spacingXs),
                Text(
                  item.subtitle!,
                  style: MelodiaTokens.footnote.copyWith(
                    color: tokens.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: isArtist ? TextAlign.center : TextAlign.start,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FallbackThumb extends StatelessWidget {
  const _FallbackThumb({
    required this.isArtist,
    required this.title,
    required this.tokens,
  });

  final bool isArtist;
  final String title;
  final MelodiaTokens tokens;

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    if (name.trim().isEmpty) return '?';
    return name.trim().substring(0, name.trim().length >= 2 ? 2 : 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    if (!isArtist) {
      return Icon(
        Icons.music_note_rounded,
        size: 48,
        color: tokens.textTertiary,
      );
    }
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            tokens.surface2,
            tokens.accent.withValues(alpha: 0.24),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        _initials(title),
        style: MelodiaTokens.title3.copyWith(
          color: tokens.text,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
