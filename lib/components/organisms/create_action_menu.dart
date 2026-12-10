import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../atoms/app_icon.dart';

enum CreateAction { group, trip }

/// A dismissible menu that grows out of the bottom navigation's add button.
class CreateActionMenuRoute extends PopupRoute<CreateAction> {
  CreateActionMenuRoute({required this.anchor});

  final Offset anchor;
  static final Animatable<double> _optionScale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.3,
        end: 1.045,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 80,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.045,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 20,
    ),
  ]);

  @override
  Color get barrierColor => AppColors.secondaryDark.withValues(alpha: 0.55);

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => 'Close create menu';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 280);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final itemWidth = math.min(128.0, (width - 32) / 2);
        final spread = math.max(
          0.0,
          math.min(110.0, math.min(width * 0.24, (width - itemWidth) / 2 - 8)),
        );
        final finalTop = math.max(8.0, anchor.dy - 156);
        final motion = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return AnimatedBuilder(
          animation: motion,
          builder: (context, _) {
            Widget option({
              required double direction,
              required CreateAction action,
              required String label,
              required IconData icon,
              required Color color,
              required Color iconColor,
            }) {
              return Positioned(
                left:
                    anchor.dx -
                    itemWidth / 2 +
                    direction * spread * motion.value,
                top: lerpDouble(anchor.dy - 40, finalTop, motion.value),
                width: itemWidth,
                child: Opacity(
                  opacity: motion.value,
                  child: Transform.scale(
                    scale: _optionScale.transform(animation.value),
                    child: _CreateOption(
                      label: label,
                      icon: icon,
                      color: color,
                      iconColor: iconColor,
                      onTap: () => Navigator.of(context).pop(action),
                    ),
                  ),
                ),
              );
            }

            return Stack(
              clipBehavior: Clip.none,
              children: [
                option(
                  direction: -1,
                  action: CreateAction.group,
                  label: 'Create Group',
                  icon: Iconsax.profile_2user5,
                  color: AppColors.primaryNavy,
                  iconColor: Colors.white,
                ),
                option(
                  direction: 1,
                  action: CreateAction.trip,
                  label: 'Plan a Trip',
                  icon: Iconsax.send_25,
                  color: AppColors.semanticYellow,
                  iconColor: AppColors.secondaryDark,
                ),
                Positioned(
                  left: anchor.dx - 23,
                  top: anchor.dy - 23,
                  child: Semantics(
                    button: true,
                    label: 'Close create menu',
                    child: GestureDetector(
                      key: const ValueKey('close-create-menu'),
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 46,
                        height: 46,
                        decoration: const BoxDecoration(
                          color: AppColors.secondaryDark,
                          shape: BoxShape.circle,
                        ),
                        child: Transform.rotate(
                          angle: math.pi / 4 * motion.value,
                          child: const Icon(
                            Iconsax.add,
                            color: Colors.white,
                            size: 26,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _CreateOption extends StatelessWidget {
  const _CreateOption({
    required this.label,
    required this.icon,
    required this.color,
    required this.iconColor,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: GestureDetector(
      key: ValueKey('create-action-$label'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.secondaryDark, width: 2.5),
            ),
            child: Center(child: AppIcon(icon, size: 29, color: iconColor)),
          ),
          const SizedBox(height: 7),
          Container(
            constraints: const BoxConstraints(minHeight: 29),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFDCE8F7),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: AppColors.secondaryDark, width: 2),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: AppTypography.titleMedium.copyWith(
                  color: AppColors.secondaryDark,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
