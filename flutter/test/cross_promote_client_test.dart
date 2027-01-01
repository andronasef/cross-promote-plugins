import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'package:cross_promote_flutter/cross_promote_flutter.dart';
import 'package:cross_promote_flutter/src/storage/image_store.dart';

void main() {
  CrossPromoteClient.isRelease = true;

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
        cachedAt: DateTime.now().subtract(const Duration(days: 2)),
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

    group('placements', () {
      final sent = <Map<String, dynamic>>[];
      final asked = <Uri>[];
      Map<String, dynamic> item(String id, {bool primary = true, String? trailer}) => {
            'id': id, 'campaign_id': 'app-$id', 'target_app_id': id, 'title': id, 'click_url': '',
            'primary': primary, 'trailer_url': trailer,
          };
      CrossPromoteClient newClient() => CrossPromoteClient(
            config: const CrossPromoteConfig(baseUrl: 'https://promo.test', sourceAppId: 'host'),
            storage: storage,
            httpClient: MockClient((r) async {
              if (r.method == 'POST') {
                sent.addAll((jsonDecode(r.body)['events'] as List).cast<Map<String, dynamic>>());
                return http.Response('{}', 200);
              }
              asked.add(r.url);
              final more = r.url.queryParameters['view'] == 'more';
              return http.Response(
                  jsonEncode({
                    'promotions': [
                      if (more) item('z', primary: false),
                      item('a'),
                      item('b', trailer: 'https://cdn.test/b.mp4'),
                      if (more) item('c'),
                    ],
                    'rules': {'max_shows': more ? null : 1, 'per_days': null, 'stop_after_click': !more},
                  }),
                  200);
            }),
          );
      Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 2));

      setUp(() {
        sent.clear();
        asked.clear();
      });

      test('More from us lists everything, closest first, in changing order, and uses no showings', () async {
        final client = newClient();
        final orders = <String>{};
        for (var i = 0; i < 40; i++) {
          final apps = await client.getMoreApps();
          expect(apps.last.targetAppId, 'z');
          expect(apps, hasLength(4));
          orders.add(apps.map((p) => p.targetAppId).join());
          client.recordImpression(campaignId: 'app-a', targetAppId: 'a', placement: CrossPromoteClient.placementMore);
        }
        expect(orders.length, greaterThan(1));
        await settle();
        expect(sent.last['shows'], 0);
        expect((await client.getPromotions()).map((p) => p.targetAppId), ['a', 'b']);
      });

      test('events say where, what and after how many showings; a fast return is reported once', () async {
        final client = newClient();
        client.recordImpression(campaignId: 'app-a', targetAppId: 'a', placement: 'discover');
        await settle();
        client.recordClick(campaignId: 'app-a', targetAppId: 'a', placement: 'discover', element: 'button');
        await settle();
        client.appResumed();
        client.appResumed();
        client.recordDismiss(campaignId: 'app-b', targetAppId: 'b', placement: 'folders');
        await settle();
        expect(sent.map((e) => e['event_type']), ['impression', 'click', 'quick_return', 'dismiss']);
        expect(sent[2], containsPair('element', 'button'));
        expect(sent[2], containsPair('shows', 1));
        expect(sent[3], containsPair('shows', 0));
      });

      test('one card in every 5 opens, none in the first session, due until seen', () async {
        expect(await newClient().startSession(['x']), isNull);
        // Never seen: from the picked open on, it stays due.
        var due = 0;
        for (var i = 0; i < 9; i++) {
          final got = await newClient().startSession(['x']);
          if (due > 0) expect(got, 'x');
          if (got != null) due++;
        }
        expect(due, greaterThanOrEqualTo(5));
        // Seen every time: exactly one per 5 opens.
        var client = newClient();
        await client.startSession(['x']);
        client.recordImpression(campaignId: 'app-a', targetAppId: 'a', placement: 'x');
        await settle();
        for (var round = 0; round < 6; round++) {
          var cards = 0;
          for (var i = 0; i < 5; i++) {
            client = newClient();
            if (await client.startSession(['x']) == null) continue;
            cards++;
            client.recordImpression(campaignId: 'app-a', targetAppId: 'a', placement: 'x');
            await settle();
          }
          expect(cards, 1);
        }
      });

      test('the dashboard sets how often, also when it changes in the middle of a round', () async {
        Future<void> rules(int card, int rewarded) => storage.write(
            'cross_promote_feed_v1_host',
            CachedFeedData.serialize(CachedFeedData(
                promotions: [PromotionItem.fromJson(item('b', trailer: 'https://cdn.test/b.mp4'))],
                rules: ShowRules(cardEvery: card, rewardedEvery: rewarded),
                cachedAt: DateTime.now())));
        await rules(100, 1);
        await newClient().startSession(['x']);
        expect(await newClient().nextRewardedPromotion(), isNotNull);
        await rules(0, 0);
        expect(await newClient().startSession(['x']), isNull);
        expect(await newClient().nextRewardedPromotion(), isNull);
        await rules(1, 3);
        expect(await newClient().startSession(['x']), 'x');
      });

      test('every third rewarded ad is ours, and stays next until it is shown', () async {
        var client = newClient();
        expect(await client.nextRewardedPromotion(), isNull);
        await client.recordOtherRewardedAd();
        expect(await client.nextRewardedPromotion(), isNull);
        await client.recordOtherRewardedAd();
        client = newClient();
        expect((await client.nextRewardedPromotion())!.targetAppId, 'b');
        expect((await client.nextRewardedPromotion())!.trailerUrl, 'https://cdn.test/b.mp4');
        client.recordImpression(campaignId: 'app-b', targetAppId: 'b', placement: CrossPromoteClient.placementRewarded);
        await settle();
        expect(await client.nextRewardedPromotion(), isNull);
        await client.recordOtherRewardedAd();
        await client.recordOtherRewardedAd();
        expect(await client.nextRewardedPromotion(), isNull); // b reached its limit, no other trailer: AdMob
      });

      test('an app without a trailer is ours only with screenshots: true', () async {
        await storage.write(
            'cross_promote_feed_v1_host',
            CachedFeedData.serialize(CachedFeedData(promotions: [
              PromotionItem.fromJson(item('bare')),
              PromotionItem.fromJson({
                ...item('shots'),
                'media': [
                  {'type': 'screenshot', 'url': 'https://cdn.test/1.png'}
                ]
              }),
            ], rules: const ShowRules(cardEvery: 1, rewardedEvery: 1), cachedAt: DateTime.now())));
        expect(await newClient().nextRewardedPromotion(), isNull);
        expect((await newClient().nextRewardedPromotion(screenshots: true))!.targetAppId, 'shots');
      });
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

    group('offline', () {
      final asked = <String>[];
      var online = true;
      var icon = 'icon';
      late _FakeImageCache images;
      setUp(() {
        asked.clear();
        online = true;
        icon = 'icon';
        images = _FakeImageCache(() => online);
      });

      CrossPromoteClient newClient({String locale = 'en', Duration ttl = const Duration(days: 1)}) =>
          CrossPromoteClient(
            config: CrossPromoteConfig(
                baseUrl: 'https://promo.test',
                sourceAppId: 'host',
                locale: locale,
                cacheTtl: ttl,
                savedScreenshots: 2,
                imageCache: images),
            storage: storage,
            httpClient: MockClient((r) async {
              if (!online) throw const SocketException('offline');
              asked.add(r.url.queryParameters['view'] ?? 'cards');
              return http.Response(
                  jsonEncode({
                    'promotions': [
                      {
                        'id': 'a', 'target_app_id': 'a', 'title': r.url.queryParameters['locale'], 'click_url': '',
                        'icon_url': icon, 'trailer_url': 'trailer',
                        'media': [
                          for (final m in ['banner', 'screenshot', 'video', 'screenshot'])
                            {'type': m, 'url': m, 'thumbnail_url': m == 'video' ? 'thumb' : null},
                        ],
                      },
                    ],
                  }),
                  200);
            }),
          );

      test('prefetch saves both lists and the first images once, never videos; asks again after a day', () async {
        await newClient().prefetch();
        expect(asked, ['cards', 'more']);
        expect(images.downloaded, ['icon', 'screenshot', 'thumb']);

        await newClient().prefetch();
        expect(asked, hasLength(2));
        expect(images.downloaded, hasLength(3));

        await newClient(ttl: Duration.zero).prefetch();
        expect(asked, hasLength(4));
        expect(images.downloaded, hasLength(3));

        online = false;
        final offline = newClient(ttl: Duration.zero);
        expect(await offline.getPromotions(), hasLength(1));
        expect(await offline.getMoreApps(), hasLength(1));
        await offline.prefetch();
      });

      test('with no connection it stops after 3 images and tries the rest next time', () async {
        await newClient().prefetch();
        icon = 'new-icon';
        images.saved.clear();
        images.downloaded.clear();
        online = false;
        await newClient(ttl: Duration.zero).prefetch();
        expect(images.tries, 3 + 3);
        online = true;
        await newClient(ttl: Duration.zero).prefetch();
        expect(images.downloaded, ['new-icon', 'screenshot', 'thumb']);
      });

      test('a new language is asked for at once; without a connection the old one stays', () async {
        expect((await newClient().getPromotions()).single.title, 'en');
        expect((await newClient(locale: 'ar').getPromotions()).single.title, 'ar');
        online = false;
        expect((await newClient(locale: 'fr').getPromotions()).single.title, 'ar');
      });

      test('setLocale gets the new language ready, and later calls use it', () async {
        final client = newClient();
        expect((await client.getPromotions()).single.title, 'en');
        await client.setLocale('ar');
        expect(asked, ['cards', 'cards', 'more']);
        expect((await client.getPromotions()).single.title, 'ar');
        expect((await client.getMoreApps()).single.title, 'ar');
        expect(asked, hasLength(3));
      });

      test('the same request at the same time is sent once', () async {
        final client = newClient();
        await Future.wait([client.getPromotions(), client.getPromotions()]);
        expect(asked, hasLength(1));
      });
    });

    test('the trailer cover is saved only when the trailer comes first', () {
      PromotionItem promo(bool first) => PromotionItem.fromJson({
            'id': 'a', 'target_app_id': 'a', 'title': 'a', 'click_url': '', 'icon_url': 'icon',
            'trailer_url': 'trailer.mp4', 'trailer_poster_url': 'cover', 'trailer_youtube_url': 'yt', 'trailer_first': first,
            'media': [{'type': 'screenshot', 'url': 'shot'}],
          });
      expect(imagesOf(promo(true), 4), ['icon', 'cover', 'shot']);
      expect(imagesOf(promo(false), 4), ['icon', 'shot']);
      expect(promo(true).toJson(), containsPair('trailer_poster_url', 'cover'));
    });

    test('the YouTube trailer that fits the screen, or the other one', () {
      PromotionItem promo(String? up, String? wide) => PromotionItem.fromJson(PromotionItem.fromJson({
            'id': 'a', 'target_app_id': 'a', 'title': 'a', 'click_url': '',
            'trailer_youtube_url': up, 'trailer_youtube_landscape_url': wide,
          }).toJson());
      expect(promo('up', 'wide').youtubeTrailer(landscape: true), 'wide');
      expect(promo('up', 'wide').youtubeTrailer(landscape: false), 'up');
      expect(promo('up', null).youtubeTrailer(landscape: true), 'up');
      expect(promo(null, 'wide').youtubeTrailer(landscape: false), 'wide');
      expect(promo(null, null).youtubeTrailer(landscape: true), isNull);
    });

    test('every event also goes to the app, and an error there changes nothing', () async {
      final events = <CrossPromoteEvent>[];
      final posted = <String>[];
      final client = CrossPromoteClient(
        config: CrossPromoteConfig(
            baseUrl: 'https://promo.test',
            sourceAppId: 'host',
            appKey: 'key',
            onEvent: (e) {
              events.add(e);
              throw StateError('app analytics broke');
            }),
        storage: storage,
        httpClient: MockClient((r) async {
          if (r.method == 'POST') posted.add(r.body);
          return http.Response(
              jsonEncode({
                'promotions': [
                  {'id': 'a', 'campaign_id': 'c', 'target_app_id': 'a', 'title': 'App A', 'click_url': ''}
                ]
              }),
              200);
        }),
      );
      await client.getPromotions();
      client.recordClick(campaignId: 'c', targetAppId: 'a', placement: 'folders', element: 'button');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      client.recordVideoStart(targetAppId: 'a');
      client.recordVideoClose(targetAppId: 'a', seconds: 4);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      client.recordMoreOpen(apps: 6);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(events.map((e) => e.name),
          ['cross_promote_click', 'cross_promote_video_start', 'cross_promote_video_close', 'cross_promote_more_open']);
      expect(events.first.parameters, {
        'target_app_id': 'a', 'target_app_name': 'App A',
        'placement': 'folders', 'element': 'button', 'shows': 0,
      });
      expect(events[2].parameters, {'target_app_id': 'a', 'target_app_name': 'App A', 'placement': 'rewarded', 'shows': 0, 'seconds': 4});
      expect(events[3].parameters, {'placement': 'more', 'apps': 6});
      final sent = [for (final body in posted) (jsonDecode(body)['events'] as List).single as Map];
      expect(sent.map((e) => e['event_type']), ['click', 'video_start', 'video_close', 'more_open']);
      expect(sent.map((e) => e['app_key']), everyElement('key'));
      expect(sent[2], containsPair('seconds', 4));
      expect(sent[2], containsPair('campaign_id', 'c'));
      expect(sent[3].keys, isNot(contains('target_app_id')));
    });

    test('a debug build shows promotions but sends no event anywhere', () async {
      CrossPromoteClient.isRelease = kReleaseMode; // what an app gets: false in a test, as in a debug build
      addTearDown(() => CrossPromoteClient.isRelease = true);
      var told = 0, posted = 0;
      final client = CrossPromoteClient(
        config: CrossPromoteConfig(
            baseUrl: 'https://promo.test', sourceAppId: 'host', appKey: 'key', onEvent: (_) { told++; }),
        storage: storage,
        httpClient: MockClient((r) async {
          if (r.method == 'POST') posted++;
          return http.Response(
              jsonEncode({
                'promotions': [
                  {'id': 'a', 'campaign_id': 'c', 'target_app_id': 'a', 'title': 'App A', 'click_url': ''}
                ]
              }),
              200);
        }),
      );
      expect(await client.getPromotions(), hasLength(1));
      client.recordImpression(campaignId: 'c', targetAppId: 'a', placement: 'folders');
      client.recordClick(campaignId: 'c', targetAppId: 'a');
      client.recordVideoStart(targetAppId: 'a');
      client.recordMoreOpen(apps: 1);
      client.appResumed();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((told, posted), (0, 0));
    });
  });
}

/// Remembers what was saved, and fails while offline.
class _FakeImageCache implements BaseCacheManager {
  _FakeImageCache(this._online);
  final bool Function() _online;
  final saved = <String>{};
  final downloaded = <String>[];
  var tries = 0;

  @override
  Future<FileInfo?> getFileFromCache(String key, {bool ignoreMemCache = false}) async =>
      saved.contains(key) ? _FakeFileInfo() : null;

  @override
  Future<FileInfo> downloadFile(String url, {String? key, Map<String, String>? authHeaders, bool force = false}) async {
    tries++;
    if (!_online()) throw const SocketException('offline');
    saved.add(url);
    downloaded.add(url);
    return _FakeFileInfo();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFileInfo implements FileInfo {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
