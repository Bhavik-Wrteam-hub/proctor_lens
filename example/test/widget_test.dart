import 'package:example/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('waits for the person to start', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('0 events'), findsOneWidget);
  });
}
