import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/constants/app_constants.dart';
import 'package:eyye24_app/main.dart';

void main() {
  testWidgets('App starts and shows the initial route', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: EyyeApp()));
    await tester.pumpAndSettle();

    expect(find.text(AppConstants.appName), findsOneWidget);
  });
}
