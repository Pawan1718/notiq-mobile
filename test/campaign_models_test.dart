import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/campaigns/campaign_repository.dart';
import 'package:notiq_mobile/features/campaigns/campaign_retarget_sheet.dart';
import 'package:notiq_mobile/features/campaigns/campaigns_page.dart';

void main() {
  test('campaign list matches backend payload', () {
    final page = CampaignPage.fromJson({
      'items': [{'id': 7, 'name': 'Fall', 'status': 'Scheduled',
        'totalRecipients': 10, 'sentCount': 0, 'failedCount': 0}],
      'totalPages': 2,
    });
    expect(page.items.single.name, 'Fall');
    expect(page.items.single.status, 'Scheduled');
    expect(page.items.single.total, 10);
    expect(page.totalPages, 2);
  });
  test('server permissions drive campaign actions', () {
    final detail = CampaignDetail.fromJson({
      'id': 7, 'name': 'Fall', 'status': 'Draft', 'isDraft': true,
      'canPublishDraft': true, 'canCancel': false, 'canEditDraft': true,
    });
    expect(detail.canPublish, true);
    expect(detail.canCancel, false);
    expect(detail.canEditDraft, true);
  });
  test('recipient reports respect nested page envelope', () {
    final report = RecipientReport.fromJson({
      'summary': {'total': 3, 'failed': 1},
      'recipients': {
        'items': [{'recipientName': 'Test', 'recipientAddress': '100', 'status': 1}],
        'totalPages': 2,
      },
    });
    expect(report.recipients.length, 1);
    expect(report.totalPages, 2);
    expect(number(report.summary['failed']), 1);
  });
  test('campaign detail status label formats CompletedWithFailures and PartiallyCancelled accurately', () {
    expect(
      formatCampaignDetailStatusLabel('CompletedWithFailures', failedCount: 3),
      'Completed with failures',
    );
    expect(
      formatCampaignDetailStatusLabel('CompletedWithFailures', failedCount: 0),
      'Completed',
    );
    expect(
      formatCampaignDetailStatusLabel('PartiallyCancelled', failedCount: 0),
      'Partially cancelled',
    );
    expect(
      formatCampaignDetailStatusLabel('Cancelled', failedCount: 0),
      'Cancelled',
    );
  });
  test('retarget seed payload includes parentCampaignId and triggerEvent for lineage', () {
    final seed = buildRetargetSeedPayload(
      campaignId: 42,
      campaignName: 'Follow-up 42',
      contactGroupId: 99,
      retargetContactIds: [12, 5, 19],
    );
    expect(seed['parentCampaignId'], 42);
    expect(seed['triggerEvent'], 'ManualRetarget');
    expect(seed['contactGroupId'], 99);
    expect(seed['retargetContactIds'], [5, 12, 19]);
  });
}
