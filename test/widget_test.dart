import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tracify/main.dart';

void main() {
  testWidgets('Tracify displays its splash screen', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MyApp());
    expect(find.text('Tracify'), findsOneWidget);
    // Let the splash delay finish so no timers are left pending.
    await tester.pump(const Duration(seconds: 2));
  });
}
