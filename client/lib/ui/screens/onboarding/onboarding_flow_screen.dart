import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../api/errors.dart';
import '../../../api/preferences_api.dart';
import '../../../data/preferences_providers.dart';
import '../../../theme/tokens.dart';

const _kDefaultGenreGroups = <String, List<String>>{
  'Pakistani / South Asian': [
    'Pakistani Pop',
    'Coke Studio',
    'Pakistani Classical',
    'Sufi',
    'Qawwali',
    'Pakistani Hip-Hop',
    'Punjabi Music',
    'Urdu Pop',
    'Pashto Music',
    'Balochi Music',
    'Sindhi Music',
    'Bollywood',
    'Indian Classical',
    'Indian Pop',
    'Punjabi Indian Music',
  ],
  'International': [
    'Pop',
    'Hip-Hop',
    'R&B',
    'Rap',
    'Rock',
    'Alternative',
    'Electronic',
    'EDM',
    'Jazz',
    'Classical',
    'Indie',
    'Lo-fi',
    'Acoustic',
    'Soul',
    'Country',
  ],
};

const _kDefaultMoods = <String>[
  'Chill & Relaxing',
  'Romantic',
  'Sad & Emotional',
  'Energetic',
  'Party & Dance',
  'Motivational',
  'Focus & Study',
  'Late Night',
  'Workout',
  'Spiritual & Peaceful',
  'Travel & Road Trips',
];

const _kDefaultLanguages = <String>[
  'Urdu',
  'Hindi',
  'Punjabi',
  'English',
  'Pashto',
  'Sindhi',
  'Arabic',
  'Bengali',
  'Other',
];

class OnboardingFlowScreen extends ConsumerStatefulWidget {
  const OnboardingFlowScreen({super.key});

  @override
  ConsumerState<OnboardingFlowScreen> createState() =>
      _OnboardingFlowScreenState();
}

class _OnboardingFlowScreenState extends ConsumerState<OnboardingFlowScreen> {
  final _pageCtrl = PageController();
  final _artistSearchCtrl = TextEditingController();

  int _step = 0;
  String? _selectedArtistCategory;
  String _artistQuery = '';
  bool _resolveArtistImages = false;
  bool _saving = false;
  String? _saveError;

  final Set<String> _genres = {};
  final Set<String> _artists = {};
  final Set<String> _moods = {};
  final Set<String> _languages = {};
  bool _seededFromPrefs = false;

  @override
  void dispose() {
    _pageCtrl.dispose();
    _artistSearchCtrl.dispose();
    super.dispose();
  }

  void _seedExistingPreferences(MusicPreferences? prefs) {
    if (_seededFromPrefs || prefs == null) return;
    _seededFromPrefs = true;
    _genres.addAll(prefs.preferredGenres);
    _artists.addAll(prefs.favouriteArtists);
    _moods.addAll(prefs.preferredMoods);
    _languages.addAll(prefs.preferredLanguages);
  }

  void _goToStep(int next) {
    if (next < 0 || next > 5) return;
    setState(() => _step = next);
    _pageCtrl.animateToPage(
      next,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _completeOnboarding() async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await ref.read(musicPreferencesProvider.notifier).savePreferences(
            MusicPreferences(
              preferredGenres: _genres.toList(),
              favouriteArtists: _artists.toList(),
              preferredLanguages: _languages.toList(),
              preferredMoods: _moods.toList(),
              onboardingCompleted: true,
            ),
          );
      if (mounted) {
        context.go('/listen-now');
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _saveError = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _saveError = 'Could not save preferences. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final existingPrefs = ref.watch(musicPreferencesProvider).valueOrNull;
    _seedExistingPreferences(existingPrefs);

    final catalog = ref.watch(onboardingCatalogProvider).valueOrNull;
    final genreGroups = catalog?.genres ?? _kDefaultGenreGroups;
    final moods = catalog?.moods ?? _kDefaultMoods;
    final languages = catalog?.languages ?? _kDefaultLanguages;

    return Scaffold(
      backgroundColor: tokens.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Container(
              margin: MediaQuery.sizeOf(context).width > 640
                  ? const EdgeInsets.symmetric(vertical: 24, horizontal: 16)
                  : EdgeInsets.zero,
              decoration: BoxDecoration(
                color: MediaQuery.sizeOf(context).width > 640
                    ? tokens.surface
                    : tokens.background,
                borderRadius: MediaQuery.sizeOf(context).width > 640
                    ? BorderRadius.circular(MelodiaTokens.radiusSheet)
                    : BorderRadius.zero,
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
            if (_step > 0)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MelodiaTokens.spacingMd,
                  vertical: MelodiaTokens.spacingSm,
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      onPressed: _saving ? null : () => _goToStep(_step - 1),
                      icon: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: tokens.accent,
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: (_step + 1) / 6,
                          minHeight: 5,
                          backgroundColor: tokens.surface2,
                          color: tokens.accent,
                        ),
                      ),
                    ),
                    const SizedBox(width: MelodiaTokens.spacingMd),
                    Text(
                      '${_step + 1}/6',
                      style: MelodiaTokens.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: PageView(
                controller: _pageCtrl,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _buildWelcomeStep(tokens),
                  _buildGenresStep(tokens, genreGroups),
                  _buildArtistsStep(tokens),
                  _buildMoodsStep(tokens, moods),
                  _buildLanguagesStep(tokens, languages),
                  _buildSummaryStep(tokens),
                ],
              ),
            ),
          ],
        ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomeStep(MelodiaTokens tokens) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(MelodiaTokens.spacingXl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        tokens.accent,
                        tokens.accent.withValues(alpha: 0.65),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Icon(
                    Icons.graphic_eq_rounded,
                    size: 44,
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
              ),
              const SizedBox(height: MelodiaTokens.spacingXl),
              Text(
                "Let's make VIBRA yours.",
                textAlign: TextAlign.center,
                style: MelodiaTokens.title1.copyWith(
                  color: tokens.text,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: MelodiaTokens.spacingMd),
              Text(
                "Tell us what you love listening to, and we'll create a music experience that matches your taste.",
                textAlign: TextAlign.center,
                style: MelodiaTokens.body.copyWith(
                  color: tokens.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: MelodiaTokens.spacingXl),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: FilledButton(
                  onPressed: () => _goToStep(1),
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.accent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
                    ),
                  ),
                  child: const Text('Get Started'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGenresStep(
    MelodiaTokens tokens,
    Map<String, List<String>> genreGroups,
  ) {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(MelodiaTokens.spacingLg),
            children: [
              Text(
                'Select Your Favourite Genres',
                style: MelodiaTokens.title2.copyWith(color: tokens.text),
              ),
              const SizedBox(height: 6),
              Text(
                'Choose at least 3 genres recommended (${_genres.length} selected)',
                style: MelodiaTokens.subhead.copyWith(
                  color: _genres.length >= 3
                      ? tokens.accent
                      : tokens.textSecondary,
                ),
              ),
              const SizedBox(height: MelodiaTokens.spacingLg),
              for (final entry in genreGroups.entries) ...[
                Text(
                  entry.key,
                  style: MelodiaTokens.headline.copyWith(color: tokens.text),
                ),
                const SizedBox(height: MelodiaTokens.spacingSm),
                Wrap(
                  spacing: MelodiaTokens.spacingSm,
                  runSpacing: MelodiaTokens.spacingSm,
                  children: entry.value.map((genre) {
                    final selected = _genres.contains(genre);
                    return _GenreCard(
                      label: genre,
                      selected: selected,
                      onTap: () {
                        setState(() {
                          if (selected) {
                            _genres.remove(genre);
                          } else {
                            _genres.add(genre);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: MelodiaTokens.spacingLg),
              ],
            ],
          ),
        ),
        _buildBottomBar(
          tokens,
          primaryLabel: 'Continue',
          onPrimary: () => _goToStep(2),
          secondaryLabel: 'Skip',
          onSecondary: () => _goToStep(2),
        ),
      ],
    );
  }

  Widget _buildArtistsStep(MelodiaTokens tokens) {
    final artistsAsync = ref.watch(
      onboardingArtistsProvider((
        category: _selectedArtistCategory,
        query: _artistQuery,
        resolveImages: _resolveArtistImages,
      )),
    );
    const categories = [
      null,
      'Pakistani Artists',
      'Indian / Bollywood Artists',
      'International / Hollywood Artists',
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            MelodiaTokens.spacingLg,
            MelodiaTokens.spacingSm,
            MelodiaTokens.spacingLg,
            MelodiaTokens.spacingSm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Choose Your Favourite Artists',
                style: MelodiaTokens.title2.copyWith(color: tokens.text),
              ),
              const SizedBox(height: 4),
              Text(
                '${_artists.length} selected • At least 5 recommended',
                style: MelodiaTokens.subhead.copyWith(
                  color: _artists.length >= 5
                      ? tokens.accent
                      : tokens.textSecondary,
                ),
              ),
              const SizedBox(height: MelodiaTokens.spacingMd),
              TextField(
                controller: _artistSearchCtrl,
                decoration: InputDecoration(
                  hintText: 'Search artists by name...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _artistQuery.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _artistSearchCtrl.clear();
                            setState(() => _artistQuery = '');
                          },
                        )
                      : null,
                ),
                onChanged: (v) => setState(() => _artistQuery = v.trim()),
              ),
              const SizedBox(height: MelodiaTokens.spacingSm),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: categories.map((cat) {
                    final selected = _selectedArtistCategory == cat;
                    final label = cat ?? 'All';
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: selected,
                        side: BorderSide.none,
                        onSelected: (_) {
                          setState(() => _selectedArtistCategory = cat);
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: artistsAsync.when(
            data: (artists) {
              if (artists.isEmpty) {
                return Center(
                  child: Text(
                    'No artists matched "$_artistQuery".',
                    style: MelodiaTokens.subhead
                        .copyWith(color: tokens.textSecondary),
                  ),
                );
              }
              return LayoutBuilder(
                builder: (context, constraints) {
                  final crossAxisCount =
                      (constraints.maxWidth / 120).floor().clamp(3, 6);
                  return GridView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MelodiaTokens.spacingLg,
                      vertical: MelodiaTokens.spacingSm,
                    ),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: MelodiaTokens.spacingMd,
                      crossAxisSpacing: MelodiaTokens.spacingMd,
                      childAspectRatio: 0.78,
                    ),
                    itemCount: artists.length,
                    itemBuilder: (context, idx) {
                      final artist = artists[idx];
                      final isSelected = _artists.contains(artist.name);
                      return _ArtistCircleCard(
                        artist: artist,
                        selected: isSelected,
                        onTap: () {
                          setState(() {
                            if (isSelected) {
                              _artists.remove(artist.name);
                            } else {
                              _artists.add(artist.name);
                            }
                          });
                        },
                      );
                    },
                  );
                },
              );
            },
            loading: () => Center(
              child: CircularProgressIndicator(color: tokens.accent),
            ),
            error: (_, __) => Center(
              child: Text(
                'Could not load artist catalog right now.',
                style: MelodiaTokens.subhead
                    .copyWith(color: tokens.textSecondary),
              ),
            ),
          ),
        ),
        _buildBottomBar(
          tokens,
          primaryLabel: 'Continue',
          onPrimary: () => _goToStep(3),
          secondaryLabel: 'Select More',
          onSecondary: () {
            setState(() {
              _selectedArtistCategory = null;
              _artistQuery = '';
              _artistSearchCtrl.clear();
              _resolveArtistImages = true;
            });
          },
          skipLabel: 'Skip',
          onSkip: () => _goToStep(3),
        ),
      ],
    );
  }

  Widget _buildMoodsStep(MelodiaTokens tokens, List<String> moods) {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(MelodiaTokens.spacingLg),
            children: [
              Text(
                'What kind of music do you usually enjoy?',
                style: MelodiaTokens.title2.copyWith(color: tokens.text),
              ),
              const SizedBox(height: 6),
              Text(
                'Select one or more listening moods (${_moods.length} selected)',
                style: MelodiaTokens.subhead
                    .copyWith(color: tokens.textSecondary),
              ),
              const SizedBox(height: MelodiaTokens.spacingLg),
              Wrap(
                spacing: MelodiaTokens.spacingSm,
                runSpacing: MelodiaTokens.spacingSm,
                children: moods.map((mood) {
                  final selected = _moods.contains(mood);
                  return FilterChip(
                    label: Text(mood),
                    selected: selected,
                    side: BorderSide.none,
                    selectedColor: tokens.accent.withValues(alpha: 0.18),
                    checkmarkColor: tokens.accent,
                    onSelected: (val) {
                      setState(() {
                        if (val) {
                          _moods.add(mood);
                        } else {
                          _moods.remove(mood);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        _buildBottomBar(
          tokens,
          primaryLabel: 'Continue',
          onPrimary: () => _goToStep(4),
          secondaryLabel: 'Skip',
          onSecondary: () => _goToStep(4),
        ),
      ],
    );
  }

  Widget _buildLanguagesStep(MelodiaTokens tokens, List<String> languages) {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(MelodiaTokens.spacingLg),
            children: [
              Text(
                'Listening Language Preferences',
                style: MelodiaTokens.title2.copyWith(color: tokens.text),
              ),
              const SizedBox(height: 6),
              Text(
                'Which languages do you prefer?',
                style: MelodiaTokens.subhead
                    .copyWith(color: tokens.textSecondary),
              ),
              const SizedBox(height: MelodiaTokens.spacingLg),
              Wrap(
                spacing: MelodiaTokens.spacingSm,
                runSpacing: MelodiaTokens.spacingSm,
                children: languages.map((lang) {
                  final selected = _languages.contains(lang);
                  return FilterChip(
                    label: Text(lang),
                    selected: selected,
                    side: BorderSide.none,
                    selectedColor: tokens.accent.withValues(alpha: 0.18),
                    checkmarkColor: tokens.accent,
                    onSelected: (val) {
                      setState(() {
                        if (val) {
                          _languages.add(lang);
                        } else {
                          _languages.remove(lang);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        _buildBottomBar(
          tokens,
          primaryLabel: 'Continue',
          onPrimary: () => _goToStep(5),
          secondaryLabel: 'Skip',
          onSecondary: () => _goToStep(5),
        ),
      ],
    );
  }

  Widget _buildSummaryStep(MelodiaTokens tokens) {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(MelodiaTokens.spacingLg),
            children: [
              Text(
                'Complete Your Music Profile',
                style: MelodiaTokens.title2.copyWith(color: tokens.text),
              ),
              const SizedBox(height: 6),
              Text(
                'Review your taste profile before we build your personalized feed.',
                style: MelodiaTokens.subhead
                    .copyWith(color: tokens.textSecondary),
              ),
              if (_saveError != null) ...[
                const SizedBox(height: MelodiaTokens.spacingMd),
                Text(
                  _saveError!,
                  style: MelodiaTokens.footnote.copyWith(color: tokens.accent),
                ),
              ],
              const SizedBox(height: MelodiaTokens.spacingLg),
              _SummaryCard(
                title: 'Favourite Artists',
                items: _artists.toList(),
                emptyLabel: 'None selected yet',
              ),
              const SizedBox(height: MelodiaTokens.spacingMd),
              _SummaryCard(
                title: 'Music Genres',
                items: _genres.toList(),
                emptyLabel: 'None selected yet',
              ),
              const SizedBox(height: MelodiaTokens.spacingMd),
              _SummaryCard(
                title: 'Listening Moods',
                items: _moods.toList(),
                emptyLabel: 'None selected yet',
              ),
              const SizedBox(height: MelodiaTokens.spacingMd),
              _SummaryCard(
                title: 'Preferred Languages',
                items: _languages.toList(),
                emptyLabel: 'None selected yet',
              ),
            ],
          ),
        ),
        _buildBottomBar(
          tokens,
          primaryLabel: 'Create My Music Feed',
          onPrimary: _saving ? null : _completeOnboarding,
          isLoading: _saving,
        ),
      ],
    );
  }

  Widget _buildBottomBar(
    MelodiaTokens tokens, {
    required String primaryLabel,
    required VoidCallback? onPrimary,
    String? secondaryLabel,
    VoidCallback? onSecondary,
    String? skipLabel,
    VoidCallback? onSkip,
    bool isLoading = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(MelodiaTokens.spacingMd),
      decoration: BoxDecoration(
        color: tokens.surface,
      ),
      child: Row(
        children: [
          if (skipLabel != null && onSkip != null)
            TextButton(
              onPressed: _saving ? null : onSkip,
              child: Text(skipLabel),
            ),
          if (secondaryLabel != null && onSecondary != null)
            TextButton(
              onPressed: _saving ? null : onSecondary,
              child: Text(secondaryLabel),
            ),
          const Spacer(),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: FilledButton(
              onPressed: onPrimary,
              style: FilledButton.styleFrom(
                backgroundColor: tokens.accent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
                ),
              ),
              child: isLoading
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : Text(primaryLabel),
            ),
          ),
        ],
      ),
    );
  }
}

class _GenreCard extends StatelessWidget {
  const _GenreCard({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? tokens.accent.withValues(alpha: 0.16)
              : tokens.surface2,
          borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? Icons.check_circle_rounded : Icons.music_note_rounded,
              size: 16,
              color: selected ? tokens.accent : tokens.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: MelodiaTokens.subhead.copyWith(
                color: selected ? tokens.accent : tokens.text,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistCircleCard extends StatelessWidget {
  const _ArtistCircleCard({
    required this.artist,
    required this.selected,
    required this.onTap,
  });

  final OnboardingArtist artist;
  final bool selected;
  final VoidCallback onTap;

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    return name.substring(0, name.length >= 2 ? 2 : 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final thumb = artist.thumbnail;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
      child: Column(
        children: [
          Stack(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 80,
                height: 80,
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected
                      ? tokens.accent.withValues(alpha: 0.22)
                      : tokens.surface2,
                ),
                child: ClipOval(
                  child: (thumb != null && thumb.isNotEmpty)
                      ? CachedNetworkImage(
                          imageUrl: thumb,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => _ArtistFallbackAvatar(
                            initials: _initials(artist.name),
                          ),
                          errorWidget: (_, __, ___) => _ArtistFallbackAvatar(
                            initials: _initials(artist.name),
                          ),
                        )
                      : _ArtistFallbackAvatar(initials: _initials(artist.name)),
                ),
              ),
              if (selected)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: tokens.accent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            artist.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: MelodiaTokens.caption.copyWith(
              color: selected ? tokens.accent : tokens.text,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtistFallbackAvatar extends StatelessWidget {
  const _ArtistFallbackAvatar({required this.initials});

  final String initials;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            tokens.surface2,
            tokens.accent.withValues(alpha: 0.22),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: MelodiaTokens.title3.copyWith(
          color: tokens.text,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.title,
    required this.items,
    required this.emptyLabel,
  });

  final String title;
  final List<String> items;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    return Container(
      padding: const EdgeInsets.all(MelodiaTokens.spacingMd),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: MelodiaTokens.headline.copyWith(color: tokens.text),
          ),
          const SizedBox(height: MelodiaTokens.spacingSm),
          if (items.isEmpty)
            Text(
              emptyLabel,
              style: MelodiaTokens.footnote.copyWith(color: tokens.textSecondary),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: items
                  .map(
                    (e) => Chip(
                      label: Text(e),
                      side: BorderSide.none,
                      backgroundColor: tokens.surface2,
                      visualDensity: VisualDensity.compact,
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }
}
