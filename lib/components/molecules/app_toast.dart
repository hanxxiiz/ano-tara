import 'dart:async';

import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../core/constants/app_colors.dart';
import '../atoms/app_icon.dart';

enum AppToastType { info, success, error }

/// Shows a toast at the top of the screen. It slides down into view, hides
/// itself after [duration], and can be swiped left or right to dismiss.
/// Showing a new toast replaces the one on screen.
void showAppToast(
  BuildContext context,
  String message, {
  AppToastType type = AppToastType.info,
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(milliseconds: 3200),
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  _AppToastController.current?.dismiss(animate: false);
  final controller = _AppToastController();
  final entry = OverlayEntry(
    builder: (_) => _AppToastHost(
      controller: controller,
      message: message,
      type: type,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    ),
  );
  controller._entry = entry;
  _AppToastController.current = controller;
  overlay.insert(entry);
}

/// Removes the toast on screen, if any.
void hideAppToast() => _AppToastController.current?.dismiss();

class _AppToastController {
  static _AppToastController? current;

  OverlayEntry? _entry;
  Future<void> Function()? _animateOut;

  Future<void> dismiss({bool animate = true}) async {
    final entry = _entry;
    if (entry == null) return;
    _entry = null;
    if (current == this) current = null;
    if (animate && _animateOut != null) await _animateOut!();
    entry.remove();
  }
}

class _AppToastHost extends StatefulWidget {
  const _AppToastHost({
    required this.controller,
    required this.message,
    required this.type,
    required this.duration,
    this.actionLabel,
    this.onAction,
  });

  final _AppToastController controller;
  final String message;
  final AppToastType type;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<_AppToastHost> createState() => _AppToastHostState();
}

class _AppToastHostState extends State<_AppToastHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    reverseDuration: const Duration(milliseconds: 220),
  );
  late final Animation<Offset> _slide =
      Tween(begin: const Offset(0, -1.4), end: Offset.zero).animate(
        CurvedAnimation(
          parent: _anim,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        ),
      );
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.controller._animateOut = () async {
      _timer?.cancel();
      if (mounted) await _anim.reverse();
    };
    _anim.forward();
    _timer = Timer(widget.duration, widget.controller.dismiss);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  (Color, IconData) get _badge => switch (widget.type) {
    AppToastType.info => (AppColors.primaryNavy, Iconsax.info_circle5),
    AppToastType.success => (AppColors.semanticGreen, Iconsax.tick_circle5),
    AppToastType.error => (AppColors.primaryOrange, Iconsax.danger5),
  };

  @override
  Widget build(BuildContext context) {
    final (color, icon) = _badge;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SlideTransition(
            position: _slide,
            child: Dismissible(
              key: const ValueKey('app-toast'),
              direction: DismissDirection.horizontal,
              onDismissed: (_) => widget.controller.dismiss(animate: false),
              child: Semantics(
                liveRegion: true,
                container: true,
                child: Material(
                  type: MaterialType.transparency,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.secondaryDark,
                        width: 2,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: AppColors.secondaryDark,
                          offset: Offset(0, 4),
                          blurRadius: 0,
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: AppIcon(icon, size: 18, color: AppColors.white),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            widget.message,
                            style: const TextStyle(
                              fontFamily: 'OpenSans',
                              color: AppColors.secondaryDark,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                        ),
                        if (widget.actionLabel != null) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.primaryOrange,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              minimumSize: const Size(44, 36),
                            ),
                            onPressed: () {
                              widget.onAction?.call();
                              widget.controller.dismiss();
                            },
                            child: Text(
                              widget.actionLabel!,
                              style: const TextStyle(
                                fontFamily: 'Urbanist',
                                fontSize: 14,
                                color: AppColors.primaryOrange,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
