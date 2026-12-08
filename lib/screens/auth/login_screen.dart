import 'package:flutter/material.dart';
import '../../core/theme/slide_page_route.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:io';

import 'dart:async';
import '../../app_routes.dart';
import '../../components/molecules/app_toast.dart';
import '../../widgets/auth_widgets.dart';
import 'forgot_password_screen.dart';
import 'sign_up_screen.dart';
import 'validators.dart';
import 'package:anotara/main.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.confirmationMessage});

  final String? confirmationMessage;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  // onAuthStateChange listener to pop the login screen when the user signs in.
  late final StreamSubscription<AuthState> _authSub;

  @override
  void initState() {
    super.initState();
    _authSub = supabase.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.signedIn && mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
  }

  @override
  void dispose() {
    _authSub.cancel();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  //temporaray notification for erros and other
  void _show(String msg) {
    if (!mounted) return;
    showAppToast(context, msg, type: AppToastType.error);
  }

  // Turn Supabase auth errors into plain-language messages.
  String _friendlyAuthError(AuthException e) {
    final code = (e.code ?? '').toLowerCase();
    final msg = e.message.toLowerCase();

    if (code == 'invalid_credentials' ||
        msg.contains('invalid login credentials')) {
      return 'Incorrect email or password. Please try again.';
    }
    if (code == 'email_not_confirmed' || msg.contains('email not confirmed')) {
      return 'Please verify your email before logging in.';
    }
    if (code == 'over_request_rate_limit' ||
        code == 'over_email_send_rate_limit' ||
        msg.contains('rate limit')) {
      return 'Too many attempts. Please wait a moment and try again.';
    }
    if (code == 'user_banned') {
      return 'This account has been disabled. Please contact support.';
    }
    return 'Unable to log in right now. Please try again.';
  }

  bool _loading = false;

  // sign in with Supabase (email + password).
  Future<void> _logIn() async {
    if (_loading || !_formKey.currentState!.validate()) return;
    setState(() => _loading = true);

    try {
      await supabase.auth.signInWithPassword(
        email: _email.text.trim(),
        password: _password.text,
      );

      if (!mounted) return;

      // AuthGate now has the session and will choose onboarding or home based
      // on the member's saved preferences. The auth listener below returns to
      // that gate instead of forcing every account straight to Home.
    } on AuthException catch (e) {
      _show(_friendlyAuthError(e));
    } on SocketException {
      _show('No internet connection. Please check your network.');
    } catch (_) {
      _show('Something went wrong. Please try again.');
    } finally {
      // Always release the button, including after a failed login.
      if (mounted) setState(() => _loading = false);
    }
  }

  // sign in with Supabase Google OAuth.
  bool _googleLoading = false;

  Future<void> _continueWithGoogle() async {
    if (_googleLoading) return;
    setState(() => _googleLoading = true);
    try {
      await supabase.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: 'io.supabase.anotara://signup-callback/',
        authScreenLaunchMode: LaunchMode.externalApplication,
      );
    } on AuthException catch (e) {
      _show(_friendlyAuthError(e));
    } catch (_) {
      _show('Google sign-in failed. Please try again.');
    } finally {
      if (mounted) setState(() => _googleLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      children: [
        const SizedBox(height: 8),
        const LogoBadge(),
        const SizedBox(height: 24),
        const AuthHeader(title: 'Welcome Back'),
        if (widget.confirmationMessage != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFEAF7EF),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              widget.confirmationMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF176B3A)),
            ),
          ),
        ],
        const SizedBox(height: 28),
        Form(
          key: _formKey,
          child: AutofillGroup(
            child: Column(
              children: [
                AppTextField(
                  label: 'Email',
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  validator: validateEmail,
                ),
                const SizedBox(height: 16),
                AppTextField(
                  label: 'Password',
                  controller: _password,
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  validator: requiredField('Password'),
                ),
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.black),
            onPressed: () => Navigator.of(
              context,
            ).push(SlidePageRoute(page: const ForgotPasswordScreen())),
            child: const Text(
              'Forgot password?',
              style: TextStyle(fontSize: 14),
            ),
          ),
        ),
        const SizedBox(height: 20),
        AppButton(label: 'Log In', loading: _loading, onPressed: _logIn),
        const SizedBox(height: 14),
        AppButton(
          label: 'Continue with Google',
          leading: const GoogleMonoIcon(),
          variant: AppButtonVariant.secondary,
          loading: _googleLoading,
          onPressed: _continueWithGoogle,
        ),
        const SizedBox(height: 32),
        FooterPrompt(
          prompt: "Don't have an account?",
          action: 'Sign Up',
          onTap: () => Navigator.of(
            context,
          ).pushReplacement(SlidePageRoute(page: const SignUpScreen())),
        ),
      ],
    );
  }
}
