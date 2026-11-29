import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/session/oauth_broker.dart';

void main() {
  test('OAuthProviderKind parses google and spotify case-insensitively', () {
    expect(OAuthProviderKind.tryParse('google'), OAuthProviderKind.google);
    expect(OAuthProviderKind.tryParse(' SPOTIFY '), OAuthProviderKind.spotify);
    expect(OAuthProviderKind.tryParse('apple'), isNull);
  });

  test('FakeOAuthBroker records signIn and discardSession calls', () async {
    final broker = FakeOAuthBroker(
      nextResult: const OAuthBrokerSuccess('supa-jwt-123'),
    );
    expect(broker.isConfigured, isTrue);

    final res = await broker.signIn(OAuthProviderKind.google);
    expect(res, isA<OAuthBrokerSuccess>());
    expect((res as OAuthBrokerSuccess).accessToken, 'supa-jwt-123');
    expect(broker.signInCalls, [OAuthProviderKind.google]);

    await broker.discardSession();
    expect(broker.discardCount, 1);
  });

  test('SupabaseOAuthBroker reports unconfigured when keys are empty', () async {
    final broker = SupabaseOAuthBroker(url: '', anonKey: '');
    expect(broker.isConfigured, isFalse);
    expect(broker.redirectUrl, SupabaseOAuthBroker.mobileRedirectUrl);

    final res = await broker.signIn(OAuthProviderKind.spotify);
    expect(res, isA<OAuthBrokerFailure>());
  });
}
