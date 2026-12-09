import 'package:flutter/material.dart';

/// Centered circular inviter avatar with a tilted bottom-right
/// icon badge, matching the Group Invitation and Trip Invitation Figma designs.
class InvitationHeroAvatar extends StatelessWidget {
  const InvitationHeroAvatar({
    super.key,
    required this.badgeIcon,
    this.size = 112,
    this.imageUrl,
  });

  final IconData badgeIcon;
  final double size;
  final String? imageUrl;

  static const Color _darkNavy = Color(0xFF10052F);
  static const Color _avatarBg = Color(0xFF144885);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size + 16,
      height: size + 12,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // Inviter photo or generic user icon.
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: _avatarBg,
              shape: BoxShape.circle,
              border: Border.all(color: _darkNavy, width: 3.0),
            ),
            child: ClipOval(
              child: imageUrl != null && imageUrl!.trim().isNotEmpty
                  ? Image.network(
                      imageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.person,
                        color: Colors.white,
                        size: size * .6,
                      ),
                    )
                  : Icon(Icons.person, color: Colors.white, size: size * .6),
            ),
          ),

          // Tilted bottom-right badge
          Positioned(
            right: 0,
            bottom: 0,
            child: Transform.rotate(
              angle: 0.16,
              child: Container(
                width: 44,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _darkNavy, width: 2.4),
                  boxShadow: const [
                    BoxShadow(
                      color: _darkNavy,
                      offset: Offset(0, 3),
                      blurRadius: 0,
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(badgeIcon, size: 18, color: _darkNavy),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
