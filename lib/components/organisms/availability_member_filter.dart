import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../../models/group_models.dart';
import '../atoms/app_avatar.dart';

/// Filter pill for the Availability tab (05.04). Shows "All" when every
/// member is included, otherwise the initials of the selected members.
class AvailabilityFilterChip extends StatelessWidget {
  final List<GroupMember> selected;
  final bool isAll;
  final bool isOpen;
  final VoidCallback onTap;

  const AvailabilityFilterChip({
    super.key,
    required this.selected,
    required this.isAll,
    required this.isOpen,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final summary = isAll
        ? 'all members'
        : selected.isEmpty
        ? 'no members'
        : '${selected.length} members';

    return Semantics(
      container: true,
      button: true,
      expanded: isOpen,
      onTap: onTap,
      label: 'Filter availability, showing $summary',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Container(
            constraints: const BoxConstraints(minWidth: 102, minHeight: 28),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.secondaryLight,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: AppColors.secondaryDark, width: 2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Iconsax.setting_4,
                  size: 15,
                  color: AppColors.secondaryDark,
                ),
                const SizedBox(width: 8),
                if (isAll || selected.isEmpty)
                  Text(
                    isAll ? 'All' : 'None',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.secondaryDark,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  )
                else
                  AppInitialsTokenRow(
                    names: [for (final m in selected) m.name],
                    maxVisible: 3,
                    size: 20,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Checklist of members whose availability feeds the heat map.
/// Selected rows get a grey fill and a navy marker on the left.
class AvailabilityMemberFilterPanel extends StatelessWidget {
  final List<GroupMember> members;
  final Set<String> selectedIds;
  final ValueChanged<GroupMember> onToggle;

  const AvailabilityMemberFilterPanel({
    super.key,
    required this.members,
    required this.selectedIds,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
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
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < members.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            _MemberRow(
              member: members[i],
              isSelected: selectedIds.contains(members[i].id),
              onTap: () => onToggle(members[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  final GroupMember member;
  final bool isSelected;
  final VoidCallback onTap;

  const _MemberRow({
    required this.member,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      checked: isSelected,
      label: member.isCurrentUser ? '${member.name} (you)' : member.name,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(
          children: [
            // Navy marker on selected rows.
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 3,
              height: 40,
              decoration: BoxDecoration(
                color: isSelected ? AppColors.primaryNavy : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.secondaryLight
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isSelected
                        ? AppColors.secondaryDark
                        : Colors.transparent,
                    width: 1,
                  ),
                ),
                child: Row(
                  children: [
                    AppInitialsTokenRow(
                      names: [member.name],
                      maxVisible: 1,
                      size: 28,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        member.name,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.secondaryDark,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    _Checkbox(isChecked: isSelected),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Checkbox extends StatelessWidget {
  final bool isChecked;

  const _Checkbox({required this.isChecked});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
      ),
      child: isChecked
          ? const Icon(Icons.check, size: 15, color: AppColors.secondaryDark)
          : null,
    );
  }
}
