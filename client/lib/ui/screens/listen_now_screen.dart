import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/errors.dart';
import '../../api/models.dart';
import '../../data/discovery_providers.dart';
import '../../data/user_data_providers.dart';
import '../../player/persistence.dart';
import '../../player/player_controller.dart';
import '../../theme/tokens.dart';
import '../widgets/album_card.dart';
import '../widgets/busy_banner.dart';
import '../widgets/carousel.dart';
import '../widgets/media_item_card.dart';
import '../widgets/mosaic_cover.dart';
import '../widgets/screen_scaffold.dart';
import '../widgets/section_header.dart';
import '../widgets/shelf_section.dart';
import '../widgets/skeleton.dart';

final recentlyPlayedFallbackProvider =
    FutureProvider.autoDispose<List<Track>>((ref) async {
  final persistence = ref.watch(persistenceServiceProvider);
  return persistence.getRecentlyPlayed();
});

class ListenNowScreen extends ConsumerStatefulWidget {
  const ListenNowScreen({super.key});

  @override
  ConsumerState<ListenNowScreen> createState() => _ListenNowScreenState();
}

class _ListenNowScreenState extends ConsumerState<ListenNowScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      refreshFeedsIfStale(ref);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final batch0Async = ref.watch(personalizedBatch0Provider);
    final batch1Async = ref.watch(personalizedBatch1Provider);
    final trendingPkAsync = ref.watch(trendingPkProvider);
    final homeFeedAsync = ref.watch(homeFeedProvider);
    final chartsAsync = ref.watch(chartsProvider(null));
    final recentAsync = ref.watch(recentProvider);
    final playlistsAsync = ref.watch(playlistsProvider);

    final settingsButton = GestureDetector(
      onTap: () => context.push('/settings'),
      child: Tooltip(
        message: 'Settings & Profile',
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: tokens.surface2,
            shape: BoxShape.circle,
            border: Border.all(
              color: tokens.separator,
              width: 1,
            ),
          ),
          child: Icon(
            Icons.person_rounded,
            color: tokens.accent,
            size: 22,
          ),
        ),
      ),
    );

    return ScreenScaffold(
      title: 'Listen Now',
      trailing: settingsButton,
      slivers: [
        // 1. Personalized Feed Batch 0 (loads immediately; falls back to homeFeedProvider)
        batch0Async.when(
          data: (shelves) {
            if (shelves.isEmpty) {
              return homeFeedAsync.maybeWhen(
                data: (fallbackShelves) {
                  if (fallbackShelves.isEmpty) {
                    return const SliverToBoxAdapter(child: SizedBox.shrink());
                  }
                  return SliverList(
                    delegate: SliverChildListDelegate([
                      for (final s in fallbackShelves) ShelfSection(shelf: s),
                    ]),
                  );
                },
                orElse: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
              );
            }

            final widgets = <Widget>[];
            final topShelf = shelves.first;
            widgets.add(
              SectionHeader(
                title: topShelf.title,
                subtitle: topShelf.subtitle ?? 'Hand-picked music for today',
              ),
            );
            widgets.add(const SizedBox(height: MelodiaTokens.spacingMd));
            widgets.add(
              AlbumCarousel(
                height: 275,
                children: topShelf.items.map((item) {
                  return MediaItemCard(
                    item: item,
                    width: 200,
                  );
                }).toList(),
              ),
            );
            widgets.add(const SizedBox(height: MelodiaTokens.spacingXl));

            for (int i = 1; i < shelves.length; i++) {
              widgets.add(ShelfSection(shelf: shelves[i]));
            }

            return SliverList(delegate: SliverChildListDelegate(widgets));
          },
          loading: () => const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: MelodiaTokens.spacingLg,
                vertical: MelodiaTokens.spacingMd,
              ),
              child: SkeletonCardList(count: 3),
            ),
          ),
          error: (err, _) {
            if (err is UpstreamBusyError) {
              return SliverToBoxAdapter(
                child: BusyBanner(
                  retryAfterSeconds: err.retryAfterSeconds,
                  onRetry: () => ref.invalidate(personalizedBatch0Provider),
                ),
              );
            }
            if (err is RateLimitError) {
              return SliverToBoxAdapter(
                child: BusyBanner(
                  retryAfterSeconds: err.retryAfterSeconds,
                  onRetry: () => ref.invalidate(personalizedBatch0Provider),
                ),
              );
            }
            return homeFeedAsync.maybeWhen(
              data: (fallbackShelves) => SliverList(
                delegate: SliverChildListDelegate([
                  for (final s in fallbackShelves) ShelfSection(shelf: s),
                ]),
              ),
              orElse: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
            );
          },
        ),

        // 1b. Personalized Feed Batch 1 (progressive lazy-loaded shelves)
        batch1Async.maybeWhen(
          data: (moreShelves) {
            if (moreShelves.isEmpty) {
              return const SliverToBoxAdapter(child: SizedBox.shrink());
            }
            return SliverList(
              delegate: SliverChildListDelegate([
                for (final s in moreShelves) ShelfSection(shelf: s),
              ]),
            );
          },
          loading: () => const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: MelodiaTokens.spacingLg,
                vertical: MelodiaTokens.spacingSm,
              ),
              child: SkeletonCardList(count: 2),
            ),
          ),
          orElse: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
        ),

        // 2. Trending & Popular Picks in Pakistan
        trendingPkAsync.maybeWhen(
          data: (pkShelves) {
            if (pkShelves.isEmpty) {
              return const SliverToBoxAdapter(child: SizedBox.shrink());
            }
            return SliverList(
              delegate: SliverChildListDelegate([
                for (final s in pkShelves.skip(2)) ShelfSection(shelf: s),
              ]),
            );
          },
          orElse: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
        ),

        // 2b. Charts Preview Section
        chartsAsync.maybeWhen(
          data: (chartShelves) {
            if (chartShelves.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
            final topCharts = chartShelves.first;
            return SliverList(
              delegate: SliverChildListDelegate([
                SectionHeader(
                  title: 'Trending Charts',
                  subtitle: 'Top hits and trending music',
                  onSeeAll: () => context.go('/browse'),
                ),
                const SizedBox(height: MelodiaTokens.spacingMd),
                AlbumCarousel(
                  height: 235,
                  children: topCharts.items.take(8).map((item) {
                    return MediaItemCard(item: item, width: 150);
                  }).toList(),
                ),
                const SizedBox(height: MelodiaTokens.spacingXl),
              ]),
            );
          },
          orElse: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
        ),

        // 3. Recently Played section
        recentAsync.when(
          data: (recentTracks) {
            if (recentTracks.isNotEmpty) {
              return SliverList(
                delegate: SliverChildListDelegate([
                  const SectionHeader(
                    title: 'Recently Played',
                    subtitle: 'Jump back into your recent listening',
                  ),
                  const SizedBox(height: MelodiaTokens.spacingMd),
                  AlbumCarousel(
                    height: 235,
                    children: recentTracks.map((track) {
                      return AlbumCard(
                        title: track.title,
                        subtitle: track.artist,
                        imageUrl: track.thumbnail,
                        onTap: () {
                          ref
                              .read(playerControllerProvider.notifier)
                              .playTrack(track);
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: MelodiaTokens.spacingXl),
                ]),
              );
            }

            final fallbackAsync = ref.watch(recentlyPlayedFallbackProvider);
            return fallbackAsync.maybeWhen(
              data: (localTracks) {
                if (localTracks.isEmpty) {
                  return const SliverToBoxAdapter(child: SizedBox.shrink());
                }
                return SliverList(
                  delegate: SliverChildListDelegate([
                    const SectionHeader(
                      title: 'Recently Played',
                      subtitle: 'Jump back into your recent listening',
                    ),
                    const SizedBox(height: MelodiaTokens.spacingMd),
                    AlbumCarousel(
                      height: 235,
                      children: localTracks.map((track) {
                        return AlbumCard(
                          title: track.title,
                          subtitle: track.artist,
                          imageUrl: track.thumbnail,
                          onTap: () {
                            ref
                                .read(playerControllerProvider.notifier)
                                .playTrack(track);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: MelodiaTokens.spacingXl),
                  ]),
                );
              },
              orElse: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
            );
          },
          loading: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
          error: (_, __) => const SliverToBoxAdapter(child: SizedBox.shrink()),
        ),

        // 4. Playlists & Liked Songs section
        playlistsAsync.when(
          data: (playlists) {
            return SliverList(
              delegate: SliverChildListDelegate([
                const SectionHeader(
                  title: 'Your Playlists',
                  subtitle: 'Playlists you created and liked tracks',
                ),
                const SizedBox(height: MelodiaTokens.spacingMd),
                AlbumCarousel(
                  height: 235,
                  children: [
                    // Liked Songs shortcut card
                    _buildLikedSongsCard(context, tokens),
                    // User playlists
                    ...playlists.map((pl) => _buildPlaylistCard(context, pl, tokens)),
                  ],
                ),
                const SizedBox(height: MelodiaTokens.spacingPage),
              ]),
            );
          },
          loading: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
          error: (_, __) => const SliverToBoxAdapter(child: SizedBox.shrink()),
        ),
      ],
    );
  }

  Widget _buildLikedSongsCard(BuildContext context, MelodiaTokens tokens) {
    return Semantics(
      button: true,
      label: 'Liked Songs playlist',
      child: GestureDetector(
        onTap: () => context.push('/library'),
        child: SizedBox(
          width: 160,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 160,
                height: 160,
                decoration: BoxDecoration(
                  color: tokens.surface2,
                  borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
                  boxShadow: tokens.cardShadows,
                ),
                child: Center(
                  child: Icon(
                    Icons.favorite_rounded,
                    size: 64,
                    color: tokens.accent,
                  ),
                ),
              ),
              const SizedBox(height: MelodiaTokens.spacingSm),
              Text(
                'Liked Songs',
                style: MelodiaTokens.subhead.copyWith(
                  color: tokens.text,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: MelodiaTokens.spacingXs),
              Text(
                'Auto playlist',
                style: MelodiaTokens.footnote.copyWith(
                  color: tokens.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaylistCard(
    BuildContext context,
    Playlist playlist,
    MelodiaTokens tokens,
  ) {
    return Semantics(
      button: true,
      label: '${playlist.name}, ${playlist.trackCount} tracks',
      child: GestureDetector(
        onTap: () => context.push('/playlist/${playlist.id}'),
        child: SizedBox(
          width: 160,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MosaicCover(
                coverThumbnails: playlist.coverThumbnails,
                size: 160,
              ),
              const SizedBox(height: MelodiaTokens.spacingSm),
              Text(
                playlist.name,
                style: MelodiaTokens.subhead.copyWith(
                  color: tokens.text,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: MelodiaTokens.spacingXs),
              Text(
                '${playlist.trackCount} tracks',
                style: MelodiaTokens.footnote.copyWith(
                  color: tokens.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
