// lib/features/.../group_repository.dart  (v4, replace the whole file)
// Works wherever the file lives: it only imports group_exceptions.dart from
// the same folder.
//
// Changes from v3:
//  - groups now carry a displayable avatar link ('avatar_display_url')
//  - new uploads get a unique file name (so a changed photo is never stale)
//  - the old photo file is removed when a new one replaces it
//  - myGroups() uses two plain queries (the version you already pasted)

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'group_exceptions.dart';

/// A picked photo: raw bytes plus the file extension (jpg, png, ...).
typedef AvatarImage = ({Uint8List bytes, String ext});

class RedeemResult {
  final bool success;
  final String message;
  final String? groupId;
  final String? groupName;
  const RedeemResult(this.success, this.message, this.groupId, this.groupName);

  /// The redeem RPC reports an existing active membership as success.
  bool get alreadyMember =>
      success &&
      message.trim().toLowerCase() == 'you are already a group member.';
}

class GroupLeaveObligation {
  final String tripName;
  final String currency;
  final bool isOwed;
  final int expenseCount;
  final double amount;

  const GroupLeaveObligation({
    required this.tripName,
    required this.currency,
    required this.isOwed,
    required this.expenseCount,
    required this.amount,
  });

  factory GroupLeaveObligation.fromRow(Map<String, dynamic> row) =>
      GroupLeaveObligation(
        tripName: row['trip_name'] as String,
        currency: row['currency'] as String,
        isOwed: row['direction'] == 'owed',
        expenseCount: (row['expense_count'] as num).toInt(),
        amount: (row['amount'] as num).toDouble(),
      );
}

/// Raw database rows for one group. A mapper turns this into [GroupDetails].
class GroupBundle {
  final Map<String, dynamic> group; // includes 'avatar_display_url'
  final List<Map<String, dynamic>> members; // each has 'profile'
  final List<Map<String, dynamic>> trips;
  final String myUserId;
  final String myRole; // 'organizer' or 'member'
  const GroupBundle({
    required this.group,
    required this.members,
    this.trips = const [],
    required this.myUserId,
    required this.myRole,
  });
}

class GroupRepository {
  GroupRepository({SupabaseClient? client})
    : _db = client ?? Supabase.instance.client;
  final SupabaseClient _db;
  final _uuid = const Uuid();
  String get _uid => _db.auth.currentUser!.id;

  /// Bumps every time a group is created, joined, edited, deleted, left or a
  /// member is removed, or an invitation is answered. Screens that show groups
  /// (Home, Groups list) listen to it and reload.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);
  static void _changed() => changes.value++;

  // Must match the database exactly. Your Query 4 showed 'p_invitaiton_id'.
  // Re-check it; if it really is misspelled, use the misspelled name here.
  static const _respondInvitationParam = 'p_invitation_id';

  // ---------- Avatar (bucket 'group-avatars', path rule <group_id>/<file>) ----------
  static const _avatarBucket = 'group-avatars';

  /// Uploads the picture and returns the value stored in groups.avatar_url.
  /// Stores the storage PATH. If your check query shows the bucket is PUBLIC
  /// and you want to match groups that already store full URLs, return
  /// `_db.storage.from(_avatarBucket).getPublicUrl(path)` instead.
  /// Either works: the app displays both (see _avatarLinks).
  Future<String> _uploadGroupAvatar(String groupId, AvatarImage avatar) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final path = '$groupId/avatar_$stamp.${avatar.ext}';
    final mime = avatar.ext == 'jpg' ? 'image/jpeg' : 'image/${avatar.ext}';
    await _db.storage
        .from(_avatarBucket)
        .uploadBinary(
          path,
          avatar.bytes,
          fileOptions: FileOptions(upsert: true, contentType: mime),
        );
    return path;
  }

  /// Turns stored avatar values (a storage path, or a full URL) into links the
  /// app can show. Returns {stored value -> link}. Full URLs pass through.
  Future<Map<String, String>> _avatarLinks(Iterable<dynamic> stored) async {
    final links = <String, String>{};
    final paths = <String>{};
    for (final v in stored) {
      if (v is! String || v.isEmpty) continue;
      if (v.startsWith('http')) {
        links[v] = v;
      } else {
        paths.add(v);
      }
    }
    if (paths.isEmpty) return links;
    final bucket = _db.storage.from(_avatarBucket);
    try {
      // Works for private buckets (members may read) and public ones.
      final signed = await bucket.createSignedUrls(paths.toList(), 3600);
      for (final s in signed) {
        final p = s.path;
        if (s.signedUrl.isNotEmpty) links[p] = s.signedUrl;
      }
    } catch (e) {
      debugPrint('Signed avatar links failed, using public links: $e');
    }
    for (final p in paths) {
      links.putIfAbsent(p, () => bucket.getPublicUrl(p));
    }
    return links;
  }

  Future<void> _removeStoredAvatar(String? stored) async {
    if (stored == null || stored.isEmpty || stored.startsWith('http')) return;
    try {
      await _db.storage.from(_avatarBucket).remove([stored]);
    } catch (e) {
      debugPrint('Removing the old group photo failed (ignored): $e');
    }
  }

  // ---------- Create ----------
  /// Returns the new group's id.
  Future<String> createGroup({
    required String name,
    String? description,
    AvatarImage? avatar,
  }) async {
    final id = _uuid.v4();
    try {
      await _db.from('groups').insert({
        'id': id,
        'name': name.trim(),
        'description': description?.trim(),
        'created_by': _uid,
      }); // no .select(): the creator's membership is added by a trigger
      if (avatar != null) {
        final stored = await _uploadGroupAvatar(id, avatar);
        await _db.from('groups').update({'avatar_url': stored}).eq('id', id);
      }
      _changed();
      return id;
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  // ---------- Read ----------
  /// One row per group I am an active member of. Row: {role, status, groups: {...}}
  Future<List<Map<String, dynamic>>> myGroups() async {
    try {
      final memberships = await _db
          .from('group_members')
          .select('group_id, role, status')
          .eq('user_id', _uid)
          .eq('status', 'active');
      if (memberships.isEmpty) return [];
      final groupIds = [for (final m in memberships) m['group_id']];
      final groups = await _db
          .from('groups')
          .select()
          .inFilter('id', groupIds)
          .filter('archived_at', 'is', null);
      final byId = {for (final g in groups) g['id']: g};
      return [
        for (final m in memberships)
          if (byId[m['group_id']] != null)
            {
              'role': m['role'],
              'status': m['status'],
              'groups': byId[m['group_id']],
            },
      ];
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  String? _profileAvatarUrl(Object? value) {
    final path = (value as String?)?.trim();
    if (path == null || path.isEmpty) return null;
    if (Uri.tryParse(path)?.hasScheme == true) return path;
    return _db.storage
        .from('profile-avatars')
        .getPublicUrl(path.replaceFirst(RegExp(r'^/+'), ''));
  }

  Future<List<Map<String, dynamic>>> _profiles(List<dynamic> ids) async {
    if (ids.isEmpty) return [];
    final rows = await _db
        .from('profiles')
        .select('id,username,first_name,last_name,avatar_url')
        .inFilter('id', ids);
    return [
      for (final row in rows)
        {...row, 'avatar_url': _profileAvatarUrl(row['avatar_url'])},
    ];
  }

  // Group membership is the trips table's read boundary. The personal trips
  // RPC only lists trips the viewer was added to.
  Future<List<Map<String, dynamic>>> _groupTrips(
    List<dynamic> groupIds, {
    bool includeMembers = false,
  }) async {
    const pageSize = 100;
    final columns =
        'id,group_id,name,description,destination_name,'
        'starts_at,ends_at,status,meeting_location_name,created_at';
    final trips = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += pageSize) {
      final page = await _db
          .from('trips')
          .select(
            includeMembers
                ? '$columns,trip_members(user_id,membership_status)'
                : columns,
          )
          .inFilter('group_id', groupIds)
          .order('created_at', ascending: false)
          .order('id')
          .range(offset, offset + pageSize - 1);
      trips.addAll(page);
      if (page.length < pageSize) return trips;
    }
  }

  /// Same as [myGroups], plus each group's active members (with profiles) under
  /// 'member_rows', and a displayable photo link under 'avatar_display_url'.
  Future<List<Map<String, dynamic>>> myGroupsDetailed() async {
    final rows = await myGroups();
    if (rows.isEmpty) return rows;
    try {
      final groupIds = [for (final r in rows) (r['groups'] as Map)['id']];
      final memberRows = await _db
          .from('group_members')
          .select('group_id, user_id, role')
          .inFilter('group_id', groupIds)
          .eq('status', 'active');
      final userIds = {for (final m in memberRows) m['user_id']}.toList();
      final profiles = await _profiles(userIds);
      final trips = await _groupTrips(groupIds);
      final byId = {for (final p in profiles) p['id']: p};
      final links = await _avatarLinks([
        for (final r in rows) (r['groups'] as Map)['avatar_url'],
      ]);
      return [
        for (final r in rows)
          {
            ...r,
            'avatar_display_url': links[(r['groups'] as Map)['avatar_url']],
            'trip_rows': [
              for (final trip in trips)
                if (trip['group_id'] == (r['groups'] as Map)['id']) trip,
            ],
            'member_rows': [
              for (final m in memberRows)
                if (m['group_id'] == (r['groups'] as Map)['id'])
                  {...m, 'profile': byId[m['user_id']]},
            ],
          },
      ];
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  Future<List<Map<String, dynamic>>> members(String groupId) async {
    try {
      final rows = await _db
          .from('group_members')
          .select('user_id, role, status, joined_at')
          .eq('group_id', groupId)
          .eq('status', 'active');
      final ids = rows.map((r) => r['user_id']).toList();
      if (ids.isEmpty) return [];
      final profiles = await _profiles(ids);
      final byId = {for (final p in profiles) p['id']: p};
      return [
        for (final r in rows) {...r, 'profile': byId[r['user_id']]},
      ];
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  Future<GroupBundle> loadGroup(String groupId) async {
    try {
      final raw = await _db.from('groups').select().eq('id', groupId).single();
      final links = await _avatarLinks([raw['avatar_url']]);
      final group = {...raw, 'avatar_display_url': links[raw['avatar_url']]};
      final memberRows = await members(groupId);
      final me = memberRows.where((m) => m['user_id'] == _uid).firstOrNull;
      return GroupBundle(
        group: group,
        members: memberRows,
        trips: await _groupTrips([groupId], includeMembers: true),
        myUserId: _uid,
        myRole: (me?['role'] as String?) ?? 'member',
      );
    } on GroupException {
      rethrow;
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  // ---------- Codes ----------
  Future<RedeemResult> redeemCode(String rawCode) async {
    final code = rawCode.trim().toUpperCase();
    if (!RegExp(r'^[A-HJ-NP-Z2-9]{5}$').hasMatch(code)) {
      return const RedeemResult(false, 'That code is not valid.', null, null);
    }
    try {
      final res = await _db.rpc(
        'anotara_redeem_group_code',
        params: {'p_code': code},
      );
      final map = Map<String, dynamic>.from(res as Map);
      final result = RedeemResult(
        map['success'] == true,
        (map['message'] ?? '') as String,
        map['group_id'] as String?,
        map['group_name'] as String?,
      );
      if (result.success && !result.alreadyMember) _changed();
      return result;
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  Future<({String code, DateTime expiresAt})> rotateCode(String groupId) async {
    try {
      final res = await _db.rpc(
        'anotara_rotate_group_invite_code',
        params: {'p_group_id': groupId},
      );
      final row = (res as List).first as Map<String, dynamic>;
      return (
        code: row['invite_code'] as String,
        expiresAt: DateTime.parse(row['expires_at'] as String),
      );
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  Future<({String code, DateTime expiresAt})?> currentCode(
    String groupId,
  ) async {
    try {
      final row = await _db
          .from('group_invite_codes')
          .select('code, expires_at')
          .eq('group_id', groupId)
          .maybeSingle();
      if (row == null) return null;
      return (
        code: row['code'] as String,
        expiresAt: DateTime.parse(row['expires_at'] as String),
      );
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  // ---------- Invitations ----------
  /// [groupId] is null while creating a new group.
  Future<List<Map<String, dynamic>>> findInvitableUsers(
    String? groupId,
    String query,
  ) async {
    try {
      final res = await _db.rpc(
        'anotara_find_invitable_user',
        params: {'p_group_id': groupId, 'p_query': query},
      );
      return List<Map<String, dynamic>>.from(res as List);
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  Future<void> sendInvitation(String groupId, String inviteeUserId) async {
    try {
      await _db.rpc(
        'anotara_send_group_invitation',
        params: {'p_group_id': groupId, 'p_invitee_user_id': inviteeUserId},
      );
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  Future<List<Map<String, dynamic>>> myPendingInvitations() async {
    try {
      final res = await _db.rpc('anotara_my_pending_invitations');
      return [
        for (final row in List<Map<String, dynamic>>.from(res as List))
          {
            ...row,
            'inviter_avatar_url': _profileAvatarUrl(row['inviter_avatar_url']),
          },
      ];
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  /// Returns 'accepted', 'declined', 'expired' or 'cancelled'.
  Future<String> respondToInvitation(
    String invitationId, {
    required bool accept,
  }) async {
    try {
      final res = await _db.rpc(
        'anotara_respond_group_invitation',
        params: {_respondInvitationParam: invitationId, 'p_accept': accept},
      );
      _changed();
      return res as String;
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  // ---------- Notifications about invitation answers ----------
  /// "X accepted / declined your invitation" notifications for the organizer.
  Future<List<Map<String, dynamic>>> myGroupResponseNotifications() async {
    try {
      return await _db
          .from('notifications')
          .select('id, title, body, read_at, created_at, data, group_id')
          .eq('type', 'group_invitation_response')
          .order('created_at', ascending: false)
          .limit(50);
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  Future<void> markNotificationRead(String id) async {
    await _db.rpc(
      'anotara_mark_notifications_read',
      params: {
        'p_ids': [id],
      },
    );
  }

  Future<void> markAllNotificationsRead() async {
    await _db.rpc('anotara_mark_notifications_read');
  }

  // ---------- Edit / delete / remove ----------
  Future<void> updateGroup({
    required String groupId,
    required String name,
    String? description,
    AvatarImage? newAvatar,
  }) async {
    try {
      final values = <String, dynamic>{
        'name': name.trim(),
        'description': description?.trim(),
      };
      String? oldStored;
      if (newAvatar != null) {
        final old = await _db
            .from('groups')
            .select('avatar_url')
            .eq('id', groupId)
            .maybeSingle();
        oldStored = old?['avatar_url'] as String?;
        values['avatar_url'] = await _uploadGroupAvatar(groupId, newAvatar);
      }
      final rows = await _db
          .from('groups')
          .update(values)
          .eq('id', groupId)
          .select('id');
      if (rows.isEmpty) {
        throw const GroupException('Only the group organizer can do this.');
      }
      if (newAvatar != null && oldStored != values['avatar_url']) {
        await _removeStoredAvatar(oldStored);
      }
      _changed();
    } on GroupException {
      rethrow;
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  Future<void> deleteGroup(String groupId) async {
    try {
      await _db.rpc('anotara_delete_group', params: {'p_group_id': groupId});
      _changed();
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  Future<String> removeMember(String groupId, String userId) async {
    try {
      final res = await _db.rpc(
        'anotara_remove_group_member',
        params: {'p_group_id': groupId, 'p_user_id': userId},
      );
      _changed();
      return res as String;
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  Future<void> leaveGroup(String groupId) async {
    try {
      await _db.rpc('anotara_leave_group', params: {'p_group_id': groupId});
      _changed();
    } on PostgrestException catch (e) {
      if (e.message.toLowerCase().contains(
        'settle all group trip debts/receivables',
      )) {
        throw const GroupLeaveBlockedException();
      }
      throw mapGroupError(e);
    } catch (e) {
      throw mapGroupError(e);
    }
  }

  Future<List<GroupLeaveObligation>> leaveObligations(String groupId) async {
    try {
      final rows =
          await _db.rpc(
                'anotara_group_leave_obligations',
                params: {'p_group_id': groupId},
              )
              as List;
      return rows
          .map(
            (row) => GroupLeaveObligation.fromRow(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .toList();
    } catch (e) {
      throw mapGroupError(e);
    }
  }
}
