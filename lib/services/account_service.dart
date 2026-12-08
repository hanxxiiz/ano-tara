import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A problem the user can fix, with a message that is safe to show.
class AccountException implements Exception {
  const AccountException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The editable part of the signed-in user's profile.
class PersonalInfo {
  const PersonalInfo({
    required this.firstName,
    required this.lastName,
    required this.username,
    this.avatarUrl,
  });

  final String firstName;
  final String lastName;
  final String username;

  /// A full URL ready to display, or null for the default avatar.
  final String? avatarUrl;
}

/// A new profile photo picked from the device.
class AvatarUpload {
  const AvatarUpload({required this.bytes, required this.extension});

  final Uint8List bytes;

  /// "jpg", "png" or "webp".
  final String extension;

  String get contentType =>
      extension == 'jpg' ? 'image/jpeg' : 'image/$extension';
}

/// Settings > Personal Information / Account and Security / Log Out.
///
/// Every change goes through Supabase Auth or the database, which re-check
/// it. This class only turns their errors into friendly messages.
class AccountService {
  AccountService([SupabaseClient? client]) : _clientOverride = client;

  final SupabaseClient? _clientOverride;

  SupabaseClient get _client => _clientOverride ?? Supabase.instance.client;

  static const _avatarBucket = 'profile-avatars';
  static const _pendingEmailChangeKey = 'pending_email_change';

  /// Called by AuthGate after Supabase processes the email-change link.
  /// Returns true only after the signed-in user's email matches the requested
  /// address, so opening the request email alone never looks like success.
  static Future<bool> consumeConfirmedEmailChange() async {
    final currentEmail = Supabase.instance.client.auth.currentUser?.email;
    if (currentEmail == null) return false;

    final preferences = await SharedPreferences.getInstance();
    final pendingEmail = preferences.getString(_pendingEmailChangeKey);
    if (pendingEmail == null ||
        pendingEmail.trim().toLowerCase() != currentEmail.trim().toLowerCase()) {
      return false;
    }

    await preferences.remove(_pendingEmailChangeKey);
    return true;
  }

  User get _user {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw const AccountException('Your session has ended. Log in again.');
    }
    return user;
  }

  String? get currentEmail => _client.auth.currentUser?.email;

  Future<PersonalInfo> loadPersonalInfo() async {
    final user = _user;
    final meta = user.userMetadata ?? const {};
    Map<String, dynamic>? row;
    try {
      row = await _client
          .from('profiles')
          .select('first_name,last_name,username,avatar_url')
          .eq('id', user.id)
          .maybeSingle();
    } catch (e) {
      debugPrint('Profile row unavailable, using sign-up details: $e');
    }
    String pick(String key) =>
        (row?[key] ?? meta[key] ?? '').toString().trim();
    return PersonalInfo(
      firstName: pick('first_name'),
      lastName: pick('last_name'),
      username: pick('username'),
      avatarUrl: _publicAvatarUrl(row?['avatar_url'] ?? meta['avatar_url']),
    );
  }

  /// Saves name, username and (optionally) a new photo.
  Future<PersonalInfo> savePersonalInfo({
    required String firstName,
    required String lastName,
    required String username,
    AvatarUpload? photo,
  }) async {
    final user = _user;
    String? storedAvatar;
    String? displayAvatar;
    if (photo != null) {
      final path =
          '${user.id}/avatar-${DateTime.now().millisecondsSinceEpoch}.${photo.extension}';
      try {
        await _client.storage
            .from(_avatarBucket)
            .uploadBinary(
              path,
              photo.bytes,
              fileOptions: FileOptions(
                contentType: photo.contentType,
                upsert: true,
              ),
            );
      } catch (e) {
        debugPrint('Avatar upload failed: $e');
        throw const AccountException(
          "We couldn't upload that photo. Use a JPG, PNG or WEBP under 5 MB.",
        );
      }
      storedAvatar = path;
      displayAvatar = _publicAvatarUrl(path);
    }

    final changes = <String, dynamic>{
      'first_name': firstName,
      'last_name': lastName,
      'username': username.toLowerCase(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'avatar_url': ?storedAvatar,
    };
    try {
      await _client.from('profiles').update(changes).eq('id', user.id);
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        throw const AccountException('That username is already taken.');
      }
      debugPrint('Profile update failed: $e');
      throw const AccountException(
        "We couldn't save your changes. Please try again.",
      );
    }

    // Keep the sign-in details in sync: the Profile header reads them.
    try {
      await _client.auth.updateUser(
        UserAttributes(
          data: {
            'first_name': firstName,
            'last_name': lastName,
            'username': username.toLowerCase(),
            'avatar_url': ?displayAvatar,
          },
        ),
      );
    } catch (e) {
      debugPrint('Auth metadata sync skipped: $e');
    }
    return loadPersonalInfo();
  }

  /// Supabase sends the required email confirmation(s). With Secure email
  /// change enabled, both the current and new addresses must be confirmed.
  Future<void> changeEmail(String newEmail) async {
    _user;
    try {
      await _client.auth.updateUser(
        UserAttributes(email: newEmail),
        emailRedirectTo: 'io.supabase.anotara://email-change-callback/',
      );
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_pendingEmailChangeKey, newEmail.trim());
    } on AuthException catch (e) {
      debugPrint('Email change failed: $e');
      final msg = e.message.toLowerCase();
      if (msg.contains('already') || msg.contains('registered')) {
        throw const AccountException(
          'That email is already used by another account.',
        );
      }
      if (msg.contains('invalid')) {
        throw const AccountException('Enter a valid email address.');
      }
      throw const AccountException(
        "We couldn't change your email. Please try again later.",
      );
    }
  }

  /// Checks the current password first, then sets the new one.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _verifyPassword(currentPassword);
    try {
      await _client.auth.updateUser(UserAttributes(password: newPassword));
    } on AuthException catch (e) {
      debugPrint('Password change failed: $e');
      final msg = e.message.toLowerCase();
      if (msg.contains('different') || msg.contains('same')) {
        throw const AccountException(
          'Your new password must be different from the current one.',
        );
      }
      if (msg.contains('weak') || msg.contains('characters')) {
        throw AccountException(e.message);
      }
      throw const AccountException(
        "We couldn't change your password. Please try again.",
      );
    }
  }

  /// Deletes the account (see migration 20261208090000_delete_account.sql),
  /// removes the photo files, and signs out on this device.
  Future<void> deleteAccount(String password) async {
    final user = _user;
    try {
      await _client.rpc(
        'anotara_delete_my_account',
        params: {'p_password': password},
      );
    } on PostgrestException catch (e) {
      debugPrint('Delete account failed: $e');
      if (e.hint == 'account:wrong_password') {
        throw const AccountException('Incorrect password. Please try again.');
      }
      if (e.hint == 'account:no_password') {
        throw AccountException(e.message);
      }
      throw const AccountException(
        "We couldn't delete your account. Please try again or contact support.",
      );
    }

    // Best effort: the account is already closed even if this fails.
    try {
      final files = await _client.storage
          .from(_avatarBucket)
          .list(path: user.id);
      if (files.isNotEmpty) {
        await _client.storage
            .from(_avatarBucket)
            .remove([for (final f in files) '${user.id}/${f.name}']);
      }
    } catch (e) {
      debugPrint('Avatar cleanup skipped: $e');
    }
    await _signOutLocally();
  }

  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } catch (e) {
      debugPrint('Server sign-out failed, signing out locally: $e');
      await _signOutLocally();
    }
  }

  Future<void> _signOutLocally() async {
    try {
      await _client.auth.signOut(scope: SignOutScope.local);
    } catch (e) {
      debugPrint('Local sign-out failed: $e');
    }
  }

  Future<void> _verifyPassword(String password) async {
    final email = _user.email;
    if (email == null) {
      throw const AccountException('This account has no email address.');
    }
    try {
      await _client.auth.signInWithPassword(email: email, password: password);
    } on AuthException catch (e) {
      debugPrint('Password check failed: $e');
      throw const AccountException('Your current password is incorrect.');
    }
  }

  String? _publicAvatarUrl(Object? value) {
    final avatar = value?.toString().trim();
    if (avatar == null || avatar.isEmpty) return null;
    final uri = Uri.tryParse(avatar);
    if (uri != null && uri.hasScheme) return avatar;
    return _client.storage
        .from(_avatarBucket)
        .getPublicUrl(avatar.replaceFirst(RegExp(r'^/+'), ''));
  }
}
