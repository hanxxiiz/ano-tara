import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_routes.dart';
import '../molecules/floating_messages_button.dart';
import 'app_bottom_navigation.dart';
import 'messages_shortcut_sheet.dart';

const _buttonSize = 62.0;
const _edgeGap = 16.0;
const _panelGap = 8.0;

class MessagingRouteObserver extends NavigatorObserver {
  final topRoute = ValueNotifier<String?>(null);

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    // The navigator may report its initial route during the layout's build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator != null) this.topRoute.value = topRoute.settings.name;
    });
  }
}

class FloatingMessagingLayout extends StatefulWidget {
  const FloatingMessagingLayout({
    super.key,
    required this.visible,
    required this.navigatorKey,
    required this.child,
  });

  /// Space scrollable screens leave below their last interactive item.
  static const contentClearance = _buttonSize + _edgeGap + _panelGap;
  final bool visible;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<FloatingMessagingLayout> createState() =>
      _FloatingMessagingLayoutState();
}

class _FloatingMessagingLayoutState extends State<FloatingMessagingLayout>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 200),
  );
  late final _progress = _animation.drive(
    CurveTween(curve: Curves.easeOutCubic),
  );
  final _panelFocus = FocusScopeNode();
  final _tapGroup = Object();
  late final _entry = OverlayEntry(builder: _buildLayout);
  bool _isOpen = false;
  bool _isExpanded = false;

  void _toggleExpanded() {
    _isExpanded = !_isExpanded;
    _entry.markNeedsBuild();
  }

  void _close() {
    if (!_isOpen) return;
    _panelFocus.unfocus();
    _isOpen = false;
    _entry.markNeedsBuild();
    _animation.reverse();
  }

  void _toggle() {
    if (_isOpen) {
      _close();
      return;
    }
    _isExpanded = false;
    _isOpen = true;
    _entry.markNeedsBuild();
    _animation.forward();
  }

  @override
  void didUpdateWidget(covariant FloatingMessagingLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry.markNeedsBuild();
    if (oldWidget.visible && !widget.visible) {
      _panelFocus.unfocus();
      _isOpen = false;
      _animation.reset();
    }
  }

  @override
  void dispose() {
    _entry.remove();
    _entry.dispose();
    _panelFocus.dispose();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);

  Widget _buildLayout(BuildContext context) => LayoutBuilder(builder: _layout);

  Widget _layout(BuildContext context, BoxConstraints viewport) {
    final media = MediaQuery.of(context);
    final safe = media.viewPadding;
    final right = safe.right + _edgeGap;
    final buttonBottom = safe.bottom + AppBottomNavigation.barHeight + _edgeGap;
    final panelBottom = math.max(
      buttonBottom + _buttonSize + _panelGap,
      media.viewInsets.bottom + _panelGap,
    );

    final availableWidth = viewport.maxWidth - right - safe.left - _edgeGap;
    final availableHeight =
        viewport.maxHeight - panelBottom - safe.top - _edgeGap;

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (widget.visible && availableWidth > 0 && availableHeight > 0)
          Positioned(
            right: right,
            bottom: panelBottom,
            child: AnimatedBuilder(
              animation: _animation,
              builder: (context, _) {
                if (_animation.isDismissed) {
                  return const SizedBox.shrink();
                }
                return IgnorePointer(
                  ignoring: !_isOpen,
                  child: ExcludeSemantics(
                    excluding: !_isOpen,
                    child: FadeTransition(
                      opacity: _progress,
                      child: ScaleTransition(
                        scale: _progress,
                        alignment: const Alignment(0.85, 1),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: availableWidth,
                            maxHeight: availableHeight,
                          ),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeInOutCubic,
                            width: _isExpanded ? 720 : 420,
                            height: _isExpanded
                                ? availableHeight
                                : math.min(460, viewport.maxHeight * .56),
                            child: TapRegion(
                              groupId: _tapGroup,
                              onTapOutside: (_) => _close(),
                              child: CallbackShortcuts(
                                bindings: {
                                  const SingleActivator(
                                    LogicalKeyboardKey.escape,
                                  ): _close,
                                },
                                child: FocusScope(
                                  node: _panelFocus,
                                  autofocus: _isOpen,
                                  child: MessagesShortcutPanel(
                                    onClose: _close,
                                    isExpanded: _isExpanded,
                                    onToggleExpanded: _toggleExpanded,
                                    navigator:
                                        widget.navigatorKey.currentState!,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        if (widget.visible)
          Positioned(
            right: right,
            bottom: buttonBottom,
            child: TapRegion(
              groupId: _tapGroup,
              child: FloatingMessagesButton(
                size: _buttonSize,
                isExpanded: _isOpen,
                onPressed: _toggle,
              ),
            ),
          ),
      ],
    );
  }
}

bool isMessagingTab(String? routeName) => switch (routeName) {
  AppRoutes.home ||
  AppRoutes.trips ||
  AppRoutes.groups ||
  AppRoutes.profile => true,
  _ => false,
};
