import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/api/discovery_models.dart';
import 'package:melodia/api/models.dart';
import 'package:melodia/api/preferences_api.dart';
import 'package:melodia/data/discovery_providers.dart';
import 'package:melodia/session/session_controller.dart';
import 'package:melodia/theme/app_theme.dart';
import 'package:melodia/ui/screens/onboarding/onboarding_flow_screen.dart';
import 'package:melodia/ui/widgets/music_preferences_section.dart';

class _FakePreferencesApi implements PreferencesApi {
  MusicPreferences stored = const MusicPreferences(onboardingCompleted: false);
  bool saveCalled = false;
  bool refreshCalled = false;
  bool resetCalled = false;

  @override
  Future<MusicPreferences> getPreferences() async => stored;

  @override
  Future<MusicPreferences> savePreferences(MusicPreferences prefs) async {
    saveCalled = true;
    stored = prefs;
    return prefs;
  }

  @override
  Future<MusicPreferences> resetOnboarding() async {
    resetCalled = true;
    stored = stored.copyWith(onboardingCompleted: false);
    return stored;
  }

  @override
  Future<void> refreshRecommendations() async {
    refreshCalled = true;
  }

  @override
  Future<void> logInteraction({
    required String videoId,
    required String source,
    required String type,
  }) async {}

  @override
  Future<OnboardingCatalog> getOnboardingCatalog() async =>
      const OnboardingCatalog(
        genres: {
          'Pakistani / South Asian': ['Pakistani Pop', 'Coke Studio', 'Sufi'],
          'International': ['Pop', 'R&B'],
        },
        artistCategories: ['Pakistani Artists'],
        moods: ['Chill & Relaxing', 'Romantic'],
        languages: ['Urdu', 'English'],
      );

  @override
  Future<List<OnboardingArtist>> getOnboardingArtists({
    String? category,
    String? query,
    bool resolveImages = false,
  }) async {
    const all = [
      OnboardingArtist(name: 'Atif Aslam', category: 'Pakistani Artists'),
      OnboardingArtist(name: 'Talha Anjum', category: 'Pakistani Artists'),
    ];
    final q = (query ?? '').trim().toLowerCase();
    if (q.isEmpty) return all;
    return all.where((a) => a.name.toLowerCase().contains(q)).toList();
  }
}

void main() {
  testWidgets('OnboardingFlowScreen completes all 6 steps and saves preferences', (tester) async {
    final fakeApi = _FakePreferencesApi();
    final router = GoRouter(
      initialLocation: '/onboarding',
      routes: [
        GoRoute(
          path: '/onboarding',
          builder: (_, __) => const OnboardingFlowScreen(),
        ),
        GoRoute(
          path: '/listen-now',
          builder: (_, __) => const Scaffold(body: Text('Listen Now Home')),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesApiProvider.overrideWithValue(fakeApi),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Screen 1: Welcome
    expect(find.text("Let's make VIBRA yours."), findsOneWidget);
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();

    // Screen 2: Genres
    expect(find.text('Select Your Favourite Genres'), findsOneWidget);
    await tester.tap(find.text('Pakistani Pop'));
    await tester.tap(find.text('Coke Studio'));
    await tester.tap(find.text('Sufi'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Screen 3: Artists (search + select)
    expect(find.text('Choose Your Favourite Artists'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Atif');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Atif Aslam'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Screen 4: Moods
    expect(find.text('What kind of music do you usually enjoy?'), findsOneWidget);
    await tester.tap(find.text('Chill & Relaxing'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Screen 5: Languages
    expect(find.text('Listening Language Preferences'), findsOneWidget);
    await tester.tap(find.text('Urdu'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Screen 6: Summary
    expect(find.text('Complete Your Music Profile'), findsOneWidget);
    expect(find.text('Atif Aslam'), findsOneWidget);
    expect(find.text('Pakistani Pop'), findsOneWidget);
    expect(find.text('Chill & Relaxing'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Urdu'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Urdu'), findsOneWidget);

    await tester.tap(find.text('Create My Music Feed'));
    await tester.pumpAndSettle();

    expect(fakeApi.saveCalled, isTrue);
    expect(fakeApi.stored.onboardingCompleted, isTrue);
    expect(fakeApi.stored.favouriteArtists, contains('Atif Aslam'));
    expect(find.text('Listen Now Home'), findsOneWidget);
  });

  testWidgets('MusicPreferencesSection shows saved tastes and refreshes recommendations', (tester) async {
    final fakeApi = _FakePreferencesApi()
      ..stored = const MusicPreferences(
        favouriteArtists: ['Atif Aslam', 'The Weeknd'],
        preferredGenres: ['Pakistani Pop', 'R&B'],
        preferredMoods: ['Late Night'],
        preferredLanguages: ['Urdu', 'English'],
        onboardingCompleted: true,
      );

    final container = ProviderContainer(
      overrides: [
        preferencesApiProvider.overrideWithValue(fakeApi),
        personalizedBatch0Provider.overrideWith((_) async => const <Shelf>[]),
        personalizedBatch1Provider.overrideWith((_) async => const <Shelf>[]),
        trendingPkProvider.overrideWith((_) async => const <Shelf>[]),
      ],
    );
    addTearDown(container.dispose);

    container.read(sessionProvider.notifier).setAuthenticatedSession(
          UserOut(
            id: 'u1',
            email: 'user@example.com',
            displayName: 'User',
            createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
          ),
          'access-1',
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: SingleChildScrollView(child: MusicPreferencesSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Atif Aslam • The Weeknd'), findsOneWidget);
    expect(find.text('Pakistani Pop • R&B'), findsOneWidget);

    await tester.tap(find.text('Refresh Personalized Recommendations'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(fakeApi.refreshCalled, isTrue);
  });
}
