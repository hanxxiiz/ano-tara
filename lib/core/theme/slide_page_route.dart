import 'package:flutter/material.dart';

const _slideCurve = Curves.easeInOutCubic;

/// Horizontal push transition. Set [slideRight] to move both pages right on
/// push and left on pop.
class SlidePageRoute<T> extends PageRouteBuilder<T> {
  SlidePageRoute({
    required Widget page,
    this.slideRight = false,
    super.settings,
  }) : super(
         transitionDuration: const Duration(milliseconds: 320),
         reverseTransitionDuration: const Duration(milliseconds: 280),
         pageBuilder: (_, _, _) => page,
         transitionsBuilder: (context, animation, secondaryAnimation, child) =>
             SlideTransition(
               position: animation.drive(
                 Tween(
                   begin: Offset(slideRight ? -1 : 1, 0),
                   end: Offset.zero,
                 ).chain(CurveTween(curve: _slideCurve)),
               ),
               child: child,
             ),
       );

  final bool slideRight;

  /// Moves the page underneath in the same direction.
  @override
  DelegatedTransitionBuilder? get delegatedTransition => slideRight
      ? (context, animation, secondaryAnimation, allowSnapshotting, child) =>
            _slideOutgoingPage(secondaryAnimation, child, 0.3)
      : slideOutgoingPage;
}

/// Vertical transition for flows that open on top of a screen, like Create
/// Group: the page slides up from the bottom and slides back down when it
/// closes. The page underneath stays still.
class SlideUpPageRoute<T> extends PageRouteBuilder<T> {
  SlideUpPageRoute({required Widget page, super.settings})
    : super(
        transitionDuration: const Duration(milliseconds: 360),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, _, _) => page,
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            SlideTransition(
              position: animation.drive(
                Tween(
                  begin: const Offset(0, 1),
                  end: Offset.zero,
                ).chain(CurveTween(curve: _slideCurve)),
              ),
              child: child,
            ),
      );
}

/// Same slide for every [MaterialPageRoute], set in the app theme so screens
/// pushed without [SlidePageRoute] move the same way.
class SlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const SlidePageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 280);

  @override
  DelegatedTransitionBuilder? get delegatedTransition => slideOutgoingPage;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return SlideTransition(
      position: animation.drive(
        Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: _slideCurve)),
      ),
      child: child,
    );
  }
}

/// Slides the page under a [SlidePageRoute] off to the left as it is pushed.
Widget? slideOutgoingPage(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  bool allowSnapshotting,
  Widget? child,
) => _slideOutgoingPage(secondaryAnimation, child, -0.3);

Widget _slideOutgoingPage(
  Animation<double> secondaryAnimation,
  Widget? child,
  double offset,
) {
  return SlideTransition(
    position: secondaryAnimation.drive(
      Tween(
        begin: Offset.zero,
        end: Offset(offset, 0),
      ).chain(CurveTween(curve: _slideCurve)),
    ),
    child: child,
  );
}

/// Swaps two widgets in place with the same horizontal slide. A forward step
/// ([forward] true) enters from the right; a back step enters from the left.
class DirectionalSlideSwitcher extends StatelessWidget {
  const DirectionalSlideSwitcher({
    super.key,
    required this.forward,
    required this.child,
    this.duration = const Duration(milliseconds: 300),
  });

  final bool forward;
  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: _slideCurve,
        switchOutCurve: _slideCurve,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [...previous, ?current],
        ),
        transitionBuilder: (child, animation) {
          final entering = child.key == this.child.key;
          // Entering: forward comes from the right, back from the left.
          // Leaving: animation runs 1 -> 0, so the begin offset is where it
          // ends up: forward exits left, back exits right.
          final dx = entering == forward ? 1.0 : -1.0;
          return SlideTransition(
            position: Tween(
              begin: Offset(dx, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          );
        },
        child: child,
      ),
    );
  }
}

/// Route that appears and disappears without any animation. Used when
/// switching between the bottom navigation tabs.
class InstantPageRoute<T> extends PageRouteBuilder<T> {
  InstantPageRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => builder(context),
      );
}
