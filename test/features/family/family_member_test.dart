import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/family/domain/family_member.dart';

/// The verified `GET /families/10/members` items.
const ownerJson = <String, dynamic>{
  'member_id': 10,
  'user': {
    'id': 11,
    'name': 'Mohd Rihan',
    'mobile': '+919876500001',
    'profile_photo': null,
  },
  'relationship': 'other',
  'permission': 'admin',
  'status': 'active',
  'is_owner': true,
  'joined_at': '2026-10-07T19:39:12.000000Z',
};

const brotherJson = <String, dynamic>{
  'member_id': 11,
  'user': {
    'id': 13,
    'name': 'Rihan',
    'mobile': '+919876500002',
    'profile_photo': null,
  },
  'relationship': 'brother',
  'permission': 'view',
  'status': 'active',
  'is_owner': false,
  'joined_at': '2026-10-10T19:53:47.000000Z',
};

void main() {
  group('FamilyMember.fromJson', () {
    test('parses the verified nested response', () {
      final owner = FamilyMember.fromJson(ownerJson);

      expect(owner.displayName, 'Mohd Rihan');
      expect(owner.mobileNumber, '+919876500001');
      expect(owner.profilePhoto, isNull);
      expect(owner.profilePhotoUrl, isNull);
      expect(owner.relationship, 'other');
      expect(owner.relationshipLabel, 'Other');
      expect(owner.permissionValue, 'admin');
      expect(owner.permissionLevel, PermissionLevel.admin);
      expect(owner.permissionLabel, 'Admin');
      expect(owner.status, 'active');
      expect(owner.isActive, isTrue);
      expect(owner.isOwner, isTrue);
      expect(owner.joinedAt, DateTime.utc(2026, 10, 7, 19, 39, 12));
      expect(owner.isCurrentUser, isFalse);

      final brother = FamilyMember.fromJson(brotherJson);
      expect(brother.displayName, 'Rihan');
      expect(brother.relationshipLabel, 'Brother');
      expect(brother.permissionLabel, 'View');
      expect(brother.isOwner, isFalse);
    });

    test('keeps member_id (membership) and user.id (account) apart', () {
      final owner = FamilyMember.fromJson(ownerJson);
      expect(owner.id, '10');
      expect(owner.userId, '11');

      final brother = FamilyMember.fromJson(brotherJson);
      expect(brother.id, '11');
      expect(brother.userId, '13');
      // Membership 11 is not account 11.
      expect(brother.id, owner.userId);
      expect(brother.userId, isNot(owner.userId));
    });

    test('accepts IDs sent as numeric strings', () {
      final member = FamilyMember.fromJson({
        'member_id': '10',
        'user': {'id': '11', 'name': 'A'},
      });
      expect(member.id, '10');
      expect(member.userId, '11');
    });

    test('missing or null optional fields stay null — nothing is invented', () {
      for (final json in <Map<String, dynamic>>[
        {'member_id': 5},
        {'member_id': 5, 'user': null},
        {
          'member_id': 5,
          'user': {'id': null, 'name': null, 'mobile': null},
          'relationship': null,
          'permission': null,
          'status': null,
          'is_owner': null,
          'joined_at': null,
        },
        {'member_id': 5, 'user': 'oops', 'joined_at': 'not a date'},
      ]) {
        final member = FamilyMember.fromJson(json);
        expect(member.id, '5');
        expect(member.userId, isNull);
        expect(member.displayName, FamilyMember.unnamed);
        expect(member.mobileNumber, isNull);
        expect(member.profilePhotoUrl, isNull);
        expect(member.relationshipLabel, isNull);
        expect(member.permissionLevel, isNull);
        expect(member.permissionLabel, isNull);
        expect(member.statusLabel, isNull);
        expect(member.isOwner, isFalse);
        expect(member.joinedAt, isNull);
      }
    });

    test('is_owner is true only for a literal true', () {
      for (final value in [false, null, 'true', 1, 'yes']) {
        expect(
          FamilyMember.fromJson({'member_id': 1, 'is_owner': value}).isOwner,
          isFalse,
        );
      }
    });

    test('unknown enum values are kept and prettified, not coerced', () {
      final member = FamilyMember.fromJson({
        'member_id': 1,
        'relationship': 'step_father',
        'permission': 'location_only',
        'status': 'pending',
      });
      expect(member.relationshipLabel, 'Step Father');
      expect(member.permissionLevel, isNull);
      expect(member.permissionValue, 'location_only');
      expect(member.permissionLabel, 'Location Only');
      expect(member.statusLabel, 'Pending');
      expect(member.isActive, isFalse);
    });

    test('only an absolute http(s) profile photo is usable', () {
      String? urlFor(Object? photo) => FamilyMember.fromJson({
        'member_id': 1,
        'user': {'profile_photo': photo},
      }).profilePhotoUrl;

      expect(
        urlFor('https://eyye24.com/storage/p/1.jpg'),
        'https://eyye24.com/storage/p/1.jpg',
      );
      expect(urlFor('http://eyye24.com/p.png'), 'http://eyye24.com/p.png');
      expect(urlFor(null), isNull);
      expect(urlFor(''), isNull);
      expect(urlFor('profile_photos/1.jpg'), isNull);
      expect(urlFor('/storage/1.jpg'), isNull);
      expect(urlFor('file:///etc/passwd'), isNull);
      expect(urlFor(42), isNull);
    });

    for (final (label, json) in <(String, Map<String, dynamic>)>[
      (
        'missing member_id',
        {
          'user': {'id': 1, 'name': 'A'},
        },
      ),
      ('null member_id', {'member_id': null}),
      ('non-scalar member_id', {'member_id': <String, dynamic>{}}),
    ]) {
      test('rejects a member with a $label', () {
        expect(() => FamilyMember.fromJson(json), throwsFormatException);
      });
    }
  });
}
