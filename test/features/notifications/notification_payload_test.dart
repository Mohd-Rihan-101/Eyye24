import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/presentation/notification_tap_router.dart';

void main() {
  group('NotificationPayload.fromData', () {
    test('parses family_invitation', () {
      final payload = NotificationPayload.fromData({
        'type': 'family_invitation',
        'family_id': '12',
        'recipient_user_id': '7',
      });

      expect(payload.type, NotificationType.familyInvitation);
      expect(payload.recipientUserId, 7);
      expect(payload.data['family_id'], '12');
    });

    test('parses sos_alert (legacy alias)', () {
      final payload = NotificationPayload.fromData({'type': 'sos_alert'});

      expect(payload.type, NotificationType.sosAlert);
      expect(payload.recipientUserId, isNull);
    });

    test('parses "sos" — the exact payload the backend sends — as an SOS '
        'alert', () {
      // SosController -> NotificationService::notify('sos', ...), plus the
      // notification_id DeliverFcm adds.
      final payload = NotificationPayload.fromData({
        'type': 'sos',
        'sos_id': '501',
        'family_id': '12',
        'notification_id': '9001',
      });

      expect(payload.type, NotificationType.sosAlert);
      expect(payload.rawType, 'sos');
      expect(payload.data['sos_id'], '501');
      expect(payload.data['family_id'], '12');
      expect(NotificationType.sosAlert.wireValue, 'sos');
    });

    test('sos_resolved and sos_acknowledged are their own types, matched '
        'exactly, never an SOS alert', () {
      expect(
        NotificationType.fromWire('sos_resolved'),
        NotificationType.sosResolved,
      );
      expect(
        NotificationType.fromWire('sos_acknowledged'),
        NotificationType.sosAcknowledged,
      );
      for (final near in [
        'SOS_RESOLVED',
        'sos_resolved ',
        'sos_resolve',
        'sos_acknowledge',
        'sos_ack',
      ]) {
        expect(
          NotificationType.fromWire(near),
          NotificationType.unknown,
          reason: near,
        );
      }
    });

    test('an unrecognised future type is unknown, with the raw type kept', () {
      final payload = NotificationPayload.fromData({'type': 'geofence_exit'});

      expect(payload.type, NotificationType.unknown);
      expect(payload.rawType, 'geofence_exit');
    });

    test('missing type, empty data and bad values never throw', () {
      expect(NotificationPayload.fromData({}).type, NotificationType.unknown);
      final odd = NotificationPayload.fromData({
        'type': null,
        'recipient_user_id': 'not-a-number',
        'count': 3,
      });
      expect(odd.type, NotificationType.unknown);
      expect(odd.recipientUserId, isNull);
      expect(odd.data, {'recipient_user_id': 'not-a-number', 'count': '3'});
    });

    test('type matching is exact — no case or partial matches', () {
      expect(
        NotificationPayload.fromData({'type': 'SOS_ALERT'}).type,
        NotificationType.unknown,
      );
      expect(
        NotificationPayload.fromData({'type': 'sos_alert_v2'}).type,
        NotificationType.unknown,
      );
      for (final near in ['SOS', 'Sos', 'sos_v2', 'sosalert', 'so']) {
        expect(
          NotificationPayload.fromData({'type': near}).type,
          NotificationType.unknown,
          reason: near,
        );
      }
    });
  });

  group('NotificationPayload encode/tryDecode', () {
    test('round-trips through the local-notification payload string', () {
      final original = NotificationPayload.fromData({
        'type': 'sos_alert',
        'recipient_user_id': '4',
      });

      final decoded = NotificationPayload.tryDecode(original.encode());

      expect(decoded?.type, NotificationType.sosAlert);
      expect(decoded?.recipientUserId, 4);
    });

    test('null, empty, malformed and non-object payloads decode to null', () {
      expect(NotificationPayload.tryDecode(null), isNull);
      expect(NotificationPayload.tryDecode(''), isNull);
      expect(NotificationPayload.tryDecode('{not json'), isNull);
      expect(NotificationPayload.tryDecode('[1,2]'), isNull);
    });
  });

  group('resolveNotificationRoute', () {
    String routeFor(String type) =>
        resolveNotificationRoute(NotificationPayload.fromData({'type': type}));

    test(
      'family_invitation opens the Safe Circle tab (Pending Invitations is pushed on top)',
      () {
        expect(routeFor('family_invitation'), RoutePaths.safeCircle);
      },
    );

    test('sos_alert opens Home', () {
      expect(routeFor('sos_alert'), RoutePaths.home);
    });

    test('sos (backend type) opens the same route as sos_alert', () {
      expect(routeFor('sos'), RoutePaths.home);
      expect(routeFor('sos'), routeFor('sos_alert'));
    });

    test('an unknown type falls back to Home', () {
      expect(routeFor('something_new'), RoutePaths.home);
    });

    test('the route never depends on ids carried by the payload', () {
      final route = resolveNotificationRoute(
        NotificationPayload.fromData({
          'type': 'family_invitation',
          'family_id': '999',
          'route': '/family/dashboard',
        }),
      );
      expect(route, RoutePaths.safeCircle);
    });
  });

  group('resolveNotificationDestination', () {
    NotificationDestination destinationFor(
      Map<String, dynamic> data, {
      bool sosApi = true,
    }) => resolveNotificationDestination(
      NotificationPayload.fromData(data),
      sosApiEnabled: sosApi,
    );

    /// Exactly what the backend sends (`NotificationService::notify` data
    /// plus the `type` and `notification_id` DeliverFcm adds).
    const backendSos = {
      'type': 'sos',
      'sos_id': '501',
      'family_id': '12',
      'notification_id': '9001',
    };

    test('a valid SOS push opens Home with that alert on top, using the '
        'supplied ids', () {
      expect(destinationFor(backendSos), (
        route: RoutePaths.home,
        pushed: '/sos/alerts/12/501',
      ));
      expect(
        destinationFor({...backendSos, 'type': 'sos_alert'}).pushed,
        '/sos/alerts/12/501',
      );
    });

    test('flag off (the default): SOS opens Home only, as before', () {
      expect(destinationFor(backendSos, sosApi: false), (
        route: RoutePaths.home,
        pushed: null,
      ));
    });

    for (final type in ['sos_resolved', 'sos_acknowledged']) {
      test('$type opens that alert over Home; flag off or bad ids: Home '
          'only', () {
        final data = {...backendSos, 'type': type};
        const homeOnly = (route: RoutePaths.home, pushed: null);
        expect(destinationFor(data), (
          route: RoutePaths.home,
          pushed: '/sos/alerts/12/501',
        ));
        expect(destinationFor(data, sosApi: false), homeOnly);
        expect(destinationFor({'type': type}), homeOnly);
        for (final bad in ['', '0', '-1', ' 12', 'abc', '12/../../auth']) {
          expect(destinationFor({...data, 'sos_id': bad}), homeOnly);
          expect(destinationFor({...data, 'family_id': bad}), homeOnly);
        }
      });
    }

    test('a missing sos_id or family_id falls back to Home only', () {
      for (final data in <Map<String, dynamic>>[
        {'type': 'sos', 'family_id': '12'},
        {'type': 'sos', 'sos_id': '501'},
        {'type': 'sos'},
        {'type': 'sos', 'notification_id': '9001'},
      ]) {
        expect(destinationFor(data), (
          route: RoutePaths.home,
          pushed: null,
        ), reason: '$data');
      }
    });

    test('a malformed id falls back to Home only; no id is made up', () {
      for (final bad in [
        '',
        ' ',
        '0',
        '-1',
        '+5',
        '1.5',
        '1e3',
        '0012',
        ' 12',
        '12 ',
        'abc',
        '12abc',
        '12/../../auth',
        '12%2F1',
        '1234567890123456789', // 19 digits
      ]) {
        expect(
          destinationFor({...backendSos, 'sos_id': bad}).pushed,
          isNull,
          reason: 'sos_id "$bad"',
        );
        expect(
          destinationFor({...backendSos, 'family_id': bad}).pushed,
          isNull,
          reason: 'family_id "$bad"',
        );
      }
    });

    test('ids are taken only from sos_id/family_id, never from other '
        'fields', () {
      expect(
        destinationFor({
          'type': 'sos',
          'id': '501',
          'sosId': '501',
          'familyId': '12',
          'notification_id': '9001',
        }).pushed,
        isNull,
      );
    });

    test('family_invitation opens Pending Invitations over Safe Circle, '
        'highlighting a valid invitation_id', () {
      for (final sosApi in [true, false]) {
        expect(
          destinationFor({
            'type': 'family_invitation',
            'invitation_id': '45',
          }, sosApi: sosApi),
          (
            route: RoutePaths.safeCircle,
            pushed: '/family/invitations?invitation_id=45',
          ),
        );
      }
    });

    test('family_invitation with a missing or invalid invitation_id opens '
        'the list without a highlight', () {
      for (final data in <Map<String, dynamic>>[
        {'type': 'family_invitation'},
        for (final bad in [
          '',
          '0',
          '-4',
          ' 45',
          '4.5',
          'abc',
          '45/../1',
          '45&x=1',
        ])
          {'type': 'family_invitation', 'invitation_id': bad},
      ]) {
        expect(destinationFor(data), (
          route: RoutePaths.safeCircle,
          pushed: RoutePaths.familyInvitations,
        ), reason: '$data');
      }
    });

    test('other types are unchanged, even with SOS-like ids and the flag '
        'on', () {
      expect(
        destinationFor({
          'type': 'family_invitation',
          'sos_id': '501',
          'family_id': '12',
        }),
        (route: RoutePaths.safeCircle, pushed: RoutePaths.familyInvitations),
      );
      expect(
        destinationFor({
          'type': 'join_approved',
          'sos_id': '501',
          'family_id': '12',
        }),
        (route: RoutePaths.home, pushed: null),
      );
      expect(destinationFor({}), (route: RoutePaths.home, pushed: null));
    });

    test('notificationPayloadId accepts positive decimal ids only', () {
      expect(notificationPayloadId('1'), '1');
      expect(notificationPayloadId('501'), '501');
      expect(notificationPayloadId('123456789012345678'), '123456789012345678');
      expect(notificationPayloadId(null), isNull);
      expect(notificationPayloadId('0'), isNull);
    });
  });
}
