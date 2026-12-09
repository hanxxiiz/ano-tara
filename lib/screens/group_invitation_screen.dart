import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../components/atoms/app_button.dart';
import '../components/invitation_hero_avatar.dart';
import '../components/invitation_tile.dart';
import '../components/molecules/app_toast.dart';
import '../components/organisms/app_top_bar.dart';
import '../features/groups/presentation/widgets/data/group_exceptions.dart';
import '../models/notification_models.dart';
import '../theme/app_theme.dart';
import '../core/theme/slide_page_route.dart';
import 'invitation_result_screen.dart';

/// Group Invitation detail screen matching the Figma design.
class GroupInvitationScreen extends StatelessWidget {
  const GroupInvitationScreen({
    super.key,
    required this.invitation,
    this.onRespond,
    this.submit,
    this.onViewGroup,
  });

  final InvitationItem invitation;
  final ValueChanged<InvitationStatus>? onRespond;

  /// Talks to the server. If it throws, the screen shows the message and stays.
  final Future<void> Function(InvitationStatus decision)? submit;

  /// Runs when "View Group" is tapped on the accepted screen. [context] belongs
  /// to that screen, so the callback can replace it with the group's page.
  final Future<void> Function(BuildContext context)? onViewGroup;

  static const Color darkNavy = Color(0xFF10052F);
  static const Color inkText = Color(0xFF0F0331);
  static const Color mutedText = Color(0xFF6E6880);
  static const Color orangeAccent = Color(0xFFE94B2B);
  static const Color coralPending = Color(0xFFE57458);

  Color _statusBadgeColor(InvitationStatus status) {
    switch (status) {
      case InvitationStatus.accepted:
        return InvitationTile.acceptedBg;
      case InvitationStatus.declined:
        return InvitationTile.declinedBg;
      case InvitationStatus.pending:
        return coralPending;
    }
  }

  Future<void> _handleRespond(
    BuildContext context,
    InvitationStatus decision,
  ) async {
    try {
      await submit?.call(decision);
    } catch (e) {
      if (!context.mounted) return;
      if (e is GroupQuotaException) {
        showAppToast(context, e.message, type: AppToastType.error);
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.toString())));
      return;
    }
    if (!context.mounted) return;
    onRespond?.call(decision);
    final accepted = decision == InvitationStatus.accepted;
    Navigator.of(context).pushReplacement(
      SlidePageRoute(
        page: Builder(
          builder: (resultContext) => InvitationResultScreen(
            invitationType: InvitationType.group,
            accepted: accepted,
            targetName: invitation.title,
            onPrimaryAction: accepted && onViewGroup != null
                ? () => onViewGroup!(resultContext)
                : null,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPending = invitation.status == InvitationStatus.pending;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: const AppTopBar(title: 'Group Invitation'),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Centered Hero Avatar + Mail Badge
                    Center(
                      child: InvitationHeroAvatar(
                        badgeIcon: Icons.mark_email_unread_rounded,
                        imageUrl: invitation.inviterAvatarUrl,
                        size: 98,
                      ),
                    ),
                    const SizedBox(height: 14),

                    // "You're invited!" Heading
                    const Text(
                      "You're invited!",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppFonts.urbanist,
                        color: inkText,
                        fontSize: 25,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Centered rich-text subtitle
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text.rich(
                        TextSpan(
                          style: const TextStyle(
                            fontFamily: AppFonts.openSans,
                            color: Color(0xFF3E3752),
                            fontSize: 13,
                            height: 1.4,
                          ),
                          children: [
                            TextSpan(
                              text: invitation.inviterName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: inkText,
                              ),
                            ),
                            TextSpan(
                              text:
                                  ' (${invitation.displayHandle}) wants you to join their group and start planning adventures together.',
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Group Details Card
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: darkNavy, width: 2),
                        boxShadow: const [
                          BoxShadow(
                            color: darkNavy,
                            offset: Offset(0, 4),
                            blurRadius: 0,
                          ),
                        ],
                      ),
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Card Header: Orange Icon + Group Name + "GROUP DETAILS"
                          Row(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: orangeAccent,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Center(
                                  child: Icon(
                                    Iconsax.profile_2user,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      invitation.title,
                                      style: const TextStyle(
                                        fontFamily: AppFonts.urbanist,
                                        color: inkText,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    const Text(
                                      'GROUP DETAILS',
                                      style: TextStyle(
                                        fontFamily: AppFonts.openSans,
                                        color: mutedText,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: Color(0xFFE4E2EC),
                          ),
                          const SizedBox(height: 14),

                          // Key-Value Metadata Rows
                          _DetailRow(
                            label: 'Organizer',
                            value: invitation.displayOrganizer,
                          ),
                          const SizedBox(height: 12),
                          _DetailRow(
                            label: 'Members',
                            value: '${invitation.memberCount} members',
                          ),
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              const SizedBox(
                                width: 105,
                                child: Text(
                                  'Your status',
                                  style: TextStyle(
                                    fontFamily: AppFonts.openSans,
                                    color: mutedText,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              Container(
                                constraints: const BoxConstraints(minWidth: 84),
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: _statusBadgeColor(invitation.status),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  invitation.status.label,
                                  style: const TextStyle(
                                    fontFamily: AppFonts.openSans,
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
            // Buttons sit at the bottom edge, outside the scrolling content.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isPending) ...[
                    AppButton(
                      text: 'Accept Invitation',
                      variant: AppButtonVariant.primaryNavy,
                      customHeight: 48,
                      borderRadius: 14,
                      onPressed: () =>
                          _handleRespond(context, InvitationStatus.accepted),
                    ),
                    const SizedBox(height: 10),
                    AppButton(
                      text: 'Decline',
                      variant: AppButtonVariant.secondary,
                      customHeight: 48,
                      borderRadius: 14,
                      onPressed: () =>
                          _handleRespond(context, InvitationStatus.declined),
                    ),
                  ] else
                    AppButton(
                      text: 'Back to Invitations',
                      variant: AppButtonVariant.primaryNavy,
                      customHeight: 48,
                      borderRadius: 14,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 105,
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: AppFonts.openSans,
              color: Color(0xFF6E6880),
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontFamily: AppFonts.urbanist,
              color: Color(0xFF0F0331),
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}
