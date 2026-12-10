import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../data/itinerary_entry.dart';
import 'itinerary_widgets.dart';

/// Grey copy on the delete sheets (#635E6E).
const Color kItinerarySheetCopy = Color(0xFF635E6E);

/// Dashed "+ Add to Itinerary" tile under a day's entries (07.12).
class AddToItineraryTile extends StatelessWidget {
  final VoidCallback onTap;

  const AddToItineraryTile({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF666175);
    return Semantics(
      button: true,
      label: 'Add to Itinerary',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: CustomPaint(
          painter: const _DashedBorderPainter(
            color: AppColors.shayne,
            radius: 9,
          ),
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              color: AppColors.secondaryLight,
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Iconsax.add, size: 16, color: ink),
                const SizedBox(width: 8),
                Text(
                  'Add to Itinerary',
                  style: AppTypography.titleMedium.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + 4), paint);
        distance += 8;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}

/// Small lavender "Select" chip next to the Entries heading (07.12).
class ItinerarySelectChip extends StatelessWidget {
  final VoidCallback onTap;

  const ItinerarySelectChip({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Select entries',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Container(
            constraints: const BoxConstraints(minWidth: 75),
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              color: const Color(0xFFE7E0ED),
              borderRadius: BorderRadius.circular(5.5),
              border: Border.all(color: AppColors.secondaryDark),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Iconsax.tick_square,
                  size: 14,
                  color: AppColors.secondaryDark,
                ),
                const SizedBox(width: 6),
                Text(
                  'Select',
                  style: AppTypography.caption.copyWith(
                    color: AppColors.secondaryDark,
                    fontWeight: FontWeight.w600,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Round navy AI button floating over the entries list (07.12).
class ItineraryAiFab extends StatelessWidget {
  final VoidCallback onPressed;

  const ItineraryAiFab({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Generate with AI',
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          width: 73,
          height: 73,
          decoration: BoxDecoration(
            color: AppColors.secondaryDark,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.secondaryDark, width: 2.2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x80000000),
                offset: Offset(0, 8),
                blurRadius: 20,
              ),
            ],
          ),
          alignment: Alignment.center,
          child: const AppIcon(
            Iconsax.magic_star5,
            size: 30,
            color: AppColors.white,
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet confirming a deletion (07.14 / 07.15).
/// Resolves to `true` when the user taps Delete.
Future<bool> showDeleteEntriesSheet({
  required BuildContext context,
  required String title,
  required String message,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) =>
        _DeleteEntriesSheet(title: title, message: message),
  );
  return confirmed ?? false;
}

class _DeleteEntriesSheet extends StatelessWidget {
  final String title;
  final String message;

  const _DeleteEntriesSheet({required this.title, required this.message});

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        border: Border(
          top: BorderSide(color: AppColors.secondaryDark, width: 2),
          left: BorderSide(color: AppColors.secondaryDark, width: 2),
          right: BorderSide(color: AppColors.secondaryDark, width: 2),
        ),
      ),
      padding: EdgeInsets.fromLTRB(24, 14, 24, 28 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 45,
            height: 5,
            decoration: BoxDecoration(
              color: AppColors.secondaryDark,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: ItinerarySquareIconButton(
              icon: Icons.close_rounded,
              semanticLabel: 'Close',
              background: AppColors.white,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ),
          const AppIcon(
            Iconsax.warning_25,
            size: 80,
            color: AppColors.primaryOrange,
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTypography.h2.copyWith(
              color: AppColors.secondaryDark,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTypography.bodySmall.copyWith(
              color: kItinerarySheetCopy,
              fontWeight: FontWeight.w600,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 26),
          AppButton(
            text: 'Delete',
            variant: AppButtonVariant.primaryOrange,
            customHeight: 50,
            borderRadius: 16,
            onPressed: () => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: 16),
          AppButton(
            text: 'Cancel',
            variant: AppButtonVariant.secondary,
            customHeight: 50,
            borderRadius: 16,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
  }
}

/// Form label with an orange asterisk when [required] ("Title*").
class ItineraryFieldLabel extends StatelessWidget {
  final String text;
  final bool required;

  const ItineraryFieldLabel(this.text, {super.key, this.required = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(
        TextSpan(
          text: text,
          children: [
            if (required)
              const TextSpan(
                text: ' *',
                style: TextStyle(color: AppColors.primaryOrange),
              ),
          ],
        ),
        style: AppTypography.titleMedium.copyWith(
          color: AppColors.secondaryDark,
          fontWeight: FontWeight.w700,
          fontSize: 14,
        ),
      ),
    );
  }
}

IconData entryTypeIcon(ItineraryEntryType type) {
  switch (type) {
    case ItineraryEntryType.accommodation:
      return Iconsax.home_25;
    case ItineraryEntryType.activity:
      return Iconsax.sun_15;
    case ItineraryEntryType.dining:
      return Iconsax.reserve5;
  }
}

/// Accommodation / Activity / Dining option cards (07.16).
class EntryTypeSelector extends StatelessWidget {
  final ItineraryEntryType? selected;
  final ValueChanged<ItineraryEntryType> onChanged;

  const EntryTypeSelector({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final type in ItineraryEntryType.values) ...[
          if (type != ItineraryEntryType.values.first)
            const SizedBox(width: 14),
          Expanded(
            child: _TypeCard(
              type: type,
              selected: type == selected,
              onTap: () => onChanged(type),
            ),
          ),
        ],
      ],
    );
  }
}

class _TypeCard extends StatelessWidget {
  final ItineraryEntryType type;
  final bool selected;
  final VoidCallback onTap;

  const _TypeCard({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? AppColors.white : AppColors.secondaryDark;
    return Semantics(
      button: true,
      selected: selected,
      label: type.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 90,
          decoration: BoxDecoration(
            color: selected ? AppColors.secondaryDark : AppColors.white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: AppColors.secondaryDark, width: 2),
            boxShadow: const [
              BoxShadow(
                color: AppColors.secondaryDark,
                offset: Offset(0, 2),
                blurRadius: 0,
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(entryTypeIcon(type), size: 28, color: foreground),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  type.label,
                  style: AppTypography.titleMedium.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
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

class EntryLocationCard extends StatelessWidget {
  final String? placeName;
  final String? address;
  final double? rating;
  final VoidCallback? onChoose;

  final VoidCallback? onViewInMap;

  const EntryLocationCard({
    super.key,
    required this.placeName,
    required this.address,
    required this.rating,
    required this.onChoose,
    required this.onViewInMap,
  });

  @override
  Widget build(BuildContext context) {
    final hasPlace = placeName != null && placeName!.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 4),
            blurRadius: 0,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          hasPlace ? _buildPlace() : _buildEmpty(),
          const SizedBox(height: 12),
          AppButton(
            key: const ValueKey('entry-view-in-map'),
            text: 'View in Map',
            size: AppButtonSize.small,
            customHeight: 36,
            borderRadius: 11,
            isDisabled: onViewInMap == null,
            iconTrailing: const Icon(
              Iconsax.arrow_right_1,
              size: 16,
              color: AppColors.white,
            ),
            onPressed: onViewInMap,
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return CustomPaint(
      painter: const _DashedBorderPainter(color: AppColors.shayne, radius: 6),
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.fromLTRB(10, 10, 9, 10),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Location',
                    style: AppTypography.caption.copyWith(
                      color: AppColors.secondaryDark,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const AppIcon(
                        Iconsax.location5,
                        size: 14,
                        color: AppColors.primaryOrange,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'No Location Yet',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.secondaryDark,
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (onChoose != null) ...[
              const SizedBox(width: 8),
              _YellowButton(
                label: 'Add',
                semanticLabel: 'Add location',
                onTap: onChoose!,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPlace() {
    return Container(
      constraints: const BoxConstraints(minHeight: 62),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.secondaryDark, width: 1.5),
      ),
      padding: const EdgeInsets.fromLTRB(10, 10, 9, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  placeName!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleMedium.copyWith(
                    color: AppColors.secondaryDark,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                if ((address ?? '').isNotEmpty) ...[
                  const SizedBox(height: 6),
                  PlaceAddressLine(address: address!),
                ],
                if (rating != null) ...[
                  const SizedBox(height: 4),
                  PlaceRatingLine(rating: rating!),
                ],
              ],
            ),
          ),
          if (onChoose != null) ...[
            const SizedBox(width: 8),
            _YellowButton(
              label: 'Change',
              semanticLabel: 'Change location',
              onTap: onChoose!,
            ),
          ],
        ],
      ),
    );
  }
}

/// Orange pin + area, e.g. "Santa Fe, Bantayan".
class PlaceAddressLine extends StatelessWidget {
  final String address;
  final double size;

  const PlaceAddressLine({super.key, required this.address, this.size = 11});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        AppIcon(
          Iconsax.location5,
          size: size + 3,
          color: AppColors.primaryOrange,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            address,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.caption.copyWith(
              color: AppColors.slate,
              fontWeight: FontWeight.w600,
              fontSize: size,
            ),
          ),
        ),
      ],
    );
  }
}

/// Yellow star + "4.8 stars".
class PlaceRatingLine extends StatelessWidget {
  final double rating;
  final double size;

  const PlaceRatingLine({super.key, required this.rating, this.size = 11});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        AppIcon(
          Iconsax.star_15,
          size: size + 3,
          color: AppColors.semanticYellow,
        ),
        const SizedBox(width: 4),
        Text(
          '${rating.toStringAsFixed(1)} stars',
          style: AppTypography.caption.copyWith(
            color: AppColors.slate,
            fontWeight: FontWeight.w600,
            fontSize: size,
          ),
        ),
      ],
    );
  }
}

/// Place row used in the location sheets (07.17 – 07.19): navy icon tile,
/// name, area and rating. Tappable when [onTap] is set.
class PlaceCard extends StatelessWidget {
  final String name;
  final String address;
  final double? rating;
  final List<String> openingHours;
  final IconData icon;
  final bool highlighted;
  final VoidCallback? onTap;

  const PlaceCard({
    super.key,
    required this.name,
    required this.address,
    this.rating,
    this.openingHours = const [],
    this.icon = Iconsax.routing5,
    this.highlighted = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: highlighted ? AppColors.secondaryLight : AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 3),
            blurRadius: 0,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.secondaryDark,
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: AppIcon(icon, size: 24, color: AppColors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleMedium.copyWith(
                    color: AppColors.secondaryDark,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                if (address.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  PlaceAddressLine(address: address),
                ],
                if (openingHours.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.access_time,
                        size: 14,
                        color: AppColors.slate,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          openingHours.first,
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.slate,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return card;
    return Semantics(
      container: true,
      button: true,
      label: name,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: card,
      ),
    );
  }
}

class _YellowButton extends StatelessWidget {
  final String label;
  final String semanticLabel;
  final VoidCallback onTap;

  const _YellowButton({
    required this.label,
    required this.semanticLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // 44px tall hit area around the 24px button.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Container(
            width: 82,
            height: 24,
            decoration: BoxDecoration(
              color: AppColors.semanticYellow,
              borderRadius: BorderRadius.circular(5.25),
              border: Border.all(color: AppColors.secondaryDark, width: 1.5),
              boxShadow: const [
                BoxShadow(
                  color: AppColors.secondaryDark,
                  offset: Offset(0, 2),
                  blurRadius: 0,
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: AppTypography.titleMedium.copyWith(
                color: AppColors.secondaryDark,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
