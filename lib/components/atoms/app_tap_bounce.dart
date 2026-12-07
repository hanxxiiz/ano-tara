import 'package:flutter/material.dart';

/// Gives any tappable surface the same press feedback as [AppButton]: a quick
/// shrink and 2px drop while pressed, then a springy release before [onTap]
/// fires.
///
/// [builder] receives whether the surface is pressed so callers can also
/// shorten their hard shadow (4px -> 2px), matching the button.
class AppTapBounce extends StatefulWidget {
  const AppTapBounce({
    super.key,
    required this.builder,
    this.onTap,
    this.semanticLabel,
  });

  final Widget Function(BuildContext context, bool pressed) builder;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  State<AppTapBounce> createState() => _AppTapBounceState();
}

class _AppTapBounceState extends State<AppTapBounce> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  Future<void> _handleTapUp(TapUpDetails _) async {
    _setPressed(true);
    // Brief hold so even a quick tap visibly shows the press.
    await Future<void>.delayed(const Duration(milliseconds: 110));
    _setPressed(false);
    if (mounted) widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      onTap: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _setPressed(true) : null,
        onTapUp: enabled ? _handleTapUp : null,
        onTapCancel: enabled ? () => _setPressed(false) : null,
        child: AnimatedScale(
          scale: _pressed ? 0.965 : 1.0,
          duration: Duration(milliseconds: _pressed ? 90 : 260),
          curve: _pressed ? Curves.easeOutQuad : Curves.elasticOut,
          child: AnimatedContainer(
            duration: Duration(milliseconds: _pressed ? 80 : 220),
            curve: Curves.easeOutBack,
            transform: Matrix4.translationValues(0, _pressed ? 2.0 : 0.0, 0),
            child: widget.builder(context, _pressed),
          ),
        ),
      ),
    );
  }
}
