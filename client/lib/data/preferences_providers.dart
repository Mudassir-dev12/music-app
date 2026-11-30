import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/preferences_api.dart';
import '../session/session_controller.dart';
import 'discovery_providers.dart';

final onboardingCatalogProvider =
    FutureProvider<OnboardingCatalog>((ref) async {
  return ref.watch(preferencesApiProvider).getOnboardingCatalog();
});

final onboardingArtistsProvider = FutureProvider.family<List<OnboardingArtist>,
    ({String? category, String query, bool resolveImages})>((ref, arg) async {
  return ref.watch(preferencesApiProvider).getOnboardingArtists(
        category: arg.category,
        query: arg.query,
        resolveImages: arg.resolveImages,
      );
});

final musicPreferencesProvider =
    AsyncNotifierProvider<MusicPreferencesNotifier, MusicPreferences>(
  MusicPreferencesNotifier.new,
);

class MusicPreferencesNotifier extends AsyncNotifier<MusicPreferences> {
  @override
  Future<MusicPreferences> build() async {
    final session = ref.watch(sessionProvider);
    if (!session.isSignedIn || session.user?.id == 'offline_user') {
      return const MusicPreferences(onboardingCompleted: true);
    }
    return ref.read(preferencesApiProvider).getPreferences();
  }

  Future<MusicPreferences> savePreferences(MusicPreferences prefs) async {
    final saved = await ref.read(preferencesApiProvider).savePreferences(prefs);
    state = AsyncData(saved);
    ref.invalidate(personalizedBatch0Provider);
    ref.invalidate(personalizedBatch1Provider);
    return saved;
  }

  Future<void> resetOnboarding() async {
    final updated = await ref.read(preferencesApiProvider).resetOnboarding();
    state = AsyncData(updated);
  }

  Future<void> refreshRecommendations() async {
    await ref.read(preferencesApiProvider).refreshRecommendations();
    ref.invalidate(personalizedBatch0Provider);
    ref.invalidate(personalizedBatch1Provider);
    ref.invalidate(trendingPkProvider);
  }
}
