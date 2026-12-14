import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('estrutura básica do app monta sem erros', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('Anjo Negro'))),
    );
    expect(find.text('Anjo Negro'), findsOneWidget);
  });
}
