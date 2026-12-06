import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';

/// Gently pulsing placeholder group shown while content loads. Announced to
/// screen readers as [label].
class AppSkeleton extends StatefulWidget {
  const AppSkeleton({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  State<AppSkeleton> createState() => _AppSkeletonState();
}

class _AppSkeletonState extends State<AppSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    lowerBound: 0.55,
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 1;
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

/// One grey block inside an [AppSkeleton].
class AppSkeletonBox extends StatelessWidget {
  const AppSkeletonBox({
    super.key,
    this.width = double.infinity,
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
        color: AppColors.secondaryDark.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Outline matching the app's list cards (2px border, rounded), filled with
/// a square thumbnail and a few text lines.
class AppSkeletonListCard extends StatelessWidget {
  const AppSkeletonListCard({super.key, this.thumbnailSize = 100});

  final double thumbnailSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: AppColors.secondaryDark.withValues(alpha: 0.12),
          width: 2,
        ),
      ),
      child: Row(
        children: [
          AppSkeletonBox(
            width: thumbnailSize,
            height: thumbnailSize,
            radius: 10,
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSkeletonBox(width: 140, height: 18),
                SizedBox(height: 10),
                AppSkeletonBox(width: 110, height: 12),
                SizedBox(height: 10),
                AppSkeletonBox(width: 80, height: 20, radius: 10),
                SizedBox(height: 10),
                AppSkeletonBox(width: 160, height: 18, radius: 20),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
