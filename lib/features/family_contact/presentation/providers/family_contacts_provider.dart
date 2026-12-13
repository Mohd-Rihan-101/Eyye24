import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/demo/demo_mode.dart';

/// Made-up names for the SIMULATED map (`FamilyMapScreen` with
/// `EYYE24_LOCATION_API=false` in demo mode).
class DemoMapPeople {
  const DemoMapPeople(this.contacts);

  final List<({String id, String name})> contacts;
}

/// SAMPLE DATA for the simulated map ONLY. Empty unless [demoModeProvider]
/// is on, which it never is with `APP_ENV=production`.
///
/// Call Family / Message Family must not use this: they show real members
/// from `familyContactListProvider` in every build.
final familyContactsProvider = Provider<DemoMapPeople>((ref) {
  if (!ref.watch(demoModeProvider)) return const DemoMapPeople([]);
  return const DemoMapPeople([
    (id: 'sample-contact-1', name: 'Ayesha Khan'),
    (id: 'sample-contact-2', name: 'Imran Khan'),
    (id: 'sample-contact-3', name: 'Sara Khan'),
  ]);
});
