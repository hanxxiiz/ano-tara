import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../features/group_chat/presentation/state/group_messages_store.dart';

class FloatingMessagesButton extends StatefulWidget {
  final VoidCallback onPressed;
  final bool isExpanded;
  final bool showUnreadIndicator;
  final double size;

  const FloatingMessagesButton({
    super.key,
    required this.onPressed,
    this.isExpanded = false,
    this.showUnreadIndicator = true,
    this.size = 62.0,
  });

  @override
  State<FloatingMessagesButton> createState() => _FloatingMessagesButtonState();
}

class _FloatingMessagesButtonState extends State<FloatingMessagesButton> {
  final GroupMessagesStore _store = GroupMessagesStore.instance;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStoreChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _store.watchThreads();
      unawaited(_store.loadThreads(silent: true).catchError((_) {}));
    });
  }

  void _onStoreChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasUnread = widget.showUnreadIndicator && _store.hasAnyUnread;

    return Semantics(
      button: true,
      label: widget.isExpanded ? 'Close group messages' : 'Open group messages',
      expanded: widget.isExpanded,
      onTap: widget.onPressed,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _isPressed = true),
        excludeFromSemantics: true,
        onTapUp: (_) => setState(() => _isPressed = false),
        onTap: widget.onPressed,
        onTapCancel: () => setState(() => _isPressed = false),
        child: AnimatedScale(
          scale: _isPressed ? 0.92 : 1.0,
          duration: const Duration(milliseconds: 130),
          curve: Curves.easeOutCubic,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: _isPressed
                      ? AppColors.primaryNavy
                      : AppColors.secondaryDark,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.secondaryDark.withValues(alpha: 0.28),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Center(
                  child: Icon(
                    Icons.mail_rounded,
                    color: AppColors.white,
                    size: 28,
                  ),
                ),
              ),
              if (hasUnread)
                Positioned(
                  right: 3,
                  top: 3,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: AppColors.semanticYellow,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppColors.secondaryDark,
                        width: 2.0,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
