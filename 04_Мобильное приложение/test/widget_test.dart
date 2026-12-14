import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:musicrental_mobile/api_client.dart';
import 'package:musicrental_mobile/screens/login_screen.dart';

void main() {
  testWidgets('login screen renders demo accounts', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = ApiClient();
    await api.load();

    await tester.pumpWidget(
      MaterialApp(
        home: LoginScreen(api: api, onLoggedIn: () {}),
      ),
    );

    expect(find.text('АРЕНДА\nМУЗЫКИ\nПОД КЛЮЧ'), findsOneWidget);
    expect(find.text('АРЕНДАТОР'), findsOneWidget);
    expect(find.text('ВОЙТИ'), findsOneWidget);
  });
}
