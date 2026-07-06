import 'package:flutter_test/flutter_test.dart';
import 'package:project_uas/main.dart';

void main() {
  testWidgets('app starts and shows splash screen', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    expect(find.text('E-Ticketing Helpdesk'), findsOneWidget);
  });
}
