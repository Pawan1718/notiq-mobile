import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/core/theme/notiq_theme.dart';
import 'package:notiq_mobile/features/inbox/widgets/inbox_skeleton.dart';
import 'package:notiq_mobile/features/inbox/widgets/inbox_filter_bar.dart';

void main() {
  testWidgets('channel loading placeholders are theme-aware and non-interactive', (tester) async {
    for (final theme in [NotiqTheme.light(), NotiqTheme.darkTheme()]) {
      await tester.pumpWidget(MaterialApp(theme: theme, home: const Scaffold(
        body: Column(children: [InboxChannelFilterSkeleton()]),
      )));
      expect(find.byType(InboxChannelFilterSkeleton), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('inbox and conversation skeletons render in both themes without spinner', (tester) async {
    for (final theme in [NotiqTheme.light(), NotiqTheme.darkTheme()]) {
      for (final skeleton in [const InboxListSkeleton(), const ConversationSkeleton()]) {
        await tester.pumpWidget(MaterialApp(theme: theme, home: Scaffold(body: skeleton)));
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(tester.takeException(), isNull);
      }
    }
  });
}
