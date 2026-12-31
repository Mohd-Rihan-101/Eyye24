import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family_contact/domain/contact_phone.dart';
import 'package:eyye24_app/features/family_contact/domain/family_contact.dart';

FamilyMember _member(
  String id, {
  String? userId,
  String name = 'Ravi',
  String? mobile = '+919000000001',
  String? relationship,
  String? status = 'active',
  String permission = 'view',
}) => FamilyMember(
  id: id,
  userId: userId,
  displayName: name,
  mobileNumber: mobile,
  relationship: relationship,
  status: status,
  permissionValue: permission,
);

CircleMembers _circle(String id, String name, List<FamilyMember> members) =>
    (circle: FamilyGroup(id: id, name: name), members: members);

List<FamilyContact> _build(List<CircleMembers> circles) =>
    buildFamilyContacts(circles, myUserId: '1', myMobile: '+91 98765 00000');

void main() {
  test('only active members; every permission level is included', () {
    final contacts = _build([
      _circle('10', 'Home', [
        _member('1', userId: '11', name: 'View'),
        _member('2', userId: '12', name: 'Admin', permission: 'admin'),
        _member('3', userId: '13', name: 'Emer', permission: 'emergency_only'),
        _member('4', userId: '14', name: 'Pending', status: 'pending'),
        _member('5', userId: '15', name: 'Removed', status: 'removed'),
        _member('6', userId: '16', name: 'Unknown', status: null),
      ]),
    ]);
    expect(contacts.map((c) => c.name), ['Admin', 'Emer', 'View']);
  });

  test('never the user, by account ID or by exact number', () {
    final contacts = _build([
      _circle('10', 'Home', [
        _member('1', userId: '1', name: 'Me'),
        _member('2', name: 'Me again', mobile: '+919876500000'),
        // Same last ten digits, another country: someone else.
        _member('3', name: 'Other', mobile: '+449876500000'),
      ]),
    ]);
    expect(contacts.map((c) => c.name), ['Other']);
  });

  test('one entry per account, labelled from the first circle', () {
    final contacts = _build([
      _circle('10', 'Khan Family', [
        _member('1', userId: '11', relationship: 'son'),
      ]),
      _circle('20', 'Villa', [
        _member('7', userId: '11', relationship: 'other'),
      ]),
      _circle('30', 'Office', [
        _member('9', userId: '11', relationship: 'brother'),
      ]),
    ]);
    expect(contacts, hasLength(1));
    expect(contacts.single.subtitle, 'Son · Khan Family +2 more');
  });

  test('one circle has no "+N"; no relationship leaves only the circle', () {
    final contacts = _build([
      _circle('10', 'Khan Family', [
        _member('1', userId: '11', name: 'A', relationship: 'step_father'),
        _member('2', userId: '12', name: 'B'),
      ]),
    ]);
    expect(contacts[0].subtitle, 'Step Father · Khan Family');
    expect(contacts[1].subtitle, 'Khan Family');
  });

  test('a row without an account ID merges on the exact full number, and '
      'keeps the circle order', () {
    final contacts = _build([
      _circle('10', 'First', [
        _member('1', mobile: '+91 90000-00001', relationship: 'son'),
      ]),
      _circle('20', 'Second', [
        _member('2', userId: '11', relationship: 'other'),
      ]),
    ]);
    expect(contacts.single.subtitle, 'Son · First +1 more');
  });

  test('never merges by name, last ten digits or without a country code', () {
    final contacts = _build([
      _circle('10', 'A', [
        _member('1', mobile: '+919000000001'),
        _member('2', mobile: '+449000000001'),
        _member('3', mobile: '9000000001'),
        _member('4', mobile: '9000000001'),
        _member('5', mobile: null),
        _member('6', mobile: null),
      ]),
    ]);
    expect(contacts, hasLength(6));
    expect(contacts.map((c) => c.id).toSet(), hasLength(6));
  });

  test('two accounts with one number stay two people', () {
    final contacts = _build([
      _circle('10', 'A', [
        _member('1', userId: '11', name: 'A'),
        _member('2', userId: '12', name: 'B'),
      ]),
    ]);
    expect(contacts, hasLength(2));
  });

  test('uses the most usable number among the circles', () {
    final contacts = _build([
      _circle('10', 'A', [_member('1', userId: '11', mobile: null)]),
      _circle('20', 'B', [_member('2', userId: '11', mobile: '9000000001')]),
      _circle('30', 'C', [_member('3', userId: '11')]),
    ]);
    expect(contacts.single.phone.kind, ContactPhoneKind.international);
    expect(contacts.single.circleName, 'A');
  });

  test('sorted by name, ignoring case; members without a number stay', () {
    final contacts = _build([
      _circle('10', 'A', [
        _member('1', userId: '11', name: 'zoya'),
        _member('2', userId: '12', name: 'Bilal', mobile: null),
        _member('3', userId: '13', name: 'amir'),
      ]),
    ]);
    expect(contacts.map((c) => c.name), ['amir', 'Bilal', 'zoya']);
    expect(contacts[1].uriFor(ContactAction.call), isNull);
  });

  test('keeps the account ID and every shared circle, in circle order', () {
    final contacts = _build([
      _circle('10', 'Khan Family', [_member('1', userId: '11')]),
      _circle('20', 'Villa', [
        _member('7', userId: '11'),
        _member('8', userId: '11'),
      ]),
      _circle('30', 'Office', [_member('9', userId: '11')]),
    ]);
    expect(contacts.single.userId, '11');
    expect(contacts.single.circleIds, ['10', '20', '30']);
  });

  test('a row without an account ID takes it from the person it merges '
      'into; alone it has none', () {
    final contacts = _build([
      _circle('10', 'First', [
        _member('1', mobile: '+91 90000-00001'),
        _member('2', name: 'Solo', mobile: '+919000000002'),
      ]),
      _circle('20', 'Second', [_member('3', userId: '11')]),
    ]);
    final merged = contacts.firstWhere((c) => c.name == 'Ravi');
    expect(merged.userId, '11');
    expect(merged.circleIds, ['10', '20']);
    final solo = contacts.firstWhere((c) => c.name == 'Solo');
    expect(solo.userId, isNull);
    expect(solo.circleIds, ['10']);
  });
}
