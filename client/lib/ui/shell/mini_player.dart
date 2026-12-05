import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../player/player_controller.dart';
import '../../player/player_state.dart';
import '../../player/sleep_timer.dart';
import '../../theme/tokens.dart';
import '../widgets/marquee_text.dart';

class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playerState = ref.watch(playerControllerProvider);
    final currentTrack = playerState.queue.currentTrack;

    if (currentTrack == null) {
      return const SizedBox.shrink();
    }

    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final controller = ref.read(playerControllerProvider.notifier);

    final totalMs = playerState.duration.inMilliseconds.toDouble();
    final posMs = playerState.position.inMilliseconds.toDouble();
    final progress = totalMs > 0 ? (posMs / totalMs).clamp(0.0, 1.0) : 0.0;

    final content = Container(
              constraints: const BoxConstraints(minHeight: 64),
              decoration: BoxDecoration(
                color: tokens.surface.withValues(alpha: kIsWeb ? 0.96 : 0.95),
                border: Border(
                  top: BorderSide(
                    color: tokens.separator,
                    width: 0.5,
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Thin progress line along the top edge
                  LinearProgressIndicator(
                    value: progress,
                    minHeight: 2,
                    backgroundColor: tokens.transparent,
                    valueColor: AlwaysStoppedAnimation<Color>(tokens.accent),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MelodiaTokens.spacingLg,
                      vertical: 8,
                    ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              MelodiaTokens.radiusArtworkSm,
                            ),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: currentTrack.thumbnail != null &&
                                      currentTrack.thumbnail!.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: currentTrack.thumbnail!,
                                      fit: BoxFit.cover,
                                      memCacheWidth: 128,
                                      memCacheHeight: 128,
                                      placeholder: (_, __) => Container(
                                        color: tokens.surface2,
                                      ),
                                      errorWidget: (_, __, ___) => Container(
                                        color: tokens.surface2,
                                        child: Icon(
                                          Icons.music_note_rounded,
                                          color: tokens.textTertiary,
                                          size: 24,
                                        ),
                                      ),
                                    )
                                  : Container(
                                      color: tokens.surface2,
                                      child: Icon(
                                        Icons.music_note_rounded,
                                        color: tokens.textTertiary,
                                        size: 24,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(width: MelodiaTokens.spacingMd),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MarqueeText(
                                  text: currentTrack.title,
                                  style: MelodiaTokens.body.copyWith(
                                    color: tokens.text,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  currentTrack.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: MelodiaTokens.footnote.copyWith(
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Tiny moon icon when sleep timer is active
                          if (ref.watch(sleepTimerProvider).isActive) ...[
                            Icon(
                              Icons.bedtime_rounded,
                              color: tokens.accent,
                              size: 16,
                            ),
                            const SizedBox(width: MelodiaTokens.spacingXs),
                          ],
                          // 36x36 play/pause button (44x44 touch target via IconButton constraints)
                          IconButton(
                            tooltip: playerState.isPlaying ? 'Pause' : 'Play',
                            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              (playerState.status == PlayerStatus.playing ||
                                      playerState.status == PlayerStatus.loading ||
                                      playerState.status == PlayerStatus.buffering)
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: tokens.text,
                              size: 32,
                            ),
                            onPressed: () => controller.togglePlayPause(),
                          ),
                          // 36x36 next button (44x44 touch target)
                          IconButton(
                            tooltip: 'Next track',
                            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              Icons.fast_forward_rounded,
                              color: tokens.text,
                              size: 28,
                            ),
                            onPressed: () => controller.skipNext(),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );

    return Semantics(
      label: 'Mini Player: ${currentTrack.title} by ${currentTrack.artist}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => context.push('/now-playing'),
        onVerticalDragEnd: (details) {
          if (details.primaryVelocity != null && details.primaryVelocity! < -100) {
            context.push('/now-playing');
          }
        },
        child: kIsWeb
            ? content
            : ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                  child: content,
                ),
              ),
      ),
    );
  }
}

