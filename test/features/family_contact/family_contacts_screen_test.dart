import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family_contact/domain/family_contact.dart';
import 'package:eyye24_app/features/family_contact/presentation/providers/family_contacts_provider.dart';
import 'package:eyye24_app/features/family_contact/presentation/screens/family_contacts_screen.dart';

Widget _app(
  ContactAction action, {
  FamilyContacts? contacts,
  ContactActionLauncher? launcher,
}) => ProviderScope(
  overrides: [
    if (contacts != null) familyContactsProvider.overrideWithValue(contacts),
    if (launcher != null)
      contactActionLauncherProvider.overrideWithValue(launcher),
  ],
  child: MaterialApp(
    theme: AppTheme.light,
    home: FamilyContactsScreen(action: action),
  ),
);

void main() {
  testWidgets('Call Family lists sample contacts with a Call action', (
    tester,
  ) async {
    await tester.pumpWidget(_app(ContactAction.call));
    await tester.pumpAndSettle();

    expect(find.text('Call Family'), findsOneWidget);
    expect(find.textContaining('Showing sample contacts'), findsOneWidget);
    expect(find.text('Ayesha Khan'), findsOneWidget);
    expect(find.text('Mother'), findsOneWidget);
    expect(find.text('+91 98765 43210'), findsOneWidget);
    expect(find.text('Call'), findsNWidgets(3));
    expect(find.text('WhatsApp'), findsNothing);
  });

  testWidgets('Message Family uses the WhatsApp action', (tester) async {
    await tester.pumpWidget(_app(ContactAction.whatsapp));
    await tester.pumpAndSettle();

    expect(find.text('Message Family'), findsOneWidget);
    expect(find.text('WhatsApp'), findsNWidgets(3));
    expect(find.text('Call'), findsNothing);
  });

  testWidgets('confirming hands the action to the launcher', (tester) async {
    final launched = <(ContactAction, String)>[];
    await tester.pumpWidget(
      _app(
        ContactAction.call,
        launcher: (action, contact) async {
          launched.add((action, contact.name));
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Call').first);
    await tester.pumpAndSettle();
    expect(find.text('Call Ayesha Khan?'), findsOneWidget);

    await tester.tap(find.text('Call Now'));
    await tester.pumpAndSettle();

    expect(launched, [(ContactAction.call, 'Ayesha Khan')]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('without a launcher the number is copied instead', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(_app(ContactAction.whatsapp));
    await tester.pumpAndSettle();

    await tester.tap(find.text('WhatsApp').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open WhatsApp'));
    await tester.pumpAndSettle();

    expect(copied, '+91 98765 43210');
    expect(find.textContaining('Number copied'), findsOneWidget);
  });

  testWidgets('cancelling the sheet does nothing', (tester) async {
    await tester.pumpWidget(_app(ContactAction.call));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Call').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Call Family'), findsOneWidget);
  });

  testWidgets('shows an empty state when there are no contacts', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(ContactAction.call, contacts: const FamilyContacts(contacts: [])),
    );
    await tester.pumpAndSettle();

    expect(find.text('No family contacts yet'), findsOneWidget);
  });

  testWidgets('small screen does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(ContactAction.whatsapp));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WhatsApp').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
