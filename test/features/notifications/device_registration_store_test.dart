import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/notifications/data/device_registration_store.dart';

import '../../support/demo_test_doubles.dart' show FakeLocalStore;

void main() {
  test('round-trips per user, under separate keys', () async {
    final local = FakeLocalStore();
    final store = DeviceRegistrationStore(local);
    await store.write(1, const DeviceRegistration(deviceId: '15', token: 'a'));
    await store.write(2, const DeviceRegistration(deviceId: '16', token: 'b'));

    expect((await store.read(1))?.deviceId, '15');
    expect((await store.read(1))?.token, 'a');
    expect((await store.read(2))?.deviceId, '16');
    expect(local.values.keys, ['eyye24_push_device_1', 'eyye24_push_device_2']);

    await store.delete(1);
    expect(await store.read(1), isNull);
    expect((await store.read(2))?.deviceId, '16');
  });

  test('missing or unreadable records read as null', () async {
    final local = FakeLocalStore();
    final store = DeviceRegistrationStore(local);
    expect(await store.read(1), isNull);

    for (final raw in [
      'not json',
      '[]',
      '{"device_id": 15, "token": "a"}',
      '{"device_id": "", "token": "a"}',
      '{"device_id": "15"}',
    ]) {
      local.values['eyye24_push_device_1'] = raw;
      expect(await store.read(1), isNull, reason: raw);
    }
  });

  test('toString never contains the token', () {
    const registration = DeviceRegistration(
      deviceId: '15',
      token: 'secret-fcm',
    );
    expect(registration.toString(), isNot(contains('secret-fcm')));
  });
}
