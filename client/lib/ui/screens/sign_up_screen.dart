import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/errors.dart';
import '../../api/models.dart';
import '../../session/oauth_broker.dart';
import '../../session/session_controller.dart';
import '../../theme/tokens.dart';
import '../widgets/auth_widgets.dart';

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key, this.nextLocation});

  final String? nextLocation;

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _inviteCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _submitting = false;
  OAuthProviderKind? _busyOAuth;
  String? _errorMessage;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    _inviteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitEmail() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      final name = _nameCtrl.text.trim();
      final invite = _inviteCtrl.text.trim();
      await ref.read(sessionProvider.notifier).signUp(
            _emailCtrl.text.trim(),
            _passwordCtrl.text,
            displayName: name.isEmpty ? null : name,
            inviteCode: invite.isEmpty ? null : invite,
          );
    } on ApiError catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage = 'Could not create account. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitOAuth(OAuthProviderKind provider) async {
    setState(() {
      _busyOAuth = provider;
      _errorMessage = null;
    });
    try {
      final invite = _inviteCtrl.text.trim();
      await ref.read(sessionProvider.notifier).signInWithOAuth(
            provider,
            inviteCode: invite.isEmpty ? null : invite,
          );
    } on ApiError catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage = 'Could not sign up with ${provider.label}. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busyOAuth = null);
    }
  }

  void _goToSignIn() {
    final next = widget.nextLocation;
    if (next != null) {
      context.go('/sign-in?next=${Uri.encodeComponent(next)}');
    } else {
      context.go('/sign-in');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final broker = ref.watch(oauthBrokerProvider);
    final authConfigAsync = ref.watch(authConfigProvider);
    final authConfig = authConfigAsync.valueOrNull ??
        const AuthConfigOut(
          registrationEnabled: true,
          inviteRequired: false,
          oauthProviders: [],
          passwordMinLength: 10,
        );

    if (!authConfig.registrationEnabled) {
      return AuthScaffold(
        title: 'Sign-ups are closed',
        subtitle: 'This server is not accepting new accounts right now.',
        child: SizedBox(
          height: 48,
          child: FilledButton(
            onPressed: _goToSignIn,
            child: const Text('Back to Sign In'),
          ),
        ),
      );
    }

    final enabledProviders = broker.isConfigured
        ? authConfig.oauthProviders
            .map(OAuthProviderKind.tryParse)
            .whereType<OAuthProviderKind>()
            .toList()
        : const <OAuthProviderKind>[];

    final busy = _submitting || _busyOAuth != null;
    final minLen = authConfig.passwordMinLength;

    return AuthScaffold(
      title: 'Create your account',
      subtitle: 'Start listening across your devices.',
      child: AutofillGroup(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_errorMessage != null) ...[
                AuthMessageBanner(message: _errorMessage!),
                const SizedBox(height: MelodiaTokens.spacingMd),
              ],
              TextFormField(
                controller: _nameCtrl,
                enabled: !busy,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                maxLength: 60,
                decoration: const InputDecoration(
                  labelText: 'Display name (optional)',
                  counterText: '',
                ),
              ),
              const SizedBox(height: MelodiaTokens.spacingMd),
              TextFormField(
                controller: _emailCtrl,
                enabled: !busy,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(
                  labelText: 'Email',
                  hintText: 'you@example.com',
                ),
                validator: (val) {
                  final v = val?.trim() ?? '';
                  if (v.isEmpty || !v.contains('@')) {
                    return 'Enter a valid email address.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: MelodiaTokens.spacingMd),
              TextFormField(
                controller: _passwordCtrl,
                enabled: !busy,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(
                  labelText: 'Password',
                  helperText: 'At least $minLen characters.',
                  suffixIcon: IconButton(
                    tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                    onPressed: () {
                      setState(() => _obscurePassword = !_obscurePassword);
                    },
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (val) {
                  if (val == null || val.length < minLen) {
                    return 'Use at least $minLen characters.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: MelodiaTokens.spacingMd),
              TextFormField(
                controller: _confirmCtrl,
                enabled: !busy,
                obscureText: _obscurePassword,
                textInputAction: authConfig.inviteRequired
                    ? TextInputAction.next
                    : TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Confirm password',
                ),
                validator: (val) {
                  if (val != _passwordCtrl.text) {
                    return 'Passwords do not match.';
                  }
                  return null;
                },
              ),
              if (authConfig.inviteRequired) ...[
                const SizedBox(height: MelodiaTokens.spacingMd),
                TextFormField(
                  controller: _inviteCtrl,
                  enabled: !busy,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Invite code',
                  ),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'An invite code is required.';
                    }
                    return null;
                  },
                ),
              ],
              const SizedBox(height: MelodiaTokens.spacingLg),
              SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: busy ? null : _submitEmail,
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
                    ),
                  ),
                  child: _submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Create Account'),
                ),
              ),
              if (enabledProviders.isNotEmpty) ...[
                const SizedBox(height: MelodiaTokens.spacingLg),
                OAuthButtonsSection(
                  providers: enabledProviders,
                  busyProvider: _busyOAuth,
                  disabled: busy,
                  onPressed: _submitOAuth,
                ),
              ],
              const SizedBox(height: MelodiaTokens.spacingLg),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Already have an account? ',
                    style: MelodiaTokens.subhead.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                  TextButton(
                    onPressed: busy ? null : _goToSignIn,
                    child: const Text('Sign In'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
