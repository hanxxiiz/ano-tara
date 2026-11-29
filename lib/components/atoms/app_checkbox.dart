import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';

enum AppCheckboxSize {
  standard,
  mini,
}

/// Checkbox atom matching the Atomic Design specification (Atoms.png):
/// - Clean white rounded square with 2.0px Ink (#0F0331) border
/// - Checked state shows a bold Ink checkmark with smooth pop/fade animation
/// - Supports Standard (28x28) and Mini (20x20) visual sizes while ensuring >= 44x44px touch target
/// - Smooth tactile press feedback
class AppCheckbox extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? label;
  final bool isEnabled;
  final AppCheckboxSize size;
  final Color activeBorderColor;
  final Color activeFillColor;
  final Color checkColor;

  const AppCheckbox({
    super.key,
    required this.value,
    this.onChanged,
    this.label,
    this.isEnabled = true,
    this.size = AppCheckboxSize.standard,
    this.activeBorderColor = AppColors.secondaryDark,
    this.activeFillColor = AppColors.white,
    this.checkColor = AppColors.secondaryDark,
  });

  @override
  State<AppCheckbox> createState() => _AppCheckboxState();
}

class _AppCheckboxState extends State<AppCheckbox> {
  bool _isPressed = false;

  bool get _canInteract => widget.isEnabled && widget.onChanged != null;

  void _handleTapDown(TapDownDetails details) {
    if (!_canInteract) return;
    setState(() => _isPressed = true);
  }

  void _handleTapCancel() {
    if (!_isPressed) return;
    setState(() => _isPressed = false);
  }

  void _handleTapUp(TapUpDetails details) {
    if (!_isPressed) return;
    setState(() => _isPressed = false);
  }

  void _handleTap() {
    if (!_canInteract) return;
    widget.onChanged?.call(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final isMini = widget.size == AppCheckboxSize.mini;
    final double boxSize = isMini ? 20.0 : 28.0;
    const double borderWidth = 2.0;
    final double borderRadius = isMini ? 5.5 : 8.0;
    final double checkIconSize = isMini ? 15.0 : 20.0;

    final Color borderColor =
        widget.isEnabled ? widget.activeBorderColor : AppColors.shayne;
    final Color fillColor = _isPressed
        ? AppColors.primaryNavyLight
        : (widget.value ? widget.activeFillColor : AppColors.white);

    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: boxSize,
      height: boxSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor,
          width: borderWidth,
        ),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutBack,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) {
          return ScaleTransition(
            scale: animation,
            child: FadeTransition(
              opacity: animation,
              child: child,
            ),
          );
        },
        child: widget.value
            ? Icon(
                Icons.check_rounded,
                key: const ValueKey('checked'),
                size: checkIconSize,
                color: widget.isEnabled ? widget.checkColor : AppColors.shayne,
              )
            : const SizedBox.shrink(key: ValueKey('unchecked')),
      ),
    );

    final Widget content = widget.label != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              box,
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  widget.label!,
                  style: AppTypography.bodySmall.copyWith(
                    color: widget.isEnabled
                        ? AppColors.secondaryDark
                        : AppColors.shayne,
                    fontWeight: FontWeight.w600,
                    fontSize: isMini ? 12.0 : 13.5,
                  ),
                ),
              ),
            ],
          )
        : Center(child: box);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _canInteract ? _handleTapDown : null,
      onTapUp: _canInteract ? _handleTapUp : null,
      onTapCancel: _canInteract ? _handleTapCancel : null,
      onTap: _canInteract ? _handleTap : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44.0, minHeight: 44.0),
        child: AnimatedScale(
          scale: _isPressed ? 0.94 : 1.0,
          duration: Duration(milliseconds: _isPressed ? 80 : 180),
          curve: _isPressed ? Curves.easeOutQuad : Curves.easeOutBack,
          child: content,
        ),
      ),
    );
  }
}
