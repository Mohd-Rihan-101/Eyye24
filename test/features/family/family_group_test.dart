import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/family/domain/family_group.dart';

void main() {
  group('FamilyGroup.fromJson', () {
    test('parses the observed create-family data object', () {
      final family = FamilyGroup.fromJson({
        'id': 12,
        'name': 'Chauhan Family',
        'type': 'home',
        'owner_id': 7,
        'is_owner': true,
        'my_permission': 'admin',
        'members_count': 1,
        'join_code': 'AB12CD',
        'join_code_enabled': true,
        'created_at': '2026-10-01T09:30:00.000000Z',
      });

      expect(family.id, '12');
      expect(family.name, 'Chauhan Family');
      expect(family.type, GroupType.home);
      expect(family.typeLabel, 'Home');
      expect(family.ownerId, '7');
      expect(family.isOwner, isTrue);
      expect(family.myPermission, 'admin');
      expect(family.membersCount, 1);
      expect(family.joinCode, 'AB12CD');
      expect(family.joinCodeEnabled, isTrue);
      expect(family.createdAt, DateTime.utc(2026, 10, 1, 9, 30));
      // The families endpoints carry no member objects — none are invented.
      expect(family.members, isEmpty);
    });

    test('accepts numeric fields sent as numeric strings', () {
      final family = FamilyGroup.fromJson({
        'id': '12',
        'name': 'Chauhan Family',
        'type': 'villa',
        'owner_id': '7',
        'is_owner': '1',
        'members_count': '3',
        'join_code_enabled': 0,
      });

      expect(family.id, '12');
      expect(family.ownerId, '7');
      expect(family.isOwner, isTrue);
      expect(family.membersCount, 3);
      expect(family.joinCodeEnabled, isFalse);
    });

    test('missing or null optional fields stay null — nothing is invented', () {
      final family = FamilyGroup.fromJson({
        'id': 5,
        'name': 'Solo',
        'owner_id': null,
        'members_count': null,
      });

      expect(family.typeValue, isNull);
      expect(family.type, isNull);
      expect(family.typeLabel, isNull);
      expect(family.ownerId, isNull);
      expect(family.isOwner, isNull);
      expect(family.myPermission, isNull);
      expect(family.membersCount, isNull);
      expect(family.joinCode, isNull);
      expect(family.joinCodeEnabled, isNull);
      expect(family.createdAt, isNull);
    });

    test('malformed optional values become null instead of a guess', () {
      final family = FamilyGroup.fromJson({
        'id': 5,
        'name': 'Solo',
        'members_count': 'many',
        'is_owner': 'maybe',
        'created_at': 'not a date',
      });

      expect(family.membersCount, isNull);
      expect(family.isOwner, isNull);
      expect(family.createdAt, isNull);
    });

    test('an unknown type value is preserved, not coerced', () {
      final family = FamilyGroup.fromJson({
        'id': 5,
        'name': 'Fort',
        'type': 'castle',
      });

      expect(family.type, isNull);
      expect(family.typeValue, 'castle');
      expect(family.typeLabel, 'castle');
    });

    test('contradictory owner_id / is_owner are both kept as sent', () {
      final family = FamilyGroup.fromJson({
        'id': 5,
        'name': 'Odd',
        'owner_id': 99,
        'is_owner': true,
      });

      expect(family.ownerId, '99');
      expect(family.isOwner, isTrue);
    });

    for (final (label, json) in <(String, Map<String, dynamic>)>[
      ('missing id', {'name': 'No Id'}),
      ('null id', {'id': null, 'name': 'No Id'}),
      ('non-scalar id', {'id': <String, dynamic>{}, 'name': 'No Id'}),
      ('missing name', {'id': 1}),
      ('blank name', {'id': 1, 'name': '   '}),
      ('non-string name', {'id': 1, 'name': 42}),
    ]) {
      test('rejects a family with a $label', () {
        expect(() => FamilyGroup.fromJson(json), throwsFormatException);
      });
    }
  });

  group('GroupType', () {
    test('sends exactly the values the API allows', () {
      expect(
        [for (final type in GroupType.values) type.apiValue],
        ['home', 'villa', 'mansion'],
      );
    });

    test('fromApiValue rejects anything else', () {
      expect(GroupType.fromApiValue('mansion'), GroupType.mansion);
      expect(GroupType.fromApiValue('Villa'), GroupType.villa);
      expect(GroupType.fromApiValue('castle'), isNull);
      expect(GroupType.fromApiValue(null), isNull);
    });
  });
}
