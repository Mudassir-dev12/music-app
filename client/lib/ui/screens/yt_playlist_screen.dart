import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/errors.dart';
import '../../api/models.dart';
import '../../data/discovery_providers.dart';
import '../../player/player_controller.dart';
import '../../theme/tokens.dart';
import '../widgets/busy_banner.dart';
import '../widgets/collection_download_button.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_state.dart';
import '../widgets/track_row.dart';

class YtPlaylistScreen extends ConsumerStatefulWidget {
  const YtPlaylistScreen({super.key, required this.playlistId});

  final String playlistId;

  @override
  ConsumerState<YtPlaylistScreen> createState() => _YtPlaylistScreenState();
}

class _YtPlaylistScreenState extends ConsumerState<YtPlaylistScreen> {
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  String get _sourceKey => 'ytplaylist:${widget.playlistId}';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchQuery = '';
        _searchController.clear();
      }
    });
  }

  String _formatTotalDuration(int totalSeconds) {
    if (totalSeconds <= 0) return '';
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    if (hours > 0) {
      return '$hours hr $minutes min';
    } else {
      return '$minutes min';
    }
  }

  bool _isPlaylistActive() {
    return ref.read(playerControllerProvider).queue.sourceKey == _sourceKey;
  }

  void _onPlayPausePressed(List<Track> tracks) {
    if (tracks.isEmpty) return;
    final controller = ref.read(playerControllerProvider.notifier);
    final playerState = ref.read(playerControllerProvider);

    if (_isPlaylistActive()) {
      if (playerState.isPlaying) {
        controller.pause();
      } else {
        controller.resume();
      }
      return;
    }

    final startIdx = playerState.queue.shuffle ? Random().nextInt(tracks.length) : 0;
    controller.playList(tracks, startIdx, sourceKey: _sourceKey);
  }

  void _onShufflePressed(List<Track> tracks) {
    if (tracks.isEmpty) return;
    final controller = ref.read(playerControllerProvider.notifier);

    if (_isPlaylistActive()) {
      controller.toggleShuffle();
      return;
    }

    controller.setShuffle(true);
    final startIdx = Random().nextInt(tracks.length);
    controller.playList(tracks, startIdx, sourceKey: _sourceKey);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final playlistAsync = ref.watch(ytPlaylistDetailProvider(widget.playlistId));

    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        backgroundColor: tokens.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: tokens.accent),
          onPressed: () => context.pop(),
        ),
        actions: [
          if (playlistAsync.valueOrNull != null)
            IconButton(
              tooltip: _isSearching ? 'Close search' : 'Search playlist',
              icon: Icon(
                _isSearching ? Icons.close_rounded : Icons.search_rounded,
                color: tokens.accent,
              ),
              onPressed: _toggleSearch,
            ),
        ],
      ),
      body: playlistAsync.when(
        data: (pl) {
          final durStr = _formatTotalDuration(pl.durationSeconds);
          final meta = [
            if (pl.author != null && pl.author!.isNotEmpty) pl.author!,
            '${pl.trackCount} ${pl.trackCount == 1 ? "song" : "songs"}',
            if (durStr.isNotEmpty) durStr,
          ].join(' • ');

          final filteredTracks = _searchQuery.isEmpty
              ? pl.tracks
              : pl.tracks.where((t) {
                  final q = _searchQuery.toLowerCase();
                  return t.title.toLowerCase().contains(q) ||
                      t.artist.toLowerCase().contains(q);
                }).toList();

          return CustomScrollView(
            slivers: [
              if (_isSearching)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(
                      left: MelodiaTokens.spacingLg,
                      right: MelodiaTokens.spacingLg,
                      top: MelodiaTokens.spacingXs,
                      bottom: MelodiaTokens.spacingMd,
                    ),
                    child: TextField(
                      controller: _searchController,
                      autofocus: true,
                      textAlignVertical: TextAlignVertical.center,
                      style: MelodiaTokens.body.copyWith(color: tokens.text),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Find in playlist',
                        hintStyle:
                            MelodiaTokens.body.copyWith(color: tokens.textTertiary),
                        prefixIcon:
                            Icon(Icons.search_rounded, color: tokens.textSecondary, size: 20),
                        prefixIconConstraints:
                            const BoxConstraints(minWidth: 40, minHeight: 40),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: Icon(Icons.clear_rounded,
                                    color: tokens.textSecondary, size: 20),
                                onPressed: () {
                                  setState(() {
                                    _searchQuery = '';
                                    _searchController.clear();
                                  });
                                },
                              )
                            : null,
                        suffixIconConstraints:
                            const BoxConstraints(minWidth: 40, minHeight: 40),
                        filled: true,
                        fillColor: tokens.surface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: MelodiaTokens.spacingMd,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(MelodiaTokens.radiusCard),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (val) => setState(() => _searchQuery = val.trim()),
                    ),
                  ),
                ),
              // 1. Header
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: MelodiaTokens.spacingLg),
                  child: Column(
                    children: [
                      Container(
                        width: 200,
                        height: 200,
                        decoration: BoxDecoration(
                          color: tokens.surface2,
                          borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
                          boxShadow: tokens.cardShadows,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
                          child: pl.thumbnail != null && pl.thumbnail!.isNotEmpty
                              ? CachedNetworkImage(
                                  imageUrl: pl.thumbnail!,
                                  fit: BoxFit.cover,
                                  errorWidget: (_, __, ___) => Icon(
                                    Icons.queue_music_rounded,
                                    size: 64,
                                    color: tokens.textTertiary,
                                  ),
                                )
                              : Icon(
                                  Icons.queue_music_rounded,
                                  size: 64,
                                  color: tokens.textTertiary,
                                ),
                        ),
                      ),
                      const SizedBox(height: MelodiaTokens.spacingLg),
                      Text(
                        pl.title,
                        textAlign: TextAlign.center,
                        style: MelodiaTokens.title2.copyWith(
                          color: tokens.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: MelodiaTokens.spacingSm),
                      Text(
                        meta,
                        textAlign: TextAlign.center,
                        style: MelodiaTokens.footnote.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                      const SizedBox(height: MelodiaTokens.spacingLg),

                      // Action row: Download icon (whole playlist) + Share on left, Shuffle + Play circle on right
                      if (pl.tracks.isNotEmpty)
                        Row(
                          children: [
                            CollectionDownloadButton(
                              collectionKey: 'ytplaylist:${pl.id}',
                              title: pl.title,
                              tracks: pl.tracks,
                              compact: true,
                            ),
                            IconButton(
                              tooltip: 'Share playlist',
                              icon: Icon(
                                Icons.share_outlined,
                                size: 24,
                                color: tokens.textSecondary,
                              ),
                              onPressed: () async {
                                final lines = <String>[
                                  pl.title,
                                  '${pl.tracks.length} ${pl.tracks.length == 1 ? 'song' : 'songs'}',
                                  '',
                                  ...pl.tracks.take(20).toList().asMap().entries.map(
                                        (e) => '${e.key + 1}. ${e.value.title} — ${e.value.artist}',
                                      ),
                                  if (pl.tracks.length > 20) '...and ${pl.tracks.length - 20} more',
                                ];
                                await Clipboard.setData(ClipboardData(text: lines.join('\n')));
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Playlist "${pl.title}" copied to clipboard',
                                        style: MelodiaTokens.footnote.copyWith(color: tokens.text),
                                      ),
                                      backgroundColor: tokens.surface2,
                                      duration: const Duration(seconds: 2),
                                    ),
                                  );
                                }
                              },
                            ),
                            const Spacer(),
                            Builder(
                              builder: (context) {
                                final playerState = ref.watch(playerControllerProvider);
                                final isShuffle = playerState.queue.shuffle;
                                final isThisPlaylistPlaying =
                                    playerState.queue.sourceKey == _sourceKey &&
                                        playerState.isPlaying;
                                return Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: isShuffle ? 'Shuffle on' : 'Shuffle off',
                                      icon: Icon(
                                        Icons.shuffle_rounded,
                                        size: 24,
                                        color: isShuffle ? tokens.accent : tokens.textSecondary,
                                      ),
                                      onPressed: () => _onShufflePressed(pl.tracks),
                                    ),
                                    const SizedBox(width: MelodiaTokens.spacingSm),
                                    Material(
                                      color: tokens.accent,
                                      shape: const CircleBorder(),
                                      child: InkWell(
                                        customBorder: const CircleBorder(),
                                        onTap: () => _onPlayPausePressed(pl.tracks),
                                        child: SizedBox(
                                          width: 48,
                                          height: 48,
                                          child: Icon(
                                            isThisPlaylistPlaying
                                                ? Icons.pause_rounded
                                                : Icons.play_arrow_rounded,
                                            size: 30,
                                            color: Theme.of(context).colorScheme.onPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      const SizedBox(height: MelodiaTokens.spacingXl),
                    ],
                  ),
                ),
              ),

              // 2. Tracks List
              if (filteredTracks.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.music_off_rounded,
                    title: _searchQuery.isNotEmpty ? 'No Matching Songs' : 'No Tracks',
                    subtitle: _searchQuery.isNotEmpty
                        ? 'No songs matching "$_searchQuery" in this playlist.'
                        : 'This playlist currently has no playable tracks.',
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final track = filteredTracks[index];
                      return TrackRow(
                        track: track,
                        onTap: () {
                          final realIdx =
                              pl.tracks.indexWhere((t) => t.videoId == track.videoId);
                          ref.read(playerControllerProvider.notifier).playQueue(
                                pl.tracks,
                                initialIndex: realIdx >= 0 ? realIdx : 0,
                                sourceKey: _sourceKey,
                              );
                        },
                      );
                    },
                    childCount: filteredTracks.length,
                  ),
                ),

              const SliverToBoxAdapter(child: SizedBox(height: 120)),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) {
          if (err is UpstreamBusyError) {
            return Center(
              child: BusyBanner(
                retryAfterSeconds: err.retryAfterSeconds,
                onRetry: () => ref.invalidate(ytPlaylistDetailProvider(widget.playlistId)),
              ),
            );
          }
          return Center(
            child: ErrorState(
              message: 'Failed to load playlist.',
              onRetry: () => ref.invalidate(ytPlaylistDetailProvider(widget.playlistId)),
            ),
          );
        },
      ),
    );
  }
}
