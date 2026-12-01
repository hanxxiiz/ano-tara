import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../theme/app_theme.dart';

class HomeSectionStatus extends StatelessWidget {
  const HomeSectionStatus({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.iconColor = AppColors.primaryBlue,
    this.onRetry,
  });

  final IconData icon;
  final String title;
  final String? description;
  final Color iconColor;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primaryBackground,
        borderRadius: BorderRadius.circular(AppTokens.cardRadius),
        border: Border.all(
          color: AppColors.primaryDarkAccent,
          width: AppTokens.borderWidth,
        ),
        boxShadow: AppTokens.hardShadow,
      ),
      child: Column(
        children: [
          Icon(icon, size: 32, color: iconColor),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: AppFonts.urbanist,
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.primaryText,
            ),
          ),
          if (description != null) ...[
            const SizedBox(height: 4),
            Text(
              description!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: AppFonts.openSans,
                fontSize: 13,
                color: AppColors.secondaryText,
              ),
            ),
          ],
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

class HomeSection<T> extends StatelessWidget {
  const HomeSection({
    super.key,
    required this.title,
    required this.future,
    required this.skeleton,
    required this.empty,
    required this.onRetry,
    required this.buildContent,
    this.errorContent,
  });

  final String title;
  final Future<T> future;
  final Widget skeleton;
  final Widget empty;
  final VoidCallback onRetry;
  final Widget? Function(T data) buildContent;
  final Widget? errorContent;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasError) {
          final error = HomeSectionStatus(
            icon: Iconsax.close_circle,
            title: 'Couldn’t load ${title.toLowerCase()}',
            onRetry: onRetry,
          );
          return errorContent == null
              ? error
              : Column(spacing: 12, children: [error, errorContent!]);
        }
        if (snapshot.hasData) return buildContent(snapshot.data as T) ?? empty;
        return _LoadingPulse(
          label: 'Loading ${title.toLowerCase()}',
          child: skeleton,
        );
      },
    );
  }
}

class HomeSkeletonBlock extends StatelessWidget {
  const HomeSkeletonBlock({
    super.key,
    required this.width,
    required this.height,
    this.radius = 8,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.primaryDarkAccent.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

class _LoadingPulse extends StatefulWidget {
  const _LoadingPulse({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  State<_LoadingPulse> createState() => _LoadingPulseState();
}

class _LoadingPulseState extends State<_LoadingPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    lowerBound: 0.6,
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.label,
      liveRegion: true,
      excludeSemantics: true,
      child: FadeTransition(opacity: _controller, child: widget.child),
    );
  }
}
