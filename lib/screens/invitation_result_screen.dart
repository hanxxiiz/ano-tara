import 'package:flutter/material.dart';

import '../components/atoms/app_button.dart';
import '../components/molecules/success_animation.dart';
import '../models/notification_models.dart';
import '../theme/app_theme.dart';

/// Accepted and Declined result screens matching Figma:
/// - `04.04 · Group invitation — accepted success.png`
/// - `04.04 · Group invitation — accepted success-1.png` (Trip accepted)
/// - `04.05 · Group invitation — declined success.png`
/// - `04.08 · Trip invitation — declined success.png`
class InvitationResultScreen extends StatelessWidget {
  const InvitationResultScreen({
    super.key,
    required this.invitationType,
    required this.accepted,
    required this.targetName,
    this.onPrimaryAction,
  });

  final InvitationType invitationType;
  final bool accepted;
  final String targetName;
  final VoidCallback? onPrimaryAction;

  static const Color badgeOrange = Color(0xFFE24B27);
  static const Color inkColor = Color(0xFF0F0331);

  String get _title {
    if (accepted) {
      return invitationType == InvitationType.group
          ? 'Group Invitation Accepted'
          : 'Trip Invitation Accepted';
    }
    return invitationType == InvitationType.group
        ? 'Group Invitation Declined'
        : 'Invitation Declined';
  }

  String get _description {
    if (accepted) {
      if (invitationType == InvitationType.group) {
        return "You've successfully joined $targetName. You're now part of the group and can start planning trips together.";
      }
      return "You've successfully joined $targetName. Start sharing ideas, dreaming up adventures, and planning the perfect itinerary together.";
    }
    if (invitationType == InvitationType.group) {
      return "You've declined the invitation to $targetName. You won't be added to the group.";
    }
    return "You've declined the invitation to $targetName. Your response has been updated to Not Going.";
  }

  String get _buttonLabel {
    if (accepted) {
      return invitationType == InvitationType.group
          ? 'View Group'
          : 'View Trip';
    }
    return 'Back to Invitations';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(flex: 3),
              Center(
                child: accepted
                    ? const SuccessAnimation(width: 230)
                    : const SizedBox(
                        width: 142,
                        height: 142,
                        child: CustomPaint(
                          painter: _DeclinedBadgePainter(color: badgeOrange),
                        ),
                      ),
              ),
              const SizedBox(height: 36),
              Text(
                _title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: AppFonts.urbanist,
                  color: inkColor,
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  _description,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: AppFonts.openSans,
                    color: inkColor,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    height: 1.45,
                  ),
                ),
              ),
              const Spacer(flex: 3),
              AppButton(
                text: _buttonLabel,
                variant: AppButtonVariant.primaryNavy,
                customHeight: 52,
                borderRadius: 16,
                onPressed: onPrimaryAction ?? () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// Paints the solid terracotta circle with a bold white X mark
/// matching Figma `04.05` and `04.08`.
class _DeclinedBadgePainter extends CustomPainter {
  const _DeclinedBadgePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.47;

    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius, fillPaint);

    final crossPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.085
      ..strokeCap = StrokeCap.round;

    final offset = size.width * 0.16;
    canvas.drawLine(
      Offset(center.dx - offset, center.dy - offset),
      Offset(center.dx + offset, center.dy + offset),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx + offset, center.dy - offset),
      Offset(center.dx - offset, center.dy + offset),
      crossPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _DeclinedBadgePainter oldDelegate) =>
      oldDelegate.color != color;
}
