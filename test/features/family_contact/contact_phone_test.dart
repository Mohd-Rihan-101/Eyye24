import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/family_contact/domain/contact_phone.dart';

void main() {
  for (final stored in const [
    '+919000000001',
    '+91 90000 00001',
    ' +91-90000-00001 ',
    '+91 (90000) 00.001',
  ]) {
    test('"$stored" works for the dialer and WhatsApp', () {
      final phone = ContactPhone.parse(stored);
      expect(phone.kind, ContactPhoneKind.international);
      expect(phone.dialUri.toString(), 'tel:+919000000001');
      expect(phone.whatsAppUri.toString(), 'https://wa.me/919000000001');
      expect(phone.international, '+919000000001');
      expect(phone.display, stored.trim());
    });
  }

  for (final (stored, digits) in const [
    ('90000 00001', '9000000001'),
    ('09000000001', '09000000001'),
    ('919000000001', '919000000001'),
  ]) {
    test('"$stored" has no country code: dialled as stored, no WhatsApp', () {
      final phone = ContactPhone.parse(stored);
      expect(phone.kind, ContactPhoneKind.withoutCountryCode);
      expect(phone.dialUri.toString(), 'tel:$digits');
      expect(phone.whatsAppUri, isNull);
      expect(phone.international, isNull);
    });
  }

  for (final stored in const [null, '', '   ']) {
    test('"$stored" is missing', () {
      final phone = ContactPhone.parse(stored);
      expect(phone.kind, ContactPhoneKind.missing);
      expect(phone.dialUri, isNull);
      expect(phone.whatsAppUri, isNull);
    });
  }

  for (final stored in const [
    'not a number',
    '*#06#',
    '+91900000*0001',
    '+0123456789',
    '+1234567',
    '+1234567890123456',
    '112',
    '1234567890123456',
    '9000000001,,9',
    '9000000001;ext=2',
  ]) {
    test('"$stored" is not a valid number and never reaches a link', () {
      final phone = ContactPhone.parse(stored);
      expect(phone.kind, ContactPhoneKind.invalid);
      expect(phone.display, isEmpty);
      expect(phone.dialUri, isNull);
      expect(phone.whatsAppUri, isNull);
    });
  }
}
