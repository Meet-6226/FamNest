import 'package:famnest/main.dart' as famnest;
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('explains missing environment configuration', (tester) async {
    await famnest.main();
    await tester.pumpAndSettle();
    expect(
      find.text('Set the FamNest API and Supabase configuration to continue.'),
      findsOneWidget,
    );
  });
}
