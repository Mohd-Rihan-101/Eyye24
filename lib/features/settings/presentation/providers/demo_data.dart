import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../family/presentation/providers/demo_family_controller.dart';
import '../../../sos/presentation/providers/sos_demo_controller.dart';
import 'feedback_controller.dart';

/// How much on-device demo data the signed-in user currently has.
typedef DemoDataSummary = ({int invitations, int sosRuns, int feedback});

final demoDataSummaryProvider = Provider<DemoDataSummary>((ref) {
  return (
    invitations: ref.watch(demoFamilyProvider).length,
    sosRuns: ref.watch(sosDemoProvider).length,
    feedback: ref.watch(feedbackProvider).length,
  );
});

/// Removes every piece of on-device demo data for the signed-in user: demo
/// invitations/members, SOS demo runs and locally kept feedback.
///
/// Touches nothing on the backend and nothing that came from it — real
/// families, members, the profile and notifications received from FCM are
/// left exactly as they are. In-app preferences are settings, not demo
/// data, and are kept.
void resetDemoData(WidgetRef ref) {
  ref.read(demoFamilyProvider.notifier).reset();
  ref.read(sosDemoProvider.notifier).reset();
  ref.read(feedbackProvider.notifier).reset();
}
