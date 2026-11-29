import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../session/session_controller.dart';
import '../../theme/tokens.dart';

/// Landing route for web OAuth redirects (`/auth/callback`).
///
/// `supabase_flutter` processes the URL query/fragment automatically while
/// [SupabaseOAuthBroker.signIn] awaits completion. Once [SessionController]
/// transitions to signed-in, the router redirects away from this screen.
class AuthCallbackScreen extends ConsumerWidget {
  const AuthCallbackScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;

    return Scaffold(
      backgroundColor: tokens.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: tokens.accent),
            const SizedBox(height: MelodiaTokens.spacingLg),
            Text(
              session.isSignedIn ? 'Signed in! Redirecting...' : 'Completing sign-in...',
              style: MelodiaTokens.subhead.copyWith(color: tokens.textSecondary),
            ),
            const SizedBox(height: MelodiaTokens.spacingMd),
            TextButton(
              onPressed: () => context.go('/sign-in'),
              child: const Text('Back to Sign In'),
            ),
          ],
        ),
      ),
    );
  }
}
