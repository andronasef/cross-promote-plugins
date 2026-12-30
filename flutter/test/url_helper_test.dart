import 'package:test/test.dart';
import 'package:cross_promote_flutter/src/utils/url_helper.dart';

void main() {
  group('UrlHelper', () {
    test('normalizeBaseUrl trims trailing slashes', () {
      expect(
        UrlHelper.normalizeBaseUrl('https://promo.example.com/'),
        'https://promo.example.com',
      );
      expect(
        UrlHelper.normalizeBaseUrl('https://promo.example.com///'),
        'https://promo.example.com',
      );
    });

    test('normalizeBaseUrl strips redundant /api/v1 suffix', () {
      expect(
        UrlHelper.normalizeBaseUrl('https://promo.example.com/api/v1'),
        'https://promo.example.com',
      );
      expect(
        UrlHelper.normalizeBaseUrl('https://promo.example.com/api/v1/'),
        'https://promo.example.com',
      );
    });

    test('normalizeBaseUrl strips redundant /api suffix', () {
      expect(
        UrlHelper.normalizeBaseUrl('https://promo.example.com/api'),
        'https://promo.example.com',
      );
    });

    test('buildFeedUri constructs proper path and query params', () {
      final uri = UrlHelper.buildFeedUri(
        baseUrl: 'https://promo.example.com/api/v1',
        sourceAppId: 'app_123',
        os: 'ios',
        locale: 'en-US',
        limit: 5,
        categories: ['Games', 'Soundboards'],
      );

      expect(uri.scheme, 'https');
      expect(uri.host, 'promo.example.com');
      expect(uri.path, '/api/v1/feed');
      expect(uri.queryParameters['source_app_id'], 'app_123');
      expect(uri.queryParameters['os'], 'ios');
      expect(uri.queryParameters['locale'], 'en-US');
      expect(uri.queryParameters['limit'], '5');
      expect(uri.queryParameters['categories'], 'Games,Soundboards');
    });

    test('buildEventsUri targets pinned /api/v1/events', () {
      final uri = UrlHelper.buildEventsUri('https://promo.example.com');
      expect(uri.toString(), 'https://promo.example.com/api/v1/events');
    });
  });
}
