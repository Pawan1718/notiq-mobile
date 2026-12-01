import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:notiq_mobile/core/auth/secure_session_store.dart';
import 'package:notiq_mobile/core/auth/auth_models.dart';
import 'package:notiq_mobile/features/campaigns/campaign_repository.dart';
import 'package:notiq_mobile/features/contacts/contact_organize_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('old unauthorized response cannot clear a newer session', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureSessionStore(const FlutterSecureStorage());
    final expiry = DateTime.now().toUtc().add(const Duration(hours: 1));
    await store.save(token:'old', expiresAt:expiry, tenantId:1);
    await store.save(token:'new', expiresAt:expiry, tenantId:2);
    expect(await store.clearIfToken('old'), isFalse);
    expect((await store.readSession())?.tenantId,2);
    expect(await store.clearIfToken('new'),isTrue);
    expect(await store.readValidToken(),isNull);
  });
  test('expired login and invalid tenant rejected', () {
    expect(() => LoginSession.fromJson({'accessToken':'test','tenantId':1,'expiresAtUtc':'2000-01-01T00:00:00Z'}),throwsFormatException);
    expect(() => LoginSession.fromJson({'accessToken':'test','tenantId':0,'expiresAtUtc':'2099-01-01T00:00:00Z'}),throwsFormatException);
  });
  test('web enum strings and numbers map identically', () {
    expect(campaignChannelNumber('WhatsApp'),4);
    expect(campaignChannelNumber(4),4);
    expect(campaignAudienceNumber('ContactGroup'),3);
    expect(campaignAudienceNumber('ImportedCsv'),4);
  });
  test('CSV extracts phone column and handles quoted commas', () {
    expect(parseMobileImportFile('name,phone\n"Example, A",+15551234567','test.csv'),['+15551234567']);
    expect(() => parseMobileImportFile('name,email\na,b','test.csv'),throwsFormatException);
    expect(() => parseMobileImportFile('phone\n"123','test.csv'),throwsFormatException);
    expect(parseMobileImportFile('123,456\n789','test.txt'),['123','456','789']);
  });
}
