import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:anotara/components/molecules/app_toast.dart';
import 'package:anotara/main.dart';
import 'package:anotara/screens/auth/start_screen.dart';
import 'package:anotara/models/member_preferences.dart';
import 'package:anotara/services/account_service.dart';
import 'package:anotara/services/preferences_service.dart';
import 'package:anotara/screens/home_screen.dart';
import 'package:anotara/screens/onboarding/onboarding_flow.dart'; // adjust to your path

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, this.homeBuilder});

  final WidgetBuilder? homeBuilder;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final StreamSubscription<AuthState> _authSubscription;
  bool _initializingAuth = true;

  @override
  void initState() {
    super.initState();
    _authSubscription = supabase.auth.onAuthStateChange.listen(
      (state) => unawaited(_handleAuthState(state)),
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Auth state listener failed: $error');
      },
    );
    unawaited(_initializeAuthGate());
  }

  Future<void> _initializeAuthGate() async {
    try {
      await _checkEmailChangeConfirmation();
      await _validateStoredSession();
    } catch (error) {
      debugPrint('Could not initialize authentication: $error');
    } finally {
      if (mounted && _initializingAuth) {
        setState(() => _initializingAuth = false);
      }
    }
  }

  Future<void> _handleAuthState(AuthState state) async {
    await _checkEmailChangeConfirmation();
    if (state.event == AuthChangeEvent.signedIn) {
      await _validateStoredSession();
    }
  }

  Future<void> _checkEmailChangeConfirmation() async {
    try {
      final confirmed = await AccountService.consumeConfirmedEmailChange();
      if (!mounted || !confirmed) return;

      // Keep the newly verified session active, clear the settings stack, and
      // return the user to Home with a visible success notification.
      showAppToast(
        context,
        'Your email address has been changed.',
        type: AppToastType.success,
        duration: const Duration(seconds: 5),
      );
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (error) {
      debugPrint('Could not check email confirmation: $error');
    }
  }

  /// A cached session can outlive an account deleted from Supabase on another
  /// device or in the dashboard. Verify it with Auth before showing protected
  /// screens. Network/server failures keep the cached session; invalid-user
  /// responses clear it and let the stream display the auth screen.
  Future<void> _validateStoredSession() async {
    if (supabase.auth.currentSession == null) return;

    try {
      final response = await supabase.auth.getUser();
      final userWasDeleted = response.user?.userMetadata?['deleted'] == true;
      if (userWasDeleted) {
        debugPrint('Stored session belongs to a deleted account; signing out.');
        await supabase.auth.signOut(scope: SignOutScope.local);
      }
    } on AuthException catch (error) {
      final code = (error.code ?? '').toLowerCase();
      final invalidSession =
          error.statusCode == '401' ||
          error.statusCode == '403' ||
          error.statusCode == '404' ||
          code == 'user_not_found' ||
          code == 'bad_jwt' ||
          code == 'invalid_token';

      if (invalidSession) {
        debugPrint('Stored session belongs to an invalid account; signing out.');
        await supabase.auth.signOut(scope: SignOutScope.local);
      } else {
        debugPrint('Could not validate stored session: $error');
      }
    } catch (error) {
      // Keep the session on transport failures, such as being offline.
      debugPrint('Session validation unavailable: $error');
    }
  }

  @override
  void dispose() {
    _authSubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initializingAuth) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return StreamBuilder<AuthState>(
      stream: supabase.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = snapshot.data?.session ?? supabase.auth.currentSession;
        if (session == null) return const StartScreen();
        // key = user id, so the check re-runs only when the user changes
        return OnboardingCheck(
          key: ValueKey(session.user.id),
          homeBuilder: widget.homeBuilder,
        );
      },
    );
  }
}

class OnboardingCheck extends StatefulWidget {
  const OnboardingCheck({super.key, this.homeBuilder});

  final WidgetBuilder? homeBuilder;

  @override
  State<OnboardingCheck> createState() => _OnboardingCheckState();
}

class _OnboardingCheckState extends State<OnboardingCheck> {
  late Future<MemberPreferences?> _future = _load();

  Future<MemberPreferences?> _load() async {
    try {
      return await PreferencesService().load();
    } catch (e, st) {
      debugPrint('OnboardingCheck load failed: $e\n$st');
      rethrow;
    }
  }

  void _retry() => setState(() {
    _future = _load();
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<MemberPreferences?>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: _retry,
                      child: const Text("Couldn't load. Tap to retry."),
                    ),
                    if (kDebugMode) ...[
                      const SizedBox(height: 12),
                      SelectableText(
                        '${snap.error}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12, color: Colors.red),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => supabase.auth.signOut(),
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return snap.data == null
            ? OnboardingFlow(onCompleted: _retry)
            : widget.homeBuilder?.call(context) ?? const HomeScreen();
      },
    );
  }
}
