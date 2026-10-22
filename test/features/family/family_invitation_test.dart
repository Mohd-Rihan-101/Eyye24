import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/family/domain/family_invitation.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';

void main() {
  group('toE164Mobile', () {
    test('Indian numbers in common forms become +91 + 10 digits', () {
      for (final input in [
        '9876543210',
        '98765 43210',
        '98765-43210',
        '09876543210',
        '919876543210',
        '+919876543210',
        '+91 98765 43210',
        ' (+91) 98765-43210 ',
      ]) {
        expect(toE164Mobile(input), '+919876543210', reason: input);
      }
    });

    test('other international numbers are kept as given', () {
      expect(toE164Mobile('+44 20 7946 0958'), '+442079460958');
    });

    test('anything that cannot be E.164 is rejected', () {
      for (final input in [
        '',
        '12345',
        '987654321', // 9 digits
        '98765432101', // 11 digits, not 0-prefixed
        '0123456789', // national number starting with 0
        '+0919876543210',
        '+91',
        '+1234567', // too short
        '+1234567890123456', // too long
        '98765abc10',
        '9876543210; DROP',
      ]) {
        expect(toE164Mobile(input), isNull, reason: input);
      }
    });
  });

  group('API values', () {
    test('relationships are exactly the documented values', () {
      expect(FamilyRelationship.values.map((r) => r.apiValue), [
        'father',
        'mother',
        'son',
        'daughter',
        'husband',
        'wife',
        'brother',
        'sister',
        'grandfather',
        'grandmother',
        'guardian',
        'other',
      ]);
      expect(FamilyRelationship.brother.label, 'Brother');
      expect(
        FamilyRelationship.fromApiValue(' Sister '),
        FamilyRelationship.sister,
      );
      expect(FamilyRelationship.fromApiValue('spouse'), isNull);
    });

    test('permissions are exactly the documented values', () {
      expect(PermissionLevel.values.map((p) => p.apiValue), [
        'view',
        'admin',
        'emergency_only',
      ]);
      for (final level in PermissionLevel.values) {
        expect(PermissionLevel.fromApiValue(level.apiValue), level);
      }
    });

    test('invitation statuses are exactly the documented values', () {
      expect(InvitationStatus.values.map((s) => s.name), [
        'pending',
        'accepted',
        'rejected',
        'expired',
        'cancelled',
      ]);
      expect(InvitationStatus.fromApiValue('unknown'), isNull);
    });
  });

  group('FamilyInvitation.fromJson', () {
    test('reads nested family/inviter objects', () {
      final invitation = FamilyInvitation.fromJson({
        'id': 81,
        'family': {'id': 12, 'name': 'Chauhan Family'},
        'invited_by': {'name': 'Asha'},
        'relationship': 'grandmother',
        'permission': 'emergency_only',
        'status': 'pending',
        'expires_at': '2026-10-27T10:00:00Z',
        'created_at': '2026-10-20T10:00:00Z',
      });
      expect(invitation.id, '81');
      expect(invitation.familyId, '12');
      expect(invitation.familyName, 'Chauhan Family');
      expect(invitation.inviterName, 'Asha');
      expect(invitation.relationshipLabel, 'Grandmother');
      expect(invitation.permissionLabel, 'Emergency Only');
      expect(invitation.statusLabel, 'Pending');
      expect(invitation.createdAt, DateTime.utc(2026, 10, 20, 10));
    });

    test('reads flat fields and invitation_id', () {
      final invitation = FamilyInvitation.fromJson({
        'invitation_id': '81',
        'family_id': 12,
        'family_name': 'Chauhan Family',
        'inviter_name': 'Asha',
      });
      expect(invitation.id, '81');
      expect(invitation.familyId, '12');
      expect(invitation.familyName, 'Chauhan Family');
      expect(invitation.inviterName, 'Asha');
    });

    test('missing fields stay null — nothing is invented', () {
      final invitation = FamilyInvitation.fromJson({'id': 5});
      expect(invitation.familyName, isNull);
      expect(invitation.inviterName, isNull);
      expect(invitation.relationshipLabel, isNull);
      expect(invitation.permissionLabel, isNull);
      expect(invitation.statusLabel, isNull);
      expect(invitation.expiresAt, isNull);
    });

    test('an unknown raw value is shown as sent', () {
      final invitation = FamilyInvitation.fromJson({
        'id': 5,
        'status': 'on_hold',
        'relationship': 'cousin',
      });
      expect(invitation.status, isNull);
      expect(invitation.statusLabel, 'on_hold');
      expect(invitation.relationshipLabel, 'cousin');
    });

    test('no usable id is a FormatException', () {
      for (final json in <Map<String, dynamic>>[
        {},
        {'id': ''},
        {'id': 1.5},
        {'id': null, 'family_id': 12},
      ]) {
        expect(() => FamilyInvitation.fromJson(json), throwsFormatException);
      }
    });
  });

  group('can respond', () {
    final now = DateTime.utc(2026, 10, 20, 12);

    FamilyInvitation withFields({String? status, DateTime? expiresAt}) =>
        FamilyInvitation(id: '1', statusValue: status, expiresAt: expiresAt);

    test('pending (or no status) and not yet expired', () {
      expect(withFields(status: 'pending').canRespond(now), isTrue);
      expect(withFields().canRespond(now), isTrue);
      expect(
        withFields(expiresAt: now.add(const Duration(days: 1))).canRespond(now),
        isTrue,
      );
    });

    test('expired by status or by time, or already handled', () {
      expect(withFields(status: 'expired').isExpired(now), isTrue);
      expect(withFields(expiresAt: now).isExpired(now), isTrue);
      for (final status in ['accepted', 'rejected', 'expired', 'cancelled']) {
        expect(withFields(status: status).canRespond(now), isFalse);
      }
      expect(
        withFields(
          status: 'pending',
          expiresAt: now.subtract(const Duration(minutes: 1)),
        ).canRespond(now),
        isFalse,
      );
    });
  });
}
