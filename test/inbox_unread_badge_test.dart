import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/core/theme/notiq_theme.dart';
import 'package:notiq_mobile/features/inbox/inbox_page.dart';

void main() {
  for (final dark in [false, true]) {
    for (final count in [1, 99, 1000]) {
      testWidgets('unread badge fits narrow list: dark=$dark count=$count',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: dark ? NotiqTheme.darkTheme() : NotiqTheme.light(),
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Center(
                child: SizedBox(
                  width: 320,
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      ListTile(
                        leading: const CircleAvatar(radius: 25),
                        title: const Text('Customer', maxLines: 1),
                        subtitle: const Text('Message preview', maxLines: 2),
                        trailing: InboxUnreadBadge(count: count),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ));
        expect(tester.takeException(), isNull);
        expect(find.text(count > 99 ? '99+' : '$count'), findsOneWidget);
        final badgeWidth = tester.getSize(find.byType(InboxUnreadBadge)).width;
        expect(badgeWidth, lessThan(120));
        expect(badgeWidth, greaterThanOrEqualTo(24));
      });
    }
  }
}
