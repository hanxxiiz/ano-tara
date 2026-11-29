import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../trips/data/trip_repository.dart';

enum EntryAddedAction { viewItinerary, addAnother }

/// "Added to Itinerary!" confirmation after saving a new entry (07.20).
/// Pops with an [EntryAddedAction]; the back gesture means Review Itinerary.
class EntryAddedScreen extends StatelessWidget {
  final ItineraryItemModel item;

  /// Day the entry was added to. Kept for callers; not shown in the design.
  final DateTime? date;

  const EntryAddedScreen({super.key, required this.item, this.date});

  @override
  Widget build(BuildContext context) {
    void finish(EntryAddedAction action) => Navigator.of(context).pop(action);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) finish(EntryAddedAction.viewItinerary);
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      children: [
                        const AppIcon(
                          Iconsax.verify5,
                          size: 120,
                          color: AppColors.primaryOrange,
                        ),
                        const SizedBox(height: 28),
                        Text(
                          'Added to Itinerary!',
                          textAlign: TextAlign.center,
                          style: AppTypography.h2.copyWith(
                            color: AppColors.secondaryDark,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${item.title} has been added to your plans for '
                          'the day.',
                          textAlign: TextAlign.center,
                          style: AppTypography.bodyMedium.copyWith(
                            color: AppColors.secondaryDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                child: Column(
                  children: [
                    AppButton(
                      text: 'Add More',
                      customHeight: 50,
                      borderRadius: 16,
                      onPressed: () => finish(EntryAddedAction.addAnother),
                    ),
                    const SizedBox(height: 14),
                    AppButton(
                      text: 'Review Itinerary',
                      variant: AppButtonVariant.secondary,
                      customHeight: 50,
                      borderRadius: 16,
                      onPressed: () => finish(EntryAddedAction.viewItinerary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
