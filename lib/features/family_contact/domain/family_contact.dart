import 'package:flutter/widgets.dart' show StringCharacters;

import '../../family/domain/family_group.dart';
import '../../family/domain/family_member.dart';
import 'contact_phone.dart';

/// How the user wants to reach a family member.
enum ContactAction { call, whatsapp }

/// One person on the Call Family / Message Family screens, built from the
/// real Safe Circle members by [buildFamilyContacts].
class FamilyContact {
  const FamilyContact({
    required this.id,
    required this.name,
    required this.phone,
    required this.circleName,
    this.relationship,
    this.otherCircles = 0,
    this.userId,
    this.circleIds = const [],
  });

  /// Unique within one list; not a backend ID.
  final String id;

  /// [FamilyMember.displayName], the name Group detail shows.
  final String name;
  final ContactPhone phone;

  /// [FamilyMember.relationshipLabel] in the circle called [circleName], as
  /// that circle's Group detail shows it. Null when the backend sent none.
  final String? relationship;

  /// The first of the user's circles this person is in.
  final String circleName;

  /// How many more of the user's circles they are in.
  final int otherCircles;

  /// The person's account ID ([FamilyMember.userId]), the ID the member
  /// location routes take. Null when no row for them carried one.
  final String? userId;

  /// The IDs of the user's circles this person is in, in Safe Circle list
  /// order: [circleName]'s first.
  final List<String> circleIds;

  String get initial =>
      name.isEmpty ? '?' : name.characters.first.toUpperCase();

  /// `Son · Khan Family +2 more`.
  String get subtitle => [
    ?relationship,
    otherCircles == 0 ? circleName : '$circleName +$otherCircles more',
  ].join(' · ');

  /// What [action] opens, or null when this number can't be used for it.
  Uri? uriFor(ContactAction action) => switch (action) {
    ContactAction.call => phone.dialUri,
    ContactAction.whatsapp => phone.whatsAppUri,
  };
}

/// One circle and the members the backend returned for it.
typedef CircleMembers = ({FamilyGroup circle, List<FamilyMember> members});

/// The people the signed-in user can call or message, one entry per person,
/// sorted by name. [circles] is in Safe Circle list order.
///
/// - Only members whose backend status is `active`; never the user.
/// - The same person in several circles is one entry, matched by account ID,
///   or by the exact international number when a row has no account ID.
///   Never by name.
/// - Members without a usable number stay in the list.
List<FamilyContact> buildFamilyContacts(
  List<CircleMembers> circles, {
  required String myUserId,
  required String? myMobile,
}) {
  final myNumber = ContactPhone.parse(myMobile).international;
  final rows =
      <_Row>[
        for (final (index, entry) in circles.indexed)
          for (final member in entry.members)
            if (member.isActive)
              _Row(
                index,
                entry.circle,
                member,
                ContactPhone.parse(member.mobileNumber),
              ),
      ].where((row) {
        final userId = row.member.userId;
        if (userId != null) return userId != myUserId;
        final number = row.phone.international;
        return number == null || number != myNumber;
      }).toList();

  final people = <String, List<_Row>>{};
  for (final row in rows) {
    final userId = row.member.userId;
    if (userId != null) (people['user-$userId'] ??= []).add(row);
  }
  // Rows without an account ID come second, so they can join a person
  // already known by ID whichever circle came first.
  final idsByNumber = <String, Set<String>>{};
  for (final MapEntry(key: id, value: known) in people.entries) {
    for (final row in known) {
      final number = row.phone.international;
      if (number != null) (idsByNumber[number] ??= {}).add(id);
    }
  }
  for (final row in rows) {
    if (row.member.userId != null) continue;
    final number = row.phone.international;
    final matches = idsByNumber[number];
    final id = number == null
        ? 'member-${row.circle.id}-${row.member.id}'
        : matches != null && matches.length == 1
        ? matches.single
        : 'phone-$number';
    (people[id] ??= []).add(row);
  }

  final contacts = [
    for (final MapEntry(key: id, value: rows) in people.entries)
      _merge(id, rows),
  ];
  return contacts..sort((a, b) {
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return byName != 0 ? byName : a.id.compareTo(b.id);
  });
}

FamilyContact _merge(String id, List<_Row> rows) {
  rows.sort((a, b) => a.order.compareTo(b.order));
  final first = rows.first;
  final named = rows.firstWhere(
    (row) => row.member.displayName != FamilyMember.unnamed,
    orElse: () => first,
  );
  // The most usable number: ContactPhoneKind is declared best first.
  final phone = rows
      .map((row) => row.phone)
      .reduce((best, next) => next.kind.index < best.kind.index ? next : best);
  final circleIds = {for (final row in rows) row.circle.id}.toList();
  return FamilyContact(
    id: id,
    name: named.member.displayName,
    phone: phone,
    relationship: first.member.relationshipLabel,
    circleName: first.circle.name,
    otherCircles: circleIds.length - 1,
    userId: rows
        .map((row) => row.member.userId)
        .firstWhere((userId) => userId != null, orElse: () => null),
    circleIds: List.unmodifiable(circleIds),
  );
}

class _Row {
  const _Row(this.order, this.circle, this.member, this.phone);

  final int order;
  final FamilyGroup circle;
  final FamilyMember member;
  final ContactPhone phone;
}
