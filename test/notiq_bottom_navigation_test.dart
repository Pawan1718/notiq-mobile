import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/core/router/notiq_bottom_navigation.dart';
import 'package:notiq_mobile/core/theme/notiq_theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('four tabs, selection and badge (dark=$dark)', (tester) async {
      var index = 0;
      await tester.pumpWidget(MaterialApp(
        theme: dark ? NotiqTheme.darkTheme() : NotiqTheme.light(),
        home: Scaffold(bottomNavigationBar: StatefulBuilder(
          builder: (context, setState) => NotiqBottomNavigation(
            selectedIndex: index,
            unreadCount: 120,
            onSelected: (next) => setState(() => index = next),
          ),
        )),
      ));
      expect(find.byType(NavigationDestination), findsNWidgets(4));
      for (final label in ['Chats', 'Campaigns', 'Audience', 'Tools']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Home'), findsNothing);
      expect(find.text('99+'), findsWidgets);
      await tester.tap(find.text('Tools'));
      await tester.pumpAndSettle();
      expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 3);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('zero or unknown unread count has no badge', (tester) async {
    for (final count in <int?>[0, null]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        bottomNavigationBar: NotiqBottomNavigation(
          selectedIndex: 0, unreadCount: count, onSelected: (_) {},
        ),
      )));
      expect(find.byType(Badge), findsNothing);
    }
  });
}
