import 'package:flutter/material.dart';
import 'package:anotara/components/molecules/app_toast.dart';
import 'package:iconsax/iconsax.dart';
import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../components/organisms/app_bottom_navigation.dart';
import '../../../../components/organisms/app_main_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../screens/view_trip_members_screen.dart';
import '../../data/trip_expense_repository.dart';
import '../../domain/trip_view_models.dart';
import 'styled_map_canvas.dart';
import 'trip_card_widgets.dart';
import 'trip_group_pill.dart';
import 'trip_attempt.dart' show isSupabaseInitialized;
import '../screens/trip_expenses_screen.dart';
import '../screens/trip_itinerary_readonly_screen.dart';
import '../screens/trip_map_screen.dart';
import '../screens/trip_members_screen.dart';

/// Shared layout for the two read-only trip overview destinations.
class HistoricalTripLayout extends StatefulWidget {
  const HistoricalTripLayout({
    super.key,
    required this.trip,
    required this.statusCard,
    required this.canManage,
    this.statusCardBuilder,
    this.showBackButton = false,
    this.expenseRepository,
    this.onDelete,
  });

  final TripDetailData trip;
  final Widget statusCard;
  final Widget Function(bool hasExpenses, VoidCallback onViewExpenses)?
  statusCardBuilder;
  final bool canManage;
  final bool showBackButton;
  final TripExpenseRepository? expenseRepository;
  final Future<bool> Function()? onDelete;

  @override
  State<HistoricalTripLayout> createState() => _HistoricalTripLayoutState();
}

class _HistoricalTripLayoutState extends State<HistoricalTripLayout> {
  late bool _hasExpenses = widget.trip.expenses.isNotEmpty;
  bool _expenseLoadFailed = false;

  @override
  void initState() {
    super.initState();
    if (widget.statusCardBuilder != null &&
        (widget.expenseRepository != null || isSupabaseInitialized())) {
      _loadExpenses();
    }
  }

  Future<void> _loadExpenses() async {
    setState(() => _expenseLoadFailed = false);
    try {
      final data = await (widget.expenseRepository ?? TripExpenseRepository())
          .load(widget.trip.id);
      if (mounted) setState(() => _hasExpenses = data.expenses.isNotEmpty);
    } catch (_) {
      if (mounted) setState(() => _expenseLoadFailed = true);
    }
  }

  void _viewExpenses() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TripExpensesScreen(
          trip: widget.trip,
          initialDay: 1,
          repository: widget.expenseRepository,
        ),
      ),
    );
  }

  void _showDeleteTripModal(TripDetailData trip) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          decoration: const BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(color: AppColors.secondaryDark, width: 2.0),
              left: BorderSide(color: AppColors.secondaryDark, width: 2.0),
              right: BorderSide(color: AppColors.secondaryDark, width: 2.0),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: AppColors.secondaryDark,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TripModalCloseButton(
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ),
                const Center(
                  child: Icon(
                    Iconsax.trash,
                    color: AppColors.primaryOrange,
                    size: 48,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Delete Trip',
                  textAlign: TextAlign.center,
                  style: AppTypography.h3.copyWith(
                    color: AppColors.secondaryDark,
                    fontWeight: FontWeight.w800,
                    fontSize: 22,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Are you sure you want to delete "${trip.title}"? This action cannot be undone.',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.shayne,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 22),
                AppButton(
                  text: 'Delete Trip',
                  variant: AppButtonVariant.destructive,
                  borderRadius: 16,
                  onPressed: () async {
                    final navigator = Navigator.of(context);
                    final route = ModalRoute.of(context);
                    Navigator.of(ctx).pop();
                    final deleted =
                        await (widget.onDelete?.call() ?? Future.value(true));
                    if (!deleted ||
                        !navigator.mounted ||
                        route?.isCurrent != true)
                      return;

                    navigator.maybePop();
                    if (!navigator.mounted) return;
                    showAppToast(
                      navigator.context,
                      '${trip.title} deleted.',
                      type: AppToastType.success,
                    );
                  },
                ),
                const SizedBox(height: 10),
                AppButton(
                  text: 'Cancel',
                  variant: AppButtonVariant.secondary,
                  borderRadius: 16,
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;

    return Scaffold(
      backgroundColor: AppColors.white,
      // AppMainTopBar already draws the shared light gray underline.
      appBar: AppMainTopBar(
        showBackButton: widget.showBackButton,
        onProfileTap: () => Navigator.of(context).maybePop(),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Hero Trip Card
              _buildHeroTripCard(trip),
              const SizedBox(height: 16),

              // 2. 2x2 Action Grid (Itinerary, Expenses, Members, Map)
              if (widget.canManage || !trip.isCancelled) ...[
                Row(
                  children: [
                    Expanded(
                      child: _OverviewActionCard(
                        title: 'Itinerary',
                        subtitle: 'View and\nmanage plans.',
                        icon: Iconsax.calendar_add5,
                        iconBgColor: AppColors.primaryNavy,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => TripItineraryReadOnlyScreen(
                                trip: trip,
                                initialDay: 1,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _OverviewActionCard(
                        title: 'Expenses',
                        subtitle: 'Track and split\ncosts.',
                        icon: Iconsax.wallet_25,
                        iconBgColor: AppColors.primaryOrange,
                        onTap: _viewExpenses,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _OverviewActionCard(
                        title: 'Members',
                        subtitle: 'See your travel\nbuddies.',
                        icon: Iconsax.profile_2user5,
                        iconBgColor: AppColors.semanticYellow,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => widget.canManage
                                  ? TripMembersScreen(trip: trip)
                                  : ViewTripMembersScreen(
                                      tripId: trip.id,
                                      isOrganizer: false,
                                    ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _OverviewActionCard(
                        title: 'Map',
                        subtitle: 'Keep everyone\nin sight.',
                        icon: Iconsax.map_15,
                        iconBgColor: const Color(0xFF524B6B),
                        isMuted: trip.isReadOnly,
                        onTap: trip.isReadOnly
                            ? null
                            : () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => TripMapScreen(trip: trip),
                                  ),
                                );
                              },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              widget.statusCardBuilder?.call(_hasExpenses, _viewExpenses) ??
                  widget.statusCard,
              if (_expenseLoadFailed)
                TextButton(
                  onPressed: _loadExpenses,
                  child: const Text('Could not load expenses. Tap to retry.'),
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: AppBottomNavigation(currentIndex: 1),
    );
  }

  Widget _buildHeroTripCard(TripDetailData trip) {
    final isCancelled = trip.isCancelled;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.secondaryDark, width: 2.0),
        boxShadow: kTripHardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Stylized Map Banner with Status Badge
          SizedBox(
            height: 76,
            width: double.infinity,
            child: Stack(
              children: [
                const Positioned.fill(
                  child: StyledMapCanvas(denseRoads: false),
                ),
                Positioned(
                  top: 14,
                  right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: isCancelled
                          ? AppColors.primaryOrange
                          : AppColors.semanticYellow,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: AppColors.secondaryDark,
                        width: 1.6,
                      ),
                    ),
                    child: Text(
                      trip.status.badgeLabel,
                      style: AppTypography.badge.copyWith(
                        color: isCancelled
                            ? AppColors.white
                            : AppColors.secondaryDark,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(
            height: 1.8,
            thickness: 1.8,
            color: AppColors.secondaryDark,
          ),

          // Trip Details Body
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title Row with Delete icon on the rightmost side
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (trip.groupName.trim().isNotEmpty) ...[
                            TripGroupPill(groupName: trip.groupName),
                            const SizedBox(height: 3),
                          ],
                          Text(
                            trip.title,
                            style: AppTypography.h2.copyWith(
                              color: AppColors.secondaryDark,
                              fontWeight: FontWeight.w800,
                              fontSize: 25,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (widget.canManage)
                      GestureDetector(
                        key: const Key('delete_trip_button'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _showDeleteTripModal(trip),
                        child: const Tooltip(
                          message: 'Delete Trip',
                          child: Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(
                              Iconsax.trash,
                              color: AppColors.primaryOrange,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),

                // Location + Member Initials Stack
                Row(
                  children: [
                    const Icon(
                      Iconsax.location,
                      color: AppColors.primaryOrange,
                      size: 16,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        trip.location,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.shayne,
                          fontSize: 12.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    TripInitialsAvatarStack(
                      initials: trip.memberInitials,
                      extraCount: trip.extraMemberCount,
                      size: 25,
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // ABOUT THIS TRIP Read-only Box
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 68),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.secondaryDark,
                      width: 1.6,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ABOUT THIS TRIP',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.shayne,
                          fontWeight: FontWeight.w700,
                          fontSize: 9.5,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        trip.about,
                        style: AppTypography.bodyMedium.copyWith(
                          color: AppColors.secondaryDark,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OverviewActionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconBgColor;
  final bool isMuted;
  final VoidCallback? onTap;

  const _OverviewActionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconBgColor,
    this.isMuted = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 12, 8, 12),
        decoration: BoxDecoration(
          color: isMuted ? const Color(0xFFEBEAEF) : AppColors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.secondaryDark, width: 2.0),
          boxShadow: kTripHardShadow,
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: iconBgColor,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Center(
                child: AppIcon(icon, color: AppColors.white, size: 24),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.titleMedium.copyWith(
                      color: isMuted
                          ? const Color(0xFF524B6B)
                          : AppColors.secondaryDark,
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5,
                      height: 1.15,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: AppTypography.caption.copyWith(
                      color: isMuted
                          ? const Color(0xFF6B657E)
                          : AppColors.carla,
                      fontSize: 10.5,
                      height: 1.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: isMuted
                  ? const Color(0xFF524B6B)
                  : AppColors.secondaryDark,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}
