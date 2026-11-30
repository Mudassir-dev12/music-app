import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';

final preferencesApiProvider = Provider<PreferencesApi>((ref) {
  return PreferencesApi(ref.watch(apiClientProvider));
});

class MusicPreferences {
  const MusicPreferences({
    this.preferredGenres = const [],
    this.favouriteArtists = const [],
    this.preferredLanguages = const [],
    this.preferredMoods = const [],
    this.onboardingCompleted = false,
  });

  final List<String> preferredGenres;
  final List<String> favouriteArtists;
  final List<String> preferredLanguages;
  final List<String> preferredMoods;
  final bool onboardingCompleted;

  factory MusicPreferences.fromJson(Map<String, dynamic> json) {
    List<String> readList(String key) =>
        (json[key] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
        const [];
    return MusicPreferences(
      preferredGenres: readList('preferred_genres'),
      favouriteArtists: readList('favourite_artists'),
      preferredLanguages: readList('preferred_languages'),
      preferredMoods: readList('preferred_moods'),
      onboardingCompleted: json['onboarding_completed'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'preferred_genres': preferredGenres,
        'favourite_artists': favouriteArtists,
        'preferred_languages': preferredLanguages,
        'preferred_moods': preferredMoods,
        'onboarding_completed': onboardingCompleted,
      };

  MusicPreferences copyWith({
    List<String>? preferredGenres,
    List<String>? favouriteArtists,
    List<String>? preferredLanguages,
    List<String>? preferredMoods,
    bool? onboardingCompleted,
  }) {
    return MusicPreferences(
      preferredGenres: preferredGenres ?? this.preferredGenres,
      favouriteArtists: favouriteArtists ?? this.favouriteArtists,
      preferredLanguages: preferredLanguages ?? this.preferredLanguages,
      preferredMoods: preferredMoods ?? this.preferredMoods,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
    );
  }
}

class OnboardingArtist {
  const OnboardingArtist({
    required this.name,
    required this.category,
    this.browseId,
    this.thumbnail,
  });

  final String name;
  final String category;
  final String? browseId;
  final String? thumbnail;

  factory OnboardingArtist.fromJson(Map<String, dynamic> json) =>
      OnboardingArtist(
        name: json['name'] as String,
        category: (json['category'] as String?) ?? 'Artists',
        browseId: json['browse_id'] as String?,
        thumbnail: json['thumbnail'] as String?,
      );
}

class OnboardingCatalog {
  const OnboardingCatalog({
    required this.genres,
    required this.artistCategories,
    required this.moods,
    required this.languages,
  });

  final Map<String, List<String>> genres;
  final List<String> artistCategories;
  final List<String> moods;
  final List<String> languages;

  factory OnboardingCatalog.fromJson(Map<String, dynamic> json) {
    final rawGenres = json['genres'] as Map<String, dynamic>? ?? {};
    final parsedGenres = <String, List<String>>{};
    for (final entry in rawGenres.entries) {
      parsedGenres[entry.key] =
          (entry.value as List<dynamic>?)?.map((e) => e.toString()).toList() ??
              const [];
    }
    return OnboardingCatalog(
      genres: parsedGenres,
      artistCategories: (json['artist_categories'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      moods: (json['moods'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      languages: (json['languages'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }
}

class PreferencesApi {
  const PreferencesApi(this._client);

  final ApiClient _client;

  static const _prefsCacheKey = 'music_preferences_cache_v1';

  Future<MusicPreferences> getPreferences() async {
    try {
      final res = await _client.get('/me/preferences');
      final prefs = MusicPreferences.fromJson(res as Map<String, dynamic>);
      try {
        final sp = await SharedPreferences.getInstance();
        await sp.setString(_prefsCacheKey, jsonEncode(prefs.toJson()));
      } catch (_) {}
      return prefs;
    } catch (e) {
      try {
        final sp = await SharedPreferences.getInstance();
        final raw = sp.getString(_prefsCacheKey);
        if (raw != null && raw.isNotEmpty) {
          return MusicPreferences.fromJson(
              jsonDecode(raw) as Map<String, dynamic>);
        }
      } catch (_) {}
      return const MusicPreferences(onboardingCompleted: false);
    }
  }

  Future<MusicPreferences> savePreferences(MusicPreferences prefs) async {
    final res = await _client.put('/me/preferences', prefs.toJson());
    final saved = MusicPreferences.fromJson(res as Map<String, dynamic>);
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_prefsCacheKey, jsonEncode(saved.toJson()));
    } catch (_) {}
    return saved;
  }

  Future<MusicPreferences> resetOnboarding() async {
    final res =
        await _client.post('/me/preferences/reset-onboarding', const <String, dynamic>{});
    final updated = MusicPreferences.fromJson(res as Map<String, dynamic>);
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_prefsCacheKey, jsonEncode(updated.toJson()));
    } catch (_) {}
    return updated;
  }

  Future<void> refreshRecommendations() async {
    await _client.post('/me/recommendations/refresh', const <String, dynamic>{});
  }

  Future<void> logInteraction({
    required String videoId,
    required String source,
    required String type,
  }) async {
    try {
      await _client.post('/me/recommendations/interaction', {
        'song_video_id': videoId,
        'recommendation_source': source,
        'interaction_type': type,
      });
    } catch (_) {
      // Non-blocking telemetry
    }
  }

  Future<OnboardingCatalog> getOnboardingCatalog() async {
    final res = await _client.get('/discover/onboarding/catalog');
    return OnboardingCatalog.fromJson(res as Map<String, dynamic>);
  }

  Future<List<OnboardingArtist>> getOnboardingArtists({
    String? category,
    String? query,
    bool resolveImages = false,
  }) async {
    final params = <String, String>{
      if (category != null && category.isNotEmpty) 'category': category,
      if (query != null && query.isNotEmpty) 'q': query,
      if (resolveImages) 'resolve_images': 'true',
    };
    final res = await _client.get(
      '/discover/onboarding/artists',
      queryParams: params,
    );
    final list = (res as Map<String, dynamic>)['artists'] as List<dynamic>? ?? [];
    return list
        .map((e) => OnboardingArtist.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
