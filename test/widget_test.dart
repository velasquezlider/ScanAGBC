// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';

import 'package:scanagbc/app.dart';

void main() {
  testWidgets('Render login screen', (WidgetTester tester) async {
    await tester.pumpWidget(const ScanAgbcApp());

    expect(find.text('Bienvenido'), findsOneWidget);
    expect(find.text('Iniciar sesion'), findsOneWidget);
    expect(find.text('Olvide mi contrasena'), findsOneWidget);
  });
}
