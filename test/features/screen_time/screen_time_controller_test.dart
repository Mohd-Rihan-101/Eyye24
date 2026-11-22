import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/screen_time/data/screen_time_native_api.dart';
import 'package:eyye24_app/features/screen_time/domain/screen_time.dart';
import 'package:eyye24_app/features/screen_time/domain/screen_time_access.dart';
import 'package:eyye24_app/features/screen_time/presentation/providers/screen_time_providers.dart';

import '../../support/demo_test_doubles.dart';
import 'screen_time_test_doubles.dart';

ProviderContainer _container({
  required ScreenTimePlatform platform,
  FakeLocalStore? store,
  FakeAndroidUsageStatsApi? android,
  FakeIosFamilyControlsApi? ios,
  FakeScreenTimeSync? sync,
  bool demoMode = true,
}) {
  final c = ProviderContainer(
    overrides: screenTimeOverrides(
      platform: platform,
      store: store,
      android: android,
      ios: ios,
      sync: sync,
      demoMode: demoMode,
    ),
  );
  addTearDown(c.dispose);
  c.listen(screenTimeControllerProvider, (_, _) {});
  return c;
}

ScreenTimeController _ctl(ProviderContainer c) =>
    c.read(screenTimeControllerProvider.notifier);

/// Lets the build-time refresh run, then runs a final one to completion.
Future<ScreenTimeState> _settle(ProviderContainer c) async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  await _ctl(c).refresh();
  return c.read(screenTimeControllerProvider);
}

FakeLocalStore _consented() => FakeLocalStore()
  ..values[consentKey] = jsonEncode({
    'granted_at': DateTime(2026, 11, 20).toUtc().toIso8601String(),
  });

RawUsageEvents _youtubeToday(int minutes) {
  final b = EventsBuilder()..session(0, at(0, 9), at(0, 9, minutes));
  return RawUsageEvents(
    ownPackage: 'com.eyye24.app',
    homePackages: const {},
    packages: const ['com.google.android.youtube'],
    labels: const {'com.google.android.youtube': 'YouTube'},
    events: b.events,
  );
}

void main() {
  group('Android', () {
    test('asks for consent first and reads nothing before it', () async {
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted);
      final c = _container(platform: ScreenTimePlatform.android, android: api);

      final state = await _settle(c);

      expect(state.phase, ScreenTimePhase.consentRequired);
      expect(state.report, isNull);
      expect(api.queries, isEmpty);
    });

    test(
      'consent is saved; then Usage Access is required when denied',
      () async {
        final store = FakeLocalStore();
        final api = FakeAndroidUsageStatsApi();
        final c = _container(
          platform: ScreenTimePlatform.android,
          store: store,
          android: api,
        );
        await _settle(c);

        await _ctl(c).grantConsent();

        expect(jsonDecode(store.values[consentKey]!), contains('granted_at'));
        final state = c.read(screenTimeControllerProvider);
        expect(state.phase, ScreenTimePhase.accessRequired);
        expect(state.access, ScreenTimeAccess.denied);
        expect(api.queries, isEmpty);
      },
    );

    test('requesting access opens Usage Access settings; granting it is '
        'picked up on the next refresh (resume)', () async {
      final api = FakeAndroidUsageStatsApi()..events = _youtubeToday(40);
      final c = _container(
        platform: ScreenTimePlatform.android,
        store: _consented(),
        android: api,
      );
      await _settle(c);

      await _ctl(c).requestAccess();
      expect(api.settingsOpened, 1);
      expect(
        c.read(screenTimeControllerProvider).phase,
        ScreenTimePhase.accessRequired,
      );

      api.access = ScreenTimeAccess.granted; // user turned it on
      final state = await _settle(c);

      expect(state.phase, ScreenTimePhase.ready);
      expect(state.report!.isSample, isFalse);
      expect(state.report!.todayTotal, const Duration(minutes: 40));
      expect(state.report!.todayApps.single.name, 'YouTube');
    });

    test('settings that cannot be opened explain the manual path', () async {
      final api = FakeAndroidUsageStatsApi()..settingsOpenable = false;
      final c = _container(
        platform: ScreenTimePlatform.android,
        store: _consented(),
        android: api,
      );
      await _settle(c);

      await _ctl(c).requestAccess();

      final state = c.read(screenTimeControllerProvider);
      expect(state.phase, ScreenTimePhase.accessRequired);
      expect(state.message, contains('Special app access'));
    });

    test('a granted phone with no recorded use shows "no data", not zeros '
        'dressed up as a report', () async {
      final c = _container(
        platform: ScreenTimePlatform.android,
        store: _consented(),
        android: FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted),
      );
      final state = await _settle(c);
      expect(state.phase, ScreenTimePhase.noData);
    });

    test('saves a local snapshot of each successful read', () async {
      final store = _consented();
      final c = _container(
        platform: ScreenTimePlatform.android,
        store: store,
        android: FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
          ..events = _youtubeToday(30),
      );
      await _settle(c);

      final saved = ScreenTimeReport.fromJson(
        (jsonDecode(store.values[snapshotKey]!) as Map).cast<String, dynamic>(),
      );
      expect(saved.todayTotal, const Duration(minutes: 30));
      expect(saved.week.days, hasLength(7));
    });

    test(
      'Usage Access revoked between checks -> access required again',
      () async {
        final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
          ..events = _youtubeToday(30);
        final c = _container(
          platform: ScreenTimePlatform.android,
          store: _consented(),
          android: api,
        );
        expect((await _settle(c)).phase, ScreenTimePhase.ready);

        api.access = ScreenTimeAccess.denied;
        final state = await _settle(c);

        expect(state.phase, ScreenTimePhase.accessRequired);
        expect(state.report, isNull);
      },
    );

    test(
      'a failed read falls back to the saved snapshot, marked stale',
      () async {
        final store = _consented();
        final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
          ..events = _youtubeToday(25);
        final c = _container(
          platform: ScreenTimePlatform.android,
          store: store,
          android: api,
        );
        await _settle(c);

        api.queryError = const ScreenTimeUnavailableException('boom');
        final state = await _settle(c);

        expect(state.phase, ScreenTimePhase.ready);
        expect(state.isStale, isTrue);
        expect(state.report!.todayTotal, const Duration(minutes: 25));
      },
    );

    test('a failed read with nothing saved is "unavailable", never sample '
        'data', () async {
      final c = _container(
        platform: ScreenTimePlatform.android,
        store: _consented(),
        android: FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
          ..queryError = const ScreenTimeUnavailableException(),
      );
      final state = await _settle(c);
      expect(state.phase, ScreenTimePhase.unavailable);
      expect(state.report, isNull);
    });

    test('sync is "not connected" while there is no backend API', () async {
      final c = _container(
        platform: ScreenTimePlatform.android,
        store: _consented(),
        android: FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
          ..events = _youtubeToday(10),
      );
      final state = await _settle(c);
      expect(state.sync!.state, ScreenTimeSyncState.notConnected);
    });

    test(
      'a backend sync failure keeps the local report and reports failed',
      () async {
        final sync = FakeScreenTimeSync(error: Exception('500'));
        final c = _container(
          platform: ScreenTimePlatform.android,
          store: _consented(),
          android: FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
            ..events = _youtubeToday(10),
          sync: sync,
        );
        final state = await _settle(c);
        expect(state.phase, ScreenTimePhase.ready);
        expect(state.sync!.state, ScreenTimeSyncState.failed);

        sync.error = null;
        final retried = await _settle(c);
        expect(retried.sync!.state, ScreenTimeSyncState.synced);
        expect(sync.uploads.last, hasLength(7));
      },
    );

    test('withdrawing consent stops reading, deletes the snapshot and points '
        'at the still-on Usage Access switch', () async {
      final store = _consented();
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
        ..events = _youtubeToday(10);
      final c = _container(
        platform: ScreenTimePlatform.android,
        store: store,
        android: api,
      );
      await _settle(c);
      expect(store.values, contains(snapshotKey));

      await _ctl(c).withdrawConsent();
      final reads = api.queries.length;
      final state = await _settle(c);

      expect(state.phase, ScreenTimePhase.consentRequired);
      expect(state.consent.withdrawnAt, isNotNull);
      expect(state.access, ScreenTimeAccess.granted);
      expect(store.values, isNot(contains(snapshotKey)));
      expect(api.queries.length, reads, reason: 'no usage read after withdraw');
    });

    test('consent belongs to the user: another account starts over', () async {
      final store = _consented();
      store.values['eyye24_local_screen_time_consent_2'] = '{}';
      final c = _container(
        platform: ScreenTimePlatform.android,
        store: store,
        android: FakeAndroidUsageStatsApi(),
      );
      expect((await _settle(c)).phase, ScreenTimePhase.accessRequired);
      expect(
        store.values['eyye24_local_screen_time_consent_2'],
        '{}',
        reason: 'user 1 never touches user 2',
      );
    });
  });

  group('iOS', () {
    test('without the native Screen Time code -> not configured', () async {
      final c = _container(
        platform: ScreenTimePlatform.ios,
        store: _consented(),
        ios: FakeIosFamilyControlsApi()..notConfigured = true,
      );
      expect((await _settle(c)).phase, ScreenTimePhase.notConfigured);
    });

    test('iOS < 16 -> unavailable with the reason', () async {
      final c = _container(
        platform: ScreenTimePlatform.ios,
        store: _consented(),
        ios: FakeIosFamilyControlsApi(status: ScreenTimeAccess.unavailable),
      );
      final state = await _settle(c);
      expect(state.phase, ScreenTimePhase.unavailable);
      expect(state.message, contains('iOS 16'));
    });

    test('not determined -> authorization required; individual and child '
        'requests reach Family Controls', () async {
      final ios = FakeIosFamilyControlsApi()
        ..requestResult = ScreenTimeAccess.denied;
      final c = _container(
        platform: ScreenTimePlatform.ios,
        store: _consented(),
        ios: ios,
      );
      expect((await _settle(c)).phase, ScreenTimePhase.accessRequired);

      await _ctl(c).requestAccess(child: true);
      expect(ios.calls, ['request:child']);
      final denied = c.read(screenTimeControllerProvider);
      expect(denied.phase, ScreenTimePhase.accessRequired);
      expect(denied.access, ScreenTimeAccess.denied);

      ios.requestResult = ScreenTimeAccess.granted;
      await _ctl(c).requestAccess();
      expect(ios.calls.last, 'request:individual');
      expect(
        c.read(screenTimeControllerProvider).phase,
        ScreenTimePhase.iosReport,
      );
    });

    test('authorized: Apple report only — no usage figures in Flutter, sync '
        'unsupported on this platform, limit shared for the report', () async {
      final ios = FakeIosFamilyControlsApi(status: ScreenTimeAccess.granted);
      final c = _container(
        platform: ScreenTimePlatform.ios,
        store: _consented(),
        ios: ios,
      );
      final state = await _settle(c);

      expect(state.phase, ScreenTimePhase.iosReport);
      expect(state.report, isNull);
      expect(state.sync!.state, ScreenTimeSyncState.unsupportedOnPlatform);
      expect(ios.sharedLimit, const Duration(hours: 4));
    });

    test('limit alerts: pick apps, start at the limit, stop', () async {
      final ios = FakeIosFamilyControlsApi(status: ScreenTimeAccess.granted)
        ..pickResult = const IosActivitySelection(
          applications: 2,
          categories: 1,
        );
      final c = _container(
        platform: ScreenTimePlatform.ios,
        store: _consented(),
        ios: ios,
      );
      await _settle(c);

      await _ctl(c).pickIosActivities();
      expect(
        c.read(screenTimeControllerProvider).iosAlerts!.selection.applications,
        2,
      );
      expect(
        await _ctl(c).startIosLimitAlerts(const Duration(hours: 3)),
        isTrue,
      );
      expect(
        c.read(screenTimeControllerProvider).iosAlerts!.threshold,
        const Duration(hours: 3),
      );
      await _ctl(c).stopIosLimitAlerts();
      expect(
        c.read(screenTimeControllerProvider).iosAlerts!.isMonitoring,
        isFalse,
      );
      expect(ios.calls, ['pick', 'start:180', 'stop']);
    });

    test(
      'withdrawing consent stops alerts and revokes authorization',
      () async {
        final ios = FakeIosFamilyControlsApi(status: ScreenTimeAccess.granted);
        final c = _container(
          platform: ScreenTimePlatform.ios,
          store: _consented(),
          ios: ios,
        );
        await _settle(c);

        await _ctl(c).withdrawConsent();

        expect(ios.calls, containsAllInOrder(['stop', 'revoke']));
        expect(
          c.read(screenTimeControllerProvider).phase,
          ScreenTimePhase.consentRequired,
        );
      },
    );
  });

  group('other platforms', () {
    test(
      'demo builds: labelled sample data, never saved as a snapshot',
      () async {
        final store = FakeLocalStore();
        final c = _container(
          platform: ScreenTimePlatform.unsupported,
          store: store,
        );
        final state = await _settle(c);
        expect(state.phase, ScreenTimePhase.ready);
        expect(state.report!.isSample, isTrue);
        expect(store.values, isNot(contains(snapshotKey)));
      },
    );

    test('non-demo builds: unavailable, no sample data', () async {
      final c = _container(
        platform: ScreenTimePlatform.unsupported,
        demoMode: false,
      );
      final state = await _settle(c);
      expect(state.phase, ScreenTimePhase.unavailable);
      expect(state.report, isNull);
    });

    test('Android and iOS never use sample data, even in demo builds', () {
      for (final platform in [
        ScreenTimePlatform.android,
        ScreenTimePlatform.ios,
      ]) {
        final c = _container(platform: platform);
        expect(c.read(screenTimeUsesSampleDataProvider), isFalse);
      }
    });
  });
}
