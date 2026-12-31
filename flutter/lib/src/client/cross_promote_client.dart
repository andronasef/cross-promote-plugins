import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;

import '../models/config.dart';
import '../models/event.dart';
import '../models/promotion_item.dart';
import '../storage/image_store.dart';
import '../storage/storage_adapter.dart';
import '../utils/url_helper.dart';

class CrossPromoteClient {
  final CrossPromoteConfig config;
  final CrossPromoteStorage _storage;
  final http.Client _httpClient;
  final bool _ownsHttpClient;

  static const String _storageKeyPrefix = 'cross_promote_feed_v1_';

  /// Placement name of the "More from us" page. Showings there do not count toward the limits.
  static const String placementMore = 'more';

  /// Placement name of our video in place of a rewarded ad.
  static const String placementRewarded = 'rewarded';

  final Map<String, Future<CachedFeedData?>> _refreshing = {};
  final Map<String, String> _names = {};
  Future<SeenApps>? _seen;
  Future<Map<String, dynamic>>? _pace;
  String? _cardPlacement;
  ({DateTime at, Future<void> Function() send})? _lastClick;
  String? _locale;

  /// The language promotions are asked for when a call passes none: [setLocale]'s, or [CrossPromoteConfig.locale].
  String? get locale => _locale ?? config.locale;

  /// Call when the user changes the app's language. Later calls use it, and it gets the new language's
  /// promotions and pictures ready at once. Then load the cards again: they come back in the new language.
  Future<void> setLocale(String locale) {
    _locale = locale;
    return prefetch();
  }

  CrossPromoteClient({
    required this.config,
    CrossPromoteStorage? storage,
    http.Client? httpClient,
  })  : _storage = storage ?? InMemoryStorage(),
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  String _cacheKey(bool more) =>
      '$_storageKeyPrefix${config.sourceAppId}${more ? '_more' : ''}';
  String get _paceKey => 'cross_promote_pace_v1_${config.sourceAppId}';

  /// Generates a unique client event ID for impression deduplication.
  static String generateEventId() {
    final rand = Random().nextInt(1000000).toString().padLeft(6, '0');
    final ts = DateTime.now().microsecondsSinceEpoch;
    return 'cp_${ts}_$rand';
  }

  /// Filters out items where target_app_id matches the host's sourceAppId (FLUTTER-04).
  List<PromotionItem> _filterSelfExclusion(List<PromotionItem> items) {
    return items
        .where((promo) => promo.targetAppId != config.sourceAppId)
        .toList();
  }

  String get _seenKey => 'cross_promote_seen_v1_${config.sourceAppId}';

  Future<SeenApps> _loadSeen() => _seen ??= () async {
        try {
          return SeenApps.deserialize(await _storage.read(_seenKey));
        } catch (_) {
          return SeenApps();
        }
      }();

  /// Updates what this user saw. Returns how many times they have seen the app.
  Future<int> _remember(
      String targetAppId, String eventType, String? placement) async {
    final seen = await _loadSeen();
    if (eventType == 'click') {
      seen.noteClicked(targetAppId);
      await _storage.write(_seenKey, seen.serialize());
    } else if (eventType == 'impression' && placement != placementMore) {
      seen.noteShown(targetAppId, DateTime.now());
      await _storage.write(_seenKey, seen.serialize());
      if (placement != null &&
          (placement == _cardPlacement || placement == placementRewarded)) {
        final pace = await _loadPace();
        placement == placementRewarded
            ? pace['rewarded'] = 0
            : pace['seen'] = true;
        await _savePace();
      }
    }
    return seen.timesShown(targetAppId);
  }

  /// Leaves out this app itself, and apps that reached the show limit or were tapped.
  Future<List<PromotionItem>> _visible(CachedFeedData feed, bool more) async {
    for (final promo in feed.promotions) {
      _names[promo.targetAppId] = promo.title;
    }
    if (more) {
      // The user asked for this page: nothing is hidden, and each group gets a new order every time.
      final items = _filterSelfExclusion(feed.promotions)..shuffle();
      return [
        ...items.where((p) => p.primary),
        ...items.where((p) => !p.primary)
      ];
    }
    final seen = await _loadSeen();
    final now = DateTime.now();
    return _filterSelfExclusion(feed.promotions)
        .where((p) => seen.mayShow(p.targetAppId, feed.rules, now))
        .toList();
  }

  /// The promotions to show now. Saved ones come back at once, also with no internet, and are refreshed behind
  /// the scenes when older than [CrossPromoteConfig.cacheTtl].
  Future<List<PromotionItem>> getPromotions({
    bool forceRefresh = false,
    int? limit,
    String? locale,
    String? os,
  }) =>
      _load(false,
          forceRefresh: forceRefresh, limit: limit, locale: locale, os: os);

  /// Every app for a "More from us" page, in a new order each time, the closest ones first.
  /// The show limits do not apply. Which apps it lists is set in the dashboard.
  Future<List<PromotionItem>> getMoreApps(
          {bool forceRefresh = false, String? locale, String? os}) =>
      _load(true, forceRefresh: forceRefresh, locale: locale, os: os);

  Future<List<PromotionItem>> _load(
    bool more, {
    required bool forceRefresh,
    int? limit,
    String? locale,
    String? os,
  }) async {
    final cached = await _read(more);
    if (cached != null &&
        !forceRefresh &&
        cached.locale == (locale ?? this.locale)) {
      final items = await _visible(cached, more);
      if (!cached.isFresh(config.cacheTtl)) {
        unawaited(_refresh(more, cached, limit: limit, locale: locale, os: os));
      }
      return items;
    }

    // Nothing saved in this language yet. Without a connection, another language is better than nothing.
    final feed = await _refresh(more, forceRefresh ? null : cached,
            limit: limit, locale: locale, os: os) ??
        cached;
    return feed == null ? const [] : await _visible(feed, more);
  }

  Future<CachedFeedData?> _read(bool more) async {
    try {
      return CachedFeedData.deserialize(await _storage.read(_cacheKey(more)));
    } catch (_) {
      return null;
    }
  }

  /// Asks the server and saves the answer. null when that failed. Same requests at the same time are sent once.
  Future<CachedFeedData?> _refresh(bool more, CachedFeedData? cached,
      {int? limit, String? locale, String? os}) {
    locale ??= this.locale;
    return _refreshing['$more $limit $locale $os'] ??= () async {
      try {
        final sameLocale = cached?.locale == locale;
        final result = await _fetchNetwork(more,
            cachedEtag: sameLocale ? cached?.etag : null,
            limit: limit,
            locale: locale,
            os: os);
        final unchanged = result.isNotModified;
        if (unchanged && cached == null) return null;
        final feed = CachedFeedData(
          promotions: unchanged
              ? cached!.promotions
              : _filterSelfExclusion(result.promotions!),
          rules: unchanged ? cached!.rules : result.rules,
          etag: unchanged ? cached!.etag : result.etag,
          locale: locale,
          cachedAt: DateTime.now(),
        );
        try {
          await _storage.write(_cacheKey(more), CachedFeedData.serialize(feed));
        } catch (_) {
          // Shown now, asked for again next time
        }
        return feed;
      } catch (_) {
        return null;
      } finally {
        unawaited(_refreshing.remove('$more $limit $locale $os'));
      }
    }();
  }

  /// Call once per app open, without waiting for it. Gets everything ready for a phone with no internet:
  /// the cards, the "More from us" list, and their icons and first screenshots, never videos.
  /// Asks the server only when [CrossPromoteConfig.cacheTtl] has passed (default: once a day).
  ///
  /// Images go to [CrossPromoteConfig.imageCache], by default the cache `CachedNetworkImage` reads,
  /// so drawing them with `CachedNetworkImage` shows them offline. Each is downloaded once.
  Future<void> prefetch({String? locale}) async {
    final feeds = <CachedFeedData>[];
    for (final more in [false, true]) {
      final cached = await _read(more);
      final current = cached != null &&
          cached.isFresh(config.cacheTtl) &&
          cached.locale == (locale ?? this.locale);
      final feed = current
          ? cached
          : await _refresh(more, cached, locale: locale) ?? cached;
      if (feed != null) feeds.add(feed);
    }
    if (!config.saveImages || feeds.isEmpty) return;
    final perApp = [
      for (final feed in feeds)
        for (final promo in feed.promotions)
          imagesOf(promo, config.savedScreenshots),
    ];
    // One picture of every app before the second of any, so an interrupted download still helps all.
    final urls = {
      for (var i = 0; i <= config.savedScreenshots; i++)
        for (final list in perApp)
          if (i < list.length) list[i],
    };
    final cache = config.imageCache ?? DefaultCacheManager();
    var failures = 0;
    for (final url in urls) {
      try {
        if (await cache.getFileFromCache(url) == null)
          await cache.downloadFile(url);
      } catch (_) {
        if (++failures >= 3)
          return; // No connection: the rest is tried on the next open
      }
    }
  }

  Future<_FeedFetchResult> _fetchNetwork(
    bool more, {
    String? cachedEtag,
    int? limit,
    String? locale,
    String? os,
  }) async {
    final uri = UrlHelper.buildFeedUri(
      baseUrl: config.baseUrl,
      sourceAppId: config.sourceAppId,
      os: os ?? config.deviceOs,
      locale: locale ?? this.locale,
      limit: limit,
      categories: config.categories,
      view: more ? 'more' : null,
    );

    final headers = <String, String>{
      'Accept': 'application/json',
      if (cachedEtag != null && cachedEtag.isNotEmpty)
        'If-None-Match': cachedEtag,
    };

    final response =
        await _httpClient.get(uri, headers: headers).timeout(config.timeout);

    if (response.statusCode == 304) {
      return _FeedFetchResult(isNotModified: true);
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decoded = jsonDecode(response.body);
      final rawPromotions =
          (decoded is Map ? decoded['promotions'] : null) as List? ?? [];
      final items = rawPromotions
          .whereType<Map<String, dynamic>>()
          .map((m) => PromotionItem.fromJson(m))
          .toList();

      final etag = response.headers['etag'] ?? response.headers['ETag'];
      final rules = decoded is Map ? decoded['rules'] : null;
      return _FeedFetchResult(
        promotions: items,
        rules: rules is Map<String, dynamic> ? ShowRules.fromJson(rules) : null,
        etag: etag,
      );
    }

    throw http.ClientException(
      'Feed request failed with status ${response.statusCode}',
      uri,
    );
  }

  /// The promotion is on screen. Counts as one showing, except on the "More from us" page ([placementMore]).
  void recordImpression({
    required String campaignId,
    required String targetAppId,
    String? eventId,
    String? deviceOs,
    String? placement,
  }) =>
      unawaited(_record('impression', campaignId, targetAppId,
          eventId: eventId, deviceOs: deviceOs, placement: placement));

  /// The user tapped the promotion. [element] is what they tapped: `button`, `icon`, `screenshot`, `card`.
  void recordClick({
    required String campaignId,
    required String targetAppId,
    String? eventId,
    String? deviceOs,
    String? placement,
    String? element,
  }) {
    _lastClick = (
      at: DateTime.now(),
      send: () => _record('quick_return', campaignId, targetAppId,
          deviceOs: deviceOs, placement: placement, element: element),
    );
    unawaited(_record('click', campaignId, targetAppId,
        eventId: eventId,
        deviceOs: deviceOs,
        placement: placement,
        element: element));
  }

  /// The user closed the promotion with the ×.
  void recordDismiss(
          {required String campaignId,
          required String targetAppId,
          String? placement}) =>
      unawaited(
          _record('dismiss', campaignId, targetAppId, placement: placement));

  /// The user watched the trailer to the end.
  void recordVideoComplete(
          {required String campaignId,
          required String targetAppId,
          String? placement}) =>
      unawaited(_record('video_complete', campaignId, targetAppId,
          placement: placement));

  /// Our video started playing: in place of a rewarded ad by default, or as a card's App Preview
  /// (pass the card's [placement] and `element: 'preview'`). Goes to the app's analytics only.
  void recordVideoStart(
          {required String targetAppId, String? placement, String? element}) =>
      unawaited(_tell(CrossPromoteEvent(
          type: 'video_start',
          targetAppId: targetAppId,
          targetAppName: _names[targetAppId],
          placement: placement ?? placementRewarded,
          element: element)));

  /// Our video was closed or scrolled away before the end, after [seconds]. Same parameters as
  /// [recordVideoStart]. Goes to the app's analytics only.
  void recordVideoClose(
          {required String targetAppId,
          required int seconds,
          String? placement,
          String? element}) =>
      unawaited(_tell(CrossPromoteEvent(
          type: 'video_close',
          targetAppId: targetAppId,
          targetAppName: _names[targetAppId],
          placement: placement ?? placementRewarded,
          element: element,
          seconds: seconds)));

  /// The user opened the "More from us" page, listing [apps] apps. Goes to the app's analytics only.
  void recordMoreOpen({required int apps}) => unawaited(_tell(CrossPromoteEvent(
      type: 'more_open', placement: placementMore, apps: apps)));

  /// Hands one event to [CrossPromoteConfig.onEvent]. An error there is ignored.
  Future<void> _tell(CrossPromoteEvent event) async {
    try {
      await config.onEvent?.call(event);
    } catch (_) {
      // The app's own analytics must not stop anything
    }
  }

  /// Call when the app comes back to the front. Back within 5 seconds of a tap means the tap was
  /// probably an accident, and is reported as such.
  void appResumed() {
    final click = _lastClick;
    _lastClick = null;
    if (click != null &&
        DateTime.now().difference(click.at) < const Duration(seconds: 5)) {
      unawaited(click.send());
    }
  }

  Future<void> _record(
    String eventType,
    String campaignId,
    String targetAppId, {
    String? eventId,
    String? deviceOs,
    String? placement,
    String? element,
  }) async {
    int? shows;
    try {
      shows = await _remember(targetAppId, eventType, placement);
    } catch (_) {
      // A storage failure must not stop telemetry
    }
    try {
      await _tell(CrossPromoteEvent(
        type: eventType,
        targetAppId: targetAppId,
        targetAppName: _names[targetAppId],
        placement: placement,
        element: element,
        shows: shows,
      ));
    } catch (_) {
      // Never stops our own count
    }
    try {
      final payload = {
        'events': [
          {
            'event_id': eventId ?? generateEventId(),
            'campaign_id': campaignId,
            'source_app_id': config.sourceAppId,
            'target_app_id': targetAppId,
            'event_type': eventType,
            'device_os': deviceOs ?? config.deviceOs ?? 'ios',
            if (placement != null) 'placement': placement,
            if (element != null) 'element': element,
            if (shows != null) 'shows': shows,
          }
        ],
      };

      await _httpClient
          .post(
            UrlHelper.buildEventsUri(config.baseUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(config.timeout);
    } catch (_) {
      // Telemetry errors are intentionally silenced to avoid breaking host app UI
    }
  }

  Future<Map<String, dynamic>> _loadPace() => _pace ??= () async {
        try {
          return jsonDecode(await _storage.read(_paceKey) ?? '{}')
              as Map<String, dynamic>;
        } catch (_) {
          return <String, dynamic>{};
        }
      }();

  Future<void> _savePace() async {
    try {
      await _storage.write(_paceKey, jsonEncode(await _loadPace()));
    } catch (_) {
      // Pacing continues in memory
    }
  }

  Future<ShowRules> _cachedRules() async {
    try {
      final cached =
          CachedFeedData.deserialize(await _storage.read(_cacheKey(false)));
      return cached?.rules ?? const ShowRules();
    } catch (_) {
      return const ShowRules();
    }
  }

  /// Call once when the app opens. Returns the one placement, picked at random from [cardPlacements],
  /// that gets a card in this session, or null.
  ///
  /// One open in every N gets a card, at random. N is set in the dashboard (default 5, 0 = never); [every] overrides it. A card nobody saw stays due on the next opens, until
  /// [recordImpression] is called with that placement. The first session never gets one.
  Future<String?> startSession(List<String> cardPlacements,
      {int? every}) async {
    every ??= (await _cachedRules()).cardEvery;
    final pace = await _loadPace();
    final random = Random();
    final open = (pace['open'] as int?) ??
        -1; // opens in the current round; -1 = first launch ever
    final pick = 1 + random.nextInt(max(1, every));
    _cardPlacement = null;
    if (open < 0) {
      pace.addAll({'open': 0, 'pick': pick, 'seen': false});
    } else {
      pace['open'] = open + 1;
      if (open + 1 > every && pace['seen'] == true) {
        pace.addAll({'open': 1, 'pick': pick, 'seen': false});
      }
      final due = min(pace['pick'] as int,
          every); // the setting may have changed since it was picked
      if (every > 0 &&
          pace['seen'] != true &&
          (pace['open'] as int) >= due &&
          cardPlacements.isNotEmpty) {
        _cardPlacement = cardPlacements[random.nextInt(cardPlacements.length)];
      }
    }
    await _savePace();
    return _cardPlacement;
  }

  /// The promotion to show in place of the next rewarded ad, or null when it is AdMob's turn.
  ///
  /// Every Nth rewarded ad is ours (N is set in the dashboard, default 3, 0 = never; [every] overrides it), if an app with a trailer may still be shown. Calling this changes
  /// nothing, so call it early and load the video. If the video fails, show AdMob; ours stays next.
  /// With [screenshots], an app without a trailer counts too, if it has screenshots: show them for 15 seconds instead.
  Future<PromotionItem?> nextRewardedPromotion(
      {int? every, bool screenshots = false}) async {
    every ??= (await _cachedRules()).rewardedEvery;
    final others = ((await _loadPace())['rewarded'] as int?) ?? 0;
    if (every <= 0 || others < every - 1) return null;
    for (final promo in await getPromotions()) {
      if (promo.trailerUrl != null ||
          screenshots && promo.media.any((m) => m.type == 'screenshot')) {
        return promo;
      }
    }
    return null;
  }

  /// Call after a rewarded ad that was not ours.
  Future<void> recordOtherRewardedAd() async {
    final pace = await _loadPace();
    pace['rewarded'] = ((pace['rewarded'] as int?) ?? 0) + 1;
    await _savePace();
  }

  /// Clears the saved promotions. Images stay in the image cache; what this user already saw stays.
  Future<void> clearCache() async {
    await _storage.delete(_cacheKey(false));
    await _storage.delete(_cacheKey(true));
  }

  /// Disposes client resources if owned.
  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }
}

class _FeedFetchResult {
  final bool isNotModified;
  final List<PromotionItem>? promotions;
  final ShowRules? rules;
  final String? etag;

  _FeedFetchResult({
    this.isNotModified = false,
    this.promotions,
    this.rules,
    this.etag,
  });
}
