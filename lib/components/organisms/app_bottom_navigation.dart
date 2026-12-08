import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '../../app_routes.dart';
import '../../core/constants/app_colors.dart';
import '../molecules/app_navigation_item.dart';

enum AppTab { home, trips, create, groups, profile }

RectTween _fixedNavigationRectTween(Rect? begin, Rect? end) {
  final rect = begin ?? end;
  return RectTween(begin: rect, end: rect);
}

/// O01 Bottom Navigation Bar organism built from AppNavigationItem molecules.
/// Selected / Pressed tab uses AppColors.primaryNavy (#144885) and unselected uses AppColors.shayne (#868097).
/// Features smooth scale and press feedback.
class AppBottomNavigation extends StatefulWidget {
  static const barHeight = 65.2;
  static const _borderWidth = 1.2;

  final int currentIndex;
  final VoidCallback? onCreateTrip;

  const AppBottomNavigation({
    super.key,
    required this.currentIndex,
    this.onCreateTrip,
  });

  @override
  State<AppBottomNavigation> createState() => _AppBottomNavigationState();
}

class _AppBottomNavigationState extends State<AppBottomNavigation> {
  bool _isCreatePressed = false;

  void _selectTab(AppTab tab) {
    final navigator = Navigator.of(context);
    if (tab == AppTab.home) {
      if (widget.currentIndex != AppTab.home.index) {
        if (navigator.canPop()) {
          navigator.popUntil(
            (route) => route.settings.name == AppRoutes.home || route.isFirst,
          );
        } else {
          navigator.pushNamed(AppRoutes.home);
        }
      }
      return;
    }
    if (tab == AppTab.create && widget.onCreateTrip != null) {
      widget.onCreateTrip!();
      return;
    }
    final route = switch (tab) {
      AppTab.home => AppRoutes.home,
      AppTab.trips => AppRoutes.trips,
      AppTab.create => AppRoutes.createTrip,
      AppTab.groups => AppRoutes.groups,
      AppTab.profile => AppRoutes.profile,
    };
    if (ModalRoute.of(context)?.settings.name != route) {
      navigator.pushNamed(route);
    }
  }

  Future<void> _handleCreateTapUp() async {
    if (!_isCreatePressed) {
      setState(() => _isCreatePressed = true);
    }
    _selectTab(AppTab.create);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (mounted) {
      setState(() => _isCreatePressed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: 'app-bottom-navigation',
      createRectTween: _fixedNavigationRectTween,
      transitionOnUserGestures: true,
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.white,
          border: Border(
            top: BorderSide(
              color: Color(0xFFE8E6E3),
              width: AppBottomNavigation._borderWidth,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height:
                AppBottomNavigation.barHeight -
                AppBottomNavigation._borderWidth,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                AppNavigationItem(
                  icon: Iconsax.home_15,
                  label: 'Home',
                  isSelected: widget.currentIndex == 0,
                  onTap: () => _selectTab(AppTab.home),
                ),
                AppNavigationItem(
                  icon: Iconsax.send_25,
                  label: 'Trips',
                  isSelected: widget.currentIndex == 1,
                  onTap: () => _selectTab(AppTab.trips),
                ),
                _buildCreateItem(),
                AppNavigationItem(
                  icon: Iconsax.profile_2user5,
                  label: 'Groups',
                  isSelected: widget.currentIndex == 3,
                  onTap: () => _selectTab(AppTab.groups),
                ),
                AppNavigationItem(
                  icon: Iconsax.user5,
                  label: 'Profile',
                  isSelected: widget.currentIndex == 4,
                  onTap: () => _selectTab(AppTab.profile),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCreateItem() {
    final isSelected =
        widget.currentIndex == AppTab.create.index || _isCreatePressed;
    return Expanded(
      child: Center(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _isCreatePressed = true),
          onTapUp: (_) => _handleCreateTapUp(),
          onTapCancel: () => setState(() => _isCreatePressed = false),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44.0, minHeight: 44.0),
            child: AnimatedScale(
              scale: _isCreatePressed ? 0.90 : (isSelected ? 1.06 : 1.0),
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primaryNavy
                      : AppColors.secondaryDark,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Iconsax.add,
                  color: AppColors.white,
                  size: 26,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
