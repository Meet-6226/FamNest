import 'package:famnest/entry_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shopping editor returns a trimmed item and quantity', (tester) async {
    Map<String, dynamic>? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () async {
          saved = await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (_) => const EntryDialog(heading: 'Add item', label: 'Item name', quantity: true),
          );
        },
        child: const Text('Open editor'),
      ))),
    ));
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Item name'), '  Rice  ');
    await tester.enterText(find.widgetWithText(TextFormField, 'Quantity'), '2 kg');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved, {'title': 'Rice', 'quantity': '2 kg'});
  });
}
