import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';

/// Top Navigation Bar organism matching Figma "Top Navigation Bar" variants (#1, #2, #3).
class AppTopBar extends StatelessWidget implements PreferredSizeWidget {
  final String? title;
  final String? subtitle;
  final bool showBackButton;
  final VoidCallback? onBackPressed;
  final List<Widget>? actions;
  final Widget? leading;
  final Color backgroundColor;
  final Color? foregroundColor;

  const AppTopBar({
    super.key,
    this.title,
    this.subtitle,
    this.showBackButton = true,
    this.onBackPressed,
    this.actions,
    this.leading,
    this.backgroundColor = AppColors.background,
    this.foregroundColor,
  });

  @override
  Size get preferredSize => const Size.fromHeight(56.0);

  @override
  Widget build(BuildContext context) {
    Widget? leadingWidget = leading;
    if (leadingWidget == null && showBackButton) {
      leadingWidget = ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44.0, minHeight: 44.0),
        child: IconButton(
          icon: Icon(
            Iconsax.arrow_left,
            color: foregroundColor ?? AppColors.secondaryDark,
            size: 22,
          ),
          onPressed: onBackPressed ?? () => Navigator.of(context).maybePop(),
          splashRadius: 22,
        ),
      );
    }

    return AppBar(
      backgroundColor: backgroundColor,
      elevation: 0,
      scrolledUnderElevation: 0,
      // Light gray divider under the bar, shared with every other top bar.
      shape: const Border(
        bottom: BorderSide(
          color: AppTypography.topBarDividerColor,
          width: AppTypography.topBarDividerThickness,
        ),
      ),
      leading: leadingWidget,
      titleSpacing: showBackButton ? 0 : 20,
      title: title != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title!,
                  style: AppTypography.topBarTitle.copyWith(
                    color: foregroundColor,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: AppTypography.bodySmall),
                ],
              ],
            )
          : null,
      actions: actions != null ? [...actions!, const SizedBox(width: 8)] : null,
    );
  }
}
