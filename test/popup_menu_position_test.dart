import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/core/theme/notiq_theme.dart';

void main() {
  testWidgets('app bar popup opens below the trigger in both themes', (tester) async {
    for (final theme in [NotiqTheme.light(), NotiqTheme.darkTheme()]) {
      expect(theme.popupMenuTheme.position, PopupMenuPosition.under);
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(appBar: AppBar(actions: [
          PopupMenuButton<String>(
            key: const Key('trigger'),
            offset: const Offset(0, 8),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'refresh', child: Text('Refresh')),
            ],
          ),
        ])),
      ));
      final trigger = tester.getRect(find.byKey(const Key('trigger')));
      await tester.tap(find.byKey(const Key('trigger')));
      await tester.pumpAndSettle();
      final menu = tester.getRect(find.byType(PopupMenuItem<String>));
      expect(menu.top, greaterThanOrEqualTo(trigger.bottom));
      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();
    }
  });
}
