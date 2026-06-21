import 'package:flutter_test/flutter_test.dart';

import 'package:stillfiti_mobile/main.dart';

void main() {
  testWidgets('StillFiti starts on auth screen', (WidgetTester tester) async {
    await tester.pumpWidget(const StillFitiApp());

    expect(find.text('StillFiti'), findsOneWidget);
    expect(find.text('Sign In'), findsWidgets);
    expect(find.text('Create Account'), findsWidgets);
  });
}
