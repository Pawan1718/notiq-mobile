import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/campaigns/campaign_audience_selection.dart';

void main() {
  test('tracks unlinkedRecipientIds and totalTargetCount alongside contactIds', () {
    final selection = CampaignAudienceSelection();

    selection.toggle({
      'campaignRecipientId': 101,
      'contactId': null,
      'recipientAddress': '+918830384317',
    }, replied: false);

    selection.toggle({
      'campaignRecipientId': 102,
      'contactId': 55,
      'recipientAddress': '+919999999999',
    }, replied: false);

    expect(selection.contactIds, {55});
    expect(selection.unlinkedRecipientIds, {101});
    expect(selection.totalTargetCount, 2);
  });
}
