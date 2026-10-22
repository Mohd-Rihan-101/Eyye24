import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/auth/presentation/screens/login_screen.dart';

void main() {
  Widget wrap() => ProviderScope(
    child: MaterialApp(theme: AppTheme.light, home: const LoginScreen()),
  );
  testWidgets('Send OTP requires a valid mobile number', (tester) async {
    await tester.pumpWidget(wrap());
    ElevatedButton button() =>
        tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(button().onPressed, isNull);
    await tester.enterText(find.byType(TextFormField), '123');
    await tester.pump();
    expect(find.text('Enter a valid 10-digit number'), findsOneWidget);
    expect(button().onPressed, isNull);
    await tester.enterText(find.byType(TextFormField), '9876543210');
    await tester.pump();
    expect(button().onPressed, isNotNull);
    expect(find.text('Login'), findsOneWidget);
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.text('EMAIL (OPTIONAL)'), findsNothing);
  });
  testWidgets('Existing international country validation remains available', (
    tester,
  ) async {
    await tester.pumpWidget(wrap());
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+44').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '1234567');
    await tester.pump();
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNotNull,
    );
  });
}
