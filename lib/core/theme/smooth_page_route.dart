import 'slide_page_route.dart';

/// Kept for existing call sites. Uses the app-wide horizontal slide: in from
/// the right on push, back out to the right on pop.
class SmoothPageRoute<T> extends SlidePageRoute<T> {
  SmoothPageRoute({
    required super.page,
    super.settings,
    // Durations are fixed by [SlidePageRoute] so every screen moves alike.
    Duration? duration,
    Duration? reverseDuration,
  });
}
