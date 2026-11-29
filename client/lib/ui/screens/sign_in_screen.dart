import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/errors.dart';
import '../../api/models.dart';
import '../../session/session_controller.dart';
import '../../theme/tokens.dart';
import '../widgets/auth_widgets.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, this.nextLocation});

  final String? nextLocation;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _submitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitEmail() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      await ref.read(sessionProvider.notifier).signIn(
            _emailCtrl.text.trim(),
            _passwordCtrl.text,
          );
    } on ApiError catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage =
              'Could not sign in. Please check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final session = ref.watch(sessionProvider);
    final authConfigAsync = ref.watch(authConfigProvider);
    final authConfig = authConfigAsync.valueOrNull ??
        const AuthConfigOut(
          registrationEnabled: true,
          inviteRequired: false,
          passwordMinLength: 10,
        );

    return AuthScaffold(
      title: 'Welcome back',
      subtitle: 'Sign in to your music library.',
      child: AutofillGroup(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (session.authNotice != null) ...[
                AuthMessageBanner(
                  message: session.authNotice!,
                  isError: false,
                ),
                const SizedBox(height: MelodiaTokens.spacingMd),
              ],
              if (_errorMessage != null) ...[
                AuthMessageBanner(message: _errorMessage!),
                const SizedBox(height: MelodiaTokens.spacingMd),
              ],
              TextFormField(
                controller: _emailCtrl,
                enabled: !_submitting,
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
                enabled: !_submitting,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onFieldSubmitted: (_) => _submitEmail(),
                decoration: InputDecoration(
                  labelText: 'Password',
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
                  if (val == null || val.isEmpty) {
                    return 'Enter your password.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: MelodiaTokens.spacingLg),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: FilledButton(
                  onPressed: _submitting ? null : _submitEmail,
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.accent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
                    ),
                  ),
                  child: _submitting
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Theme.of(context).colorScheme.onPrimary,
                          ),
                        )
                      : const Text('Sign In'),
                ),
              ),
              const SizedBox(height: MelodiaTokens.spacingLg),
              if (authConfig.registrationEnabled)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'New here? ',
                      style: MelodiaTokens.subhead.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                    TextButton(
                      onPressed: _submitting
                          ? null
                          : () {
                              final next = widget.nextLocation;
                              if (next != null) {
                                context.go(
                                  '/sign-up?next=${Uri.encodeComponent(next)}',
                                );
                              } else {
                                context.go('/sign-up');
                              }
                            },
                      child: const Text('Create an account'),
                    ),
                  ],
                )
              else
                Text(
                  'New sign-ups are currently closed on this server.',
                  textAlign: TextAlign.center,
                  style: MelodiaTokens.footnote.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
