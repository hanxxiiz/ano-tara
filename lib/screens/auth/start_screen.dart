import 'package:flutter/material.dart';

import '../../components/atoms/app_button.dart';
import '../../core/theme/slide_page_route.dart';
import '../../core/constants/app_colors.dart';
import 'login_screen.dart';
import 'sign_up_screen.dart';

class StartScreen extends StatelessWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Center(
                child: Container(
                  width: 164,
                  height: 164,
                  decoration: const BoxDecoration(
                    color: AppColors.primaryOrange,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              // Logo stays centered; the buttons sit near the bottom edge.
              const Spacer(),
              AppButton(
                text: 'Create Account',
                customHeight: 50,
                onPressed: () => Navigator.of(
                  context,
                ).push(SlidePageRoute(page: const SignUpScreen())),
              ),
              const SizedBox(height: 19),
              AppButton(
                text: 'Log In',
                customHeight: 50,
                variant: AppButtonVariant.secondary,
                onPressed: () => Navigator.of(
                  context,
                ).push(SlidePageRoute(page: const LoginScreen())),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
