import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../domain/trip_view_models.dart';
import '../widgets/trip_card_widgets.dart';
import '../widgets/historical_trip_layout.dart';

class CompletedTripScreen extends StatefulWidget {
  const CompletedTripScreen({
    super.key,
    required this.trip,
    this.canManage = true,
    this.showBackButton = false,
    this.onDelete,
  });

  final TripDetailData trip;
  final bool canManage;
  final bool showBackButton;
  final Future<bool> Function()? onDelete;

  @override
  State<CompletedTripScreen> createState() => _CompletedTripScreenState();
}

class _CompletedTripScreenState extends State<CompletedTripScreen> {
  late int _selectedDay = widget.trip.currentDay.clamp(
    1,
    widget.trip.totalDays,
  );

  @override
  Widget build(BuildContext context) => HistoricalTripLayout(
    trip: widget.trip,
    canManage: widget.canManage,
    showBackButton: widget.showBackButton,
    onDelete: widget.onDelete,
    statusCard: _buildDayCard(),
  );

  /// Navy Day Progress Card matching Figma 11.01 (Completed Trip).
  Widget _buildDayCard() {
    final trip = widget.trip;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: AppColors.primaryNavy,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.secondaryDark, width: 2.0),
        boxShadow: kTripHardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: RichText(
                  text: TextSpan(
                    children: [
                      TextSpan(
                        text: 'Day ',
                        style: AppTypography.h1.copyWith(
                          color: AppColors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 32,
                        ),
                      ),
                      TextSpan(
                        text: '$_selectedDay',
                        style: AppTypography.h1.copyWith(
                          color: AppColors.semanticYellow,
                          fontWeight: FontWeight.w800,
                          fontSize: 34,
                        ),
                      ),
                      TextSpan(
                        text: ' of ${trip.totalDays}',
                        style: AppTypography.h3.copyWith(
                          color: AppColors.white.withValues(alpha: 0.9),
                          fontWeight: FontWeight.w700,
                          fontSize: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const DashedCircleIconBadge(
                size: 56,
                child: Icon(
                  Icons.cloud_rounded,
                  color: AppColors.white,
                  size: 30,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 3 Yellow Progress Pills
          Row(
            children: List.generate(trip.totalDays, (index) {
              return Expanded(
                child: Container(
                  height: 10,
                  margin: EdgeInsets.only(
                    right: index < trip.totalDays - 1 ? 10 : 0,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.semanticYellow,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: AppColors.secondaryDark,
                      width: 1.4,
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 14),

          // 3 Day Selector Boxes
          Row(
            children: List.generate(trip.totalDays, (index) {
              final dayNum = index + 1;
              final isSelected = dayNum == _selectedDay;
              final dateLabel = index < trip.shortDayDates.length
                  ? trip.shortDayDates[index]
                  : 'Day $dayNum';

              return Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _selectedDay = dayNum),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: EdgeInsets.only(
                      right: index < trip.totalDays - 1 ? 10 : 0,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.semanticYellow
                          : AppColors.primaryNavyHover.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.secondaryDark
                            : AppColors.white.withValues(alpha: 0.8),
                        width: 1.5,
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'Day $dayNum',
                          style: AppTypography.caption.copyWith(
                            color: isSelected
                                ? AppColors.secondaryDark
                                : AppColors.white.withValues(alpha: 0.85),
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          dateLabel,
                          style: AppTypography.titleLarge.copyWith(
                            color: isSelected
                                ? AppColors.secondaryDark
                                : AppColors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 18),

          const DashedDivider(),
          const SizedBox(height: 12),

          Row(
            children: [
              const Icon(
                Iconsax.calendar_1,
                color: AppColors.semanticYellow,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                trip.fullDateRange,
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
