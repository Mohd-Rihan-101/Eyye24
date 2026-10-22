import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../family/presentation/providers/family_controller.dart';
import '../../domain/family_contact.dart';

/// SAMPLE DATA — shown only while the Safe Circle has no other member with
/// a mobile number, so the Call/Message screens are testable. Not real
/// people or numbers.
const _sampleContacts = [
  FamilyContact(
    id: 'sample-contact-1',
    name: 'Ayesha Khan',
    relationship: 'Mother',
    mobileNumber: '+91 98765 43210',
  ),
  FamilyContact(
    id: 'sample-contact-2',
    name: 'Imran Khan',
    relationship: 'Father',
    mobileNumber: '+91 98765 43211',
  ),
  FamilyContact(
    id: 'sample-contact-3',
    name: 'Sara Khan',
    relationship: 'Sister',
    mobileNumber: '+91 98765 43212',
  ),
];

/// Family members the user can call or message.
///
/// Uses the existing local [familyProvider] members (other than the user)
/// that have a mobile number; falls back to clearly-flagged sample contacts
/// when there are none. Reads only — it never changes family state.
final familyContactsProvider = Provider<FamilyContacts>((ref) {
  final members = ref.watch(familyProvider).primaryGroup?.members ?? const [];
  final contacts = [
    for (final member in members)
      if (!member.isCurrentUser && member.mobileNumber != null)
        FamilyContact(
          id: member.id,
          name: member.displayName,
          relationship: member.relationship ?? 'Family member',
          mobileNumber: member.mobileNumber!,
        ),
  ];
  if (contacts.isNotEmpty) return FamilyContacts(contacts: contacts);
  return const FamilyContacts(contacts: _sampleContacts, isSample: true);
});

/// Hands a call/WhatsApp action to the device. Returns false when it could
/// not be handed off.
typedef ContactActionLauncher =
    Future<bool> Function(ContactAction action, FamilyContact contact);

/// The single seam for real dialer/WhatsApp hand-off.
///
/// The project has no launcher package yet, so the default reports "not
/// handed off" and the UI falls back to copying the number. To make the
/// buttons open the dialer/WhatsApp, override or replace this provider
/// (e.g. with `url_launcher`: `tel:` / `https://wa.me/<number>`) — no
/// screen changes are needed.
final contactActionLauncherProvider = Provider<ContactActionLauncher>(
  (ref) =>
      (action, contact) async => false,
);
