import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/screens/member_detail_screen.dart';

Widget _wrap(Widget child) {
  return ProviderScope(
    child: MaterialApp(theme: AppTheme.light, home: child),
  );
}

const _self = FamilyMember(
  id: 'local-member-1',
  displayName: 'You',
  permissionValue: 'admin',
  isCurrentUser: true,
);

const _other = FamilyMember(
  id: 'local-member-2',
  displayName: 'Alex',
  permissionValue: 'view',
  relationship: 'son',
  isCurrentUser: false,
);

void main() {
  testWidgets('renders member info honestly, no Remove button for self', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const MemberDetailScreen(member: _self)));

    expect(find.text('You (You)'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
    expect(find.text('Remove Member'), findsNothing);
    expect(find.text('Manage Permission'), findsOneWidget);
  });

  testWidgets('renders a non-self member with a Remove Member action', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const MemberDetailScreen(member: _other)));

    expect(find.text('Alex'), findsOneWidget);
    expect(find.text('View'), findsOneWidget);
    expect(find.text('Son'), findsOneWidget);
    expect(find.text('Remove Member'), findsOneWidget);
  });

  testWidgets('Manage Permission opens a dialog with all permission levels', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const MemberDetailScreen(member: _other)));

    await tester.tap(find.text('Manage Permission'));
    await tester.pumpAndSettle();

    expect(find.text('View'), findsWidgets);
    expect(find.text('Admin'), findsOneWidget);
    expect(find.text('Emergency Only'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
  });

  // Without a family ID (a legacy route) no member API can be called: the
  // screen says where to manage the member and never claims success. The
  // real calls are covered in family_management_flow_test.dart.
  testWidgets('without a family, saving a permission sends nothing and does '
      'not claim success', (tester) async {
    await tester.pumpWidget(_wrap(const MemberDetailScreen(member: _other)));

    await tester.tap(find.text('Manage Permission'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Safe Circle dashboard'), findsOneWidget);
    expect(find.textContaining('Permission changed'), findsNothing);
  });

  testWidgets(
    'Remove Member shows a confirmation; without a family it sends nothing '
    'and shows no "removed" success',
    (tester) async {
      await tester.pumpWidget(_wrap(const MemberDetailScreen(member: _other)));

      await tester.tap(find.text('Remove Member'));
      await tester.pumpAndSettle();

      expect(find.text('Remove member?'), findsOneWidget);

      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Safe Circle dashboard'), findsOneWidget);
      expect(find.textContaining('removed'), findsNothing);
    },
  );
}
