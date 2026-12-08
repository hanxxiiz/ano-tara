import 'package:flutter/material.dart';

import '../../../core/theme/slide_page_route.dart';
import '../../profile/presentation/screens/profile_screen.dart';
import '../data/dev_schedule_samples.dart';
import '../data/schedule_repository.dart';

/// TODO(remove): Temporary dev shortcut to preview Profile -> My Schedule
/// without signing in. Delete this file and its call in `start_screen.dart`
/// before merging.
void openTempSchedulePreview(BuildContext context) {
  final responses = <String, String>{};

  final previewRepo = ScheduleRepository(
    fetchTrips: () async => demoScheduleTrips(responses: responses),
    fetchInvitations: () async => demoScheduleInvites(),
    respondToInvitation: (tripId, {required accept}) async {
      responses[tripId] = accept ? 'going' : 'not_going';
      return accept ? 'accepted' : 'declined';
    },
  );

  Navigator.of(context).push(
    SlidePageRoute<void>(page: ProfileScreen(scheduleRepository: previewRepo)),
  );
}
