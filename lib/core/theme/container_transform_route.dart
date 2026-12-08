import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'slide_page_route.dart';

/// Material hierarchical (parent to child) transition: the tapped item grows
/// from its place in the list into the full screen, and shrinks back into it
/// when the screen is popped.
///
/// Use [containerTransformRoute] to build one from the tapped item's context.
class ContainerTransformPageRoute<T> extends PageRouteBuilder<T> {
  ContainerTransformPageRoute({
    required Widget page,
    required Rect sourceRect,
    double sourceRadius = 16,
    Color containerColor = Colors.white,
    super.settings,
  }) : super(
         transitionDuration: const Duration(milliseconds: 300),
         reverseTransitionDuration: const Duration(milliseconds: 250),
         pageBuilder: (_, _, _) => page,
         transitionsBuilder: (context, animation, secondaryAnimation, child) =>
             _ContainerTransform(
               animation: animation,
               sourceRect: sourceRect,
               sourceRadius: sourceRadius,
               containerColor: containerColor,
               child: child,
             ),
       );
}

/// Builds a [ContainerTransformPageRoute] that grows out of the widget whose
/// [itemContext] is given. Falls back to the app's slide when the item's
/// position can't be measured.
Route<T> containerTransformRoute<T>(
  BuildContext itemContext, {
  required Widget page,
  double radius = 16,
  Color containerColor = Colors.white,
}) {
  final rect = _rectOf(itemContext);
  if (rect == null) return SlidePageRoute<T>(page: page);
  return ContainerTransformPageRoute<T>(
    page: page,
    sourceRect: rect,
    sourceRadius: radius,
    containerColor: containerColor,
  );
}

/// The item's rect in the coordinates of the navigator it is pushed on.
Rect? _rectOf(BuildContext context) {
  if (!context.mounted) return null;
  final box = context.findRenderObject();
  final navigatorBox = Navigator.of(context).context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || !box.attached) return null;
  final origin = box.localToGlobal(
    Offset.zero,
    ancestor: navigatorBox is RenderBox ? navigatorBox : null,
  );
  return origin & box.size;
}

class _ContainerTransform extends StatelessWidget {
  const _ContainerTransform({
    required this.animation,
    required this.sourceRect,
    required this.sourceRadius,
    required this.containerColor,
    required this.child,
  });

  final Animation<double> animation;
  final Rect sourceRect;
  final double sourceRadius;
  final Color containerColor;
  final Widget child;

  // Container bounds and corners move on the emphasized curve.
  static const _boundsCurve = Curves.fastOutSlowIn;
  // The list behind is dimmed slightly while the item grows.
  static const _scrimMax = 0.32;
  // The new screen fades in after the container has started to grow.
  static const _contentFade = Interval(0.2, 0.6, curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final full = Offset.zero & constraints.biggest;
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, page) {
            final t = _boundsCurve.transform(animation.value);
            final rect = Rect.lerp(sourceRect, full, t)!;
            final radius = lerpDouble(sourceRadius, 0, t)!;
            final contentOpacity = _contentFade.transform(animation.value);
            return Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(
                        alpha: _scrimMax * animation.value * (1 - t),
                      ),
                    ),
                  ),
                ),
                Positioned.fromRect(
                  rect: rect,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: ColoredBox(
                      color: containerColor,
                      child: Opacity(
                        opacity: contentOpacity,
                        // Lay the page out at full size and scale it to the
                        // container's width, so its layout never squeezes.
                        child: FittedBox(
                          fit: BoxFit.fitWidth,
                          alignment: Alignment.topCenter,
                          clipBehavior: Clip.hardEdge,
                          child: SizedBox.fromSize(
                            size: full.size,
                            child: page,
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
