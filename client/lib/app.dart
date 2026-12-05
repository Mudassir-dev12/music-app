import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/brand.dart';
import 'core/config.dart' as config;
import 'core/connectivity/connectivity_controller.dart';
import 'data/playlist_outbox.dart';
import 'data/preferences_providers.dart';
import 'player/history_outbox.dart';
import 'player/persistence.dart';
import 'player/player_controller.dart';
import 'player/shortcuts.dart';
import 'session/session_controller.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';
import 'theme/tokens.dart';
import 'ui/screens/album_screen.dart';
import 'ui/screens/artist_screen.dart';
import 'ui/screens/browse_screen.dart';
import 'ui/screens/download_queue_screen.dart' deferred as download_queue_screen;
import 'ui/screens/downloaded_screen.dart' deferred as downloaded_screen;
import 'ui/screens/history_screen.dart';
import 'ui/screens/library_screen.dart';
import 'ui/screens/listen_now_screen.dart';
import 'ui/screens/mood_playlists_screen.dart';
import 'ui/screens/now_playing_screen.dart' deferred as now_playing_screen;
import 'ui/screens/onboarding/onboarding_flow_screen.dart'
    deferred as onboarding_screen;
import 'ui/screens/playlist_screen.dart';
import 'ui/screens/queue_panel_screen.dart' deferred as queue_panel_screen;
import 'ui/screens/search_screen.dart';
import 'ui/screens/settings_screen.dart' deferred as settings_screen;
import 'ui/screens/sign_in_screen.dart';
import 'ui/screens/sign_up_screen.dart';
import 'ui/screens/yt_playlist_screen.dart';
import 'ui/shell/adaptive_shell.dart';
import 'ui/widgets/server_url_dialog.dart';
import 'ui/widgets/startup_splash.dart';

class _DeferredRoute extends StatefulWidget {
  const _DeferredRoute({
    required this.loadLibrary,
    required this.builder,
  });

  final Future<void> Function() loadLibrary;
  final WidgetBuilder builder;

  @override
  State<_DeferredRoute> createState() => _DeferredRouteState();
}

class _DeferredRouteState extends State<_DeferredRoute> {
  late final Future<void> _loadFuture = widget.loadLibrary();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _loadFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done) {
          return widget.builder(context);
        }
        return const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        );
      },
    );
  }
}

final _rootNavigatorKey = GlobalKey<NavigatorState>();

String? _safeNextRoute(String? rawNext) {
  if (rawNext == null || rawNext.isEmpty) return null;
  if (!rawNext.startsWith('/') || rawNext.startsWith('//')) return null;
  if (rawNext == '/sign-in' || rawNext == '/sign-up') {
    return null;
  }
  return rawNext;
}

class _RouterRefreshNotifier extends ChangeNotifier {
  _RouterRefreshNotifier(Ref ref) {
    _sub = ref.listen<SessionState>(sessionProvider, (_, __) {
      notifyListeners();
    });
    _prefSub = ref.listen(musicPreferencesProvider, (_, __) {
      notifyListeners();
    });
  }

  late final ProviderSubscription<SessionState> _sub;
  late final ProviderSubscription _prefSub;

  @override
  void dispose() {
    _sub.close();
    _prefSub.close();
    super.dispose();
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier(ref);
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/listen-now',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      if (session.isLoading) return null;

      final isSignedIn = session.isSignedIn;
      final path = state.uri.path;
      final isAuthRoute = path == '/sign-in' || path == '/sign-up';

      if (!isSignedIn && !isAuthRoute) {
        final full = state.uri.toString();
        if (path == '/listen-now' || path == '/') {
          return '/sign-in';
        }
        return '/sign-in?next=${Uri.encodeComponent(full)}';
      }

      if (isSignedIn && isAuthRoute) {
        return _safeNextRoute(state.uri.queryParameters['next']) ??
            '/listen-now';
      }

      if (isSignedIn && session.user?.id != 'offline_user') {
        final prefs = ref.read(musicPreferencesProvider).valueOrNull;
        if (prefs != null) {
          if (!prefs.onboardingCompleted && path != '/onboarding') {
            return '/onboarding';
          }
          if (prefs.onboardingCompleted && path == '/onboarding') {
            return '/listen-now';
          }
        }
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => _DeferredRoute(
          loadLibrary: onboarding_screen.loadLibrary,
          builder: (_) => onboarding_screen.OnboardingFlowScreen(),
        ),
      ),
      GoRoute(
        path: '/sign-in',
        builder: (context, state) => SignInScreen(
          nextLocation: _safeNextRoute(state.uri.queryParameters['next']),
        ),
      ),
      GoRoute(
        path: '/sign-up',
        builder: (context, state) => SignUpScreen(
          nextLocation: _safeNextRoute(state.uri.queryParameters['next']),
        ),
      ),
      ShellRoute(
        builder: (context, state, child) {
          final path = state.uri.path;
          int index = 0;
          if (path.startsWith('/browse') || path.startsWith('/mood')) {
            index = 1;
          } else if (path.startsWith('/library') ||
              path.startsWith('/playlist') ||
              path.startsWith('/downloaded') ||
              path.startsWith('/downloads')) {
            index = 2;
          } else if (path.startsWith('/search')) {
            index = 3;
          }
          return AdaptiveShell(
            currentIndex: index,
            onTap: (i) {
              switch (i) {
                case 0:
                  context.go('/listen-now');
                  break;
                case 1:
                  context.go('/browse');
                  break;
                case 2:
                  context.go('/library');
                  break;
                case 3:
                  context.go('/search');
                  break;
              }
            },
            child: child,
          );
        },
        routes: [
          GoRoute(
            path: '/listen-now',
            builder: (context, state) => const ListenNowScreen(),
          ),
          GoRoute(
            path: '/browse',
            builder: (context, state) => const BrowseScreen(),
          ),
          GoRoute(
            path: '/library',
            builder: (context, state) => const LibraryScreen(),
          ),
          GoRoute(
            path: '/downloaded',
            builder: (context, state) => _DeferredRoute(
              loadLibrary: downloaded_screen.loadLibrary,
              builder: (_) => downloaded_screen.DownloadedScreen(),
            ),
          ),
          GoRoute(
            path: '/downloads/queue',
            builder: (context, state) => _DeferredRoute(
              loadLibrary: download_queue_screen.loadLibrary,
              builder: (_) => download_queue_screen.DownloadQueueScreen(),
            ),
          ),
          GoRoute(
            path: '/search',
            builder: (context, state) => const SearchScreen(),
          ),
          GoRoute(
            path: '/playlist/:id',
            builder: (context, state) => PlaylistScreen(
              playlistId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/album/:id',
            builder: (context, state) => AlbumScreen(
              albumId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/artist/:id',
            builder: (context, state) => ArtistScreen(
              artistId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/ytplaylist/:id',
            builder: (context, state) => YtPlaylistScreen(
              playlistId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/mood/:params',
            builder: (context, state) => MoodPlaylistsScreen(
              params: state.pathParameters['params']!,
              title: state.uri.queryParameters['title'] ?? 'Mood',
            ),
          ),
          GoRoute(
            path: '/history',
            builder: (context, state) => const HistoryScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) => _DeferredRoute(
              loadLibrary: settings_screen.loadLibrary,
              builder: (_) => settings_screen.SettingsScreen(),
            ),
          ),
        ],
      ),
      GoRoute(
        parentNavigatorKey: _rootNavigatorKey,
        path: '/now-playing',
        pageBuilder: (context, state) => MaterialPage(
          fullscreenDialog: true,
          child: _DeferredRoute(
            loadLibrary: now_playing_screen.loadLibrary,
            builder: (_) => now_playing_screen.NowPlayingScreen(),
          ),
        ),
      ),
      GoRoute(
        parentNavigatorKey: _rootNavigatorKey,
        path: '/queue',
        pageBuilder: (context, state) => MaterialPage(
          fullscreenDialog: true,
          child: _DeferredRoute(
            loadLibrary: queue_panel_screen.loadLibrary,
            builder: (_) => queue_panel_screen.QueuePanelScreen(),
          ),
        ),
      ),
    ],
  );
});

class MelodiaApp extends ConsumerStatefulWidget {
  const MelodiaApp({super.key});

  @override
  ConsumerState<MelodiaApp> createState() => _MelodiaAppState();
}

class _MelodiaAppState extends ConsumerState<MelodiaApp> {
  late final AppLifecycleListener _lifecycleListener;

  /// Keeps the branded splash (small logo + spinner) visible long enough to
  /// hand off cleanly from the native Android launch screen.
  static const _startupSplashDuration = Duration(milliseconds: 600);
  bool _showStartupSplash = true;
  Timer? _startupSplashTimer;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onPause: _flushSession,
      onInactive: _flushSession,
      onDetach: _flushSession,
    );
    _startupSplashTimer = Timer(_startupSplashDuration, () {
      if (mounted) {
        setState(() => _showStartupSplash = false);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(connectivityProvider.notifier).startConnectivityListener();
      }
    });
  }

  void _flushSession() {
    try {
      final playerState = ref.read(playerControllerProvider);
      ref.read(persistenceServiceProvider).saveState(playerState);
    } catch (_) {}
  }

  @override
  void dispose() {
    _startupSplashTimer?.cancel();
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeAsync = ref.watch(themeControllerProvider);
    final themeMode = themeAsync.valueOrNull ?? ThemeMode.system;
    final router = ref.watch(routerProvider);
    final session = ref.watch(sessionProvider);
    ref.watch(historyOutboxProvider);
    ref.watch(playlistOutboxProvider);

    // 1. Release mode configuration guard
    if (!config.isReleaseConfigured) {
      return MaterialApp(
        title: AppBrand.displayName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark,
        home: Scaffold(
          backgroundColor: MelodiaTokens.dark.background,
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: MelodiaTokens.spacingXl),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.settings_suggest_rounded,
                      size: 56,
                      color: MelodiaTokens.dark.accent,
                    ),
                    const SizedBox(height: MelodiaTokens.spacingLg),
                    Text(
                      'This build is not configured',
                      textAlign: TextAlign.center,
                      style: MelodiaTokens.title3.copyWith(
                        color: MelodiaTokens.dark.text,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: MelodiaTokens.spacingMd),
                    Text(
                      'This release build of Melodia was compiled without a production server address.\n\nPlease rebuild with:\n--dart-define=API_URL=https://music-api.yourdomain.com',
                      textAlign: TextAlign.center,
                      style: MelodiaTokens.subhead.copyWith(
                        color: MelodiaTokens.dark.textSecondary,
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

    // 2. Branded startup splash (small logo + loading indicator)
    if (_showStartupSplash) {
      return MaterialApp(
        title: 'Melodia',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeMode,
        home: Scaffold(
          backgroundColor: MelodiaTokens.dark.background,
          body: const StartupSplash(),
        ),
      );
    }

    if (session.isLoading) {
      return MaterialApp(
        title: 'Melodia',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeMode,
        home: Scaffold(
          backgroundColor: MelodiaTokens.dark.background,
          body: StartupSplash(
            action: session.isConnecting
                ? TextButton(
                    child: const Text('Continue Offline'),
                    onPressed: () {
                      ref.read(sessionProvider.notifier).continueOffline();
                    },
                  )
                : null,
          ),
        ),
      );
    }

    if (session.isConnecting && session.error != null) {
      final err = session.error!;
      final errLower = err.toLowerCase();
      final connectivity = ref.watch(connectivityProvider);
      final isNoInternet =
          connectivity.status == ConnectivityStatus.noInternet ||
              errLower.contains('failed host lookup') ||
              errLower.contains('network is unreachable') ||
              errLower.contains('no address associated with hostname') ||
              errLower.contains('no route to host');
      final isNetwork = isNoInternet ||
          err.contains('NetworkError') ||
          errLower.contains('connection') ||
          errLower.contains('socket') ||
          errLower.contains('timeout');

      final displayMessage = isNoInternet
          ? 'Please reconnect your Wi-Fi or mobile data and try again.'
          : isNetwork
              ? "Can't reach the music server. Check your connection; we'll keep trying."
              : err;

      return MaterialApp(
        title: 'Melodia',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeMode,
        home: Scaffold(
          backgroundColor: MelodiaTokens.dark.background,
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: MelodiaTokens.spacingXl,
                  vertical: MelodiaTokens.spacingLg,
                ),
                child: Builder(
                  builder: (scaffoldContext) {
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isNoInternet
                              ? Icons.wifi_off_rounded
                              : isNetwork
                                  ? Icons.cloud_off_rounded
                                  : Icons.error_outline_rounded,
                          size: 56,
                          color: MelodiaTokens.dark.accent,
                        ),
                        const SizedBox(height: MelodiaTokens.spacingLg),
                        Text(
                          isNoInternet
                              ? 'No Internet Connection'
                              : isNetwork
                                  ? "Can't Reach Server"
                                  : 'Configuration Error',
                          textAlign: TextAlign.center,
                          style: MelodiaTokens.title3.copyWith(
                            color: MelodiaTokens.dark.text,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: MelodiaTokens.spacingMd),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: MelodiaTokens.spacingMd,
                            vertical: MelodiaTokens.spacingSm,
                          ),
                          decoration: BoxDecoration(
                            color: MelodiaTokens.dark.surface,
                            borderRadius: BorderRadius.circular(
                              MelodiaTokens.radiusCard,
                            ),
                          ),
                          child: Text(
                            config.apiUrl,
                            textAlign: TextAlign.center,
                            style: MelodiaTokens.footnote.copyWith(
                              color: MelodiaTokens.dark.textSecondary,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                        const SizedBox(height: MelodiaTokens.spacingMd),
                        Text(
                          displayMessage,
                          textAlign: TextAlign.center,
                          style: MelodiaTokens.subhead.copyWith(
                            color: MelodiaTokens.dark.textSecondary,
                          ),
                        ),
                        if (kDebugMode && !isNetwork) ...[
                          const SizedBox(height: MelodiaTokens.spacingSm),
                          Text(
                            'Host: ${Uri.tryParse(config.apiUrl)?.host ?? config.apiUrl}',
                            style: MelodiaTokens.caption.copyWith(
                              color: MelodiaTokens.dark.textTertiary,
                            ),
                          ),
                        ],
                        const SizedBox(height: MelodiaTokens.spacingXl),
                        FilledButton.icon(
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Retry Connection'),
                          onPressed: () {
                            ref.invalidate(sessionProvider);
                          },
                        ),
                        const SizedBox(height: MelodiaTokens.spacingSm),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Change Server URL'),
                          onPressed: () {
                            showServerUrlDialog(scaffoldContext, ref);
                          },
                        ),
                        const SizedBox(height: MelodiaTokens.spacingSm),
                        TextButton.icon(
                          icon: const Icon(Icons.offline_bolt_outlined, size: 18),
                          label: const Text('Continue in Offline Mode'),
                          onPressed: () {
                            ref.read(sessionProvider.notifier).continueOffline();
                          },
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
    }

    return MelodiaShortcuts(
      child: MaterialApp.router(
        title: AppBrand.displayName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeMode,
        routerConfig: router,
      ),
    );
  }
}
