import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'package:cross_promote_flutter/cross_promote_flutter.dart';

void main() {
  group('CrossPromoteClient & CrossPromote Facade', () {
    late InMemoryStorage storage;

    setUp(() {
      storage = InMemoryStorage();
      CrossPromote.reset();
    });

    tearDown(() {
      CrossPromote.reset();
    });

    test('throws StateError when accessing client before init', () {
      expect(() => CrossPromote.client, throwsStateError);
      expect(CrossPromote.isInitialized, isFalse);
    });

    test('initializes singleton cleanly (FLUTTER-01)', () {
      CrossPromote.init(
        baseUrl: 'https://promo.example.com',
        sourceAppId: 'app_my_host',
        storage: storage,
      );

      expect(CrossPromote.isInitialized, isTrue);
      expect(CrossPromote.client.config.sourceAppId, 'app_my_host');
      expect(CrossPromote.client.config.baseUrl, 'https://promo.example.com');
    });

    test('strictly enforces client-side self-exclusion (FLUTTER-04)', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/v1/feed') {
          return http.Response(
            jsonEncode({
              'promotions': [
                {
                  'id': 'promo_self',
                  'campaign_id': 'camp_1',
                  'target_app_id': 'app_my_host', // Self!
                  'title': 'My Own App',
                  'click_url': 'https://promo.example.com/l/self',
                },
                {
                  'id': 'promo_other',
                  'campaign_id': 'camp_2',
                  'target_app_id': 'app_other_friend', // Other app!
                  'title': 'Other App',
                  'click_url': 'https://promo.example.com/l/other',
                },
              ]
            }),
            200,
            headers: {'etag': 'etag_123', 'content-type': 'application/json'},
          );
        }
        return http.Response('Not found', 404);
      });

      final client = CrossPromoteClient(
        config: const CrossPromoteConfig(
          baseUrl: 'https://promo.example.com',
          sourceAppId: 'app_my_host',
        ),
        storage: storage,
        httpClient: mockClient,
      );

      final promotions = await client.getPromotions(forceRefresh: true);

      // Self app MUST be excluded
      expect(promotions.length, 1);
      expect(promotions.first.targetAppId, 'app_other_friend');
      expect(promotions.first.title, 'Other App');
    });

    test('serves cached promotions immediately and revalidates (FLUTTER-03)', () async {
      // Pre-seed storage
      final preseedData = CachedFeedData(
        promotions: const [
          PromotionItem(
            id: 'p_cached',
            campaignId: 'c_cached',
            targetAppId: 'app_cached',
            title: 'Cached App Title',
            clickUrl: 'https://example.com/cached',
            storeUrls: StoreUrls(),
          ),
        ],
        etag: 'etag_cached_1',
        cachedAt: DateTime.now(),
      );
      await storage.write(
        'cross_promote_feed_v1_app_host',
        CachedFeedData.serialize(preseedData),
      );

      var networkRequested = false;
      String? sentIfNoneMatch;

      final mockClient = MockClient((request) async {
        networkRequested = true;
        sentIfNoneMatch = request.headers['If-None-Match'];
        // Return 304 Not Modified
        return http.Response('', 304);
      });

      final client = CrossPromoteClient(
        config: const CrossPromoteConfig(
          baseUrl: 'https://promo.example.com',
          sourceAppId: 'app_host',
        ),
        storage: storage,
        httpClient: mockClient,
      );

      // Call getPromotions (without forceRefresh) -> must return immediately from cache
      final items = await client.getPromotions();
      expect(items.length, 1);
      expect(items.first.title, 'Cached App Title');

      // Allow background microtask to execute
      await Future.delayed(const Duration(milliseconds: 50));
      expect(networkRequested, isTrue);
      expect(sentIfNoneMatch, 'etag_cached_1');
    });

    test('dispatches telemetry asynchronously without blocking (FLUTTER-05)', () async {
      final receivedRequests = <http.Request>[];

      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/v1/events') {
          receivedRequests.add(request);
          return http.Response(jsonEncode({'success': true, 'processed': 1}), 200);
        }
        return http.Response('Not found', 404);
      });

      final client = CrossPromoteClient(
        config: const CrossPromoteConfig(
          baseUrl: 'https://promo.example.com',
          sourceAppId: 'host_app_1',
          deviceOs: 'ios',
        ),
        storage: storage,
        httpClient: mockClient,
      );

      client.recordImpression(
        campaignId: 'camp_imp_1',
        targetAppId: 'target_app_99',
      );

      client.recordClick(
        campaignId: 'camp_click_1',
        targetAppId: 'target_app_99',
      );

      // Allow async events to dispatch
      await Future.delayed(const Duration(milliseconds: 50));

      expect(receivedRequests.length, 2);

      final impPayload = jsonDecode(receivedRequests[0].body);
      expect(impPayload['events'][0]['event_type'], 'impression');
      expect(impPayload['events'][0]['campaign_id'], 'camp_imp_1');
      expect(impPayload['events'][0]['source_app_id'], 'host_app_1');
      expect(impPayload['events'][0]['target_app_id'], 'target_app_99');
      expect(impPayload['events'][0]['device_os'], 'ios');
      expect(impPayload['events'][0]['event_id'], isNotEmpty);

      final clickPayload = jsonDecode(receivedRequests[1].body);
      expect(clickPayload['events'][0]['event_type'], 'click');
      expect(clickPayload['events'][0]['campaign_id'], 'camp_click_1');
    });

    test('silently suppresses network errors during telemetry logging', () async {
      final mockClient = MockClient((request) async {
        throw http.ClientException('Network down');
      });

      final client = CrossPromoteClient(
        config: const CrossPromoteConfig(
          baseUrl: 'https://promo.example.com',
          sourceAppId: 'host_app',
        ),
        storage: storage,
        httpClient: mockClient,
      );

      // Should not throw or crash
      client.recordImpression(
        campaignId: 'c1',
        targetAppId: 't1',
      );
      client.recordClick(
        campaignId: 'c1',
        targetAppId: 't1',
      );

      await Future.delayed(const Duration(milliseconds: 50));
      expect(true, isTrue); // Arrived here safely
    });

    test('clearCache empties stored feed data', () async {
      await storage.write('cross_promote_feed_v1_app_1', 'cached_payload');
      expect(await storage.read('cross_promote_feed_v1_app_1'), 'cached_payload');

      final client = CrossPromoteClient(
        config: const CrossPromoteConfig(
          baseUrl: 'https://promo.example.com',
          sourceAppId: 'app_1',
        ),
        storage: storage,
      );

      await client.clearCache();
      expect(await storage.read('cross_promote_feed_v1_app_1'), isNull);
    });

    group('show limits', () {
      Map<String, dynamic>? rules;
      Map<String, dynamic> item(String id) => {
            'id': id, 'campaign_id': 'app-$id', 'target_app_id': id, 'title': id, 'click_url': '',
          };
      CrossPromoteClient newClient() => CrossPromoteClient(
            config: const CrossPromoteConfig(baseUrl: 'https://promo.test', sourceAppId: 'host'),
            storage: storage,
            httpClient: MockClient((_) async => http.Response(
                jsonEncode({'promotions': [item('a'), item('b')], 'rules': rules}), 200)),
          );
      Future<List<String>> ids(CrossPromoteClient c) async =>
          (await c.getPromotions(forceRefresh: true)).map((p) => p.targetAppId).toList();
      Future<void> show(CrossPromoteClient c, String id) async {
        c.recordImpression(campaignId: 'app-$id', targetAppId: id);
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }

      setUp(() => rules = {'max_shows': 3, 'per_days': null, 'stop_after_click': true});

      test('stops each app at its own limit, remembers it after a restart, and continues when raised', () async {
        final client = newClient();
        for (var i = 0; i < 3; i++) {
          expect(await ids(client), ['a', 'b']);
          await show(client, 'a');
        }
        expect(await ids(client), ['b']);
        expect(await ids(newClient()), ['b']);

        rules!['max_shows'] = 5;
        final later = newClient();
        await show(later, 'a');
        expect(await ids(later), ['a', 'b']);
        await show(later, 'a');
        expect(await ids(later), ['b']);
      });

      test('counts only the last N days', () async {
        rules = {'max_shows': 1, 'per_days': 7, 'stop_after_click': true};
        int daysAgo(int n) => DateTime.now().subtract(Duration(days: n)).millisecondsSinceEpoch;
        await storage.write('cross_promote_seen_v1_host',
            jsonEncode({'shown_at': {'a': [daysAgo(8)], 'b': [daysAgo(6)]}, 'clicked': []}));
        expect(await ids(newClient()), ['a']);
      });

      test('stops an app after a tap, also in the cached feed', () async {
        rules = {'max_shows': null, 'per_days': null, 'stop_after_click': true};
        final client = newClient();
        expect(await ids(client), ['a', 'b']);
        client.recordClick(campaignId: 'app-a', targetAppId: 'a');
        await Future<void>.delayed(const Duration(milliseconds: 1));
        expect((await client.getPromotions()).map((p) => p.targetAppId), ['b']);
      });

      test('has no limits when the server sends no rules', () async {
        rules = null;
        final client = newClient();
        for (var i = 0; i < 5; i++) {
          await show(client, 'a');
        }
        expect(await ids(client), ['a', 'b']);
      });
    });
  });
}
