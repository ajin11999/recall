import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:recall/screens/login_screen.dart';
import 'package:recall/theme/app_theme.dart';

void main() {
  group('UI Tests', () {
    testWidgets('verify login screen rendering in light theme', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: LoginScreen(onLogin: (url, token) async {}),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Recall'), findsOneWidget);
      expect(find.text('Server URL'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Log in'), findsOneWidget);
    });

    testWidgets('verify login screen rendering in dark theme', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark(),
        home: LoginScreen(onLogin: (url, token) async {}),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Connect to your vault'), findsOneWidget);
      expect(find.text('Manual Books'), findsOneWidget);
    });
  });
}
