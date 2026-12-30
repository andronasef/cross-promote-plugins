import 'package:test/test.dart';
import 'package:cross_promote_flutter/src/models/promotion_item.dart';

void main() {
  group('PromotionItem', () {
    test('parses snake_case payload accurately', () {
      final json = {
        'id': 'promo_1',
        'campaign_id': 'camp_100',
        'target_app_id': 'app_abc',
        'title': 'Habit Tracker',
        'tagline': 'Track good habits',
        'description': 'Full description text',
        'icon_url': 'https://example.com/icon.webp',
        'creative_url': 'https://example.com/creative.webp',
        'category': 'Productivity',
        'click_url': 'https://promo.example.com/l/habits',
        'store_urls': {
          'ios': 'https://apps.apple.com/app/123',
          'android': 'https://play.google.com/store/apps/details?id=com.app',
          'web': 'https://example.com',
        },
      };

      final item = PromotionItem.fromJson(json);

      expect(item.id, 'promo_1');
      expect(item.campaignId, 'camp_100');
      expect(item.targetAppId, 'app_abc');
      expect(item.title, 'Habit Tracker');
      expect(item.tagline, 'Track good habits');
      expect(item.description, 'Full description text');
      expect(item.iconUrl, 'https://example.com/icon.webp');
      expect(item.creativeUrl, 'https://example.com/creative.webp');
      expect(item.category, 'Productivity');
      expect(item.clickUrl, 'https://promo.example.com/l/habits');
      expect(item.storeUrls.ios, 'https://apps.apple.com/app/123');
      expect(item.storeUrls.android,
          'https://play.google.com/store/apps/details?id=com.app');
      expect(item.storeUrls.web, 'https://example.com');
    });

    test('parses camelCase payload accurately', () {
      final json = {
        'campaignId': 'camp_200',
        'targetAppId': 'app_xyz',
        'title': 'Finance App',
        'iconUrl': 'https://example.com/fin.webp',
        'clickUrl': 'https://promo.example.com/l/finance',
        'storeUrls': {
          'ios': 'https://apps.apple.com/app/456',
        },
      };

      final item = PromotionItem.fromJson(json);

      expect(item.campaignId, 'camp_200');
      expect(item.targetAppId, 'app_xyz');
      expect(item.title, 'Finance App');
      expect(item.iconUrl, 'https://example.com/fin.webp');
      expect(item.clickUrl, 'https://promo.example.com/l/finance');
      expect(item.tagline, isNull);
      expect(item.storeUrls.ios, 'https://apps.apple.com/app/456');
      expect(item.storeUrls.android, isNull);
    });

    test('media survives the offline cache round trip', () {
      final item = PromotionItem.fromJson({
        'media': [
          {'type': 'video', 'url': 'https://cdn.example.com/a.mp4', 'thumbnail_url': 'https://cdn.example.com/a.png'},
          {'type': 'screenshot', 'url': 'https://cdn.example.com/s.png', 'thumbnail_url': null},
        ],
      });
      final cached = PromotionItem.fromJson(item.toJson());
      expect(cached.media.map((m) => m.type), ['video', 'screenshot']);
      expect(cached.media.first.thumbnailUrl, 'https://cdn.example.com/a.png');
      expect(PromotionItem.fromJson({'title': 'Old server'}).media, isEmpty);
    });

    test('toJson serializes correctly', () {
      const item = PromotionItem(
        id: 'p1',
        campaignId: 'c1',
        targetAppId: 'a1',
        title: 'App One',
        clickUrl: 'https://promo.example.com/l/app1',
        storeUrls: StoreUrls(ios: 'https://apple.com/1'),
      );

      final json = item.toJson();
      expect(json['id'], 'p1');
      expect(json['campaign_id'], 'c1');
      expect(json['target_app_id'], 'a1');
      expect(json['title'], 'App One');
      expect(json['click_url'], 'https://promo.example.com/l/app1');
      expect(json['store_urls'], {'ios': 'https://apple.com/1'});
    });
  });
}
