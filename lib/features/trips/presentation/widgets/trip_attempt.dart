import 'package:flutter/material.dart';
import 'package:anotara/components/molecules/app_toast.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/trip_repository.dart';

/// Runs [action], catching any [TripException] and displaying its message in
/// a [SnackBar]. Returns `true` if [action] completed without throwing.
Future<bool> attemptTripAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } on TripException catch (e) {
    if (context.mounted) {
      if (e.quota != null) {
        showAppToast(context, e.message, type: AppToastType.error);
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
    return false;
  }
}

/// True when [Supabase.initialize] has completed (false in isolated unit tests).
bool isSupabaseInitialized() {
  try {
    Supabase.instance.client;
    return true;
  } on AssertionError {
    return false;
  } catch (_) {
    return false;
  }
}
