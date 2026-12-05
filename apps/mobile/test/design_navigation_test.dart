import 'package:famnest/design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('bottom navigation keeps the active family when opening Shopping', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            bottomNavigationBar: NestNavigation(index: 0, family: 'household'),
          ),
        ),
        GoRoute(
          path: '/workspace',
          builder: (_, state) => Scaffold(
            body: Text(
              '${state.uri.queryParameters['family']} / ${state.uri.queryParameters['view']}',
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('Shopping'));
    await tester.pumpAndSettle();
    expect(find.text('household / shopping'), findsOneWidget);
  });
}
